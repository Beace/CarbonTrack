import Foundation
import os

/// Resilient Garmin China (`connectapi.garmin.cn`) telemetry fetcher, v2 overview parser, and multi-range (3D–1Y) history client.
enum GarminCNAPIClient {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.beace.carbontrack", category: "GarminCNAPI")

    private static func baseGateway(for session: GarminCNSession) -> String {
        session.apiGateway
    }

    nonisolated static func diBackendHost(forGateway gateway: String) -> String {
        gateway.contains("garmin.com") ? "connectapi.garmin.com" : "connectapi.garmin.cn"
    }

    // MARK: - Full Daily + 9-Card Overview + Activities Dashboard Sync

    static func fetchFullTelemetry(
        using initialSession: GarminCNSession,
        referenceDate: Date = Date()
    ) async throws -> (snapshot: TelemetrySnapshot, updatedSession: GarminCNSession) {
        var session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = baseGateway(for: session)
        let dateStr = isoDateString(referenceDate)
        let sixDaysAgoStr = isoDateString(Calendar.current.date(byAdding: .day, value: -6, to: referenceDate) ?? referenceDate)
        let twentySevenDaysAgoStr = isoDateString(Calendar.current.date(byAdding: .day, value: -27, to: referenceDate) ?? referenceDate)
        let yearAgoStr = isoDateString(Calendar.current.date(byAdding: .day, value: -365, to: referenceDate) ?? referenceDate)

        // 1. Always refresh user social profile (`displayName`, `fullName`, `userProfilePk`, Garmin avatar URL & `userLevel`/`userPoint`)
        if let profile = try? await getJSONObject(
            path: "/userprofile-service/socialProfile",
            gateway: gateway,
            token: session.accessToken
        ) {
            let parsedProfile = parseSocialProfile(profile, region: session.region)
            session.displayName = parsedProfile.displayName ?? session.displayName
            session.fullName = parsedProfile.fullName ?? session.fullName ?? session.displayName
            session.avatarURL = parsedProfile.avatarURL ?? session.avatarURL
            session.userLevel = parsedProfile.userLevel ?? session.userLevel
            session.userPoint = parsedProfile.userPoint ?? session.userPoint
            session.levelPointThreshold = parsedProfile.levelPointThreshold ?? session.levelPointThreshold
            session.levelUpdateDate = parsedProfile.levelUpdateDate ?? session.levelUpdateDate
            session.userProfilePk = GarminJSON.int(profile["userProfileNumber"])
                ?? GarminJSON.int(profile["profileId"])
                ?? GarminJSON.int(profile["id"])
                ?? session.userProfilePk
        }

        // Fallback check on `/userprofile-service/socialProfile/{displayName}` if unscoped profile omitted `userLevel`
        if session.userLevel == nil,
           let dName = session.displayName,
           !dName.isEmpty,
           let enc = dName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let scopedProfile = try? await getJSONObject(
               path: "/userprofile-service/socialProfile/\(enc)",
               gateway: gateway,
               token: session.accessToken
           )
        {
            let parsedScoped = parseSocialProfile(scopedProfile, region: session.region)
            session.userLevel = parsedScoped.userLevel ?? session.userLevel
            session.userPoint = parsedScoped.userPoint ?? session.userPoint
            session.levelPointThreshold = parsedScoped.levelPointThreshold ?? session.levelPointThreshold
            session.levelUpdateDate = parsedScoped.levelUpdateDate ?? session.levelUpdateDate
        }

        if (session.fullName ?? "").isEmpty,
           let personalInfo = try? await getJSONObject(
               path: "/userprofile-service/userprofile/personal-information",
               gateway: gateway,
               token: session.accessToken
           ),
           let userInfo = GarminJSON.dict(personalInfo["userInfo"])
        {
            let first = GarminJSON.string(userInfo["firstName"]) ?? ""
            let last = GarminJSON.string(userInfo["lastName"]) ?? ""
            let combined = "\(last)\(first)".trimmingCharacters(in: .whitespacesAndNewlines)
            if !combined.isEmpty {
                session.fullName = combined
            }
        }

        let displayName = session.displayName ?? ""
        let encodedName = displayName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? displayName
        let accessToken = session.accessToken
        let avatarURLString = session.avatarURL

        // 2. Parallel structured-concurrency fetch across all Garmin Connect domains
        let summaryPath = encodedName.isEmpty
            ? "/usersummary-service/v2/dailysummaries?startDate=\(dateStr)&endDate=\(dateStr)"
            : "/usersummary-service/usersummary/daily/\(encodedName)?calendarDate=\(dateStr)"
        let hrPath = encodedName.isEmpty
            ? "/wellness-service/wellness/dailyHeartRate?date=\(dateStr)"
            : "/wellness-service/wellness/dailyHeartRate/\(encodedName)?date=\(dateStr)"
        let sleepPath = encodedName.isEmpty
            ? "/wellness-service/wellness/dailySleepData?date=\(dateStr)&nonSleepBufferMinutes=60"
            : "/wellness-service/wellness/dailySleepData/\(encodedName)?date=\(dateStr)&nonSleepBufferMinutes=60"
        let stepsChartPath = encodedName.isEmpty
            ? "/wellness-service/wellness/dailySummaryChart?date=\(dateStr)"
            : "/wellness-service/wellness/dailySummaryChart/\(encodedName)?date=\(dateStr)"
        let racePredPath = encodedName.isEmpty
            ? "/metrics-service/metrics/racepredictions/latest"
            : "/metrics-service/metrics/racepredictions/latest/\(encodedName)"
        let prsPath = encodedName.isEmpty ? nil : "/personalrecord-service/personalrecord/prs/\(encodedName)"

        async let devicesData = getDataOptional(path: "/device-service/deviceregistration/devices", gateway: gateway, token: accessToken)
        async let summaryData = getDataOptional(path: summaryPath, gateway: gateway, token: accessToken)
        async let hrData = getDataOptional(path: hrPath, gateway: gateway, token: accessToken)
        async let stressData = getDataOptional(path: "/wellness-service/wellness/dailyStress/\(dateStr)", gateway: gateway, token: accessToken)
        async let bodyBatteryData = getDataOptional(path: "/wellness-service/wellness/bodyBattery/reports/daily?startDate=\(dateStr)&endDate=\(dateStr)", gateway: gateway, token: accessToken)
        async let sleepData = getDataOptional(path: sleepPath, gateway: gateway, token: accessToken)
        async let hrvData = getDataOptional(path: "/hrv-service/hrv/\(dateStr)", gateway: gateway, token: accessToken)
        async let hrvDailyData = getDataOptional(path: "/hrv-service/hrv/daily/\(twentySevenDaysAgoStr)/\(dateStr)", gateway: gateway, token: accessToken)
        async let spo2Data = getDataOptional(path: "/wellness-service/wellness/dailySpO2/\(dateStr)", gateway: gateway, token: accessToken)
        async let respirationData = getDataOptional(path: "/wellness-service/wellness/dailyRespiration/\(dateStr)", gateway: gateway, token: accessToken)
        async let hydrationData = getDataOptional(path: "/usersummary-service/usersummary/hydration/daily/\(dateStr)", gateway: gateway, token: accessToken)
        async let readinessData = getDataOptional(path: "/metrics-service/metrics/trainingreadiness/\(dateStr)", gateway: gateway, token: accessToken)
        async let stepsChartData = getDataOptional(path: stepsChartPath, gateway: gateway, token: accessToken)
        async let weekStepsData = getDataOptional(path: "/usersummary-service/stats/steps/daily/\(sixDaysAgoStr)/\(dateStr)", gateway: gateway, token: accessToken)
        async let trainingStatusData = getDataOptional(path: "/metrics-service/metrics/trainingstatus/aggregated/\(dateStr)", gateway: gateway, token: accessToken)
        async let fitnessAgeV2Data = getDataOptional(path: "/fitnessage-service/fitnessage/v2/\(dateStr)", gateway: gateway, token: accessToken)
        async let fitnessAgeV1Data = getDataOptional(path: "/fitnessage-service/fitnessage/\(dateStr)", gateway: gateway, token: accessToken)
        async let lactateData = getDataOptional(path: "/biometric-service/biometric/latestLactateThreshold", gateway: gateway, token: accessToken)
        async let racePredData = getDataOptional(path: racePredPath, gateway: gateway, token: accessToken)
        async let weightRangeData = getDataOptional(path: "/weight-service/weight/range/\(yearAgoStr)/\(dateStr)?includeAll=true", gateway: gateway, token: accessToken)
        async let userSettingsData = getDataOptional(path: "/userprofile-service/userprofile/user-settings", gateway: gateway, token: accessToken)
        async let activitiesData = getDataOptional(path: "/activitylist-service/activities/search/activities?start=0&limit=60", gateway: gateway, token: accessToken)
        async let gearData: Data? = nil
        async let prsData = prsPath != nil ? getDataOptional(path: prsPath!, gateway: gateway, token: accessToken) : nil
        async let badgesData = getDataOptional(path: "/badge-service/badge/earned", gateway: gateway, token: accessToken)
        async let workoutsData = getDataOptional(path: "/workout-service/workouts?start=0&limit=25", gateway: gateway, token: accessToken)
        async let avatarImageBytes = downloadAvatarImageData(
            urlString: avatarURLString,
            accessToken: accessToken,
            region: session.region
        )

        let (
            dDevices,
            dSummary,
            dHR,
            dStress,
            dBB,
            dSleep,
            dHRV,
            dHRVDaily,
            dSpO2,
            dResp,
            dHydration,
            dReadiness,
            dSteps,
            dWeekSteps,
            dTraining,
            dFitAgeV2,
            dFitAgeV1,
            dLT,
            dRace,
            dWeightRange,
            dUserSettings,
            dActivities,
            dGear,
            dPRs,
            dBadges,
            dWorkouts,
            dAvatar
        ) = await (
            devicesData,
            summaryData,
            hrData,
            stressData,
            bodyBatteryData,
            sleepData,
            hrvData,
            hrvDailyData,
            spo2Data,
            respirationData,
            hydrationData,
            readinessData,
            stepsChartData,
            weekStepsData,
            trainingStatusData,
            fitnessAgeV2Data,
            fitnessAgeV1Data,
            lactateData,
            racePredData,
            weightRangeData,
            userSettingsData,
            activitiesData,
            gearData,
            prsData,
            badgesData,
            workoutsData,
            avatarImageBytes
        )

        let devicesVal = decodeJSONAny(dDevices)
        let summaryVal = decodeJSONAny(dSummary)
        let hrVal = decodeJSONDict(dHR)
        let stressVal = decodeJSONDict(dStress)
        let bbVal = decodeJSONAny(dBB)
        let sleepVal = decodeJSONDict(dSleep)
        let hrvVal = decodeJSONDict(dHRV)
        let hrvDailyVal = decodeJSONAny(dHRVDaily)
        let spo2Val = decodeJSONDict(dSpO2)
        let respVal = decodeJSONDict(dResp)
        let hydrationVal = decodeJSONDict(dHydration)
        let readinessVal = decodeJSONAny(dReadiness)
        let stepsVal = decodeJSONAny(dSteps)
        let weekStepsVal = decodeJSONAny(dWeekSteps)
        let trainingVal = decodeJSONDict(dTraining)
        let fitAgeVal = decodeJSONDict(dFitAgeV2) ?? decodeJSONDict(dFitAgeV1)
        let ltVal = decodeJSONAny(dLT)
        let raceVal = decodeJSONAny(dRace)
        let weightVal = decodeJSONDict(dWeightRange)
        let userSettingsVal = decodeJSONDict(dUserSettings)
        let activitiesVal = decodeJSONAny(dActivities)
        let gearVal = decodeJSONAny(dGear)
        let prsVal = decodeJSONAny(dPRs)
        let badgesVal = decodeJSONAny(dBadges)
        let workoutsVal = decodeJSONAny(dWorkouts)

        if session.userProfilePk == nil, let pk = GarminJSON.int(userSettingsVal?["id"]) {
            session.userProfilePk = pk
        }

        if summaryVal == nil && hrVal == nil && activitiesVal == nil && devicesVal == nil {
            _ = try await getJSONObject(
                path: "/userprofile-service/socialProfile",
                gateway: gateway,
                token: session.accessToken
            )
        }

        var snapshot = buildSnapshot(
            referenceDate: referenceDate,
            session: session,
            avatarData: dAvatar,
            devicesAny: devicesVal,
            summaryAny: summaryVal,
            hrDict: hrVal,
            stressDict: stressVal,
            bodyBatteryAny: bbVal,
            sleepDict: sleepVal,
            hrvDict: hrvVal,
            hrvDailyAny: hrvDailyVal,
            spo2Dict: spo2Val,
            respDict: respVal,
            hydrationDict: hydrationVal,
            readinessAny: readinessVal,
            stepsAny: stepsVal,
            weekStepsAny: weekStepsVal,
            trainingDict: trainingVal,
            fitnessAgeDict: fitAgeVal,
            lactateAny: ltVal,
            racePredAny: raceVal,
            weightDict: weightVal,
            userSettingsDict: userSettingsVal,
            gearAny: gearVal,
            prsAny: prsVal,
            badgesAny: badgesVal,
            workoutsAny: workoutsVal,
            activitiesAny: activitiesVal
        )

        if let firstRun = snapshot.activities.first(where: { $0.detailKind == .run }) {
            if let detail = try? await fetchRunActivityDetail(activityID: firstRun.id, fallbackItem: firstRun, session: session) {
                snapshot.runDetailsByID[firstRun.id] = detail
                if let idx = snapshot.activities.firstIndex(where: { $0.id == firstRun.id }),
                   !detail.hrSeries.isEmpty
                {
                    snapshot.activities[idx].hrPreviewSeries = downsample(detail.hrSeries, targetCount: 16)
                    snapshot.activities[idx].powerPreviewSeries = downsample(detail.powerSeries, targetCount: 16)
                }
            }
        }
        if let firstStrength = snapshot.activities.first(where: { $0.detailKind == .strength }) {
            if let detail = try? await fetchStrengthActivityDetail(activityID: firstStrength.id, fallbackItem: firstStrength, session: session) {
                snapshot.strengthDetailsByID[firstStrength.id] = detail
            }
        }

        logger.info("Synced Garmin.cn 9-metric snapshot with \(snapshot.activities.count) activities")
        return (snapshot, session)
    }

    // MARK: - Historical Multi-Range & Year-Scoped Trend Fetcher (`1D / 7D / 1M / 3M / 6M / 1Y + Year Switcher`)

    static func fetchMetricHistory(
        metric: HomeMetricKind,
        range: MetricTimeRange,
        selectedYear: Int? = nil,
        session initialSession: GarminCNSession,
        snapshot: TelemetrySnapshot,
        cachedSummaries: [String: [String: Any]] = [:],
        referenceDate: Date = Date()
    ) async throws -> (
        dataset: MetricTrendDataset,
        updatedDisplayName: String?,
        mergedSummaries: [String: [String: Any]]
    ) {
        let window = MetricDateWindow.resolve(range: range, year: selectedYear, referenceDate: referenceDate)

        // `.today` renders directly from the live intraday snapshot without redundant multi-day API fan-out.
        if range == .today {
            let todayDataset = DemoTelemetryData.makeTodayTrendDataset(
                metric: metric,
                snapshot: snapshot,
                referenceDate: referenceDate
            )
            return (todayDataset, nil, cachedSummaries)
        }

        var session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = baseGateway(for: session)
        let token = session.accessToken

        // Ensure `displayName` is always resolved for user-scoped `garmin.cn` endpoints
        var newlyResolvedDisplayName: String?
        if (session.displayName ?? "").isEmpty,
           let profile = try? await getJSONObject(
               path: "/userprofile-service/socialProfile",
               gateway: gateway,
               token: token
           )
        {
            let parsed = parseSocialProfile(profile)
            if let dName = parsed.displayName, !dName.isEmpty {
                session.displayName = dName
                newlyResolvedDisplayName = dName
            }
        }

        let displayName = session.displayName ?? ""
        let encodedName = displayName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? displayName
        let chunks = makeDateChunks(startDate: window.startDate, endDate: window.endDate, maxSpanDays: 28)
        var summaryCache = cachedSummaries

        let points: [MetricTrendPoint]
        switch metric {
        case .heartRate:
            let sampled = await fetchSampledUserSummaries(
                window: window,
                maxSamples: 31,
                encodedName: encodedName,
                gateway: gateway,
                token: token,
                cache: &summaryCache
            )
            points = await buildHeartRateTrend(
                sampledSummaries: sampled,
                range: range,
                window: window,
                encodedName: encodedName,
                gateway: gateway,
                token: token,
                snapshot: snapshot
            )

        case .calories:
            let sampled = await fetchSampledUserSummaries(
                window: window,
                maxSamples: 31,
                encodedName: encodedName,
                gateway: gateway,
                token: token,
                cache: &summaryCache
            )
            points = buildCaloriesTrend(
                sampledSummaries: sampled,
                range: range,
                window: window,
                snapshot: snapshot
            )

        case .steps:
            var stepPts = await fetchStepsTrend(
                chunks: chunks,
                range: range,
                gateway: gateway,
                token: token,
                defaultGoal: snapshot.steps.dailyGoal
            )
            if stepPts.count < 2 {
                let sampled = await fetchSampledUserSummaries(
                    window: window,
                    maxSamples: 31,
                    encodedName: encodedName,
                    gateway: gateway,
                    token: token,
                    cache: &summaryCache
                )
                stepPts = buildStepsFromUserSummaries(
                    sampledSummaries: sampled,
                    range: range,
                    defaultGoal: snapshot.steps.dailyGoal
                )
            }
            points = stepPts

        case .stress:
            var stressPts = await fetchStressTrend(
                chunks: chunks,
                range: range,
                gateway: gateway,
                token: token
            )
            if stressPts.count < 2 {
                let sampled = await fetchSampledUserSummaries(
                    window: window,
                    maxSamples: 31,
                    encodedName: encodedName,
                    gateway: gateway,
                    token: token,
                    cache: &summaryCache
                )
                stressPts = buildStressFromUserSummaries(sampledSummaries: sampled, range: range)
            }
            points = stressPts

        case .bodyBattery:
            var bbPts = await fetchBodyBatteryTrend(
                chunks: chunks,
                range: range,
                gateway: gateway,
                token: token
            )
            if bbPts.count < 2 {
                let sampled = await fetchSampledUserSummaries(
                    window: window,
                    maxSamples: 31,
                    encodedName: encodedName,
                    gateway: gateway,
                    token: token,
                    cache: &summaryCache
                )
                bbPts = buildBodyBatteryFromUserSummaries(sampledSummaries: sampled, range: range)
            }
            points = bbPts

        case .sleep:
            points = await fetchSleepTrend(
                chunks: chunks,
                range: range,
                window: window,
                encodedName: encodedName,
                gateway: gateway,
                token: token
            )

        case .weight:
            points = await fetchWeightTrend(
                range: range,
                window: window,
                gateway: gateway,
                token: token,
                snapshot: snapshot
            )

        case .fitnessAge:
            points = await fetchFitnessAgeTrend(
                range: range,
                window: window,
                gateway: gateway,
                token: token,
                snapshot: snapshot
            )

        case .trainingLoad:
            points = await fetchTrainingLoadTrend(
                range: range,
                window: window,
                gateway: gateway,
                token: token,
                snapshot: snapshot
            )

        case .spo2:
            points = await fetchSpO2Trend(
                range: range,
                window: window,
                gateway: gateway,
                token: token,
                snapshot: snapshot
            )

        case .hydration:
            points = await fetchHydrationTrend(
                chunks: chunks,
                range: range,
                window: window,
                gateway: gateway,
                token: token,
                snapshot: snapshot
            )
        }

        var dataset = DemoTelemetryData.summarizeTrendPoints(
            metric: metric,
            range: range,
            points: points,
            snapshot: snapshot,
            selectedYear: window.selectedYear
        )
        dataset.fetchedAt = Date()
        dataset.isHistoricalYear = !window.includesToday
        return (dataset, newlyResolvedDisplayName, summaryCache)
    }

    /// Queries the verified `connectapi.garmin.cn` personal endpoint `/usersummary-service/usersummary/daily/{displayName}?calendarDate={YYYY-MM-DD}`
    /// in bounded HTTP/2 waves of 10 concurrent tasks, reusing any already-cached dates across metrics.
    private static func fetchSampledUserSummaries(
        window: MetricDateWindow,
        maxSamples: Int = 31,
        encodedName: String,
        gateway: String,
        token: String,
        cache: inout [String: [String: Any]]
    ) async -> [(date: String, dict: [String: Any])] {
        let dates = makeSampledDates(startDate: window.startDate, endDate: window.endDate, maxSamples: maxSamples)
        let missingDates = dates.filter { cache[$0] == nil }

        let waveSize = 10
        var waveStart = 0
        while waveStart < missingDates.count {
            let slice = Array(missingDates[waveStart..<min(missingDates.count, waveStart + waveSize)])
            var fetched: [(String, Data?)] = []
            await withTaskGroup(of: (String, Data?).self) { group in
                for cDate in slice {
                    let path = encodedName.isEmpty
                        ? "/usersummary-service/usersummary/daily?calendarDate=\(cDate)"
                        : "/usersummary-service/usersummary/daily/\(encodedName)?calendarDate=\(cDate)"
                    group.addTask {
                        (cDate, await getDataOptional(path: path, gateway: gateway, token: token))
                    }
                }
                for await pair in group {
                    fetched.append(pair)
                }
            }
            for (cDate, data) in fetched {
                if let dict = decodeJSONDict(data), !dict.isEmpty {
                    cache[cDate] = dict
                }
            }
            waveStart += waveSize
        }

        return dates.compactMap { d in
            guard let dict = cache[d] else { return nil }
            return (d, dict)
        }
    }

    private static func buildHeartRateTrend(
        sampledSummaries: [(date: String, dict: [String: Any])],
        range: MetricTimeRange,
        window: MetricDateWindow,
        encodedName: String,
        gateway: String,
        token: String,
        snapshot: TelemetrySnapshot
    ) async -> [MetricTrendPoint] {
        var byDate: [String: MetricTrendPoint] = [:]
        for (cDate, row) in sampledSummaries {
            let rhr = GarminJSON.int(row["restingHeartRate"])
                ?? GarminJSON.int(row["lastSevenDaysAvgRestingHeartRate"])
                ?? GarminJSON.int(row["minHeartRate"])
                ?? 0
            let maxHR = GarminJSON.int(row["maxHeartRate"]) ?? 0
            guard rhr > 25 || maxHR > 40 else { continue }
            let prim = rhr > 25 ? rhr : maxHR
            let label = trendDateLabel(fromISO: cDate, range: range)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(prim),
                secondaryValue: maxHR > 40 ? Double(maxHR) : nil,
                summaryText: maxHR > 40 ? "\(label) · 静息 \(prim) · 最高 \(maxHR) bpm" : "\(label) · 静息 \(prim) bpm"
            )
        }

        // Secondary fallback via `/userstats-service/wellness/daily/{displayName}?metricId=60`
        if byDate.count < 2, !encodedName.isEmpty {
            let startStr = isoDateString(window.startDate)
            let endStr = isoDateString(window.endDate)
            let statsPath = "/userstats-service/wellness/daily/\(encodedName)?fromDate=\(startStr)&untilDate=\(endStr)&metricId=60"
            if let statsDict = decodeJSONDict(await getDataOptional(path: statsPath, gateway: gateway, token: token)),
               let allMetrics = GarminJSON.dict(statsDict["allMetrics"]),
               let metricsMap = GarminJSON.dict(allMetrics["metricsMap"]),
               let rhrRows = metricsMap["WELLNESS_RESTING_HEART_RATE"] as? [[String: Any]]
            {
                for item in rhrRows {
                    guard let cDate = GarminJSON.string(item["calendarDate"]).map({ String($0.prefix(10)) }),
                          let val = GarminJSON.int(item["value"]),
                          val > 25
                    else { continue }
                    let label = trendDateLabel(fromISO: cDate, range: range)
                    byDate[cDate] = MetricTrendPoint(
                        id: cDate,
                        dateLabel: label,
                        primaryValue: Double(val),
                        summaryText: "\(label) · 静息 \(val) bpm"
                    )
                }
            }
        }

        let todayStr = isoDateString(window.endDate)
        if window.includesToday, byDate[todayStr] == nil, snapshot.heartRate.restingBPM > 25 {
            let label = trendDateLabel(fromISO: todayStr, range: range)
            let rhr = snapshot.heartRate.restingBPM
            let peak = snapshot.heartRate.peakBPM
            byDate[todayStr] = MetricTrendPoint(
                id: todayStr,
                dateLabel: label,
                primaryValue: Double(rhr),
                secondaryValue: peak > 40 ? Double(peak) : nil,
                summaryText: peak > 40 ? "\(label) · 静息 \(rhr) · 最高 \(peak) bpm" : "\(label) · 静息 \(rhr) bpm"
            )
        }

        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func buildCaloriesTrend(
        sampledSummaries: [(date: String, dict: [String: Any])],
        range: MetricTimeRange,
        window: MetricDateWindow,
        snapshot: TelemetrySnapshot
    ) -> [MetricTrendPoint] {
        var byDate: [String: MetricTrendPoint] = [:]
        for (cDate, row) in sampledSummaries {
            let active = max(0, GarminJSON.int(row["activeKilocalories"]) ?? 0)
            let bmr = max(0, GarminJSON.int(row["bmrKilocalories"]) ?? 0)
            let total = max(active + bmr, GarminJSON.int(row["totalKilocalories"]) ?? (active + bmr))
            guard total > 50 else { continue }
            let label = trendDateLabel(fromISO: cDate, range: range)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(total),
                secondaryValue: Double(active),
                summaryText: "\(label) · 总计 \(GarminFormatter.groupedInteger(total)) · 运动 \(active) kcal"
            )
        }

        let todayStr = isoDateString(window.endDate)
        if window.includesToday, byDate[todayStr] == nil, snapshot.calories.totalKcal > 50 {
            let label = trendDateLabel(fromISO: todayStr, range: range)
            byDate[todayStr] = MetricTrendPoint(
                id: todayStr,
                dateLabel: label,
                primaryValue: Double(snapshot.calories.totalKcal),
                secondaryValue: Double(snapshot.calories.activeKcal),
                summaryText: "\(label) · 总计 \(snapshot.calories.formattedTotal) · 运动 \(snapshot.calories.activeKcal) kcal"
            )
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func buildStepsFromUserSummaries(
        sampledSummaries: [(date: String, dict: [String: Any])],
        range: MetricTimeRange,
        defaultGoal: Int
    ) -> [MetricTrendPoint] {
        var out: [MetricTrendPoint] = []
        for (cDate, row) in sampledSummaries {
            guard let steps = GarminJSON.int(row["totalSteps"]), steps >= 0 else { continue }
            let goal = max(1000, GarminJSON.int(row["dailyStepGoal"]) ?? defaultGoal)
            let label = trendDateLabel(fromISO: cDate, range: range)
            out.append(
                MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: Double(steps),
                    secondaryValue: Double(goal),
                    goalValue: Double(goal),
                    summaryText: "\(label) · \(GarminFormatter.groupedInteger(steps)) 步"
                )
            )
        }
        return out.sorted { $0.id < $1.id }
    }

    private static func buildStressFromUserSummaries(
        sampledSummaries: [(date: String, dict: [String: Any])],
        range: MetricTimeRange
    ) -> [MetricTrendPoint] {
        var out: [MetricTrendPoint] = []
        for (cDate, row) in sampledSummaries {
            let avg = GarminJSON.int(row["averageStressLevel"]) ?? -1
            guard avg >= 0 else { continue }
            let maxVal = GarminJSON.int(row["maxStressLevel"]) ?? 0
            let label = trendDateLabel(fromISO: cDate, range: range)
            out.append(
                MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: Double(avg),
                    secondaryValue: maxVal > 0 ? Double(maxVal) : nil,
                    summaryText: maxVal > 0 ? "\(label) · 均压 \(avg) · 最高 \(maxVal)" : "\(label) · 均压 \(avg)"
                )
            )
        }
        return out.sorted { $0.id < $1.id }
    }

    private static func buildBodyBatteryFromUserSummaries(
        sampledSummaries: [(date: String, dict: [String: Any])],
        range: MetricTimeRange
    ) -> [MetricTrendPoint] {
        var out: [MetricTrendPoint] = []
        for (cDate, row) in sampledSummaries {
            let high = GarminJSON.int(row["bodyBatteryHighestValue"])
                ?? GarminJSON.int(row["bodyBatteryMostRecentValue"])
                ?? 0
            let low = GarminJSON.int(row["bodyBatteryLowestValue"]) ?? 0
            guard high > 0 else { continue }
            let label = trendDateLabel(fromISO: cDate, range: range)
            out.append(
                MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: Double(min(100, high)),
                    secondaryValue: low > 0 ? Double(min(100, low)) : nil,
                    summaryText: low > 0 ? "\(label) · 最高 \(high) · 最低 \(low)" : "\(label) · 最高 \(high)"
                )
            )
        }
        return out.sorted { $0.id < $1.id }
    }

    private static func fetchStepsTrend(
        chunks: [(start: String, end: String)],
        range: MetricTimeRange,
        gateway: String,
        token: String,
        defaultGoal: Int
    ) async -> [MetricTrendPoint] {
        let rows = await fetchChunkedArrayRows(
            chunks: chunks,
            pathBuilder: { "/usersummary-service/stats/steps/daily/\($0)/\($1)" },
            gateway: gateway,
            token: token
        )
        var byDate: [String: MetricTrendPoint] = [:]
        for row in rows {
            guard let cDate = GarminJSON.string(row["calendarDate"]),
                  let steps = GarminJSON.int(row["totalSteps"])
            else { continue }
            let goal = GarminJSON.int(row["stepGoal"]) ?? defaultGoal
            let label = trendDateLabel(fromISO: cDate, range: range)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(max(0, steps)),
                secondaryValue: Double(max(1000, goal)),
                goalValue: Double(max(1000, goal)),
                summaryText: "\(label) · \(GarminFormatter.groupedInteger(steps)) 步"
            )
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchStressTrend(
        chunks: [(start: String, end: String)],
        range: MetricTimeRange,
        gateway: String,
        token: String
    ) async -> [MetricTrendPoint] {
        let rows = await fetchChunkedArrayRows(
            chunks: chunks,
            pathBuilder: { "/usersummary-service/stats/stress/daily/\($0)/\($1)" },
            gateway: gateway,
            token: token
        )
        var byDate: [String: MetricTrendPoint] = [:]
        for row in rows {
            guard let cDate = GarminJSON.string(row["calendarDate"]) else { continue }
            let valuesObj = GarminJSON.dict(row["values"]) ?? row
            let avg = GarminJSON.int(valuesObj["overallStressLevel"])
                ?? GarminJSON.int(row["overallStressLevel"])
                ?? GarminJSON.int(row["averageStressLevel"])
                ?? -1
            guard avg >= 0 else { continue }
            let maxVal = GarminJSON.int(row["maxStressLevel"])
                ?? GarminJSON.int(valuesObj["maxStressLevel"])
            let label = trendDateLabel(fromISO: cDate, range: range)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(avg),
                secondaryValue: (maxVal ?? 0) > 0 ? Double(maxVal!) : nil,
                summaryText: "\(label) · 均压 \(avg)"
            )
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchBodyBatteryTrend(
        chunks: [(start: String, end: String)],
        range: MetricTimeRange,
        gateway: String,
        token: String
    ) async -> [MetricTrendPoint] {
        let rows = await fetchChunkedArrayRows(
            chunks: chunks,
            pathBuilder: { "/wellness-service/wellness/bodyBattery/reports/daily?startDate=\($0)&endDate=\($1)" },
            gateway: gateway,
            token: token
        )
        var byDate: [String: MetricTrendPoint] = [:]
        for row in rows {
            let rawDate = GarminJSON.string(row["date"]) ?? GarminJSON.string(row["calendarDate"])
            guard let cDate = rawDate.map({ String($0.prefix(10)) }) else { continue }

            let series = extractBodyBatteryTimedSamples(row["bodyBatteryValuesArray"]).map { Double($0.value) }
            let high = GarminJSON.int(row["bodyBatteryHighestValue"])
                ?? series.max().map { Int($0.rounded()) }
                ?? GarminJSON.int(row["charged"])
                ?? 0
            let low = GarminJSON.int(row["bodyBatteryLowestValue"])
                ?? series.min().map { Int($0.rounded()) }
                ?? 0
            guard high > 0 else { continue }

            let label = trendDateLabel(fromISO: cDate, range: range)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(min(100, high)),
                secondaryValue: low > 0 ? Double(min(100, low)) : nil,
                summaryText: low > 0 ? "\(label) · 最高 \(high) · 最低 \(low)" : "\(label) · 最高 \(high)"
            )
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchSleepTrend(
        chunks: [(start: String, end: String)],
        range: MetricTimeRange,
        window: MetricDateWindow,
        encodedName: String,
        gateway: String,
        token: String
    ) async -> [MetricTrendPoint] {
        let rows = await fetchChunkedArrayRows(
            chunks: chunks,
            pathBuilder: { "/sleep-service/sleep/dailySleepSummariesByDate?startDate=\($0)&endDate=\($1)" },
            gateway: gateway,
            token: token
        )
        var byDate: [String: MetricTrendPoint] = [:]
        for row in rows {
            guard let cDate = GarminJSON.string(row["calendarDate"]) else { continue }
            let scores = GarminJSON.dict(row["sleepScores"])
            let score = GarminJSON.int(GarminJSON.dict(scores?["overall"])?["value"])
                ?? GarminJSON.int(row["overallSleepScore"])
                ?? GarminJSON.int(row["sleepScore"])
                ?? 0
            let sec = GarminJSON.int(row["sleepTimeSeconds"]) ?? 0
            guard score > 0 || sec > 600 else { continue }
            let label = trendDateLabel(fromISO: cDate, range: range)
            let durText = GarminFormatter.compactHoursMinutes(seconds: sec)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(score > 0 ? score : min(100, sec / 288)),
                summaryText: score > 0 ? "\(label) · \(score) 分 · \(durText)" : "\(label) · \(durText)"
            )
        }

        if byDate.count < 2 {
            // Sample verified `dailySleepData/{displayName}` across up to 24 anchor dates in bounded waves
            let anchors = makeSampledDates(startDate: window.startDate, endDate: window.endDate, maxSamples: 24)
            let waveSize = 10
            var waveStart = 0
            while waveStart < anchors.count {
                let slice = Array(anchors[waveStart..<min(anchors.count, waveStart + waveSize)])
                await withTaskGroup(of: (String, Data?).self) { group in
                    for cDate in slice {
                        let p = encodedName.isEmpty
                            ? "/wellness-service/wellness/dailySleepData?date=\(cDate)&nonSleepBufferMinutes=60"
                            : "/wellness-service/wellness/dailySleepData/\(encodedName)?date=\(cDate)&nonSleepBufferMinutes=60"
                        group.addTask {
                            (cDate, await getDataOptional(path: p, gateway: gateway, token: token))
                        }
                    }
                    for await (cDate, data) in group {
                        guard let dict = decodeJSONDict(data) else { continue }
                        let dto = GarminJSON.dict(dict["dailySleepDTO"]) ?? dict
                        let scores = GarminJSON.dict(dto["sleepScores"])
                        let score = GarminJSON.int(GarminJSON.dict(scores?["overall"])?["value"])
                            ?? GarminJSON.int(dto["overallSleepScore"])
                            ?? 0
                        let sec = GarminJSON.int(dto["sleepTimeSeconds"]) ?? 0
                        guard score > 0 || sec > 600 else { continue }
                        let label = trendDateLabel(fromISO: cDate, range: range)
                        byDate[cDate] = MetricTrendPoint(
                            id: cDate,
                            dateLabel: label,
                            primaryValue: Double(score > 0 ? score : min(100, sec / 288)),
                            summaryText: "\(label) · \(score) 分 · \(GarminFormatter.compactHoursMinutes(seconds: sec))"
                        )
                    }
                }
                waveStart += waveSize
            }
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchWeightTrend(
        range: MetricTimeRange,
        window: MetricDateWindow,
        gateway: String,
        token: String,
        snapshot: TelemetrySnapshot
    ) async -> [MetricTrendPoint] {
        let startStr = isoDateString(window.startDate)
        let endStr = isoDateString(window.endDate)

        let data = await getDataOptional(
            path: "/weight-service/weight/range/\(startStr)/\(endStr)?includeAll=true",
            gateway: gateway,
            token: token
        )
        let dict = decodeJSONDict(data)
        let entries = extractWeightEntries(from: dict)

        var points: [MetricTrendPoint] = entries.map { item in
            let label = trendDateLabel(fromISO: item.date, range: range)
            let bmiSuffix = item.bmi.map { String(format: " · BMI %.1f", $0) } ?? ""
            return MetricTrendPoint(
                id: item.date,
                dateLabel: label,
                primaryValue: item.kg,
                goalValue: snapshot.bodyComposition.goalWeightKg,
                summaryText: String(format: "%@ · %.1f kg%@", label, item.kg, bmiSuffix)
            )
        }

        // Only anchor with latest profile weight when viewing a window that includes today
        if window.includesToday, points.count < 2, let currentKg = snapshot.bodyComposition.weightKg, currentKg > 20 {
            let sLabel = trendDateLabel(fromISO: startStr, range: range)
            let eLabel = trendDateLabel(fromISO: endStr, range: range)
            if points.isEmpty {
                points = [
                    MetricTrendPoint(id: startStr, dateLabel: sLabel, primaryValue: currentKg, summaryText: String(format: "%@ · %.1f kg", sLabel, currentKg)),
                    MetricTrendPoint(id: endStr, dateLabel: eLabel, primaryValue: currentKg, summaryText: String(format: "%@ · %.1f kg", eLabel, currentKg)),
                ]
            } else if let only = points.first, only.id != endStr {
                points.append(MetricTrendPoint(id: endStr, dateLabel: eLabel, primaryValue: currentKg, summaryText: String(format: "%@ · %.1f kg", eLabel, currentKg)))
            }
        }
        return points.sorted { $0.id < $1.id }
    }

    private static func fetchFitnessAgeTrend(
        range: MetricTimeRange,
        window: MetricDateWindow,
        gateway: String,
        token: String,
        snapshot: TelemetrySnapshot
    ) async -> [MetricTrendPoint] {
        let anchors = makeSampledDates(startDate: window.startDate, endDate: window.endDate, maxSamples: 18)
        var byDate: [String: MetricTrendPoint] = [:]

        await withTaskGroup(of: (String, Data?).self) { group in
            for cDate in anchors {
                group.addTask {
                    if let d2 = await getDataOptional(path: "/fitnessage-service/fitnessage/v2/\(cDate)", gateway: gateway, token: token),
                       decodeJSONDict(d2)?["fitnessAge"] != nil
                    {
                        return (cDate, d2)
                    }
                    let d1 = await getDataOptional(path: "/fitnessage-service/fitnessage/\(cDate)", gateway: gateway, token: token)
                    return (cDate, d1)
                }
            }
            for await (cDate, data) in group {
                guard let dict = decodeJSONDict(data),
                      let age = GarminJSON.double(dict["fitnessAge"]),
                      age > 10
                else { continue }
                let goal = GarminJSON.double(dict["achievableFitnessAge"]) ?? snapshot.fitnessAgeDetail.achievableAge
                let label = trendDateLabel(fromISO: cDate, range: range)
                byDate[cDate] = MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: (age * 10).rounded() / 10.0,
                    secondaryValue: goal > 10 ? (goal * 10).rounded() / 10.0 : nil,
                    summaryText: String(format: "%@ · 身体年龄 %.1f · 目标 %.1f", label, age, goal)
                )
            }
        }

        if window.includesToday, byDate.count < 2, snapshot.fitnessAgeDetail.fitnessAge > 10 {
            let startStr = isoDateString(window.startDate)
            let endStr = isoDateString(window.endDate)
            let age = (snapshot.fitnessAgeDetail.fitnessAge * 10).rounded() / 10.0
            let goal = snapshot.fitnessAgeDetail.achievableAge > 10 ? (snapshot.fitnessAgeDetail.achievableAge * 10).rounded() / 10.0 : nil
            for cDate in [startStr, endStr] where byDate[cDate] == nil {
                let label = trendDateLabel(fromISO: cDate, range: range)
                byDate[cDate] = MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: age,
                    secondaryValue: goal,
                    summaryText: String(format: "%@ · 身体年龄 %.1f", label, age)
                )
            }
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchTrainingLoadTrend(
        range: MetricTimeRange,
        window: MetricDateWindow,
        gateway: String,
        token: String,
        snapshot: TelemetrySnapshot
    ) async -> [MetricTrendPoint] {
        let anchors = makeSampledDates(startDate: window.startDate, endDate: window.endDate, maxSamples: 18)
        var byDate: [String: MetricTrendPoint] = [:]

        await withTaskGroup(of: (String, Data?).self) { group in
            for cDate in anchors {
                group.addTask {
                    let d = await getDataOptional(path: "/metrics-service/metrics/trainingstatus/aggregated/\(cDate)", gateway: gateway, token: token)
                    return (cDate, d)
                }
            }
            for await (cDate, data) in group {
                guard let dict = decodeJSONDict(data),
                      let latestMap = GarminJSON.dict(dict["mostRecentTrainingStatus"])?["latestTrainingStatusData"] as? [String: Any],
                      let firstDevice = latestMap.values.first as? [String: Any],
                      let dto = GarminJSON.dict(firstDevice["acuteTrainingLoadDTO"])
                else { continue }

                let acute = GarminJSON.int(dto["dailyTrainingLoadAcute"]) ?? 0
                let chronic = GarminJSON.int(dto["dailyTrainingLoadChronic"]) ?? 0
                let ratio = GarminJSON.double(dto["dailyAcuteChronicWorkloadRatio"]) ?? 0
                guard acute > 0 || chronic > 0 else { continue }
                let label = trendDateLabel(fromISO: cDate, range: range)
                byDate[cDate] = MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: Double(acute),
                    secondaryValue: chronic > 0 ? Double(chronic) : nil,
                    summaryText: String(format: "%@ · 短期 %d / 长期 %d · 负荷比 %.1f", label, acute, chronic, ratio)
                )
            }
        }

        if window.includesToday, byDate.count < 2, snapshot.trainingStatus.sevenDayLoad > 0 {
            let startStr = isoDateString(window.startDate)
            let endStr = isoDateString(window.endDate)
            let acute = Double(snapshot.trainingStatus.sevenDayLoad)
            let chronic = snapshot.trainingStatus.chronicLoad > 0 ? Double(snapshot.trainingStatus.chronicLoad) : nil
            for cDate in [startStr, endStr] where byDate[cDate] == nil {
                let label = trendDateLabel(fromISO: cDate, range: range)
                byDate[cDate] = MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: acute,
                    secondaryValue: chronic,
                    summaryText: "\(label) · 短期 \(snapshot.trainingStatus.sevenDayLoad) / 长期 \(snapshot.trainingStatus.chronicLoad)"
                )
            }
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchSpO2Trend(
        range: MetricTimeRange,
        window: MetricDateWindow,
        gateway: String,
        token: String,
        snapshot: TelemetrySnapshot
    ) async -> [MetricTrendPoint] {
        let anchors = makeSampledDates(startDate: window.startDate, endDate: window.endDate, maxSamples: 20)
        var byDate: [String: MetricTrendPoint] = [:]

        let waveSize = 10
        var idx = 0
        while idx < anchors.count {
            let slice = Array(anchors[idx..<min(anchors.count, idx + waveSize)])
            await withTaskGroup(of: (String, Data?).self) { group in
                for cDate in slice {
                    group.addTask {
                        (cDate, await getDataOptional(path: "/wellness-service/wellness/dailySpO2/\(cDate)", gateway: gateway, token: token))
                    }
                }
                for await (cDate, data) in group {
                    guard let dict = decodeJSONDict(data) else { continue }
                    let avg = GarminJSON.int(dict["averageSpO2"]) ?? GarminJSON.int(dict["avgSleepSpO2"]) ?? 0
                    let lo = GarminJSON.int(dict["lowestSpO2"]) ?? 0
                    guard avg >= 75 else { continue }
                    let label = trendDateLabel(fromISO: cDate, range: range)
                    byDate[cDate] = MetricTrendPoint(
                        id: cDate,
                        dateLabel: label,
                        primaryValue: Double(avg),
                        secondaryValue: lo >= 70 ? Double(lo) : nil,
                        summaryText: lo >= 70 ? "\(label) · 平均 \(avg)% · 最低 \(lo)%" : "\(label) · 平均 \(avg)%"
                    )
                }
            }
            idx += waveSize
        }

        if window.includesToday, byDate.count < 2, snapshot.spo2Respiration.averageSpO2 >= 80 {
            let startStr = isoDateString(window.startDate)
            let endStr = isoDateString(window.endDate)
            for cDate in [startStr, endStr] where byDate[cDate] == nil {
                let label = trendDateLabel(fromISO: cDate, range: range)
                byDate[cDate] = MetricTrendPoint(
                    id: cDate,
                    dateLabel: label,
                    primaryValue: Double(snapshot.spo2Respiration.averageSpO2),
                    secondaryValue: Double(snapshot.spo2Respiration.lowestSpO2),
                    summaryText: "\(label) · 平均 \(snapshot.spo2Respiration.averageSpO2)% · 最低 \(snapshot.spo2Respiration.lowestSpO2)%"
                )
            }
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchHydrationTrend(
        chunks: [(start: String, end: String)],
        range: MetricTimeRange,
        window: MetricDateWindow,
        gateway: String,
        token: String,
        snapshot: TelemetrySnapshot
    ) async -> [MetricTrendPoint] {
        let rows = await fetchChunkedArrayRows(
            chunks: chunks,
            pathBuilder: { "/usersummary-service/stats/hydration/daily/\($0)/\($1)" },
            gateway: gateway,
            token: token
        )
        var byDate: [String: MetricTrendPoint] = [:]
        for row in rows {
            guard let cDate = GarminJSON.string(row["calendarDate"]).map({ String($0.prefix(10)) }) else { continue }
            let valObj = GarminJSON.dict(row["values"]) ?? row
            let ml = Int((GarminJSON.double(valObj["valueInML"]) ?? GarminJSON.double(row["valueInML"]) ?? -1).rounded())
            guard ml >= 0 else { continue }
            let goal = Int((GarminJSON.double(valObj["goalInML"]) ?? GarminJSON.double(row["goalInML"]) ?? Double(snapshot.hydration.goalML)).rounded())
            let label = trendDateLabel(fromISO: cDate, range: range)
            byDate[cDate] = MetricTrendPoint(
                id: cDate,
                dateLabel: label,
                primaryValue: Double(ml),
                secondaryValue: Double(max(1000, goal)),
                goalValue: Double(max(1000, goal)),
                summaryText: "\(label) · \(ml) / \(max(1000, goal)) ml"
            )
        }

        if byDate.count < 2 {
            let anchors = makeSampledDates(startDate: window.startDate, endDate: window.endDate, maxSamples: 16)
            await withTaskGroup(of: (String, Data?).self) { group in
                for cDate in anchors {
                    group.addTask {
                        (cDate, await getDataOptional(path: "/usersummary-service/usersummary/hydration/daily/\(cDate)", gateway: gateway, token: token))
                    }
                }
                for await (cDate, data) in group {
                    guard let dict = decodeJSONDict(data) else { continue }
                    let ml = Int((GarminJSON.double(dict["valueInML"]) ?? -1).rounded())
                    guard ml >= 0 else { continue }
                    let goal = max(1000, Int((GarminJSON.double(dict["goalInML"]) ?? Double(snapshot.hydration.goalML)).rounded()))
                    let label = trendDateLabel(fromISO: cDate, range: range)
                    byDate[cDate] = MetricTrendPoint(
                        id: cDate,
                        dateLabel: label,
                        primaryValue: Double(ml),
                        secondaryValue: Double(goal),
                        goalValue: Double(goal),
                        summaryText: "\(label) · \(ml) / \(goal) ml"
                    )
                }
            }
        }
        return byDate.values.sorted { $0.id < $1.id }
    }

    private static func fetchChunkedArrayRows(
        chunks: [(start: String, end: String)],
        pathBuilder: @Sendable @escaping (String, String) -> String,
        gateway: String,
        token: String
    ) async -> [[String: Any]] {
        var dataChunks: [(Int, Data?)] = []
        await withTaskGroup(of: (Int, Data?).self) { group in
            for (idx, chunk) in chunks.enumerated() {
                let path = pathBuilder(chunk.start, chunk.end)
                group.addTask {
                    (idx, await getDataOptional(path: path, gateway: gateway, token: token))
                }
            }
            for await pair in group {
                dataChunks.append(pair)
            }
        }

        var merged: [[String: Any]] = []
        for (_, data) in dataChunks.sorted(by: { $0.0 < $1.0 }) {
            if let arr = decodeJSONAny(data) as? [[String: Any]] {
                merged.append(contentsOf: arr)
            } else if let dict = decodeJSONDict(data) {
                for key in ["dailySleepSummaries", "summaries", "values", "data"] {
                    if let sub = dict[key] as? [[String: Any]] {
                        merged.append(contentsOf: sub)
                    }
                }
            }
        }
        return merged
    }

    // MARK: - On-Demand Running & Strength Activity Details

    static func fetchRunActivityDetail(
        activityID: String,
        fallbackItem: ActivitySummaryItem?,
        session: GarminCNSession
    ) async throws -> RunningActivityDetail {
        let validSession = try await GarminCNAuthService.ensureValidSession(session)
        let gateway = baseGateway(for: validSession)
        let token = validSession.accessToken

        async let activityData = getDataOptional(path: "/activity-service/activity/\(activityID)", gateway: gateway, token: token)
        async let chartData = getDataOptional(path: "/activity-service/activity/\(activityID)/details?maxChartSize=260", gateway: gateway, token: token)
        async let splitsData = getDataOptional(path: "/activity-service/activity/\(activityID)/splits", gateway: gateway, token: token)
        async let zonesData = getDataOptional(path: "/activity-service/activity/\(activityID)/hrTimeInZones", gateway: gateway, token: token)
        async let gearData: Data? = nil
        async let weatherData = getDataOptional(path: "/activity-service/activity/\(activityID)/weather", gateway: gateway, token: token)

        let (dAct, dChart, dSplits, dZones, dGear, dWeather) = await (activityData, chartData, splitsData, zonesData, gearData, weatherData)
        return mapRunningDetail(
            activityID: activityID,
            fallbackItem: fallbackItem,
            activityDict: decodeJSONDict(dAct),
            chartDict: decodeJSONDict(dChart),
            splitsDict: decodeJSONDict(dSplits),
            zonesAny: decodeJSONAny(dZones),
            gearAny: decodeJSONAny(dGear),
            weatherDict: decodeJSONDict(dWeather)
        )
    }

    static func fetchStrengthActivityDetail(
        activityID: String,
        fallbackItem: ActivitySummaryItem?,
        session: GarminCNSession
    ) async throws -> StrengthActivityDetail {
        let validSession = try await GarminCNAuthService.ensureValidSession(session)
        let gateway = baseGateway(for: validSession)
        let token = validSession.accessToken

        async let activityData = getDataOptional(path: "/activity-service/activity/\(activityID)", gateway: gateway, token: token)
        async let setsData = getDataOptional(path: "/activity-service/activity/\(activityID)/exerciseSets", gateway: gateway, token: token)
        async let zonesData = getDataOptional(path: "/activity-service/activity/\(activityID)/hrTimeInZones", gateway: gateway, token: token)

        let (dAct, dSets, dZones) = await (activityData, setsData, zonesData)
        return mapStrengthDetail(
            activityID: activityID,
            fallbackItem: fallbackItem,
            activityDict: decodeJSONDict(dAct),
            setsDict: decodeJSONDict(dSets),
            rawSetsData: dSets,
            zonesAny: decodeJSONAny(dZones)
        )
    }

    // MARK: - Snapshot Builder (Testable & Resilient across all Garmin Connect Domains)

    nonisolated static func buildSnapshot(
        referenceDate: Date,
        session: GarminCNSession,
        avatarData: Data? = nil,
        devicesAny: Any?,
        summaryAny: Any?,
        hrDict: [String: Any]?,
        stressDict: [String: Any]?,
        bodyBatteryAny: Any?,
        sleepDict: [String: Any]?,
        hrvDict: [String: Any]?,
        hrvDailyAny: Any? = nil,
        spo2Dict: [String: Any]? = nil,
        respDict: [String: Any]? = nil,
        hydrationDict: [String: Any]? = nil,
        readinessAny: Any? = nil,
        stepsAny: Any?,
        weekStepsAny: Any? = nil,
        trainingDict: [String: Any]?,
        fitnessAgeDict: [String: Any]?,
        lactateAny: Any?,
        racePredAny: Any?,
        weightDict: [String: Any]?,
        userSettingsDict: [String: Any]? = nil,
        gearAny: Any? = nil,
        prsAny: Any? = nil,
        badgesAny: Any? = nil,
        workoutsAny: Any? = nil,
        activitiesAny: Any?
    ) -> TelemetrySnapshot {
        let summaryDict: [String: Any] = {
            if let dict = summaryAny as? [String: Any] { return dict }
            if let arr = summaryAny as? [[String: Any]], let first = arr.first { return first }
            return [:]
        }()

        let fullName = (session.fullName ?? session.displayName ?? "佳明用户").trimmingCharacters(in: .whitespacesAndNewlines)
        let initial = fullName.first.map { String($0) } ?? "佳"
        let (deviceCode, deviceChip) = parseDeviceLabel(devicesAny)
        let (dateHeader, shortDate) = chineseDateLabels(referenceDate)

        // 1. Body Battery (supports BOTH 2-element `[ts, val]` report tuples & 4-element `[ts, status, val, ver]` stress tuples)
        let bbArrayDict = (bodyBatteryAny as? [[String: Any]])?.first ?? (bodyBatteryAny as? [String: Any]) ?? [:]
        let bbReportSamples = extractBodyBatteryTimedSamples(bbArrayDict["bodyBatteryValuesArray"])
        let bbStressSamples = extractBodyBatteryTimedSamples(stressDict?["bodyBatteryValuesArray"])
        let mergedBBSamples = (bbReportSamples + bbStressSamples).sorted { $0.ts < $1.ts }
        let bbSeriesFromReport = bbReportSamples.map { Double($0.value) }
        let latestTimedBB = mergedBBSamples.last
        let summarySyncMs = parseGarminTimestampMillis(summaryDict["lastSyncTimestampGMT"], assumeGMT: true)
            ?? parseGarminTimestampMillis(summaryDict["wellnessEndTimeGmt"], assumeGMT: true)
            ?? parseGarminTimestampMillis(summaryDict["wellnessEndTimeLocal"], assumeGMT: false)

        let summaryMostRecentBB: Int? = {
            if let v = GarminJSON.int(summaryDict["bodyBatteryMostRecentValue"]), (1...100).contains(v) {
                return v
            }
            return nil
        }()
        let bbLatest: Int = {
            if let timed = latestTimedBB, let scalar = summaryMostRecentBB {
                if let sumMs = summarySyncMs, sumMs > timed.ts + 90_000 {
                    return scalar
                }
                if timed.ts > (summarySyncMs ?? 0) + 90_000 {
                    return timed.value
                }
                return scalar
            }
            return summaryMostRecentBB
                ?? latestTimedBB?.value
                ?? GarminJSON.int(summaryDict["bodyBatteryAtWakeTime"])
                ?? GarminJSON.int(summaryDict["bodyBatteryHighestValue"])
                ?? 0
        }()
        let bbSampleTime = (latestTimedBB?.ts).flatMap(formatEpochMillisLocalHHMM)
            ?? summarySyncMs.flatMap(formatEpochMillisLocalHHMM)
        let allBBVals = mergedBBSamples.map(\.value)
        let bbHigh = GarminJSON.int(summaryDict["bodyBatteryHighestValue"])
            ?? allBBVals.max()
            ?? bbLatest
        let bbLow = GarminJSON.int(summaryDict["bodyBatteryLowestValue"])
            ?? allBBVals.min()
            ?? 0
        let bbCharged = GarminJSON.int(summaryDict["bodyBatteryChargedValue"])
            ?? GarminJSON.int(bbArrayDict["charged"])
            ?? 0
        let bbDrained = GarminJSON.int(summaryDict["bodyBatteryDrainedValue"])
            ?? GarminJSON.int(bbArrayDict["drained"])
            ?? 0
        let bodyBattery = BodyBatteryTelemetry(
            currentScore: max(0, min(100, bbLatest)),
            highestScore: max(0, min(100, bbHigh)),
            lowestScore: max(0, min(100, bbLow)),
            statusLabel: GarminFormatter.bodyBatteryStatus(score: bbLatest),
            sleepCharge: bbCharged,
            activityDrain: bbDrained,
            latestSampleTimeText: bbSampleTime
        )

        // 2. Fitness Age v2
        let fitAgeDetail = parseFitnessAgeV2(fitnessAgeDict, shortDateText: shortDate)

        // 3. Training Status & Load (Acute/Chronic + ACWR)
        let training = parseTrainingLoad(
            trainingDict: trainingDict,
            fitnessAgeInt: fitAgeDetail.fitnessAge > 0 ? Int(fitAgeDetail.fitnessAge.rounded()) : nil,
            activitiesAny: activitiesAny
        )

        // 4. Intraday Heart Rate + Latest Timestamped Reading + Off-Wrist Detection + Last 4 Hours Sparkline
        let hrTimedSamples = extractTimedSeries(hrDict?["heartRateValues"], valueIndex: 1, minValid: 30)
        let hrSeries = hrTimedSamples.map(\.val)
        let latestTimedHR = hrTimedSamples.last
        let offWristCheck = detectTrailingOffWrist(raw: hrDict?["heartRateValues"], lastValidTS: latestTimedHR?.ts)
        let fourHourSeries = extractRecentWindowTupleSeries(
            hrDict?["heartRateValues"],
            windowMilliseconds: 4 * 3600 * 1000,
            minValid: 30
        )
        let restingHR = GarminJSON.int(hrDict?["restingHeartRate"])
            ?? GarminJSON.int(summaryDict["restingHeartRate"])
            ?? (hrSeries.min().map { Int($0.rounded()) } ?? 0)
        let sevenDayResting = GarminJSON.int(hrDict?["lastSevenDaysAvgRestingHeartRate"])
            ?? GarminJSON.int(summaryDict["lastSevenDaysAvgRestingHeartRate"])
            ?? restingHR
        let peakHR = GarminJSON.int(hrDict?["maxHeartRate"])
            ?? GarminJSON.int(summaryDict["maxHeartRate"])
            ?? (hrSeries.max().map { Int($0.rounded()) } ?? 0)
        let minHR = GarminJSON.int(hrDict?["minHeartRate"])
            ?? GarminJSON.int(summaryDict["minHeartRate"])
            ?? (hrSeries.min().map { Int($0.rounded()) } ?? restingHR)
        let latestHR = latestTimedHR.map { Int($0.val.rounded()) }
            ?? GarminJSON.int(summaryDict["restingHeartRate"])
            ?? restingHR
        let hrSampleTime = (latestTimedHR?.ts).flatMap(formatEpochMillisLocalHHMM)
        let hrAxisLabels = extractTupleTimeLabels(hrDict?["heartRateValues"], valueIndex: 1, minValid: 30)
        let heartRate = DailyHeartRateTelemetry(
            currentBPM: latestHR,
            restingBPM: restingHR,
            sevenDayRestingAvgBPM: sevenDayResting,
            peakBPM: peakHR,
            minBPM: minHR,
            sampleCount: hrSeries.count,
            series: downsample(hrSeries, targetCount: 48),
            lastFourHoursSeries: downsample(fourHourSeries.isEmpty ? hrSeries : fourHourSeries, targetCount: 28),
            xAxisLabels: hrAxisLabels,
            latestSampleTimeText: hrSampleTime,
            latestSampleEpochMs: latestTimedHR?.ts,
            isOffWristAtLatestSync: offWristCheck.isOffWrist
        )

        // 5. Calories (`totalKilocalories` = `activeKilocalories` + `bmrKilocalories`)
        let activeKcal = max(0, GarminJSON.int(summaryDict["activeKilocalories"]) ?? 0)
        let bmrKcal = max(0, GarminJSON.int(summaryDict["bmrKilocalories"]) ?? 0)
        let totalKcal = max(activeKcal + bmrKcal, GarminJSON.int(summaryDict["totalKilocalories"]) ?? (activeKcal + bmrKcal))
        let calories = DailyCaloriesTelemetry(
            totalKcal: totalKcal,
            activeKcal: activeKcal,
            bmrKcal: bmrKcal
        )

        // 6. Stress & Body Battery Intraday
        let rawStressSeries = extractTupleSeries(stressDict?["stressValuesArray"], valueIndex: 1, minValid: 0)
        let rawBBInStress = bbStressSamples.map { Double($0.value) }
        let combinedBBSeries = !rawBBInStress.isEmpty ? rawBBInStress : bbSeriesFromReport
        let avgStress = max(
            0,
            GarminJSON.int(stressDict?["avgStressLevel"])
                ?? GarminJSON.int(summaryDict["averageStressLevel"])
                ?? (rawStressSeries.isEmpty ? 0 : Int((rawStressSeries.reduce(0, +) / Double(rawStressSeries.count)).rounded()))
        )
        let maxStress = max(
            avgStress,
            GarminJSON.int(stressDict?["maxStressLevel"])
                ?? GarminJSON.int(summaryDict["maxStressLevel"])
                ?? (rawStressSeries.max().map { Int($0.rounded()) } ?? avgStress)
        )
        let restSec = GarminJSON.int(summaryDict["restStressDuration"]) ?? 0
        let lowSec = GarminJSON.int(summaryDict["lowStressDuration"]) ?? 0
        let medSec = GarminJSON.int(summaryDict["mediumStressDuration"]) ?? 0
        let highSec = GarminJSON.int(summaryDict["highStressDuration"]) ?? 0
        let totalStressSec = max(1, restSec + lowSec + medSec + highSec)
        let stressAxisLabels: [String] = {
            if let sRaw = stressDict?["stressValuesArray"] as? [[Any]], !sRaw.isEmpty {
                return extractTupleTimeLabels(sRaw, valueIndex: 1, minValid: -2)
            }
            if let bRaw = (stressDict?["bodyBatteryValuesArray"] ?? bbArrayDict["bodyBatteryValuesArray"]) as? [[Any]], !bRaw.isEmpty {
                return extractTupleTimeLabels(bRaw, valueIndex: 2, minValid: 0)
            }
            return ["00:00", "06:00", "12:00", "18:00", "24:00"]
        }()
        let stress = DailyStressTelemetry(
            averageScore: avgStress,
            maxScore: maxStress,
            restDurationText: GarminFormatter.compactHoursMinutes(seconds: restSec),
            lowDurationText: GarminFormatter.compactHoursMinutes(seconds: lowSec),
            mediumDurationText: GarminFormatter.compactHoursMinutes(seconds: medSec),
            highDurationText: GarminFormatter.compactHoursMinutes(seconds: highSec),
            restFraction: restSec > 0 ? Double(restSec) / Double(totalStressSec) : 0.54,
            lowFraction: lowSec > 0 ? Double(lowSec) / Double(totalStressSec) : 0.30,
            mediumHighFraction: (medSec + highSec) > 0 ? Double(medSec + highSec) / Double(totalStressSec) : 0.16,
            stressSeries: downsample(rawStressSeries, targetCount: 36),
            bodyBatterySeries: downsample(combinedBBSeries, targetCount: 36),
            xAxisLabels: stressAxisLabels
        )

        // 7. Sleep (Score + Hypnogram + Bed/Wake Times) & Night HRV
        let sleep = parseSleep(sleepDict)
        let hrv = parseHRV(hrvDict, bedtimeText: sleep.bedtimeText, wakeTimeText: sleep.wakeTimeText)

        // 8. Steps, Goal Ring & 7-Day Streak Checkmarks
        let totalSteps = GarminJSON.int(summaryDict["totalSteps"]) ?? 0
        let stepGoal = GarminJSON.int(summaryDict["dailyStepGoal"]) ?? 7500
        let distMeters = GarminJSON.double(summaryDict["totalDistanceMeters"]) ?? (Double(totalSteps) * 0.74)
        let floors = Int((GarminJSON.double(summaryDict["floorsAscended"]) ?? 0).rounded())
        let modMins = GarminJSON.int(summaryDict["moderateIntensityMinutes"]) ?? 0
        let vigMins = GarminJSON.int(summaryDict["vigorousIntensityMinutes"]) ?? 0
        let intensityMins = modMins + vigMins * 2
        let (stepBars, activeSegs) = parseStepBuckets(stepsAny)
        let weekStreak = parseRecentWeekStepStreak(
            weekStepsAny: weekStepsAny,
            referenceDate: referenceDate,
            todaySteps: totalSteps,
            todayGoal: stepGoal
        )
        let steps = DailyStepsTelemetry(
            totalSteps: totalSteps,
            dailyGoal: max(1000, stepGoal),
            distanceKm: distMeters / 1000.0,
            floorsClimbed: floors,
            intensityMinutes: intensityMins,
            activeSegments: activeSegs,
            bars: stepBars,
            recentWeekDays: weekStreak
        )

        // 9. Weight (`weight/range` + `user-settings` + `fitnessage/v2` BMI fallback) & Respiration
        let resp = Int((GarminJSON.double(summaryDict["avgWakingRespirationValue"]) ?? 15).rounded())
        let bodyComp = parseBodyComposition(
            weightDict: weightDict,
            userSettingsDict: userSettingsDict,
            fitnessAgeDetail: fitAgeDetail,
            respirationBrpm: max(8, resp),
            shortDateText: shortDate
        )

        // 10. Performance, Activities & Advanced Connect Parity Domains
        let performance = parsePerformance(trainingDict: trainingDict, lactateAny: lactateAny, racePredAny: racePredAny)
        let (activities, weekly) = parseActivities(
            activitiesAny: activitiesAny,
            referenceDate: referenceDate,
            acwr: training.acwr,
            sevenDayLoad: training.sevenDayLoad
        )

        let todayISO = isoDateString(referenceDate)
        let todayActivities = activities.filter { $0.startDateISO == todayISO }
        var enrichedBodyBattery = bodyBattery
        enrichedBodyBattery.factorEvents = parseBodyBatteryFactors(
            bodyBatteryAny: bodyBatteryAny,
            sleepCharge: bbCharged,
            activityDrain: bbDrained,
            todayActivities: todayActivities,
            naps: sleep.coach.naps
        )

        let spo2Resp = parseSpO2AndRespiration(
            spo2Dict: spo2Dict,
            respDict: respDict,
            fallbackWakingResp: max(8, resp)
        )
        let hydration = parseHydration(hydrationDict)
        let gearList = parseGearList(gearAny)
        let prs = parsePersonalRecords(
            prsAny: prsAny,
            activities: activities,
            todaySteps: totalSteps,
            recentStepGoalDays: steps.recentWeekDays,
            todayISO: todayISO
        )
        let badges = parseEarnedBadges(badgesAny)
        let workouts = parseStructuredWorkouts(workoutsAny)
        let hrvBaselineSeries = parseHRVDailyBaselineTrend(
            hrvDailyAny: hrvDailyAny,
            todayHRV: hrv,
            todayRHR: restingHR,
            referenceDate: referenceDate
        )
        let weeklyVols = buildWeeklyVolumeBuckets(
            activities: activities,
            todayIntensityMinutes: intensityMins,
            referenceDate: referenceDate
        )

        let nativeReadiness: Int? = {
            if let arr = readinessAny as? [[String: Any]], let first = arr.first {
                return GarminJSON.int(first["score"])
            }
            if let dict = readinessAny as? [String: Any] {
                return GarminJSON.int(dict["score"])
            }
            return nil
        }()
        let recoveryHrs: Int? = {
            if let arr = readinessAny as? [[String: Any]], let first = arr.first,
               let mins = GarminJSON.int(first["recoveryTime"])
            {
                return max(0, Int((Double(mins) / 60.0).rounded()))
            }
            return nil
        }()
        let readiness = ReadinessCalculator.compute(
            sleepScore: sleep.score,
            recentSleepScores: [sleep.score],
            bodyBatteryScore: enrichedBodyBattery.currentScore,
            hrvLastNightMs: hrv.lastNightAvgMs,
            hrvBaselineLow: hrv.baselineLowMs,
            hrvBaselineHigh: hrv.baselineHighMs,
            hrvStatusLabel: hrv.statusLabel,
            acwr: training.acwr,
            sevenDayLoad: training.sevenDayLoad,
            averageStress: avgStress,
            recoveryHours: recoveryHrs,
            nativeScore: nativeReadiness
        )

        let userLevel = GarminUserLevelTelemetry.resolve(
            apiLevel: session.userLevel,
            apiPoints: session.userPoint,
            apiNextThreshold: session.levelPointThreshold,
            apiUpdateDate: session.levelUpdateDate,
            earnedBadgesAny: badgesAny
        )

        let newestWatchEpochMs = [offWristCheck.newestRawTS, latestTimedHR?.ts, latestTimedBB?.ts, summarySyncMs].compactMap { $0 }.max()
        let watchSyncClock = newestWatchEpochMs.flatMap(formatEpochMillisLocalHHMM)

        return TelemetrySnapshot(
            isDemoData: false,
            lastUpdated: Date(),
            userInitial: initial,
            userFullName: fullName,
            userAvatarURL: session.avatarURL,
            userAvatarData: avatarData,
            userLevel: userLevel,
            deviceShortLabel: deviceChip,
            deviceModelCode: deviceCode,
            dateHeaderText: dateHeader,
            shortDateText: shortDate,
            watchLastSyncTimeText: watchSyncClock,
            bodyBattery: enrichedBodyBattery,
            trainingStatus: training,
            heartRate: heartRate,
            calories: calories,
            stress: stress,
            sleep: sleep,
            hrv: hrv,
            steps: steps,
            bodyComposition: bodyComp,
            fitnessAgeDetail: fitAgeDetail,
            performance: performance,
            weeklyOverview: weekly,
            moveIQSummaryText: nil,
            readiness: readiness,
            spo2Respiration: spo2Resp,
            hydration: hydration,
            gearItems: gearList,
            personalRecords: prs,
            earnedBadges: badges,
            structuredWorkouts: workouts,
            hrvBaselineTrend: hrvBaselineSeries,
            weeklyVolumes: weeklyVols,
            activities: activities,
            runDetailsByID: [:],
            strengthDetailsByID: [:]
        )
    }

    // MARK: - Sub-Parsers

    nonisolated static func parseSocialProfile(
        _ profile: [String: Any],
        region: GarminRegion = .china
    ) -> (
        displayName: String?,
        fullName: String?,
        avatarURL: String?,
        userLevel: Int?,
        userPoint: Int?,
        levelPointThreshold: Int?,
        levelUpdateDate: String?
    ) {
        let displayName = GarminJSON.string(profile["displayName"])
        let fullName = GarminJSON.string(profile["fullName"])
            ?? GarminJSON.string(profile["userProfileFullName"])
            ?? GarminJSON.string(profile["userName"])
            ?? displayName

        let rawAvatar = GarminJSON.string(profile["profileImageUrlMedium"])
            ?? GarminJSON.string(profile["profileImageUrlLarge"])
            ?? GarminJSON.string(profile["profileImageUrlSmall"])

        let userLevel = GarminJSON.int(profile["userLevel"])
            ?? GarminJSON.int(profile["level"])
        let userPoint = GarminJSON.int(profile["userPoint"])
            ?? GarminJSON.int(profile["userPoints"])
            ?? GarminJSON.int(profile["badgePoints"])
        let levelPointThreshold = GarminJSON.int(profile["levelPointThreshold"])
        let levelUpdateDate = GarminJSON.string(profile["levelUpdateDate"])

        return (
            displayName,
            fullName,
            normalizeAvatarURL(rawAvatar, region: region),
            userLevel,
            userPoint,
            levelPointThreshold,
            levelUpdateDate
        )
    }

    nonisolated static func normalizeAvatarURL(_ rawURL: String?, region: GarminRegion = .china) -> String? {
        guard let raw = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("//") { return "https:" + raw }
        if raw.hasPrefix("/") { return region.connectWebOrigin + raw }
        if raw.hasPrefix("http://") { return "https://" + raw.dropFirst("http://".count) }
        return raw
    }

    nonisolated private static func downloadAvatarImageData(
        urlString: String?,
        accessToken: String,
        region: GarminRegion = .china
    ) async -> Data? {
        guard let urlString, let url = URL(string: urlString) else { return nil }
        let host = (url.host ?? "").lowercased()
        let preferBearerFirst = host.hasSuffix("garmin.cn") || host.hasSuffix("garmin.com")

        for attachBearer in [preferBearerFirst, !preferBearerFirst] {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 12
            request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
            request.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
            if attachBearer {
                request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                request.setValue(region.connectAPIHost, forHTTPHeaderField: "DI-Backend")
            }
            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               data.count > 128,
               data.count < 5_000_000
            {
                return data
            }
        }
        return nil
    }

    nonisolated private static func parseDeviceLabel(_ devicesAny: Any?) -> (code: String, chip: String) {
        let list = (devicesAny as? [[String: Any]]) ?? []
        guard let primary = list.first(where: { ($0["primaryActivityTrackerIndicator"] as? Bool) == true }) ?? list.first else {
            return ("Garmin", tr("佳明手表", "Garmin"))
        }
        let rawName = GarminJSON.string(primary["productDisplayName"])
            ?? GarminJSON.string(primary["deviceTypeSimpleName"])
            ?? "Garmin"
        let shortCode: String = if rawName.localizedCaseInsensitiveContains("Forerunner ") {
            "FR" + (rawName.replacingOccurrences(of: "Forerunner ", with: "", options: .caseInsensitive)
                .split(separator: " ").first.map(String.init) ?? "")
        } else if rawName.localizedCaseInsensitiveContains("Fenix ") || rawName.localizedCaseInsensitiveContains("fēnix ") {
            "Fenix " + (rawName.split(separator: " ").dropFirst().first.map(String.init) ?? "")
        } else {
            String(rawName.prefix(10))
        }
        if let battery = GarminJSON.int(primary["batteryLevel"]), battery > 0 {
            return (shortCode, "\(shortCode) · \(battery)%")
        }
        return (shortCode, shortCode)
    }

    nonisolated private static func parseFitnessAgeV2(_ dict: [String: Any]?, shortDateText: String) -> FitnessAgeTelemetry {
        let fitAge = GarminJSON.double(dict?["fitnessAge"]) ?? 0
        let chrono = GarminJSON.int(dict?["chronologicalAge"]) ?? 0
        let achievable = GarminJSON.double(dict?["achievableFitnessAge"]) ?? fitAge
        let components = GarminJSON.dict(dict?["components"])
        let bmiObj = GarminJSON.dict(components?["bmi"])
        let rhrObj = GarminJSON.dict(components?["rhr"])
        let vigObj = GarminJSON.dict(components?["vigorousMinutesAvg"])

        let bmi = GarminJSON.double(bmiObj?["value"])
        let rhr = GarminJSON.int(rhrObj?["value"])
        let vig = GarminJSON.double(vigObj?["value"])

        let updated: String = if let rawDate = GarminJSON.string(dict?["lastUpdated"]) ?? GarminJSON.string(bmiObj?["lastMeasurementDate"]),
                                 rawDate.count >= 10
        {
            "更新于 \(chineseMonthDay(fromISO: String(rawDate.prefix(10))))"
        } else {
            "更新于 \(shortDateText)"
        }

        return FitnessAgeTelemetry(
            fitnessAge: fitAge,
            chronologicalAge: chrono,
            achievableAge: achievable,
            rhr: rhr,
            bmi: bmi,
            vigorousMinutesAvg: vig,
            updatedDateText: updated
        )
    }

    nonisolated private static func parseTrainingLoad(
        trainingDict: [String: Any]?,
        fitnessAgeInt: Int?,
        activitiesAny: Any?
    ) -> TrainingLoadTelemetry {
        var acwr = 1.0
        var sevenDayLoad = 0
        var chronicLoad = 0
        var phrase: String?
        var lowPct = 42
        var highPct = 43
        var anaPct = 15

        if let latestMap = GarminJSON.dict(trainingDict?["mostRecentTrainingStatus"])?["latestTrainingStatusData"] as? [String: Any],
           let firstDevice = latestMap.values.first as? [String: Any]
        {
            phrase = GarminJSON.string(firstDevice["trainingStatusFeedbackPhrase"])
            if let dto = GarminJSON.dict(firstDevice["acuteTrainingLoadDTO"]) {
                acwr = GarminJSON.double(dto["dailyAcuteChronicWorkloadRatio"]) ?? acwr
                sevenDayLoad = GarminJSON.int(dto["dailyTrainingLoadAcute"]) ?? sevenDayLoad
                chronicLoad = GarminJSON.int(dto["dailyTrainingLoadChronic"]) ?? chronicLoad
            }
        }

        if let balanceMap = GarminJSON.dict(trainingDict?["mostRecentTrainingLoadBalance"])?["metricsTrainingLoadBalanceDTOMap"] as? [String: Any],
           let firstBal = balanceMap.values.first as? [String: Any]
        {
            let low = GarminJSON.double(firstBal["monthlyLoadAerobicLow"]) ?? 0
            let high = GarminJSON.double(firstBal["monthlyLoadAerobicHigh"]) ?? 0
            let ana = GarminJSON.double(firstBal["monthlyLoadAnaerobic"]) ?? 0
            let sum = low + high + ana
            if sum > 1 {
                lowPct = Int((low / sum * 100).rounded())
                highPct = Int((high / sum * 100).rounded())
                anaPct = max(0, 100 - lowPct - highPct)
            }
        }

        if sevenDayLoad == 0, let acts = activitiesAny as? [[String: Any]] {
            let cutoff = Date().addingTimeInterval(-7 * 86400)
            for act in acts {
                if let date = parseGarminActivityDate(act), date >= cutoff {
                    sevenDayLoad += GarminJSON.int(act["activityTrainingLoad"]) ?? 0
                }
            }
        }

        return TrainingLoadTelemetry(
            shortStatusWord: GarminFormatter.trainingStatusShortWord(phrase),
            statusLabel: GarminFormatter.trainingStatusChinese(phrase),
            acwr: acwr,
            sevenDayLoad: sevenDayLoad,
            chronicLoad: chronicLoad,
            fitnessAge: fitnessAgeInt,
            lowAerobicPct: lowPct,
            highAerobicPct: highPct,
            anaerobicPct: anaPct
        )
    }

    nonisolated private static func parseSleep(_ sleepDict: [String: Any]?) -> SleepTelemetry {
        let dto = GarminJSON.dict(sleepDict?["dailySleepDTO"]) ?? sleepDict ?? [:]
        let scores = GarminJSON.dict(dto["sleepScores"])
        let score = GarminJSON.int(GarminJSON.dict(scores?["overall"])?["value"])
            ?? GarminJSON.int(dto["overallSleepScore"])
            ?? 0
        let sleepSec = GarminJSON.int(dto["sleepTimeSeconds"]) ?? 0
        let deepSec = GarminJSON.int(dto["deepSleepSeconds"]) ?? 0
        let remSec = GarminJSON.int(dto["remSleepSeconds"]) ?? 0
        let lightSec = GarminJSON.int(dto["lightSleepSeconds"]) ?? 0
        let awakeSec = GarminJSON.int(dto["awakeSleepSeconds"]) ?? 0
        let restless = GarminJSON.int(sleepDict?["restlessMomentsCount"])
            ?? GarminJSON.int(dto["restlessMomentsCount"])
            ?? 0

        let bedtime = formatMillisClock(dto["sleepStartTimestampLocal"]) ?? "--:--"
        let waketime = formatMillisClock(dto["sleepEndTimestampLocal"]) ?? "--:--"

        var blocks: [SleepStageBlock] = []
        if let levels = sleepDict?["sleepLevels"] as? [[String: Any]], !levels.isEmpty {
            for (idx, seg) in levels.prefix(36).enumerated() {
                let activityLevel = GarminJSON.double(seg["activityLevel"]) ?? 1.0
                let kind: SleepStageKind = switch Int(activityLevel.rounded()) {
                case 0: .deep
                case 1: .light
                case 2: .rem
                default: .awake
                }
                blocks.append(SleepStageBlock(id: "sl-\(idx)", kind: kind, weight: 1.0))
            }
        } else if sleepSec > 0 {
            if deepSec > 0 { blocks.append(SleepStageBlock(id: "deep", kind: .deep, weight: Double(deepSec))) }
            if lightSec > 0 { blocks.append(SleepStageBlock(id: "light", kind: .light, weight: Double(lightSec))) }
            if remSec > 0 { blocks.append(SleepStageBlock(id: "rem", kind: .rem, weight: Double(remSec))) }
            if awakeSec > 0 { blocks.append(SleepStageBlock(id: "awake", kind: .awake, weight: Double(awakeSec))) }
        }

        let coach = parseSleepCoach(sleepDict, sleepSeconds: sleepSec)

        return SleepTelemetry(
            score: score,
            totalDurationText: sleepSec > 0 ? GarminFormatter.compactHoursMinutes(seconds: sleepSec) : "未记录",
            chineseDurationText: sleepSec > 0 ? GarminFormatter.chineseHoursMinutes(seconds: sleepSec) : "未记录",
            deepDurationText: GarminFormatter.compactHoursMinutes(seconds: deepSec),
            lightDurationText: GarminFormatter.compactHoursMinutes(seconds: lightSec),
            remDurationText: GarminFormatter.compactHoursMinutes(seconds: remSec),
            bedtimeText: bedtime,
            wakeTimeText: waketime,
            restlessMoments: restless,
            stages: blocks,
            coach: coach
        )
    }

    nonisolated private static func parseHRV(
        _ hrvDict: [String: Any]?,
        bedtimeText: String = "--:--",
        wakeTimeText: String = "--:--"
    ) -> NightHRVTelemetry {
        let summary = GarminJSON.dict(hrvDict?["hrvSummary"]) ?? hrvDict ?? [:]
        let weeklyAvg = GarminJSON.int(summary["weeklyAvg"]) ?? 0
        let avg = GarminJSON.int(summary["lastNightAvg"]) ?? weeklyAvg
        let fiveMinHigh = GarminJSON.int(summary["lastNight5MinHigh"]) ?? (avg > 0 ? avg + 8 : 0)
        let status = GarminFormatter.hrvStatusChinese(GarminJSON.string(summary["status"]))
        let baseline = GarminJSON.dict(summary["baseline"])
        let low = GarminJSON.int(baseline?["balancedLow"])
        let high = GarminJSON.int(baseline?["balancedUpper"])
        let baselineText: String = if let low, let high, low > 0, high > 0 {
            "基线 \(low)–\(high) ms"
        } else {
            "基线积累中"
        }

        var readings: [Double] = []
        var readingClocks: [String] = []
        if let arr = hrvDict?["hrvReadings"] as? [[String: Any]] {
            for item in arr {
                if let val = GarminJSON.double(item["hrvValue"]), val > 0 {
                    readings.append(val)
                    if let localTime = GarminJSON.string(item["readingTimeLocal"]),
                       let tIdx = localTime.firstIndex(of: "T")
                    {
                        let clockSub = localTime[localTime.index(after: tIdx)...].prefix(5)
                        if clockSub.count == 5 {
                            readingClocks.append(String(clockSub))
                        }
                    }
                }
            }
        }

        if readings.count < 2, avg > 0 {
            let loAnchor = Double(max(12, low ?? max(15, avg - 5)))
            let hiAnchor = Double(max(avg + 3, fiveMinHigh))
            readings = [loAnchor, Double(avg), hiAnchor, Double(avg)]
        }

        let xLabels: [String] = {
            if readingClocks.count >= 2 {
                let target = min(5, readingClocks.count)
                let step = Double(readingClocks.count - 1) / Double(max(1, target - 1))
                return (0..<target).map { idx in
                    readingClocks[min(readingClocks.count - 1, Int((Double(idx) * step).rounded()))]
                }
            }
            if bedtimeText != "--:--", wakeTimeText != "--:--" {
                return [bedtimeText, wakeTimeText]
            }
            return ["00:30", "02:30", "04:30", "06:30", "08:20"]
        }()

        return NightHRVTelemetry(
            lastNightAvgMs: avg,
            weeklyAvgMs: weeklyAvg,
            baselineLowMs: low,
            baselineHighMs: high,
            statusLabel: status,
            baselineText: baselineText,
            series: downsample(readings, targetCount: 32),
            xAxisLabels: xLabels
        )
    }

    nonisolated private static func parseStepBuckets(_ stepsAny: Any?) -> ([StepBarBucket], Int) {
        guard let arr = stepsAny as? [[String: Any]], !arr.isEmpty else {
            return ([], 0)
        }
        var nonZeroCount = 0
        var compact: [StepBarBucket] = []
        let chunkSize = max(1, arr.count / 16)
        var idx = 0
        var bucketID = 0
        while idx < arr.count {
            let slice = arr[idx..<min(arr.count, idx + chunkSize)]
            var sumSteps = 0
            var hasHighlyActive = false
            var hasActive = false
            for entry in slice {
                let s = GarminJSON.int(entry["steps"]) ?? 0
                if s > 0 { nonZeroCount += 1 }
                sumSteps += s
                let level = (GarminJSON.string(entry["primaryActivityLevel"]) ?? "").lowercased()
                if level.contains("highlyactive") || level.contains("running") {
                    hasHighlyActive = true
                } else if level.contains("active") {
                    hasActive = true
                }
            }
            let tier: StepIntensityTier = if hasHighlyActive || sumSteps >= 1100 {
                .vigorous
            } else if hasActive || sumSteps >= 300 {
                .active
            } else {
                .light
            }
            compact.append(StepBarBucket(id: bucketID, steps: sumSteps, tier: tier))
            bucketID += 1
            idx += chunkSize
        }
        return (compact, nonZeroCount)
    }

    nonisolated private static func parseRecentWeekStepStreak(
        weekStepsAny: Any?,
        referenceDate: Date,
        todaySteps: Int,
        todayGoal: Int
    ) -> [StepGoalDayItem] {
        var stepMap: [String: (steps: Int, goal: Int)] = [:]
        if let arr = weekStepsAny as? [[String: Any]] {
            for row in arr {
                if let cDate = GarminJSON.string(row["calendarDate"]),
                   let s = GarminJSON.int(row["totalSteps"])
                {
                    let g = GarminJSON.int(row["stepGoal"]) ?? todayGoal
                    stepMap[cDate] = (s, g)
                }
            }
        }

        let cal = Calendar.current
        let wFmt = DateFormatter()
        wFmt.locale = Locale(identifier: "zh_CN")
        wFmt.dateFormat = "EEEEE"

        var out: [StepGoalDayItem] = []
        let zhChars = ["日", "一", "二", "三", "四", "五", "六"]
        for offset in stride(from: 6, through: 0, by: -1) {
            let d = cal.date(byAdding: .day, value: -offset, to: referenceDate) ?? referenceDate
            let key = isoDateString(d)
            let weekdayIdx = max(1, min(7, cal.component(.weekday, from: d))) - 1
            let charLabel = zhChars[weekdayIdx]
            let isToday = offset == 0
            let entry = stepMap[key]
            out.append(
                StepGoalDayItem(
                    id: key,
                    shortWeekday: charLabel,
                    steps: isToday ? max(todaySteps, entry?.steps ?? 0) : (entry?.steps ?? 0),
                    goal: entry?.goal ?? todayGoal,
                    isToday: isToday
                )
            )
        }
        return out
    }

    nonisolated private static func extractWeightEntries(
        from weightDict: [String: Any]?
    ) -> [(date: String, kg: Double, bmi: Double?, bodyFat: Double?)] {
        guard let weightDict else { return [] }
        var byDate: [String: (date: String, kg: Double, bmi: Double?, bodyFat: Double?)] = [:]

        if let summaries = weightDict["dailyWeightSummaries"] as? [[String: Any]] {
            for row in summaries {
                let cDate = GarminJSON.string(row["summaryDate"]) ?? GarminJSON.string(row["calendarDate"]) ?? ""
                let metric = GarminJSON.dict(row["latestWeight"]) ?? row
                if let grams = GarminJSON.double(metric["weight"]), grams > 1000, cDate.count >= 10 {
                    let key = String(cDate.prefix(10))
                    byDate[key] = (
                        key,
                        (grams / 100.0).rounded() / 10.0,
                        GarminJSON.double(metric["bmi"]),
                        GarminJSON.double(metric["bodyFat"])
                    )
                }
            }
        }
        if let list = weightDict["dateWeightList"] as? [[String: Any]] {
            for row in list {
                let cDate = GarminJSON.string(row["calendarDate"]) ?? ""
                if let grams = GarminJSON.double(row["weight"]), grams > 1000, cDate.count >= 10 {
                    let key = String(cDate.prefix(10))
                    byDate[key] = (
                        key,
                        (grams / 100.0).rounded() / 10.0,
                        GarminJSON.double(row["bmi"]),
                        GarminJSON.double(row["bodyFat"])
                    )
                }
            }
        }
        return byDate.values.sorted { $0.date < $1.date }
    }

    nonisolated private static func parseBodyComposition(
        weightDict: [String: Any]?,
        userSettingsDict: [String: Any]?,
        fitnessAgeDetail: FitnessAgeTelemetry,
        respirationBrpm: Int,
        shortDateText: String
    ) -> BodyCompositionTelemetry {
        let entries = extractWeightEntries(from: weightDict)
        let userData = GarminJSON.dict(userSettingsDict?["userData"])

        let settingsWeightKg: Double? = {
            if let grams = GarminJSON.double(userData?["weight"]), grams > 1000 {
                return (grams / 100.0).rounded() / 10.0
            }
            return nil
        }()
        let heightCm = GarminJSON.double(userData?["height"])
        let goalWeightKg: Double? = {
            if let grams = GarminJSON.double(userData?["goalWeight"]), grams > 1000 {
                return (grams / 100.0).rounded() / 10.0
            }
            return nil
        }()

        let latestEntry = entries.last
        let prevEntry = entries.count >= 2 ? entries[entries.count - 2] : nil

        let weightKg = latestEntry?.kg ?? settingsWeightKg
        let deltaKg: Double = if let latest = latestEntry?.kg, let prev = prevEntry?.kg {
            ((latest - prev) * 10).rounded() / 10.0
        } else {
            0.0
        }

        let computedBMI: Double? = {
            if let b = latestEntry?.bmi, b > 10 { return (b * 10).rounded() / 10.0 }
            if let b = fitnessAgeDetail.bmi, b > 10 { return (b * 10).rounded() / 10.0 }
            if let w = weightKg, let h = heightCm, h > 80 {
                let m = h / 100.0
                return ((w / (m * m)) * 10).rounded() / 10.0
            }
            return nil
        }()

        let updatedText: String = if let d = latestEntry?.date {
            "更新于 \(chineseMonthDay(fromISO: d))"
        } else {
            fitnessAgeDetail.updatedDateText.isEmpty ? "更新于 \(shortDateText)" : fitnessAgeDetail.updatedDateText
        }

        return BodyCompositionTelemetry(
            weightKg: weightKg,
            goalWeightKg: goalWeightKg,
            deltaKg: deltaKg,
            bmi: computedBMI,
            bodyFatPct: latestEntry?.bodyFat,
            updatedDateText: updatedText,
            noteText: weightKg != nil ? "最近称重记录 · 佳明中国已同步" : "暂无近期称重记录 · 可在佳明端录入",
            respirationBrpm: respirationBrpm
        )
    }

    nonisolated private static func parsePerformance(
        trainingDict: [String: Any]?,
        lactateAny: Any?,
        racePredAny: Any?
    ) -> PerformancePredictionTelemetry {
        var vo2Value: Double?
        var vo2Subtitle = "VO2 Max 待户外校准"
        if let vo2Obj = GarminJSON.dict(trainingDict?["mostRecentVO2Max"]) {
            let generic = GarminJSON.dict(vo2Obj["generic"]) ?? vo2Obj
            if let vo2 = GarminJSON.double(generic["vo2MaxPreciseValue"]) ?? GarminJSON.double(generic["vo2MaxValue"]),
               vo2 > 10
            {
                vo2Value = (vo2 * 10).rounded() / 10.0
                vo2Subtitle = String(format: "VO2 Max %.1f", vo2)
            }
        }

        var ltPace = "--'--\"/km"
        var ltHR = "-- bpm"
        let ltList = (lactateAny as? [[String: Any]]) ?? (lactateAny as? [String: Any]).map { [$0] } ?? []
        for entry in ltList {
            if let speed = GarminJSON.double(entry["speed"]), speed > 0.2 {
                let normalizedSpeed = speed < 1.0 ? speed * 10.0 : speed
                ltPace = GarminFormatter.pacePerKm(metersPerSecond: normalizedSpeed)
            }
            if let hr = GarminJSON.int(entry["heartRate"]) ?? GarminJSON.int(entry["lactateThresholdHeartRate"]), hr > 60 {
                ltHR = "\(hr) bpm"
            }
        }

        var fiveK = "--:--"
        var fiveKPace = "--'--\"/km"
        var tenK = "--:--"
        var tenKPace = "--'--\"/km"
        var halfM = "--:--:--"
        var halfMPace = "--'--\"/km"
        var fullM = "--:--:--"
        var fullMPace = "--'--\"/km"

        let raceDict = (racePredAny as? [String: Any]) ?? (racePredAny as? [[String: Any]])?.first ?? [:]
        if let t5 = GarminJSON.int(raceDict["time5K"]), t5 > 0 {
            fiveK = GarminFormatter.raceClock(seconds: t5)
            fiveKPace = GarminFormatter.pacePerKm(metersPerSecond: 5000.0 / Double(t5))
        }
        if let t10 = GarminJSON.int(raceDict["time10K"]), t10 > 0 {
            tenK = GarminFormatter.raceClock(seconds: t10)
            tenKPace = GarminFormatter.pacePerKm(metersPerSecond: 10000.0 / Double(t10))
        }
        if let tHalf = GarminJSON.int(raceDict["timeHalfMarathon"]), tHalf > 0 {
            halfM = GarminFormatter.raceClock(seconds: tHalf)
            halfMPace = GarminFormatter.pacePerKm(metersPerSecond: 21097.5 / Double(tHalf))
        }
        if let tFull = GarminJSON.int(raceDict["timeMarathon"]), tFull > 0 {
            fullM = GarminFormatter.raceClock(seconds: tFull)
            fullMPace = GarminFormatter.pacePerKm(metersPerSecond: 42195.0 / Double(tFull))
        }

        return PerformancePredictionTelemetry(
            vo2MaxValue: vo2Value,
            vo2MaxSubtitle: vo2Subtitle,
            ltPaceText: ltPace,
            ltHeartRateText: ltHR,
            fiveKPredictionText: fiveK,
            fiveKPaceText: fiveKPace,
            tenKPredictionText: tenK,
            tenKPaceText: tenKPace,
            halfMarathonPredictionText: halfM,
            halfMarathonPaceText: halfMPace,
            marathonPredictionText: fullM,
            marathonPaceText: fullMPace
        )
    }

    nonisolated static func parseActivities(
        activitiesAny: Any?,
        referenceDate: Date,
        acwr: Double,
        sevenDayLoad: Int
    ) -> ([ActivitySummaryItem], WeeklyTrainingOverview) {
        let rawList = (activitiesAny as? [[String: Any]]) ?? []
        let calendar = Calendar.current
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: referenceDate) ?? referenceDate

        var items: [ActivitySummaryItem] = []
        var weekCount = 0
        var weekSeconds = 0

        for (index, raw) in rawList.enumerated() {
            let id = GarminJSON.int(raw["activityId"]).map(String.init)
                ?? GarminJSON.string(raw["activityId"])
                ?? "act-\(index)"
            let typeKey = (GarminJSON.string(GarminJSON.dict(raw["activityType"])?["typeKey"]) ?? "").lowercased()
            let rawName = GarminJSON.string(raw["activityName"]) ?? "佳明运动"
            let name = GarminFormatter.normalizedActivityTitle(rawName, sportTypeKey: typeKey)

            let startDate = parseGarminActivityDate(raw) ?? referenceDate
            if startDate >= sevenDaysAgo {
                weekCount += 1
                weekSeconds += Int((GarminJSON.double(raw["duration"]) ?? 0).rounded())
            }

            let timeHHMM = formatHHMM(startDate)
            let (groupTitle, weekday) = activityGroupLabels(date: startDate, referenceDate: referenceDate)

            let isRun = typeKey.contains("run") || typeKey.contains("treadmill") || typeKey.contains("track")
            let isStrength = typeKey.contains("strength") || (typeKey.contains("fitness_equipment") && name.contains("力量"))
            let category: ActivityCategoryFilter = isRun ? .run : (isStrength ? .strength : .other)
            let detailKind: ActivityDetailKind = isRun ? .run : (isStrength ? .strength : .run)

            let durationSec = Int((GarminJSON.double(raw["duration"]) ?? 0).rounded())
            let distanceM = GarminJSON.double(raw["distance"]) ?? 0
            let avgHR = GarminJSON.int(raw["averageHR"]) ?? 0
            let avgPower = GarminJSON.int(raw["avgPower"]) ?? GarminJSON.int(raw["normPower"])
            let avgSpeed = GarminJSON.double(raw["averageSpeed"]) ?? (durationSec > 0 ? distanceM / Double(durationSec) : 0)
            let calories = Int((GarminJSON.double(raw["calories"]) ?? 0).rounded())
            let aeroTE = GarminJSON.double(raw["aerobicTrainingEffect"])
            let anaTE = GarminJSON.double(raw["anaerobicTrainingEffect"])
            let lapCount = GarminJSON.int(raw["lapCount"])
            let totalSets = GarminJSON.int(raw["ActiveSets"]) ?? GarminJSON.int(raw["activeSets"]) ?? GarminJSON.int(raw["totalSets"])
            let totalReps = GarminJSON.int(raw["totalReps"])

            let isTreadmill = typeKey.contains("treadmill") || typeKey == "indoor_running" || typeKey == "virtual_run"
            let (symbol, accent): (String, MetricAccentRole) = if isTreadmill {
                ("figure.run.treadmill", .primary)
            } else if isRun {
                ("figure.run", .primary)
            } else if isStrength {
                ("dumbbell.fill", .tertiary)
            } else if typeKey.contains("walk") || typeKey.contains("hik") {
                ("figure.walk", .secondary)
            } else if typeKey.contains("stair") || typeKey.contains("floor") {
                ("figure.stairs", .primary)
            } else if typeKey.contains("tennis") || typeKey.contains("badminton") {
                ("tennis.racket", .secondary)
            } else if typeKey.contains("cycl") || typeKey.contains("bik") {
                ("bicycle", .primary)
            } else {
                ("bolt.heart.fill", .secondary)
            }

            let subtitle: String = if isRun, let lapCount, lapCount > 0 {
                "\(timeHHMM) · \(lapCount) 圈自动计圈"
            } else if isStrength, let totalSets, totalSets > 0 {
                "\(timeHHMM) · 动作识别 \(totalSets) 组"
            } else if let aeroTE, aeroTE > 0 {
                String(format: "%@ · 有氧 TE %.1f", timeHHMM, aeroTE)
            } else {
                timeHHMM
            }

            var metrics: [ActivityMetricPair] = []
            if isRun {
                metrics = [
                    ActivityMetricPair(id: "dist", label: "距离", value: GarminFormatter.distanceKm(distanceM), accentRole: .neutral),
                    ActivityMetricPair(id: "dur", label: "用时", value: GarminFormatter.mmss(seconds: durationSec), accentRole: .neutral),
                    ActivityMetricPair(
                        id: "pwr",
                        label: avgPower != nil ? "腕部功率" : "平均配速",
                        value: avgPower.map { "\($0) W" } ?? GarminFormatter.shortPace(metersPerSecond: avgSpeed),
                        accentRole: .primary
                    ),
                    ActivityMetricPair(id: "hr", label: "平均心率", value: avgHR > 0 ? "\(avgHR) bpm" : "--", accentRole: .hr),
                ]
            } else if isStrength {
                metrics = [
                    ActivityMetricPair(id: "dur", label: "用时", value: GarminFormatter.mmss(seconds: durationSec), accentRole: .neutral),
                    ActivityMetricPair(
                        id: "reps",
                        label: totalReps != nil ? "总次数" : "热量",
                        value: totalReps.map { "\($0) 次" } ?? "\(calories) kcal",
                        accentRole: .tertiary
                    ),
                    ActivityMetricPair(id: "hr", label: "平均心率", value: avgHR > 0 ? "\(avgHR) bpm" : "--", accentRole: .hr),
                ]
            } else {
                metrics = [
                    ActivityMetricPair(id: "dur", label: "用时", value: GarminFormatter.mmss(seconds: durationSec), accentRole: .neutral),
                    ActivityMetricPair(
                        id: "cal",
                        label: distanceM > 100 ? "距离" : "热量",
                        value: distanceM > 100 ? GarminFormatter.distanceKm(distanceM) : "\(calories) kcal",
                        accentRole: .neutral
                    ),
                    ActivityMetricPair(id: "hr", label: "平均心率", value: avgHR > 0 ? "\(avgHR) bpm" : "--", accentRole: .hr),
                ]
            }

            let teLine: String? = if let aeroTE {
                String(format: "有氧 TE %.1f · 无氧 TE %.1f", aeroTE, anaTE ?? 0.0)
            } else {
                nil
            }

            items.append(
                ActivitySummaryItem(
                    id: id,
                    title: name,
                    subtitle: subtitle,
                    dateGroupTitle: groupTitle,
                    weekdayText: weekday,
                    startDateISO: isoDateString(startDate),
                    sportTypeKey: typeKey,
                    distanceMeters: distanceM,
                    durationSeconds: durationSec,
                    trainingLoadValue: GarminJSON.int(raw["activityTrainingLoad"]) ?? 0,
                    category: category,
                    detailKind: detailKind,
                    sfSymbolName: symbol,
                    iconAccent: accent,
                    hasPrimaryLeftAccent: index == 0 && isRun,
                    trailingNote: (!isRun && !isStrength) ? "详情" : nil,
                    trailingPrimaryValue: nil,
                    trailingSecondaryValue: nil,
                    metrics: metrics,
                    aerobicTEText: teLine,
                    hrPreviewSeries: [],
                    powerPreviewSeries: []
                )
            )
        }

        let weekly = WeeklyTrainingOverview(
            acwr: acwr,
            workoutCount: weekCount,
            totalDurationText: GarminFormatter.compactHoursMinutes(seconds: weekSeconds),
            sevenDayLoad: sevenDayLoad
        )
        return (items, weekly)
    }

    // MARK: - Running & Strength Detail Mappers

    nonisolated static func mapRunningDetail(
        activityID: String,
        fallbackItem: ActivitySummaryItem?,
        activityDict: [String: Any]?,
        chartDict: [String: Any]?,
        splitsDict: [String: Any]?,
        zonesAny: Any?,
        gearAny: Any?,
        weatherDict: [String: Any]? = nil
    ) -> RunningActivityDetail {
        let summary = GarminJSON.dict(activityDict?["summaryDTO"]) ?? activityDict ?? [:]
        let sportKey = (GarminJSON.string(GarminJSON.dict(activityDict?["activityTypeDTO"])?["typeKey"])
            ?? fallbackItem?.sportTypeKey
            ?? "running").lowercased()
        let rawTitle = GarminJSON.string(activityDict?["activityName"]) ?? fallbackItem?.title ?? "运动详情"
        let title = GarminFormatter.normalizedActivityTitle(rawTitle, sportTypeKey: sportKey)
        let isCycling = sportKey.contains("cycl") || sportKey.contains("bik")
        let isStairOrClimb = sportKey.contains("stair") || sportKey.contains("floor")

        let distM = GarminJSON.double(summary["distance"]) ?? fallbackItem?.distanceMeters ?? 0
        let rawMovingDur = GarminJSON.double(summary["movingDuration"]) ?? 0
        let rawTotalDur = GarminJSON.double(summary["duration"]) ?? Double(fallbackItem?.durationSeconds ?? 0)
        let movingSec = Int((rawMovingDur > 1.0 ? rawMovingDur : rawTotalDur).rounded())
        let avgSpeed = GarminJSON.double(summary["averageSpeed"]) ?? (movingSec > 0 ? distM / Double(movingSec) : 0)
        let avgHR = GarminJSON.int(summary["averageHR"]) ?? 0
        let maxHR = GarminJSON.int(summary["maxHR"]) ?? 0
        let avgPower = GarminJSON.int(summary["averagePower"]) ?? GarminJSON.int(summary["avgPower"])
        let calories = Int((GarminJSON.double(summary["calories"]) ?? 0).rounded())
        let eleGain = Int((GarminJSON.double(summary["elevationGain"]) ?? 0).rounded())
        let aeroTE = GarminJSON.double(summary["aerobicTrainingEffect"])
            ?? GarminJSON.double(summary["trainingEffect"])
            ?? GarminJSON.double(activityDict?["aerobicTrainingEffect"])
            ?? 0
        let anaTE = GarminJSON.double(summary["anaerobicTrainingEffect"])
            ?? GarminJSON.double(activityDict?["anaerobicTrainingEffect"])
            ?? 0
        let benefitLabel = chinesePrimaryBenefit(GarminJSON.string(summary["trainingEffectLabel"]))

        let streams = parseFullActivityStreamsAndRoute(chartDict: chartDict, activityDict: activityDict)
        let hrSeries = streams.hr
        let pwrOrSpeedSeries = streams.hasPower ? streams.power : streams.speedKmh
        let hasPowerChannel = streams.hasPower
        let totalSampleCount = streams.sampleCount
        let subtitle = fallbackItem?.subtitle ?? (totalSampleCount > 0 ? "\(GarminFormatter.groupedInteger(totalSampleCount)) 采样点" : "佳明中国遥测")

        let lapDTOs = (splitsDict?["lapDTOs"] as? [[String: Any]]) ?? []
        var fastestSpeed: Double = 0
        for lap in lapDTOs {
            let sp = GarminJSON.double(lap["averageSpeed"]) ?? 0
            if sp > fastestSpeed { fastestSpeed = sp }
        }
        var splits: [LapSplitItem] = []
        for (idx, lap) in lapDTOs.enumerated() {
            let lapNum = GarminJSON.int(lap["lapIndex"]) ?? (idx + 1)
            let sp = GarminJSON.double(lap["averageSpeed"]) ?? 0
            let hr = GarminJSON.int(lap["averageHR"]) ?? 0
            let pwr = GarminJSON.int(lap["averagePower"])
            splits.append(
                LapSplitItem(
                    id: lapNum,
                    lapIndex: lapNum,
                    paceText: isCycling ? String(format: "%.1f km/h", sp * 3.6) : GarminFormatter.shortPace(metersPerSecond: sp),
                    avgHR: hr,
                    avgPowerText: pwr.map { "\($0) W" } ?? "--",
                    isFastest: fastestSpeed > 0 && abs(sp - fastestSpeed) < 0.001
                )
            )
        }

        let zones = parseHRZones(zonesAny, includeZ5: true)
        let cadence = GarminJSON.double(summary["averageRunCadence"]).map { Int($0.rounded()) }
            ?? GarminJSON.double(summary["averageBikeCadence"]).map { Int($0.rounded()) }
        let strideCm = GarminJSON.double(summary["strideLength"])
        let gct = GarminJSON.double(summary["groundContactTime"]).map { Int($0.rounded()) }
        let vertOsc = GarminJSON.double(summary["verticalOscillation"])

        let cadenceText: String = if let cadence, let strideCm, strideCm > 0 {
            String(format: "%d spm · %.2f m", cadence, strideCm / 100.0)
        } else if let cadence {
            isCycling ? "\(cadence) rpm" : "\(cadence) spm"
        } else {
            "未记录步频"
        }

        let gctText: String = if let gct, let vertOsc, vertOsc > 0 {
            String(format: "%d ms · %.1f cm", gct, vertOsc)
        } else if eleGain > 0 {
            "累计爬升 \(eleGain) m"
        } else {
            "传感器未记录触地数据"
        }

        var linkedUUID: String?
        let gearText: String = {
            if let gears = gearAny as? [[String: Any]], let first = gears.first {
                linkedUUID = GarminJSON.string(first["uuid"])
                let brand = GarminJSON.string(first["gearMakeName"]) ?? ""
                let model = GarminJSON.string(first["customMakeModel"]) ?? GarminJSON.string(first["displayName"]) ?? "装备"
                let meters = GarminJSON.double(first["totalDistance"]) ?? 0
                let label = brand.isEmpty ? model : "\(brand) \(model)"
                if meters > 0 {
                    return String(format: "%@ · %.0f km", label, meters / 1000.0)
                }
                return label
            }
            return "点击绑定跑鞋/装备"
        }()

        let minHR = hrSeries.min().map { Int($0.rounded()) } ?? avgHR
        let peakHR = hrSeries.max().map { Int($0.rounded()) } ?? max(avgHR, maxHR)
        let hrLegend = minHR > 0 ? "● 心率 (\(minHR)–\(peakHR) bpm)" : "● 心率"
        let pwrLegend: String = if hasPowerChannel, let minP = pwrOrSpeedSeries.min(), let maxP = pwrOrSpeedSeries.max() {
            "● 腕部功率 (\(Int(minP.rounded()))–\(Int(maxP.rounded())) W)"
        } else {
            "● 速度曲线 (km/h)"
        }

        let headerBadge = !splits.isEmpty ? "\(splits.count) 圈" : GarminFormatter.mmss(seconds: movingSec)
        let chartHeaderRight: String = if let avgPower, avgHR > 0 {
            "\(avgHR) bpm · \(avgPower) W"
        } else if avgHR > 0 {
            "\(avgHR) bpm"
        } else {
            GarminFormatter.pacePerKm(metersPerSecond: avgSpeed)
        }

        let primLabel = isStairOrClimb && distM < 50 ? "总消耗" : "总距离"
        let primVal = isStairOrClimb && distM < 50 ? "\(calories) kcal" : GarminFormatter.distanceKm(distM)
        let thirdLabel = isCycling ? "平均时速" : (distM > 100 ? "平均配速" : "峰值心率")
        let thirdVal = isCycling
            ? String(format: "%.1f km/h", avgSpeed * 3.6)
            : (distM > 100 ? GarminFormatter.pacePerKm(metersPerSecond: avgSpeed) : (peakHR > 0 ? "\(peakHR) bpm" : "--"))

        return RunningActivityDetail(
            activityID: activityID,
            title: title,
            subtitle: subtitle,
            sportTypeKey: sportKey,
            badgeText: headerBadge,
            primaryMetricLabel: primLabel,
            distanceText: primVal,
            movingDurationText: GarminFormatter.mmss(seconds: movingSec),
            thirdMetricLabel: thirdLabel,
            avgPaceText: thirdVal,
            primaryBenefitText: benefitLabel,
            aerobicTEScore: aeroTE,
            anaerobicTEScore: anaTE,
            caloriesText: calories > 0 ? "\(calories) kcal" : "--",
            elevationGainText: "\(eleGain) m",
            maxHRText: peakHR > 0 ? "\(peakHR) bpm" : "--",
            chartSummaryText: chartHeaderRight,
            hrRangeLegend: hrLegend,
            powerRangeLegend: pwrLegend,
            hrSeries: downsample(hrSeries, targetCount: 64),
            powerSeries: downsample(pwrOrSpeedSeries, targetCount: 64),
            paceSpeedSeries: downsample(streams.speedKmh, targetCount: 64),
            elevationSeries: downsample(streams.elevation, targetCount: 64),
            cadenceSeries: downsample(streams.cadence, targetCount: 64),
            gctSeries: downsample(streams.gct, targetCount: 64),
            xAxisLabels: makeElapsedAxisLabels(totalSeconds: movingSec),
            routePoints: streams.route,
            kmMarkers: streams.kmMarkers,
            weather: parseActivityWeather(weatherDict),
            hrZones: zones,
            linkedGearUUID: linkedUUID,
            gearSummaryText: gearText,
            cadenceStrideText: cadenceText,
            groundContactOscillationText: gctText,
            totalLapsText: "共 \(splits.count) 圈",
            splits: splits
        )
    }

    nonisolated static func mapStrengthDetail(
        activityID: String,
        fallbackItem: ActivitySummaryItem?,
        activityDict: [String: Any]?,
        setsDict: [String: Any]?,
        rawSetsData: Data? = nil,
        zonesAny: Any?
    ) -> StrengthActivityDetail {
        let summary = GarminJSON.dict(activityDict?["summaryDTO"]) ?? activityDict ?? [:]
        let title = GarminJSON.string(activityDict?["activityName"]) ?? fallbackItem?.title ?? "力量训练"
        let durationSec = Int((GarminJSON.double(summary["duration"]) ?? 0).rounded())
        let avgHR = GarminJSON.int(summary["averageHR"]) ?? 0
        let calories = Int((GarminJSON.double(summary["calories"]) ?? 0).rounded())
        let aeroTE = GarminJSON.double(summary["aerobicTrainingEffect"]) ?? 0
        let benefit = chinesePrimaryBenefit(GarminJSON.string(summary["trainingEffectLabel"]))

        let rawSets = (setsDict?["exerciseSets"] as? [[String: Any]]) ?? []
        var parsedSets: [StrengthExerciseSetItem] = []
        var muscleInputs: [(token: String, reps: Int)] = []
        var activeCount = 0
        var totalReps = 0
        var workSecTotal = 0
        var totalVolumeKg = 0.0
        var anyNonZeroWeight = false

        for idx in rawSets.indices {
            let item = rawSets[idx]
            let setType = (GarminJSON.string(item["setType"]) ?? "").uppercased()
            guard setType == "ACTIVE" else { continue }
            activeCount += 1

            let reps = GarminJSON.int(item["repetitionCount"]) ?? 0
            totalReps += reps
            let workSec = Int((GarminJSON.double(item["duration"]) ?? 0).rounded())
            workSecTotal += workSec

            var restSec = 0
            if idx + 1 < rawSets.count {
                let next = rawSets[idx + 1]
                if (GarminJSON.string(next["setType"]) ?? "").uppercased() == "REST" {
                    restSec = Int((GarminJSON.double(next["duration"]) ?? 0).rounded())
                }
            }

            let rawWeightGrams = GarminJSON.double(item["weight"]) ?? 0
            let weightKg = rawWeightGrams > 0 ? rawWeightGrams / 1000.0 : 0
            if weightKg > 0.1 {
                anyNonZeroWeight = true
                totalVolumeKg += weightKg * Double(max(1, reps))
            }

            let exList = (item["exercises"] as? [[String: Any]]) ?? []
            let topEx = exList.first
            let rawCatOpt = GarminJSON.string(topEx?["category"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawNameOpt = GarminJSON.string(topEx?["name"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawCat = (rawCatOpt?.isEmpty == false ? rawCatOpt : nil) ?? "UNKNOWN"
            let exName = GarminFormatter.chineseExerciseName(
                category: rawCatOpt,
                exerciseName: rawNameOpt
            )
            let muscleToken = [rawCat, rawNameOpt ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            muscleInputs.append((token: muscleToken, reps: reps))

            let probText: String? = if let prob = GarminJSON.double(topEx?["probability"]), prob > 0 {
                "\(Int(prob.rounded()))%"
            } else {
                nil
            }

            let weightLabel = weightKg > 0.1 ? String(format: "负重 %.1f kg", weightKg) : "负重 0 kg"
            let restLabel = restSec > 0 ? " · 休息 \(restSec)s" : ""
            parsedSets.append(
                StrengthExerciseSetItem(
                    id: activeCount,
                    rawArrayIndex: idx,
                    setNumberText: String(format: "#%02d", activeCount),
                    rawCategory: rawCat,
                    exerciseName: exName,
                    confidenceText: probText,
                    weightKg: weightKg,
                    repsCount: reps,
                    workSeconds: workSec,
                    restSeconds: restSec,
                    detailLineText: "做功 \(workSec)s\(restLabel) · \(weightLabel)",
                    repsText: "\(reps) 次",
                    isHighlighted: activeCount == 1
                )
            )
        }

        let preservedData: Data? = if let rawSetsData {
            rawSetsData
        } else if let setsDict {
            try? JSONSerialization.data(withJSONObject: setsDict)
        } else {
            nil
        }

        let activations = MuscleMapMapper.computeActivations(from: muscleInputs)
        let zones = parseHRZones(zonesAny, includeZ5: false)
        let formattedVolume = totalVolumeKg > 0
            ? "\(GarminFormatter.groupedInteger(Int(totalVolumeKg.rounded()))) kg"
            : "自重训练"
        let strengthSummaryLine: String = if aeroTE >= 0.5 {
            String(format: "有氧 TE %.1f · %d kcal", aeroTE, calories)
        } else if calories > 0 {
            "抗阻消耗 \(calories) kcal · 容量 \(formattedVolume)"
        } else {
            "总容量 \(formattedVolume)"
        }
        let strengthBenefit = aeroTE >= 2.0 ? benefit : "肌力与抗阻容量"
        return StrengthActivityDetail(
            activityID: activityID,
            title: title,
            subtitle: fallbackItem?.subtitle ?? "\(activeCount) 组动作识别",
            durationBadgeText: GarminFormatter.mmss(seconds: durationSec),
            activeSetsText: "\(activeCount) 组",
            totalRepsText: "\(totalReps) 次",
            totalVolumeText: formattedVolume,
            avgHRText: avgHR > 0 ? "\(avgHR) bpm" : "--",
            teAndCaloriesText: strengthSummaryLine,
            primaryBenefitText: strengthBenefit,
            weightStatusNote: anyNonZeroWeight ? "点击任意组可修改器械负重与次数并同步佳明" : "表端未填重量 · 点击任意组可直接补录器械重量",
            workDurationText: "做功 \(GarminFormatter.mmss(seconds: workSecTotal))",
            muscleActivations: activations,
            sets: parsedSets,
            hrZones: zones,
            rawSetsJSONData: preservedData
        )
    }

    nonisolated private static func parseActivityChartMetrics(
        _ chartDict: [String: Any]?
    ) -> (hr: [Double], secondary: [Double], hasPower: Bool, count: Int) {
        guard let descriptors = chartDict?["metricDescriptors"] as? [[String: Any]],
              let rows = chartDict?["activityDetailMetrics"] as? [[String: Any]]
        else {
            return ([], [], false, 0)
        }

        var hrIdx: Int?
        var powerIdx: Int?
        var speedIdx: Int?
        for desc in descriptors {
            let key = (GarminJSON.string(desc["key"]) ?? "").lowercased()
            let idx = GarminJSON.int(desc["metricsIndex"])
            if key == "directheartrate" { hrIdx = idx }
            if key == "directpower" { powerIdx = idx }
            if key == "directspeed" { speedIdx = idx }
        }

        let secIdx = powerIdx ?? speedIdx
        var hrVals: [Double] = []
        var secVals: [Double] = []
        for row in rows {
            guard let metrics = row["metrics"] as? [Any] else { continue }
            if let hrIdx, hrIdx < metrics.count, let v = GarminJSON.double(metrics[hrIdx]), v > 30 {
                hrVals.append(v)
            }
            if let secIdx, secIdx < metrics.count, let v = GarminJSON.double(metrics[secIdx]), v > 0 {
                secVals.append(v)
            }
        }
        return (hrVals, secVals, powerIdx != nil, rows.count)
    }

    nonisolated private static func parseHRZones(_ zonesAny: Any?, includeZ5: Bool) -> [HeartRateZoneBucket] {
        let arr = (zonesAny as? [[String: Any]]) ?? []
        var secByZone: [Int: Int] = [:]
        for item in arr {
            if let z = GarminJSON.int(item["zoneNumber"]),
               let secs = GarminJSON.double(item["secsInZone"]).map({ Int($0.rounded()) })
            {
                secByZone[z] = secs
            }
        }
        let total = max(1, secByZone.values.reduce(0, +))
        let targetZones = includeZ5 ? [5, 4, 3, 2] : [4, 3, 2, 1]
        return targetZones.map { z in
            let s = secByZone[z] ?? 0
            let role: MetricAccentRole = switch z {
            case 5: .hr
            case 4: .tertiary
            case 3: .secondary
            case 2: .primary
            default: .neutral
            }
            return HeartRateZoneBucket(
                id: "z\(z)",
                zoneLabel: "Z\(z)",
                seconds: s,
                fraction: Double(s) / Double(total),
                accentRole: role
            )
        }
    }

    // MARK: - Networking & Date Chunking Helpers

    private static func getJSONObject(path: String, gateway: String, token: String) async throws -> [String: Any] {
        let data = try await getRawData(path: path, gateway: gateway, token: token)
        let any = try JSONSerialization.jsonObject(with: data)
        guard let dict = any as? [String: Any] else {
            throw GarminCNError.invalidResponse(200, "JSON 结构非对象")
        }
        return dict
    }

    nonisolated private static func decodeJSONAny(_ data: Data?) -> Any? {
        guard let data else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    nonisolated private static func decodeJSONDict(_ data: Data?) -> [String: Any]? {
        decodeJSONAny(data) as? [String: Any]
    }

    nonisolated private static func getDataOptional(path: String, gateway: String, token: String) async -> Data? {
        try? await getRawData(path: path, gateway: gateway, token: token)
    }

    nonisolated private static func getRawData(path: String, gateway: String, token: String) async throws -> Data {
        guard let url = URL(string: gateway + path) else {
            throw GarminCNError.invalidResponse(0, "无效 URL: \(path)")
        }
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 20
        )
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(diBackendHost(forGateway: gateway), forHTTPHeaderField: "DI-Backend")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw GarminCNError.sessionExpired
        }
        guard (200..<300).contains(status) else {
            let preview = String(data: data, encoding: .utf8) ?? ""
            throw GarminCNError.invalidResponse(status, String(preview.prefix(120)))
        }
        return data
    }

    nonisolated static func makeDateChunks(
        days: Int,
        referenceDate: Date,
        maxSpanDays: Int = 28
    ) -> [(start: String, end: String)] {
        let cal = Calendar(identifier: .gregorian)
        let totalDays = max(1, days)
        let startD = cal.date(byAdding: .day, value: -(totalDays - 1), to: referenceDate) ?? referenceDate
        return makeDateChunks(startDate: startD, endDate: referenceDate, maxSpanDays: maxSpanDays)
    }

    nonisolated static func makeDateChunks(
        startDate: Date,
        endDate: Date,
        maxSpanDays: Int = 28
    ) -> [(start: String, end: String)] {
        let cal = Calendar(identifier: .gregorian)
        let start = cal.startOfDay(for: min(startDate, endDate))
        let end = cal.startOfDay(for: max(startDate, endDate))
        let totalDays = max(1, (cal.dateComponents([.day], from: start, to: end).day ?? 0) + 1)

        var chunks: [(String, String)] = []
        var offsetEnd = 0
        while offsetEnd < totalDays {
            let offsetStart = min(totalDays - 1, offsetEnd + maxSpanDays - 1)
            let endD = cal.date(byAdding: .day, value: -offsetEnd, to: end) ?? end
            let startD = cal.date(byAdding: .day, value: -offsetStart, to: end) ?? start
            chunks.append((isoDateString(startD), isoDateString(endD)))
            offsetEnd = offsetStart + 1
        }
        return chunks.reversed()
    }

    nonisolated static func makeSampledDates(
        days: Int,
        maxSamples: Int,
        referenceDate: Date
    ) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        let total = max(1, days)
        let startD = cal.date(byAdding: .day, value: -(total - 1), to: referenceDate) ?? referenceDate
        return makeSampledDates(startDate: startD, endDate: referenceDate, maxSamples: maxSamples)
    }

    nonisolated static func makeSampledDates(
        startDate: Date,
        endDate: Date,
        maxSamples: Int
    ) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        let start = cal.startOfDay(for: min(startDate, endDate))
        let end = cal.startOfDay(for: max(startDate, endDate))
        let total = max(1, (cal.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
        if total <= maxSamples {
            return (0..<total).reversed().map { off in
                isoDateString(cal.date(byAdding: .day, value: -off, to: end) ?? end)
            }
        }
        let count = max(2, maxSamples)
        let step = Double(total - 1) / Double(count - 1)
        var set: [String] = []
        for idx in 0..<count {
            let off = Int((Double(count - 1 - idx) * step).rounded())
            let str = isoDateString(cal.date(byAdding: .day, value: -off, to: end) ?? end)
            if set.last != str {
                set.append(str)
            }
        }
        return set
    }

    /// Detects whether Garmin's `heartRateValues` ends with trailing `null`/`<=0` off-wrist buckets after the last valid reading.
    nonisolated static func detectTrailingOffWrist(
        raw: Any?,
        lastValidTS: Double?
    ) -> (isOffWrist: Bool, newestRawTS: Double?) {
        guard let rows = raw as? [[Any]], !rows.isEmpty else {
            return (false, nil)
        }
        var maxTS: Double?
        for row in rows where !row.isEmpty {
            if let ts = GarminJSON.double(row[0]), ts > 100_000_000 {
                if ts > (maxTS ?? 0) {
                    maxTS = ts
                }
            }
        }
        guard let newest = maxTS, let validTS = lastValidTS else {
            return (false, maxTS)
        }
        // At least 3+ minutes of trailing null buckets newer than the last valid heart rate sample => watch is off-wrist
        return (newest >= validTS + 180_000, newest)
    }

    nonisolated private static func extractTimedSeries(
        _ raw: Any?,
        valueIndex: Int,
        minValid: Double = 0
    ) -> [(ts: Double, val: Double)] {
        guard let rows = raw as? [[Any]] else { return [] }
        var pairs: [(ts: Double, val: Double)] = []
        pairs.reserveCapacity(rows.count)
        for row in rows where row.count > valueIndex {
            if let ts = GarminJSON.double(row[0]),
               ts > 100_000_000,
               let v = GarminJSON.double(row[valueIndex]),
               v >= minValid
            {
                pairs.append((ts, v))
            }
        }
        return pairs.sorted { $0.ts < $1.ts }
    }

    /// Parses Body Battery time-series from BOTH Garmin formats:
    /// - 2-element `[timestampMs, level]` (`/wellness-service/wellness/bodyBattery/reports/daily`)
    /// - 4-element `[timestampMs, "MEASURED"|"SLEEP", level, version]` (`/wellness-service/wellness/dailyStress/{date}`)
    nonisolated static func extractBodyBatteryTimedSamples(_ raw: Any?) -> [(ts: Double, value: Int)] {
        guard let rows = raw as? [[Any]] else { return [] }
        var out: [(ts: Double, value: Int)] = []
        out.reserveCapacity(rows.count)
        for row in rows where row.count >= 2 {
            guard let ts = GarminJSON.double(row[0]), ts > 100_000_000 else { continue }
            let level: Int? = if row.count >= 3, row[1] is String {
                GarminJSON.int(row[2])
            } else if !(row[1] is String), let v1 = GarminJSON.int(row[1]), (1...100).contains(v1) {
                v1
            } else if row.count >= 3 {
                GarminJSON.int(row[2])
            } else {
                nil
            }
            if let level, (1...100).contains(level) {
                out.append((ts, level))
            }
        }
        return out.sorted { $0.ts < $1.ts }
    }

    nonisolated private static func formatEpochMillisLocalHHMM(_ ms: Double) -> String? {
        guard ms > 100_000_000 else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: Date(timeIntervalSince1970: ms / 1000.0))
    }

    nonisolated private static func parseGarminTimestampMillis(_ raw: Any?, assumeGMT: Bool) -> Double? {
        if let num = GarminJSON.double(raw), num > 100_000_000_000 {
            return num
        }
        guard let str = GarminJSON.string(raw), str.count >= 16 else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = assumeGMT ? TimeZone(secondsFromGMT: 0) : .current
        for pattern in ["yyyy-MM-dd'T'HH:mm:ss.S", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
            fmt.dateFormat = pattern
            if let d = fmt.date(from: str) {
                return d.timeIntervalSince1970 * 1000.0
            }
        }
        return nil
    }

    nonisolated private static func extractTupleSeries(_ raw: Any?, valueIndex: Int, minValid: Double = 0) -> [Double] {
        guard let rows = raw as? [[Any]] else { return [] }
        var values: [Double] = []
        values.reserveCapacity(rows.count)
        for row in rows where row.count > valueIndex {
            if let v = GarminJSON.double(row[valueIndex]), v >= minValid {
                values.append(v)
            }
        }
        return values
    }

    nonisolated private static func extractRecentWindowTupleSeries(
        _ raw: Any?,
        windowMilliseconds: Double,
        minValid: Double
    ) -> [Double] {
        guard let rows = raw as? [[Any]] else { return [] }
        var pairs: [(ts: Double, val: Double)] = []
        for row in rows where row.count >= 2 {
            if let ts = GarminJSON.double(row[0]),
               let val = GarminJSON.double(row[1]),
               val >= minValid
            {
                pairs.append((ts, val))
            }
        }
        guard let latestTS = pairs.last?.ts else { return [] }
        let cutoff = latestTS - windowMilliseconds
        return pairs.filter { $0.ts >= cutoff }.map(\.val)
    }

    nonisolated static func downsample(_ values: [Double], targetCount: Int) -> [Double] {
        guard values.count > targetCount, targetCount >= 2 else { return values }
        var result: [Double] = []
        result.reserveCapacity(targetCount)
        let step = Double(values.count - 1) / Double(targetCount - 1)
        for i in 0..<targetCount {
            let idx = min(values.count - 1, Int((Double(i) * step).rounded()))
            result.append(values[idx])
        }
        return result
    }

    nonisolated private static func formatMillisClock(_ rawMillis: Any?) -> String? {
        guard let ms = GarminJSON.double(rawMillis), ms > 100_000_000 else { return nil }
        // `sleepStartTimestampLocal` in Garmin Connect represents local wall-clock epoch ms (UTC-formatted)
        let date = Date(timeIntervalSince1970: ms / 1000.0)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    nonisolated static func extractTupleTimeLabels(
        _ raw: Any?,
        valueIndex: Int = 1,
        minValid: Double = 0,
        targetCount: Int = 5
    ) -> [String] {
        guard let rows = raw as? [[Any]] else {
            return ["00:00", "06:00", "12:00", "18:00", "24:00"]
        }
        var timestamps: [Double] = []
        for row in rows where row.count > valueIndex {
            if let ts = GarminJSON.double(row[0]),
               ts > 100_000_000,
               let v = GarminJSON.double(row[valueIndex]),
               v >= minValid
            {
                timestamps.append(ts)
            }
        }
        guard let firstTS = timestamps.first,
              let lastTS = timestamps.last,
              lastTS >= firstTS
        else {
            return ["00:00", "06:00", "12:00", "18:00", "24:00"]
        }

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current
        fmt.dateFormat = "HH:mm"

        if lastTS - firstTS < 60_000 {
            return [fmt.string(from: Date(timeIntervalSince1970: firstTS / 1000.0))]
        }
        let count = max(2, targetCount)
        return (0..<count).map { idx in
            let frac = Double(idx) / Double(count - 1)
            let ms = firstTS + (lastTS - firstTS) * frac
            return fmt.string(from: Date(timeIntervalSince1970: ms / 1000.0))
        }
    }

    nonisolated static func makeElapsedAxisLabels(totalSeconds: Int, targetCount: Int = 5) -> [String] {
        guard totalSeconds > 0 else {
            return ["00:00", "15:00", "30:00", "45:00", "60:00"]
        }
        let count = max(2, targetCount)
        return (0..<count).map { idx in
            let sec = Int((Double(totalSeconds) * Double(idx) / Double(count - 1)).rounded())
            return GarminFormatter.mmss(seconds: sec)
        }
    }

    private static func trendDateLabel(fromISO iso: String, range: MetricTimeRange) -> String {
        let parts = iso.prefix(10).split(separator: "-")
        if parts.count == 3 {
            if range.dayCount >= 180 {
                let yy = parts[0].suffix(2)
                return "\(yy)/\(parts[1])/\(parts[2])"
            }
            return "\(parts[1])/\(parts[2])"
        }
        return String(iso.prefix(10))
    }

    nonisolated private static func shortMonthDay(fromISO iso: String) -> String {
        let parts = iso.prefix(10).split(separator: "-")
        if parts.count == 3 {
            return "\(parts[1])/\(parts[2])"
        }
        return String(iso.prefix(10))
    }

    nonisolated private static func chineseMonthDay(fromISO iso: String) -> String {
        let parts = iso.prefix(10).split(separator: "-")
        if parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) {
            return "\(m)月\(d)日"
        }
        return String(iso.prefix(10))
    }

    nonisolated private static func isoDateString(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    nonisolated private static func chineseDateLabels(_ date: Date) -> (String, String) {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "M月d日 EEE"
        let full = fmt.string(from: date).replacingOccurrences(of: "星期", with: "周")
        fmt.dateFormat = "M月d日"
        return (full, fmt.string(from: date))
    }

    nonisolated private static func parseGarminActivityDate(_ raw: [String: Any]) -> Date? {
        guard let local = GarminJSON.string(raw["startTimeLocal"]) else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = fmt.date(from: local) { return d }
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.S"
        return fmt.date(from: local)
    }

    nonisolated private static func formatHHMM(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    nonisolated private static func activityGroupLabels(date: Date, referenceDate: Date) -> (String, String) {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "M月d日"
        let md = fmt.string(from: date)
        fmt.dateFormat = "EEE"
        let weekday = fmt.string(from: date).replacingOccurrences(of: "星期", with: "周")

        if cal.isDate(date, inSameDayAs: referenceDate) {
            return ("今天 · \(md)", weekday)
        }
        if let yest = cal.date(byAdding: .day, value: -1, to: referenceDate),
           cal.isDate(date, inSameDayAs: yest)
        {
            return ("昨天 · \(md)", weekday)
        }
        return (md, weekday)
    }
}

// MARK: - Type-Coercing JSON Value Helper

nonisolated enum GarminJSON {
    static func string(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    static func int(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d.rounded()) }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String, let d = Double(s) { return Int(d.rounded()) }
        return nil
    }

    static func dict(_ value: Any?) -> [String: Any]? {
        value as? [String: Any]
    }
}
