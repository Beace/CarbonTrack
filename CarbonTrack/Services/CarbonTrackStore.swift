import Foundation
import Observation
import os
import SwiftUI

@Observable
final class CarbonTrackStore {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.beace.carbontrack", category: "Store")

    var snapshot: TelemetrySnapshot
    var session: GarminCNSession?
    var appearanceMode: CarbonAppearanceMode
    var languageMode: CarbonLanguageMode
    var resolvedLanguage: CarbonLanguage
    var selectedLoginRegion: GarminRegion
    let bleHeartRate = GarminBLEHeartRateService()
    var isSyncing: Bool = false
    var isLoadingActivityDetail: Bool = false
    var lastSyncErrorMessage: String?
    var isShowingSyncSheet: Bool = false
    var activeLandscapeChartSpec: TelemetryLandscapeChartSpec? = nil

    func presentLandscapeChart(_ spec: TelemetryLandscapeChartSpec) {
        withAnimation(.spring(response: 0.28, dampingFraction: 1.0)) {
            activeLandscapeChartSpec = spec
        }
    }

    func dismissLandscapeChart() {
        withAnimation(.spring(response: 0.24, dampingFraction: 1.0)) {
            activeLandscapeChartSpec = nil
        }
    }

    private static let loginRegionDefaultsKey = "carbontrack.garmin_region_v1"

    var trendCache: [String: MetricTrendDataset] = [:]
    var trendEntries: [String: CachedTrendEntry] = [:]
    var loadingTrendKeys: Set<String> = []
    var calendarCache: [String: CalendarMonthDataset] = [:]
    var calendarEntries: [String: CachedCalendarMonthEntry] = [:]
    var iCloudStatus: ICloudSyncStatus = TelemetryHistoryCacheStore.currentCloudStatus()
    var isSyncingICloud: Bool = false
    var isMutatingGarmin: Bool = false
    var actionFeedbackBanner: String? = nil
    private var dailySummaryCache: [String: [String: Any]] = [:]
    private var persistedDailySummaries: [String: CachedDailySummary] = [:]
    private var activeSyncTask: Task<Void, Never>?
    private var iCloudPersistTask: Task<Void, Never>?
    private var feedbackDismissTask: Task<Void, Never>?

    init() {
        let savedLangMode = CarbonLanguageController.loadSavedMode()
        let initialLang = CarbonLanguageController.resolve(mode: savedLangMode)
        CarbonLanguageController.setCurrent(initialLang)
        self.languageMode = savedLangMode
        self.resolvedLanguage = initialLang

        let savedSession = KeychainVault.loadSession()
        self.session = savedSession
        if let activeReg = savedSession?.region {
            self.selectedLoginRegion = activeReg
        } else if let rawReg = UserDefaults.standard.string(forKey: Self.loginRegionDefaultsKey),
                  let savedReg = GarminRegion(rawValue: rawReg)
        {
            self.selectedLoginRegion = savedReg
        } else {
            self.selectedLoginRegion = initialLang == .zhHans ? .china : .global
        }

        self.appearanceMode = CarbonAppearanceController.loadSavedMode()
        if var cached = Self.loadCachedSnapshot() {
            if cached.userLevel == nil {
                let cachedBadgePts = cached.earnedBadges.reduce(0) { $0 + $1.points * max(1, $1.earnedCount) }
                cached.userLevel = GarminUserLevelTelemetry.resolve(
                    apiLevel: savedSession?.userLevel,
                    apiPoints: savedSession?.userPoint ?? (cachedBadgePts > 0 ? cachedBadgePts : nil),
                    apiNextThreshold: savedSession?.levelPointThreshold,
                    apiUpdateDate: savedSession?.levelUpdateDate
                )
            }
            Self.sanitizeSnapshotActivityTitles(&cached)
            for (actID, var detail) in cached.strengthDetailsByID where !detail.sets.isEmpty {
                let inputs = detail.sets.map { (token: "\($0.rawCategory) \($0.exerciseName)", reps: $0.repsCount) }
                detail.muscleActivations = MuscleMapMapper.computeActivations(from: inputs)
                cached.strengthDetailsByID[actID] = detail
            }
            self.snapshot = cached
        } else {
            self.snapshot = DemoTelemetryData.makeSnapshot()
        }

        // Hydrate persisted historical curves + daily summaries immediately for 0ms chart display
        let localArchive = TelemetryHistoryCacheStore.loadLocalArchive()
        applyHistoryArchive(localArchive)
        self.iCloudStatus = TelemetryHistoryCacheStore.currentCloudStatus()

        if iCloudStatus.isCloudEnabled {
            Task { [weak self] in
                await self?.syncHistoryCacheWithICloud(silent: true)
            }
        }
    }

    private var activeAccountKey: String {
        let base: String = if let d = session?.displayName, !d.isEmpty {
            d
        } else if let f = session?.fullName, !f.isEmpty {
            f
        } else {
            snapshot.isDemoData ? "demo" : snapshot.userFullName
        }
        if let reg = session?.region, reg == .global {
            return "global:\(base)"
        }
        return base
    }

    var cachedTrendCount: Int {
        trendEntries.count
    }

    var cachedDailySummaryCount: Int {
        persistedDailySummaries.count
    }

    var historyCacheSizeText: String {
        let bytes = TelemetryHistoryCacheStore.localArchiveSizeBytes()
        if bytes <= 0 { return "0 KB" }
        if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        }
        return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0))
    }

    var isConnectedToGarminCN: Bool {
        session != nil
    }

    var activeGarminRegion: GarminRegion {
        session?.region ?? selectedLoginRegion
    }

    func setLoginRegion(_ region: GarminRegion) {
        guard selectedLoginRegion != region else { return }
        CarbonHaptics.selection()
        withAnimation(CarbonTheme.Motion.stateChange) {
            selectedLoginRegion = region
        }
        UserDefaults.standard.set(region.rawValue, forKey: Self.loginRegionDefaultsKey)
    }

    func setLanguageMode(_ mode: CarbonLanguageMode) {
        let nextResolved = CarbonLanguageController.resolve(mode: mode)
        CarbonHaptics.selection()
        CarbonLanguageController.persistMode(mode)
        CarbonLanguageController.setCurrent(nextResolved)
        withAnimation(CarbonTheme.Motion.stateChange) {
            languageMode = mode
            resolvedLanguage = nextResolved
            if snapshot.isDemoData {
                snapshot = DemoTelemetryData.makeSnapshot()
                trendCache.removeAll()
                calendarCache.removeAll()
            }
        }
    }

    func setAppearanceMode(_ mode: CarbonAppearanceMode) {
        guard appearanceMode != mode else { return }
        CarbonHaptics.selection()
        withAnimation(CarbonTheme.Motion.stateChange) {
            appearanceMode = mode
        }
        CarbonAppearanceController.persistMode(mode)
        CarbonAppearanceController.apply(mode, animated: true)
    }

    var headerSyncSubtitle: String {
        let regionName = activeGarminRegion.displayName
        if isSyncing {
            return tr("\(regionName) · 正在拉取最新云端遥测...", "\(regionName) · Syncing cloud telemetry...")
        }
        if isConnectedToGarminCN && !snapshot.isDemoData {
            let mins = max(0, Int(Date().timeIntervalSince(snapshot.lastUpdated) / 60))
            let pullText: String = if mins == 0 {
                tr("刚刚同步", "Synced just now")
            } else if mins < 60 {
                tr("\(mins)分钟前", "\(mins)m ago")
            } else {
                tr("\(mins / 60)小时前", "\(mins / 60)h ago")
            }
            if let watchClock = snapshot.watchLastSyncTimeText, !watchClock.isEmpty {
                return tr("\(pullText) · 表端上传 \(watchClock)", "\(pullText) · Watch \(watchClock)")
            }
            return "\(regionName) · \(pullText)"
        }
        return tr("演示模式 · 点击连接佳明", "Demo Mode · Tap to connect Garmin")
    }

    // MARK: - Authentication Actions

    func connectWithServiceTicket(
        _ rawTicket: String,
        region: GarminRegion? = nil,
        onTokenExchanged: (() async -> Void)? = nil
    ) async throws {
        let targetRegion = region ?? selectedLoginRegion
        lastSyncErrorMessage = nil
        isSyncing = true
        let newSession: GarminCNSession
        do {
            newSession = try await GarminCNAuthService.exchangeServiceTicket(rawTicket, region: targetRegion)
            try KeychainVault.saveSession(newSession)
            self.session = newSession
            self.selectedLoginRegion = targetRegion
            UserDefaults.standard.set(targetRegion.rawValue, forKey: Self.loginRegionDefaultsKey)
            isSyncing = false
        } catch {
            isSyncing = false
            if Self.isCancellation(error) { return }
            throw error
        }
        if let onTokenExchanged {
            await onTokenExchanged()
            await syncNow(silent: true)
        } else {
            await syncNow()
        }
    }

    func connectWithPersonalAPIKey(
        _ apiKey: String,
        region: GarminRegion? = nil,
        onTokenExchanged: (() async -> Void)? = nil
    ) async throws {
        let targetRegion = region ?? selectedLoginRegion
        lastSyncErrorMessage = nil
        isSyncing = true
        let newSession: GarminCNSession
        do {
            newSession = try await GarminCNAuthService.exchangePersonalAPIKey(apiKey, region: targetRegion)
            try KeychainVault.saveSession(newSession)
            self.session = newSession
            self.selectedLoginRegion = targetRegion
            UserDefaults.standard.set(targetRegion.rawValue, forKey: Self.loginRegionDefaultsKey)
            isSyncing = false
        } catch {
            isSyncing = false
            if Self.isCancellation(error) { return }
            throw error
        }
        if let onTokenExchanged {
            await onTokenExchanged()
            await syncNow(silent: true)
        } else {
            await syncNow()
        }
    }

    func connectWithBearerToken(
        _ rawToken: String,
        region: GarminRegion? = nil,
        onTokenExchanged: (() async -> Void)? = nil
    ) async throws {
        let targetRegion = region ?? selectedLoginRegion
        let token = rawToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "Bearer ", with: "")
        guard !token.isEmpty else {
            throw GarminCNError.authenticationFailed(tr("Bearer Token 不能为空", "Bearer Token cannot be empty"))
        }

        let previousSession = session
        let manualSession = GarminCNSession(
            region: targetRegion,
            authMethod: .manualBearer,
            accessToken: token
        )
        try KeychainVault.saveSession(manualSession)
        self.session = manualSession
        self.selectedLoginRegion = targetRegion
        UserDefaults.standard.set(targetRegion.rawValue, forKey: Self.loginRegionDefaultsKey)

        if let onTokenExchanged {
            await syncNow(silent: true)
            if let syncErr = lastSyncErrorMessage {
                if let previousSession {
                    try? KeychainVault.saveSession(previousSession)
                    self.session = previousSession
                    self.selectedLoginRegion = previousSession.region
                } else {
                    KeychainVault.deleteSession()
                    self.session = nil
                }
                self.lastSyncErrorMessage = nil
                throw GarminCNError.authenticationFailed(syncErr)
            }
            await onTokenExchanged()
        } else {
            await syncNow()
        }
    }

    /// Re-verifies the active Keychain OAuth session (`sso.garmin.cn` / `connectapi.garmin.cn`),
    /// refreshes expiring tokens if needed, and pulls fresh cloud telemetry.
    func verifyActiveAuthorization(
        onVerified: (() async -> Void)? = nil
    ) async throws {
        guard let currentSession = session else {
            throw GarminCNError.sessionExpired
        }
        lastSyncErrorMessage = nil
        let validated = try await GarminCNAuthService.ensureValidSession(currentSession)
        try KeychainVault.saveSession(validated)
        self.session = validated
        if let onVerified {
            await onVerified()
            await syncNow(silent: true)
        } else {
            await syncNow()
        }
    }

    func disconnectAndRestoreDemo() {
        activeSyncTask?.cancel()
        activeSyncTask = nil
        KeychainVault.deleteSession()
        session = nil
        isSyncing = false
        lastSyncErrorMessage = nil
        trendCache.removeAll()
        trendEntries.removeAll()
        calendarCache.removeAll()
        calendarEntries.removeAll()
        dailySummaryCache.removeAll()
        persistedDailySummaries.removeAll()
        snapshot = DemoTelemetryData.makeSnapshot()
        Self.deleteCachedSnapshot()
        TelemetryHistoryCacheStore.clearLocalArchive()
    }

    // MARK: - Live Sync from `connectapi.garmin.cn`

    func syncNow(silent: Bool = false) async {
        guard let currentSession = session else {
            if !silent {
                isShowingSyncSheet = true
            }
            return
        }

        if let existingTask = activeSyncTask {
            await existingTask.value
            return
        }

        isSyncing = true
        lastSyncErrorMessage = nil

        let emitHaptic = !silent
        let task = Task { @MainActor in
            defer {
                self.isSyncing = false
                self.activeSyncTask = nil
            }
            do {
                var (freshSnapshot, refreshedSession) = try await GarminCNAPIClient.fetchFullTelemetry(using: currentSession)
                if freshSnapshot.userAvatarData == nil,
                   freshSnapshot.userAvatarURL == self.snapshot.userAvatarURL
                {
                    freshSnapshot.userAvatarData = self.snapshot.userAvatarData
                }
                // Preserve user-configured local weight goal if Garmin CN user-settings omitted `goalWeight`
                if freshSnapshot.bodyComposition.goalWeightKg == nil,
                   let localGoal = Self.loadSavedGoalWeightKg()
                {
                    freshSnapshot.bodyComposition.goalWeightKg = localGoal
                } else if let cloudGoal = freshSnapshot.bodyComposition.goalWeightKg {
                    Self.persistGoalWeightKg(cloudGoal)
                }
                Self.sanitizeSnapshotActivityTitles(&freshSnapshot)
                self.session = refreshedSession
                try? KeychainVault.saveSession(refreshedSession)
                // Preserve immutable historical years & past-day summaries; only mark today-inclusive caches stale
                self.invalidateTodayDependentCachesOnly()
                withAnimation(CarbonTheme.Motion.stateChange) {
                    self.snapshot = freshSnapshot
                    self.lastSyncErrorMessage = nil
                }
                if emitHaptic {
                    CarbonHaptics.success()
                }
                Self.saveCachedSnapshot(freshSnapshot)
                self.persistHistoryArchiveAndScheduleICloudSync()
            } catch {
                if Self.isCancellation(error) {
                    self.logger.debug("Ignored cooperative cancellation during Garmin.cn sync")
                    return
                }
                self.logger.error("Garmin.cn sync error: \(error.localizedDescription, privacy: .public)")
                self.lastSyncErrorMessage = error.localizedDescription
            }
        }
        activeSyncTask = task
        await task.value
    }

    // MARK: - Multi-Range & Year-Scoped Historical Trend Loading (`1D / 7D / 1M / 3M / 6M / 1Y + Year`)

    func trendKey(metric: HomeMetricKind, range: MetricTimeRange, year: Int? = nil) -> String {
        if range == .oneYear, let year {
            return "\(metric.rawValue)-\(range.rawValue)-\(year)"
        }
        return "\(metric.rawValue)-\(range.rawValue)"
    }

    func cachedTrend(metric: HomeMetricKind, range: MetricTimeRange, year: Int? = nil) -> MetricTrendDataset? {
        if range == .today {
            return DemoTelemetryData.makeTodayTrendDataset(metric: metric, snapshot: snapshot)
        }
        let key = trendKey(metric: metric, range: range, year: year)
        if let hit = trendCache[key] { return hit }
        if snapshot.isDemoData || session == nil {
            let demo = DemoTelemetryData.makeDemoTrendDataset(
                metric: metric,
                range: range,
                snapshot: snapshot,
                selectedYear: year
            )
            trendCache[key] = demo
            return demo
        }
        return nil
    }

    func cachedTrendEntry(metric: HomeMetricKind, range: MetricTimeRange, year: Int? = nil) -> CachedTrendEntry? {
        trendEntries[trendKey(metric: metric, range: range, year: year)]
    }

    func isTrendLoading(metric: HomeMetricKind, range: MetricTimeRange, year: Int? = nil) -> Bool {
        loadingTrendKeys.contains(trendKey(metric: metric, range: range, year: year))
    }

    func ensureTrendLoaded(
        metric: HomeMetricKind,
        range: MetricTimeRange,
        year: Int? = nil,
        forceRefresh: Bool = false
    ) async {
        if range == .today {
            let todayDataset = DemoTelemetryData.makeTodayTrendDataset(metric: metric, snapshot: snapshot)
            let key = trendKey(metric: metric, range: .today, year: nil)
            trendCache[key] = todayDataset
            return
        }

        let key = trendKey(metric: metric, range: range, year: year)

        guard let currentSession = session, !snapshot.isDemoData else {
            if !forceRefresh, trendCache[key] != nil { return }
            let demo = DemoTelemetryData.makeDemoTrendDataset(
                metric: metric,
                range: range,
                snapshot: snapshot,
                selectedYear: year
            )
            withAnimation(CarbonTheme.Motion.stateChange) {
                trendCache[key] = demo
            }
            return
        }

        // Fast cache hit:
        // - Historical years (`isImmutableHistory == true`) never re-fetch unless explicitly pulled to refresh.
        // - Active rolling windows skip network when still fresh within TTL.
        if !forceRefresh,
           let entry = trendEntries[key],
           TelemetryHistoryCacheStore.isEntryFresh(entry, metric: metric)
        {
            if trendCache[key] == nil {
                trendCache[key] = entry.dataset
            }
            return
        }

        guard !loadingTrendKeys.contains(key) else { return }
        loadingTrendKeys.insert(key)
        defer { loadingTrendKeys.remove(key) }

        do {
            let currentSnap = snapshot
            let existingSummaries = dailySummaryCache
            let window = MetricDateWindow.resolve(range: range, year: year)
            let result = try await GarminCNAPIClient.fetchMetricHistory(
                metric: metric,
                range: range,
                selectedYear: year,
                session: currentSession,
                snapshot: currentSnap,
                cachedSummaries: existingSummaries
            )
            for (d, dict) in result.mergedSummaries {
                self.dailySummaryCache[d] = dict
                if let compact = CachedDailySummary(calendarDate: d, rawDict: dict) {
                    self.persistedDailySummaries[d] = compact
                }
            }
            if let resolvedName = result.updatedDisplayName,
               var updatedSession = self.session,
               (updatedSession.displayName ?? "").isEmpty
            {
                updatedSession.displayName = resolvedName
                self.session = updatedSession
                try? KeychainVault.saveSession(updatedSession)
            }
            let entry = CachedTrendEntry(
                dataset: result.dataset,
                fetchedAt: Date(),
                isImmutableHistory: !window.includesToday
            )
            withAnimation(CarbonTheme.Motion.stateChange) {
                self.trendCache[key] = result.dataset
                self.trendEntries[key] = entry
            }
            persistHistoryArchiveAndScheduleICloudSync()
        } catch {
            if Self.isCancellation(error) { return }
            logger.error("Failed loading \(key, privacy: .public) trend: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Persistent Local & iCloud Drive History Cache Management

    private func applyHistoryArchive(_ archive: PersistedHistoryArchive) {
        for (key, entry) in archive.trends {
            trendEntries[key] = entry
            trendCache[key] = entry.dataset
        }
        for (dateISO, summary) in archive.dailySummaries {
            persistedDailySummaries[dateISO] = summary
            if dailySummaryCache[dateISO] == nil {
                dailySummaryCache[dateISO] = summary.toRawDictionary()
            }
        }
        for (ymKey, var entry) in archive.calendarMonths {
            Self.sanitizeCalendarDataset(&entry.dataset, activities: snapshot.activities)
            calendarEntries[ymKey] = entry
            calendarCache[ymKey] = entry.dataset
        }
    }

    private static func sanitizeSnapshotActivityTitles(_ snap: inout TelemetrySnapshot) {
        var sportByID: [String: String] = [:]
        for idx in snap.activities.indices {
            let sport = snap.activities[idx].sportTypeKey
            sportByID[snap.activities[idx].id] = sport
            snap.activities[idx].title = GarminFormatter.normalizedActivityTitle(
                snap.activities[idx].title,
                sportTypeKey: sport
            )
            if (sport.contains("treadmill") || sport == "indoor_running" || sport == "virtual_run"),
               snap.activities[idx].sfSymbolName == "figure.run"
            {
                snap.activities[idx].sfSymbolName = "figure.run.treadmill"
            }
        }
        for (id, var detail) in snap.runDetailsByID {
            let sport = detail.sportTypeKey.isEmpty ? (sportByID[id] ?? "running") : detail.sportTypeKey
            detail.title = GarminFormatter.normalizedActivityTitle(detail.title, sportTypeKey: sport)
            snap.runDetailsByID[id] = detail
        }
        for idx in snap.personalRecords.indices {
            let note = snap.personalRecords[idx].paceOrNoteText
            if GarminFormatter.isGarminSuggestedRunTitle(note) {
                let sport = snap.personalRecords[idx].activityID.flatMap { sportByID[$0] }
                    ?? (snap.personalRecords[idx].category == .running ? "running" : "")
                if !sport.isEmpty {
                    snap.personalRecords[idx].paceOrNoteText = GarminFormatter.normalizedActivityTitle(
                        note,
                        sportTypeKey: sport
                    )
                }
            }
        }
    }

    private static func sanitizeCalendarDataset(_ dataset: inout CalendarMonthDataset, activities: [ActivitySummaryItem]) {
        let sportByID = Dictionary(uniqueKeysWithValues: activities.map { ($0.id, $0.sportTypeKey) })
        for (dateKey, var list) in dataset.itemsByDate {
            for idx in list.indices where list[idx].itemKind != "workout" {
                if let actID = list[idx].activityID, let sport = sportByID[actID] {
                    list[idx].title = GarminFormatter.normalizedActivityTitle(list[idx].title, sportTypeKey: sport)
                } else if list[idx].itemKind == "run" {
                    list[idx].title = GarminFormatter.normalizedActivityTitle(list[idx].title, sportTypeKey: "running")
                }
            }
            dataset.itemsByDate[dateKey] = list
        }
    }

    private func buildCurrentHistoryArchive() -> PersistedHistoryArchive {
        PersistedHistoryArchive(
            schemaVersion: PersistedHistoryArchive.currentSchemaVersion,
            accountKey: activeAccountKey,
            updatedAt: Date(),
            trends: trendEntries,
            dailySummaries: persistedDailySummaries,
            calendarMonths: calendarEntries
        )
    }

    private func invalidateTodayDependentCachesOnly() {
        let todayISO = Self.todayISOString()
        dailySummaryCache.removeValue(forKey: todayISO)
        persistedDailySummaries.removeValue(forKey: todayISO)

        // Keep cached curves visible for zero-flash UI, but backdate `fetchedAt` on non-immutable entries
        // so the next visit quietly refreshes them while immutable historical years remain permanently cached.
        let staleDate = Date(timeIntervalSince1970: 0)
        for (key, var entry) in trendEntries where !entry.isImmutableHistory {
            entry.fetchedAt = staleDate
            trendEntries[key] = entry
        }
        for (key, var calEntry) in calendarEntries where !calEntry.isImmutableHistory {
            calEntry.fetchedAt = staleDate
            calendarEntries[key] = calEntry
            calendarCache.removeValue(forKey: key)
        }
    }

    private func invalidateMutableMetricCache(_ metric: HomeMetricKind) {
        let prefix = "\(metric.rawValue)-"
        for (key, entry) in trendEntries where key.hasPrefix(prefix) && !entry.isImmutableHistory {
            trendEntries.removeValue(forKey: key)
            trendCache.removeValue(forKey: key)
        }
        persistHistoryArchiveAndScheduleICloudSync()
    }

    private func persistHistoryArchiveAndScheduleICloudSync() {
        guard !snapshot.isDemoData else { return }
        let archive = buildCurrentHistoryArchive()
        Task.detached(priority: .utility) {
            TelemetryHistoryCacheStore.saveLocalArchive(archive)
        }

        if iCloudStatus.isCloudEnabled {
            iCloudPersistTask?.cancel()
            iCloudPersistTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                await self?.syncHistoryCacheWithICloud(silent: true)
            }
        }
    }

    func bindICloudDriveFolder(_ folderURL: URL) async {
        do {
            let folderName = try TelemetryHistoryCacheStore.bindICloudDriveFolder(folderURL)
            iCloudStatus = ICloudSyncStatus(
                mode: .icloudDriveFolder,
                folderDisplayName: folderName,
                lastSyncedAt: nil,
                lastError: nil
            )
            await syncHistoryCacheWithICloud(silent: false)
        } catch {
            iCloudStatus.lastError = "绑定 iCloud Drive 文件夹失败：\(error.localizedDescription)"
        }
    }

    func unbindICloudDriveFolder() {
        TelemetryHistoryCacheStore.unbindICloudDriveFolder()
        iCloudStatus = TelemetryHistoryCacheStore.currentCloudStatus()
        showTransientFeedback(tr("已断开 iCloud Drive 同步目录（本地缓存已保留）", "Disconnected iCloud Drive folder (local cache kept)"))
    }

    func syncHistoryCacheWithICloud(silent: Bool = false) async {
        guard !isSyncingICloud else { return }
        isSyncingICloud = true
        defer { isSyncingICloud = false }

        let localArchive = buildCurrentHistoryArchive()
        let result = await Self.runOffMainICloudSync(localArchive: localArchive)
        withAnimation(CarbonTheme.Motion.stateChange) {
            applyHistoryArchive(result.archive)
            iCloudStatus = result.status
        }
        if !silent {
            if let err = result.status.lastError {
                showTransientFeedback(err)
            } else if result.status.isCloudEnabled {
                showTransientFeedback(
                    tr(
                        "已与 iCloud 合并同步（\(trendEntries.count) 条曲线 · \(persistedDailySummaries.count) 天记录）",
                        "Merged with iCloud (\(trendEntries.count) curves · \(persistedDailySummaries.count) days)"
                    )
                )
            } else {
                showTransientFeedback(tr("本地历史缓存已保存", "Local history cache saved"))
            }
        }
    }

    func clearHistoryCache() {
        trendCache.removeAll()
        trendEntries.removeAll()
        calendarCache.removeAll()
        calendarEntries.removeAll()
        dailySummaryCache.removeAll()
        persistedDailySummaries.removeAll()
        TelemetryHistoryCacheStore.clearLocalArchive()
        showTransientFeedback(tr("已清理本地历史曲线缓存", "Cleared local curve cache"))
    }

    private nonisolated static func runOffMainICloudSync(
        localArchive: PersistedHistoryArchive
    ) async -> (archive: PersistedHistoryArchive, status: ICloudSyncStatus) {
        await Task.detached(priority: .utility) {
            TelemetryHistoryCacheStore.syncWithICloud(localArchive: localArchive)
        }.value
    }

    private static func todayISOString() -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }

    nonisolated static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    // MARK: - On-Demand Activity Detail Hydration

    func ensureRunDetailLoaded(activityID: String) async {
        if snapshot.runDetailsByID[activityID] != nil { return }
        guard let currentSession = session else { return }

        isLoadingActivityDetail = true
        defer { isLoadingActivityDetail = false }

        let fallback = snapshot.activities.first(where: { $0.id == activityID })
        if let detail = try? await GarminCNAPIClient.fetchRunActivityDetail(
            activityID: activityID,
            fallbackItem: fallback,
            session: currentSession
        ) {
            snapshot.runDetailsByID[activityID] = detail
            Self.saveCachedSnapshot(snapshot)
        }
    }

    func ensureStrengthDetailLoaded(activityID: String) async {
        if snapshot.strengthDetailsByID[activityID] != nil { return }
        guard let currentSession = session else { return }

        isLoadingActivityDetail = true
        defer { isLoadingActivityDetail = false }

        let fallback = snapshot.activities.first(where: { $0.id == activityID })
        if let detail = try? await GarminCNAPIClient.fetchStrengthActivityDetail(
            activityID: activityID,
            fallbackItem: fallback,
            session: currentSession
        ) {
            snapshot.strengthDetailsByID[activityID] = detail
            Self.saveCachedSnapshot(snapshot)
        }
    }

    // MARK: - Interactive Write & Training Management Actions (`garmin.cn`)

    private func showTransientFeedback(_ text: String) {
        feedbackDismissTask?.cancel()
        withAnimation(CarbonTheme.Motion.stateChange) {
            actionFeedbackBanner = text
        }
        CarbonHaptics.success()
        feedbackDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            if self.actionFeedbackBanner == text {
                withAnimation(CarbonTheme.Motion.stateChange) {
                    self.actionFeedbackBanner = nil
                }
            }
        }
    }

    func logHydration(addML: Int) async {
        withAnimation(CarbonTheme.Motion.stateChange) {
            snapshot.hydration.intakeML = max(0, snapshot.hydration.intakeML + addML)
        }
        invalidateMutableMetricCache(.hydration)
        Self.saveCachedSnapshot(snapshot)

        if let currentSession = session, !snapshot.isDemoData {
            do {
                try await GarminCNAPIClient.logHydrationToGarmin(addML: addML, session: currentSession)
                showTransientFeedback(tr("已同步佳明饮水 +\(addML) ml", "Synced +\(addML) ml hydration to Garmin"))
            } catch {
                if !Self.isCancellation(error) {
                    showTransientFeedback(tr("已本地记录 +\(addML) ml（佳明云端稍后同步）", "Logged +\(addML) ml locally"))
                }
            }
        } else {
            showTransientFeedback(tr("已记录饮水 +\(addML) ml", "Logged +\(addML) ml hydration"))
        }
    }

    func logWeight(weightKg: Double) async {
        guard weightKg > 20, weightKg < 260 else { return }
        let prev = snapshot.bodyComposition.weightKg ?? weightKg
        let rounded = (weightKg * 10).rounded() / 10.0
        withAnimation(CarbonTheme.Motion.stateChange) {
            if let oldBmi = snapshot.bodyComposition.bmi, prev > 20 {
                let ratio = rounded / prev
                snapshot.bodyComposition.bmi = ((oldBmi * ratio) * 10).rounded() / 10.0
            }
            snapshot.bodyComposition.deltaKg = ((rounded - prev) * 10).rounded() / 10.0
            snapshot.bodyComposition.weightKg = rounded
            snapshot.bodyComposition.updatedDateText = "更新于 今日"
        }
        invalidateMutableMetricCache(.weight)
        Self.saveCachedSnapshot(snapshot)

        if let currentSession = session, !snapshot.isDemoData {
            isMutatingGarmin = true
            defer { isMutatingGarmin = false }
            do {
                try await GarminCNAPIClient.logWeightToGarmin(weightKg: rounded, session: currentSession)
                showTransientFeedback(
                    tr(
                        String(format: "体重 %.1f kg 已同步至%@", rounded, currentSession.region.displayName),
                        String(format: "Weight %.1f kg synced to %@", rounded, currentSession.region.displayName)
                    )
                )
            } catch {
                if !Self.isCancellation(error) {
                    showTransientFeedback(tr(String(format: "已记录体重 %.1f kg", rounded), String(format: "Logged weight %.1f kg", rounded)))
                }
            }
        } else {
            showTransientFeedback(tr(String(format: "已更新体重 %.1f kg", rounded), String(format: "Updated weight %.1f kg", rounded)))
        }
    }

    func createGear(brand: String, model: String, nickname: String, maxDistanceKm: Double) async {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let todayStr = fmt.string(from: Date())

        isMutatingGarmin = true
        defer { isMutatingGarmin = false }

        if let currentSession = session, !snapshot.isDemoData,
           let created = try? await GarminCNAPIClient.createGearOnGarmin(
               brandName: brand,
               modelName: model,
               displayName: nickname,
               maxDistanceKm: maxDistanceKm,
               firstUseDateISO: todayStr,
               session: currentSession
           )
        {
            withAnimation(CarbonTheme.Motion.stateChange) {
                snapshot.gearItems.insert(created, at: 0)
            }
            Self.saveCachedSnapshot(snapshot)
            showTransientFeedback(
                tr(
                    "新跑鞋「\(created.displayName)」已同步至\(currentSession.region.displayName)装备库",
                    "Synced shoe \"\(created.displayName)\" to \(currentSession.region.displayName)"
                )
            )
            return
        }

        let localGear = GarminGearItem(
            id: UUID().uuidString.lowercased(),
            brandName: brand.isEmpty ? tr("跑鞋", "Shoes") : brand,
            modelName: model.isEmpty ? nickname : model,
            displayName: nickname.isEmpty ? "\(brand) \(model)" : nickname,
            gearType: "SHOES",
            totalDistanceKm: 0,
            maxDistanceKm: maxDistanceKm,
            totalActivities: 0,
            firstUseDateText: todayStr,
            isRetired: false
        )
        withAnimation(CarbonTheme.Motion.stateChange) {
            snapshot.gearItems.insert(localGear, at: 0)
        }
        Self.saveCachedSnapshot(snapshot)
        showTransientFeedback(tr("已添加装备「\(localGear.displayName)」", "Added gear \"\(localGear.displayName)\""))
    }

    func bindGear(_ gear: GarminGearItem, toActivityID activityID: String) async {
        let prevUUID = snapshot.runDetailsByID[activityID]?.linkedGearUUID
        withAnimation(CarbonTheme.Motion.stateChange) {
            if var detail = snapshot.runDetailsByID[activityID] {
                detail.linkedGearUUID = gear.id
                detail.gearSummaryText = String(format: "%@ %@ · %.0f km", gear.brandName, gear.modelName, gear.totalDistanceKm)
                snapshot.runDetailsByID[activityID] = detail
            }
        }
        Self.saveCachedSnapshot(snapshot)

        if let currentSession = session, !snapshot.isDemoData {
            try? await GarminCNAPIClient.linkGearToActivityOnGarmin(
                gearUUID: gear.id,
                previousGearUUID: prevUUID,
                activityID: activityID,
                session: currentSession
            )
            showTransientFeedback(tr("已绑定装备：\(gear.displayName)", "Linked gear: \(gear.displayName)"))
        } else {
            showTransientFeedback(tr("已关联装备：\(gear.displayName)", "Linked gear: \(gear.displayName)"))
        }
    }

    func renameActivity(activityID: String, newName: String) async {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        withAnimation(CarbonTheme.Motion.stateChange) {
            if let idx = snapshot.activities.firstIndex(where: { $0.id == activityID }) {
                snapshot.activities[idx].title = clean
            }
            if var run = snapshot.runDetailsByID[activityID] {
                run.title = clean
                snapshot.runDetailsByID[activityID] = run
            }
            if var str = snapshot.strengthDetailsByID[activityID] {
                str.title = clean
                snapshot.strengthDetailsByID[activityID] = str
            }
        }
        Self.saveCachedSnapshot(snapshot)

        if let currentSession = session, !snapshot.isDemoData {
            try? await GarminCNAPIClient.renameActivityOnGarmin(
                activityID: activityID,
                newName: clean,
                session: currentSession
            )
            showTransientFeedback(
                tr(
                    "活动名称已同步至\(currentSession.region.displayName)",
                    "Activity name synced to \(currentSession.region.displayName)"
                )
            )
        } else {
            showTransientFeedback(tr("活动已重命名为「\(clean)」", "Renamed activity to \"\(clean)\""))
        }
    }

    func updateStrengthSet(
        activityID: String,
        setItem: StrengthExerciseSetItem,
        newWeightKg: Double,
        newReps: Int
    ) async {
        guard var detail = snapshot.strengthDetailsByID[activityID] else { return }
        if let sIdx = detail.sets.firstIndex(where: { $0.id == setItem.id }) {
            let cleanW = max(0, (newWeightKg * 10).rounded() / 10.0)
            let cleanR = max(1, newReps)
            detail.sets[sIdx].weightKg = cleanW
            detail.sets[sIdx].repsCount = cleanR
            detail.sets[sIdx].repsText = "\(cleanR) 次"
            let wText = cleanW > 0.1 ? String(format: "负重 %.1f kg", cleanW) : "负重 0 kg"
            let restText = detail.sets[sIdx].restSeconds > 0 ? " · 休息 \(detail.sets[sIdx].restSeconds)s" : ""
            detail.sets[sIdx].detailLineText = "做功 \(detail.sets[sIdx].workSeconds)s\(restText) · \(wText)"

            let totReps = detail.sets.reduce(0) { $0 + $1.repsCount }
            let totVol = detail.sets.reduce(0.0) { $0 + $1.weightKg * Double(max(1, $1.repsCount)) }
            detail.totalRepsText = "\(totReps) 次"
            detail.totalVolumeText = totVol > 0 ? "\(GarminFormatter.groupedInteger(Int(totVol.rounded()))) kg" : "自重训练"
            detail.muscleActivations = MuscleMapMapper.computeActivations(
                from: detail.sets.map { ("\($0.rawCategory) \($0.exerciseName)", $0.repsCount) }
            )
            withAnimation(CarbonTheme.Motion.stateChange) {
                snapshot.strengthDetailsByID[activityID] = detail
            }
            Self.saveCachedSnapshot(snapshot)

            if let currentSession = session, !snapshot.isDemoData {
                isMutatingGarmin = true
                defer { isMutatingGarmin = false }
                if let updatedRaw = try? await GarminCNAPIClient.updateStrengthSetOnGarmin(
                    activityID: activityID,
                    rawArrayIndex: setItem.rawArrayIndex,
                    weightKg: cleanW,
                    repsCount: cleanR,
                    rawSetsData: detail.rawSetsJSONData,
                    session: currentSession
                ) {
                    snapshot.strengthDetailsByID[activityID]?.rawSetsJSONData = updatedRaw
                    Self.saveCachedSnapshot(snapshot)
                }
                showTransientFeedback(
                    tr(
                        "第 \(setItem.setNumberText) 组负重已同步至\(currentSession.region.displayName)",
                        "Set \(setItem.setNumberText) synced to \(currentSession.region.displayName)"
                    )
                )
            } else {
                showTransientFeedback(
                    tr(
                        "已更新 \(setItem.setNumberText) 负重与次数",
                        "Updated \(setItem.setNumberText) weight & reps"
                    )
                )
            }
        }
    }

    func ensureCalendarMonthLoaded(year: Int, month: Int, forceRefresh: Bool = false) async {
        let key = String(format: "%04d-%02d", year, month)
        if !forceRefresh, let entry = calendarEntries[key] {
            let isFresh = entry.isImmutableHistory || Date().timeIntervalSince(entry.fetchedAt) < 30 * 60
            if isFresh {
                if calendarCache[key] == nil {
                    calendarCache[key] = entry.dataset
                }
                return
            }
        } else if !forceRefresh, calendarCache[key] != nil {
            return
        }
        let dataset = await GarminCNAPIClient.fetchCalendarMonth(
            year: year,
            month: month,
            activities: snapshot.activities,
            workouts: snapshot.structuredWorkouts,
            session: snapshot.isDemoData ? nil : session
        )
        let calEntry = CachedCalendarMonthEntry(
            dataset: dataset,
            fetchedAt: Date(),
            isImmutableHistory: TelemetryHistoryCacheStore.isCalendarMonthImmutable(year: year, month: month)
        )
        withAnimation(CarbonTheme.Motion.stateChange) {
            calendarCache[key] = dataset
            calendarEntries[key] = calEntry
        }
        persistHistoryArchiveAndScheduleICloudSync()
    }

    func createIntervalWorkout(_ draft: IntervalWorkoutDraft) async {
        isMutatingGarmin = true
        defer { isMutatingGarmin = false }

        if let currentSession = session, !snapshot.isDemoData,
           let uploaded = try? await GarminCNAPIClient.uploadIntervalWorkoutToGarmin(draft: draft, session: currentSession)
        {
            withAnimation(CarbonTheme.Motion.stateChange) {
                snapshot.structuredWorkouts.insert(uploaded, at: 0)
            }
            Self.saveCachedSnapshot(snapshot)
            showTransientFeedback(
                tr(
                    "间歇课表已上传至\(currentSession.region.displayName)云端（手表同步后可用）",
                    "Workout uploaded to \(currentSession.region.displayName) (sync watch to load)"
                )
            )
            return
        }

        let local = StructuredWorkoutItem(
            id: UUID().uuidString,
            name: draft.name,
            sportKey: "running",
            estimatedDurationText: tr(
                "\(draft.warmupMinutes + draft.cooldownMinutes + draft.repeatCount * 6) 分钟",
                "\(draft.warmupMinutes + draft.cooldownMinutes + draft.repeatCount * 6) min"
            ),
            stepsSummaryText: tr(
                "热身 \(draft.warmupMinutes)分 · \(draft.repeatCount)×(\(draft.intervalDistanceMeters)m @ \(draft.formattedTargetPace) + 休 \(draft.recoverySeconds)s) · 冷身 \(draft.cooldownMinutes)分",
                "Warmup \(draft.warmupMinutes)m · \(draft.repeatCount)×(\(draft.intervalDistanceMeters)m @ \(draft.formattedTargetPace) + \(draft.recoverySeconds)s rec) · Cooldown \(draft.cooldownMinutes)m"
            ),
            stepCount: 3
        )
        withAnimation(CarbonTheme.Motion.stateChange) {
            snapshot.structuredWorkouts.insert(local, at: 0)
        }
        Self.saveCachedSnapshot(snapshot)
        showTransientFeedback(tr("已创建课表「\(local.name)」", "Created workout \"\(local.name)\""))
    }

    func scheduleWorkout(_ workout: StructuredWorkoutItem, on date: Date) async {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let dateISO = fmt.string(from: date)

        if let currentSession = session, !snapshot.isDemoData {
            isMutatingGarmin = true
            defer { isMutatingGarmin = false }
            try? await GarminCNAPIClient.scheduleWorkoutOnGarmin(
                workoutID: workout.id,
                dateISO: dateISO,
                session: currentSession
            )
        }

        let cal = Calendar(identifier: .gregorian)
        let yr = cal.component(.year, from: date)
        let mo = cal.component(.month, from: date)
        let key = String(format: "%04d-%02d", yr, mo)
        calendarCache.removeValue(forKey: key)
        await ensureCalendarMonthLoaded(year: yr, month: mo, forceRefresh: true)
        showTransientFeedback(
            tr(
                "已排入 \(dateISO) 日历，\(snapshot.deviceModelCode) 同步后自动提醒",
                "Scheduled for \(dateISO) — sync \(snapshot.deviceModelCode) to load"
            )
        )
    }

    func updateDailyStepGoal(_ newGoal: Int) async {
        let clean = max(2000, min(50000, newGoal))
        withAnimation(CarbonTheme.Motion.stateChange) {
            snapshot.steps.dailyGoal = clean
            if let lastIdx = snapshot.steps.recentWeekDays.indices.last,
               snapshot.steps.recentWeekDays[lastIdx].isToday
            {
                snapshot.steps.recentWeekDays[lastIdx].goal = clean
            }
        }
        invalidateMutableMetricCache(.steps)
        Self.saveCachedSnapshot(snapshot)

        if let currentSession = session, !snapshot.isDemoData {
            isMutatingGarmin = true
            defer { isMutatingGarmin = false }
            do {
                try await GarminCNAPIClient.updateDailyStepGoalOnGarmin(newGoal: clean, session: currentSession)
                showTransientFeedback(
                    tr(
                        "每日步数目标 \(GarminFormatter.groupedInteger(clean)) 步已同步至\(currentSession.region.displayName)",
                        "Daily step goal \(GarminFormatter.groupedInteger(clean)) synced to \(currentSession.region.displayName)"
                    )
                )
            } catch {
                if !Self.isCancellation(error) {
                    showTransientFeedback(
                        tr(
                            "已本地设定步数目标 \(GarminFormatter.groupedInteger(clean)) 步",
                            "Set local step goal to \(GarminFormatter.groupedInteger(clean))"
                        )
                    )
                }
            }
        } else {
            showTransientFeedback(
                tr(
                    "每日步数目标已更新为 \(GarminFormatter.groupedInteger(clean)) 步",
                    "Updated daily step goal to \(GarminFormatter.groupedInteger(clean))"
                )
            )
        }
    }

    func updateWeightGoal(_ goalWeightKg: Double?) async {
        let cleaned: Double? = if let kg = goalWeightKg, kg >= 25, kg <= 220 {
            (kg * 10.0).rounded() / 10.0
        } else {
            nil
        }

        withAnimation(CarbonTheme.Motion.stateChange) {
            snapshot.bodyComposition.goalWeightKg = cleaned
        }
        Self.persistGoalWeightKg(cleaned)
        invalidateMutableMetricCache(.weight)
        Self.saveCachedSnapshot(snapshot)

        if let currentSession = session, !snapshot.isDemoData {
            isMutatingGarmin = true
            defer { isMutatingGarmin = false }
            do {
                try await GarminCNAPIClient.updateWeightGoalOnGarmin(goalWeightKg: cleaned, session: currentSession)
                if let cleaned {
                    showTransientFeedback(
                        tr(
                            String(format: "目标体重 %.1f kg 已同步至%@", cleaned, currentSession.region.displayName),
                            String(format: "Goal weight %.1f kg synced to %@", cleaned, currentSession.region.displayName)
                        )
                    )
                } else {
                    showTransientFeedback(
                        tr(
                            "已清除目标体重并同步至\(currentSession.region.displayName)",
                            "Cleared goal weight on \(currentSession.region.displayName)"
                        )
                    )
                }
            } catch {
                if !Self.isCancellation(error) {
                    if let cleaned {
                        showTransientFeedback(
                            tr(
                                String(format: "已本地设定目标体重 %.1f kg", cleaned),
                                String(format: "Set local goal weight to %.1f kg", cleaned)
                            )
                        )
                    } else {
                        showTransientFeedback(tr("已清除本地目标体重", "Cleared local goal weight"))
                    }
                }
            }
        } else {
            if let cleaned {
                showTransientFeedback(
                    tr(
                        String(format: "目标体重已更新为 %.1f kg", cleaned),
                        String(format: "Goal weight updated to %.1f kg", cleaned)
                    )
                )
            } else {
                showTransientFeedback(tr("已清除目标体重", "Cleared goal weight"))
            }
        }
    }

    private static let goalWeightDefaultsKey = "carbontrack.goal_weight_kg_v1"

    private static func loadSavedGoalWeightKg() -> Double? {
        let val = UserDefaults.standard.double(forKey: goalWeightDefaultsKey)
        return val >= 25 ? val : nil
    }

    private static func persistGoalWeightKg(_ kg: Double?) {
        if let kg, kg >= 25 {
            UserDefaults.standard.set(kg, forKey: goalWeightDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: goalWeightDefaultsKey)
        }
    }

    func exportGPXFile(
        activityID: String,
        title: String,
        routePoints: [ActivityRoutePoint],
        hrSeries: [Double] = []
    ) async -> URL? {
        isMutatingGarmin = true
        defer { isMutatingGarmin = false }
        return try? await GarminCNAPIClient.exportActivityGPXFile(
            activityID: activityID,
            title: title,
            routePoints: routePoints,
            hrSeries: hrSeries,
            session: snapshot.isDemoData ? nil : session
        )
    }

    // MARK: - Local Disk Cache (`v3` schema)

    private static var cacheFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("CarbonTrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("garmin_cn_snapshot_v3.json")
    }

    private static func loadCachedSnapshot() -> TelemetrySnapshot? {
        guard let data = try? Data(contentsOf: cacheFileURL) else { return nil }
        return try? JSONDecoder().decode(TelemetrySnapshot.self, from: data)
    }

    private static func saveCachedSnapshot(_ snapshot: TelemetrySnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: cacheFileURL, options: .atomic)
    }

    private static func deleteCachedSnapshot() {
        try? FileManager.default.removeItem(at: cacheFileURL)
    }
}
