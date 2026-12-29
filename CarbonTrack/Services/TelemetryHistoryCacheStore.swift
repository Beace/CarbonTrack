import Foundation
import os

/// Persistent multi-metric historical curve cache + iCloud Drive multi-device sync engine.
///
/// Works seamlessly under BOTH signing modes:
/// 1. **Native iCloud Ubiquity Container** (automatically activates when signed with an Apple Developer Program
///    account that has iCloud Documents capability enabled).
/// 2. **User-Selected iCloud Drive Folder via Security-Scoped Bookmark** (works 100% with free Personal Team
///    Apple IDs — no restricted iCloud entitlement required; the user picks a folder in iCloud Drive once and
///    iOS synchronizes `carbontrack_history_cache_v1.json` across all signed-in iPhone/iPad/Mac devices).
nonisolated struct CachedTrendEntry: Codable, Equatable, Sendable {
    var dataset: MetricTrendDataset
    var fetchedAt: Date
    var isImmutableHistory: Bool
}

nonisolated struct CachedCalendarMonthEntry: Codable, Equatable, Sendable {
    var dataset: CalendarMonthDataset
    var fetchedAt: Date
    var isImmutableHistory: Bool
}

nonisolated struct PersistedHistoryArchive: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 2

    var schemaVersion: Int = currentSchemaVersion
    var accountKey: String = ""
    var updatedAt: Date = Date()
    var trends: [String: CachedTrendEntry] = [:]
    var dailySummaries: [String: CachedDailySummary] = [:]
    var calendarMonths: [String: CachedCalendarMonthEntry] = [:]

    /// Upgrades older archive schemas cleanly without losing valid trend curves or daily summaries.
    /// - v1 -> v2: purges legacy `calendarMonths` (which had duplicate activity rows and cm->km unit inflation).
    mutating func migrateIfNeeded() {
        if schemaVersion < Self.currentSchemaVersion {
            calendarMonths.removeAll()
            schemaVersion = Self.currentSchemaVersion
        }
    }

    /// Lossless merge between two archives (e.g. local device vs. iCloud Drive copy from another device).
    /// - Keeps the fresher entry per key.
    /// - Prefers non-empty point sets over empty placeholders.
    static func merge(local: PersistedHistoryArchive, remote: PersistedHistoryArchive) -> PersistedHistoryArchive {
        var cleanLocal = local
        cleanLocal.migrateIfNeeded()
        var cleanRemote = remote
        cleanRemote.migrateIfNeeded()

        if !cleanLocal.accountKey.isEmpty, !cleanRemote.accountKey.isEmpty, cleanLocal.accountKey != cleanRemote.accountKey {
            // Different Garmin accounts: prefer whichever archive was updated more recently for the active account.
            return cleanLocal
        }

        var merged = cleanLocal
        if merged.accountKey.isEmpty {
            merged.accountKey = cleanRemote.accountKey
        }
        merged.updatedAt = max(cleanLocal.updatedAt, cleanRemote.updatedAt)

        for (key, rEntry) in cleanRemote.trends {
            if let lEntry = merged.trends[key] {
                if rEntry.dataset.points.isEmpty && !lEntry.dataset.points.isEmpty {
                    continue
                }
                if lEntry.dataset.points.isEmpty && !rEntry.dataset.points.isEmpty {
                    merged.trends[key] = rEntry
                } else if rEntry.fetchedAt > lEntry.fetchedAt {
                    merged.trends[key] = rEntry
                }
            } else {
                merged.trends[key] = rEntry
            }
        }

        for (dateISO, rSummary) in cleanRemote.dailySummaries {
            if merged.dailySummaries[dateISO] == nil {
                merged.dailySummaries[dateISO] = rSummary
            }
        }

        for (ymKey, rCal) in cleanRemote.calendarMonths {
            if let lCal = merged.calendarMonths[ymKey] {
                if rCal.fetchedAt > lCal.fetchedAt {
                    merged.calendarMonths[ymKey] = rCal
                }
            } else {
                merged.calendarMonths[ymKey] = rCal
            }
        }

        return merged
    }
}

nonisolated struct ICloudSyncStatus: Equatable, Sendable {
    enum Mode: String, Sendable {
        case localOnly
        case icloudDriveFolder
        case icloudContainer
    }

    var mode: Mode = .localOnly
    var folderDisplayName: String? = nil
    var lastSyncedAt: Date? = nil
    var lastError: String? = nil

    var isCloudEnabled: Bool {
        mode != .localOnly
    }

    var badgeText: String {
        switch mode {
        case .icloudContainer: tr("iCloud 云同步", "iCloud Sync")
        case .icloudDriveFolder: "iCloud Drive"
        case .localOnly: tr("仅本地缓存", "Local Only")
        }
    }
}

nonisolated enum TelemetryHistoryCacheStore {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.beace.carbontrack", category: "HistoryCache")
    private static let archiveFileName = "carbontrack_history_cache_v1.json"
    private static let bookmarkDefaultsKey = "carbontrack.icloud_folder_bookmark_v1"
    private static let folderNameDefaultsKey = "carbontrack.icloud_folder_name_v1"

    // MARK: - Local Storage Path

    static var localArchiveURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("CarbonTrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(archiveFileName)
    }

    static func loadLocalArchive(from url: URL? = nil) -> PersistedHistoryArchive {
        let target = url ?? localArchiveURL
        guard let data = try? Data(contentsOf: target),
              var archive = try? decoder().decode(PersistedHistoryArchive.self, from: data)
        else {
            return PersistedHistoryArchive()
        }
        let originalVersion = archive.schemaVersion
        archive.migrateIfNeeded()
        if originalVersion < PersistedHistoryArchive.currentSchemaVersion {
            saveLocalArchive(archive, to: target)
        }
        return archive
    }

    static func saveLocalArchive(_ archive: PersistedHistoryArchive, to url: URL? = nil) {
        let target = url ?? localArchiveURL
        let dir = target.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? encoder().encode(archive) else { return }
        try? data.write(to: target, options: .atomic)
    }

    static func clearLocalArchive(at url: URL? = nil) {
        let target = url ?? localArchiveURL
        try? FileManager.default.removeItem(at: target)
    }

    static func localArchiveSizeBytes(at url: URL? = nil) -> Int64 {
        let target = url ?? localArchiveURL
        let attrs = try? FileManager.default.attributesOfItem(atPath: target.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: - Freshness Rules

    /// Checks whether a cached trend entry can be served immediately without hitting Garmin's API.
    /// - Historical years (`isImmutableHistory == true`): never expires automatically.
    /// - Current rolling windows: fresh if fetched on the same calendar day within the TTL window
    ///   (2 hours for slow-moving weight/fitnessAge, 30 minutes for active intraday-updating metrics).
    static func isEntryFresh(
        _ entry: CachedTrendEntry,
        metric: HomeMetricKind,
        now: Date = Date(),
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> Bool {
        if entry.isImmutableHistory {
            return true
        }
        guard calendar.isDate(entry.fetchedAt, inSameDayAs: now) else {
            return false
        }
        let ttlSeconds: TimeInterval = switch metric {
        case .weight, .fitnessAge, .sleep: 2 * 60 * 60
        default: 30 * 60
        }
        return now.timeIntervalSince(entry.fetchedAt) < ttlSeconds
    }

    static func isCalendarMonthImmutable(year: Int, month: Int, now: Date = Date()) -> Bool {
        let cal = Calendar(identifier: .gregorian)
        let curYear = cal.component(.year, from: now)
        let curMonth = cal.component(.month, from: now)
        return year < curYear || (year == curYear && month < curMonth)
    }

    // MARK: - iCloud Drive Folder Bookmark & Native Ubiquity Container

    static func currentCloudStatus(defaults: UserDefaults = .standard) -> ICloudSyncStatus {
        if let containerURL = nativeUbiquityArchiveURL() {
            return ICloudSyncStatus(
                mode: .icloudContainer,
                folderDisplayName: containerURL.deletingLastPathComponent().lastPathComponent,
                lastSyncedAt: nil,
                lastError: nil
            )
        }
        if let _ = defaults.data(forKey: bookmarkDefaultsKey) {
            let name = defaults.string(forKey: folderNameDefaultsKey) ?? "iCloud Drive"
            return ICloudSyncStatus(
                mode: .icloudDriveFolder,
                folderDisplayName: name,
                lastSyncedAt: nil,
                lastError: nil
            )
        }
        return ICloudSyncStatus(mode: .localOnly)
    }

    static func bindICloudDriveFolder(
        _ folderURL: URL,
        defaults: UserDefaults = .standard
    ) throws -> String {
        let started = folderURL.startAccessingSecurityScopedResource()
        defer {
            if started {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        let bookmark = try folderURL.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let displayName = folderURL.lastPathComponent.isEmpty ? "iCloud Drive" : folderURL.lastPathComponent
        defaults.set(bookmark, forKey: bookmarkDefaultsKey)
        defaults.set(displayName, forKey: folderNameDefaultsKey)
        return displayName
    }

    static func unbindICloudDriveFolder(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: bookmarkDefaultsKey)
        defaults.removeObject(forKey: folderNameDefaultsKey)
    }

    /// Merges `localArchive` with the iCloud file (either native Ubiquity Container or user-bound iCloud Drive folder),
    /// writes the merged archive back to both local disk and iCloud, and returns the updated archive + status.
    static func syncWithICloud(
        localArchive: PersistedHistoryArchive,
        defaults: UserDefaults = .standard
    ) -> (archive: PersistedHistoryArchive, status: ICloudSyncStatus) {
        // 1. Prefer native iCloud Documents container when signed with iCloud capability
        if let ubiquityFileURL = nativeUbiquityArchiveURL() {
            return coordinatedMergeAndWrite(
                localArchive: localArchive,
                remoteFileURL: ubiquityFileURL,
                mode: .icloudContainer,
                folderDisplayName: "iCloud Documents"
            )
        }

        // 2. Fallback to user-selected iCloud Drive folder bookmark (works on Personal Team / free Apple ID)
        guard let bookmarkData = defaults.data(forKey: bookmarkDefaultsKey) else {
            return (localArchive, ICloudSyncStatus(mode: .localOnly))
        }

        let storedName = defaults.string(forKey: folderNameDefaultsKey) ?? "iCloud Drive"
        var isStale = false
        do {
            let folderURL = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            let started = folderURL.startAccessingSecurityScopedResource()
            defer {
                if started {
                    folderURL.stopAccessingSecurityScopedResource()
                }
            }
            if isStale, let refreshed = try? folderURL.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                defaults.set(refreshed, forKey: bookmarkDefaultsKey)
            }
            let fileURL = folderURL.appendingPathComponent(archiveFileName)
            return coordinatedMergeAndWrite(
                localArchive: localArchive,
                remoteFileURL: fileURL,
                mode: .icloudDriveFolder,
                folderDisplayName: storedName
            )
        } catch {
            logger.error("Failed resolving iCloud Drive bookmark: \(error.localizedDescription, privacy: .public)")
            return (
                localArchive,
                ICloudSyncStatus(
                    mode: .icloudDriveFolder,
                    folderDisplayName: storedName,
                    lastSyncedAt: nil,
                    lastError: "iCloud 目录访问失效，请重新选择同步文件夹"
                )
            )
        }
    }

    private static func nativeUbiquityArchiveURL() -> URL? {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
            return nil
        }
        let docs = root.appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs.appendingPathComponent(archiveFileName)
    }

    private static func coordinatedMergeAndWrite(
        localArchive: PersistedHistoryArchive,
        remoteFileURL: URL,
        mode: ICloudSyncStatus.Mode,
        folderDisplayName: String
    ) -> (archive: PersistedHistoryArchive, status: ICloudSyncStatus) {
        // Trigger iCloud download if the file exists only as a ubiquitous placeholder on this device
        try? FileManager.default.startDownloadingUbiquitousItem(at: remoteFileURL)

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var readError: NSError?
        var remoteArchive: PersistedHistoryArchive?

        coordinator.coordinate(readingItemAt: remoteFileURL, options: [.withoutChanges], error: &readError) { url in
            if let data = try? Data(contentsOf: url),
               let decoded = try? decoder().decode(PersistedHistoryArchive.self, from: data)
            {
                remoteArchive = decoded
            }
        }

        var merged = localArchive
        if let remoteArchive {
            merged = PersistedHistoryArchive.merge(local: localArchive, remote: remoteArchive)
        }
        merged.updatedAt = Date()

        saveLocalArchive(merged)

        var writeError: NSError?
        var innerWriteErr: Error?
        if let payload = try? encoder().encode(merged) {
            coordinator.coordinate(writingItemAt: remoteFileURL, options: [.forReplacing], error: &writeError) { url in
                do {
                    try payload.write(to: url, options: .atomic)
                } catch {
                    innerWriteErr = error
                }
            }
        }

        let errDesc = writeError?.localizedDescription ?? innerWriteErr?.localizedDescription
        let status = ICloudSyncStatus(
            mode: mode,
            folderDisplayName: folderDisplayName,
            lastSyncedAt: errDesc == nil ? Date() : nil,
            lastError: errDesc
        )
        return (merged, status)
    }

    private static func encoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private static func decoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}
