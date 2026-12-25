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
    let bleHeartRate = GarminBLEHeartRateService()
    var isSyncing: Bool = false
    var isLoadingActivityDetail: Bool = false
    var lastSyncErrorMessage: String?
    var isShowingSyncSheet: Bool = false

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

    init() {
        let savedSession = KeychainVault.loadSession()
        self.session = savedSession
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
        if let d = session?.displayName, !d.isEmpty { return d }
        if let f = session?.fullName, !f.isEmpty { return f }
        return snapshot.isDemoData ? "demo" : snapshot.userFullName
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
        if isSyncing {
            return "佳明中国 · 正在拉取最新云端遥测..."
        }
        if isConnectedToGarminCN && !snapshot.isDemoData {
            let mins = max(0, Int(Date().timeIntervalSince(snapshot.lastUpdated) / 60))
            let pullText: String = if mins == 0 {
                "刚刚同步"
            } else if mins < 60 {
                "\(mins)分钟前"
            } else {
                "\(mins / 60)小时前"
            }
            if let watchClock = snapshot.watchLastSyncTimeText, !watchClock.isEmpty {
                return "\(pullText) · 表端上传 \(watchClock)"
            }
            return "佳明中国 · \(pullText)"
        }
        return "演示模式 · 点击连接佳明"
    }

    // MARK: - Authentication Actions

    func connectWithServiceTicket(
        _ rawTicket: String,
        onTokenExchanged: (() async -> Void)? = nil
    ) async throws {
        lastSyncErrorMessage = nil
        isSyncing = true
        let newSession: GarminCNSession
        do {
            newSession = try await GarminCNAuthService.exchangeServiceTicket(rawTicket)
            try KeychainVault.saveSession(newSession)
            self.session = newSession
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
        onTokenExchanged: (() async -> Void)? = nil
    ) async throws {
        lastSyncErrorMessage = nil
        isSyncing = true
        let newSession: GarminCNSession
        do {
            newSession = try await GarminCNAuthService.exchangePersonalAPIKey(apiKey)
            try KeychainVault.saveSession(newSession)
            self.session = newSession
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
        onTokenExchanged: (() async -> Void)? = nil
    ) async throws {
        let token = rawToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "Bearer ", with: "")
        guard !token.isEmpty else {
            throw GarminCNError.authenticationFailed("Bearer Token 不能为空")
        }

        let previousSession = session
        let manualSession = GarminCNSession(
            authMethod: .manualBearer,
            accessToken: token
        )
        try KeychainVault.saveSession(manualSession)
        self.session = manualSession

        if let onTokenExchanged {
            await syncNow(silent: true)
            if let syncErr = lastSyncErrorMessage {
                if let previousSession {
                    try? KeychainVault.saveSession(previousSession)
                    self.session = previousSession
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
        for (ymKey, entry) in archive.calendarMonths {
            calendarEntries[ymKey] = entry
            calendarCache[ymKey] = entry.dataset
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
        showTransientFeedback("已断开 iCloud Drive 同步目录（本地缓存已保留）")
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
                showTransientFeedback("已与 iCloud 合并同步（\(trendEntries.count) 条曲线 · \(persistedDailySummaries.count) 天记录）")
            } else {
                showTransientFeedback("本地历史缓存已保存")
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
        showTransientFeedback("已清理本地历史曲线缓存")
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
        withAnimation(CarbonTheme.Motion.stateChange) {
            actionFeedbackBanner = text
        }
        CarbonHaptics.success()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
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
                showTransientFeedback("已同步佳明饮水 +\(addML) ml")
            } catch {
                if !Self.isCancellation(error) {
                    showTransientFeedback("已本地记录 +\(addML) ml（佳明云端稍后同步）")
                }
            }
        } else {
            showTransientFeedback("已记录饮水 +\(addML) ml")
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
                showTransientFeedback(String(format: "体重 %.1f kg 已同步至佳明中国", rounded))
            } catch {
                if !Self.isCancellation(error) {
                    showTransientFeedback(String(format: "已记录体重 %.1f kg", rounded))
                }
            }
        } else {
            showTransientFeedback(String(format: "已更新体重 %.1f kg", rounded))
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
            showTransientFeedback("新跑鞋「\(created.displayName)」已同步至佳明装备库")
            return
        }

        let localGear = GarminGearItem(
            id: UUID().uuidString.lowercased(),
            brandName: brand.isEmpty ? "跑鞋" : brand,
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
        showTransientFeedback("已添加装备「\(localGear.displayName)」")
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
            showTransientFeedback("已绑定装备：\(gear.displayName)")
        } else {
            showTransientFeedback("已关联装备：\(gear.displayName)")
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
            showTransientFeedback("活动名称已同步至佳明中国")
        } else {
            showTransientFeedback("活动已重命名为「\(clean)」")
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
            detail.totalVolumeText = totVol > 0 ? String(format: "%.0f kg", totVol) : "自重训练"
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
                showTransientFeedback("第 \(setItem.setNumberText) 组负重已同步至佳明中国")
            } else {
                showTransientFeedback("已更新 \(setItem.setNumberText) 负重与次数")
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
            showTransientFeedback("间歇课表已上传至佳明云端（手表同步后可用）")
            return
        }

        let local = StructuredWorkoutItem(
            id: UUID().uuidString,
            name: draft.name,
            sportKey: "running",
            estimatedDurationText: "\(draft.warmupMinutes + draft.cooldownMinutes + draft.repeatCount * 6) 分钟",
            stepsSummaryText: "热身 \(draft.warmupMinutes)分 · \(draft.repeatCount)×(\(draft.intervalDistanceMeters)m @ \(draft.formattedTargetPace) + 休 \(draft.recoverySeconds)s) · 冷身 \(draft.cooldownMinutes)分",
            stepCount: 3
        )
        withAnimation(CarbonTheme.Motion.stateChange) {
            snapshot.structuredWorkouts.insert(local, at: 0)
        }
        Self.saveCachedSnapshot(snapshot)
        showTransientFeedback("已创建课表「\(local.name)」")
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
        showTransientFeedback("已排入 \(dateISO) 日历，FR255 同步后自动提醒")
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
                showTransientFeedback("每日步数目标 \(GarminFormatter.groupedInteger(clean)) 步已同步至佳明中国")
            } catch {
                if !Self.isCancellation(error) {
                    showTransientFeedback("已本地设定步数目标 \(GarminFormatter.groupedInteger(clean)) 步")
                }
            }
        } else {
            showTransientFeedback("每日步数目标已更新为 \(GarminFormatter.groupedInteger(clean)) 步")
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
                    showTransientFeedback(String(format: "目标体重 %.1f kg 已同步至佳明中国", cleaned))
                } else {
                    showTransientFeedback("已清除目标体重并同步至佳明中国")
                }
            } catch {
                if !Self.isCancellation(error) {
                    if let cleaned {
                        showTransientFeedback(String(format: "已本地设定目标体重 %.1f kg", cleaned))
                    } else {
                        showTransientFeedback("已清除本地目标体重")
                    }
                }
            }
        } else {
            if let cleaned {
                showTransientFeedback(String(format: "目标体重已更新为 %.1f kg", cleaned))
            } else {
                showTransientFeedback("已清除目标体重")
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
