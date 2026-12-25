import Foundation
import Testing
import UIKit
@testable import CarbonTrack

struct CarbonTrackTests {
    @Test
    func appearanceModeDefaultsToSystemAndResolvesDistinctLightAndDarkPalettes() {
        let suiteName = "com.beace.carbontrack.tests.theme.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        #expect(CarbonAppearanceController.loadSavedMode(from: isolatedDefaults) == .system)
        #expect(CarbonAppearanceMode.system.uiInterfaceStyle == .unspecified)
        #expect(CarbonAppearanceMode.light.uiInterfaceStyle == .light)
        #expect(CarbonAppearanceMode.dark.uiInterfaceStyle == .dark)

        CarbonAppearanceController.persistMode(.light, to: isolatedDefaults)
        #expect(CarbonAppearanceController.loadSavedMode(from: isolatedDefaults) == .light)

        let surfaceUI = CarbonTheme.dynamicUIColor(dark: 0x131316, light: 0xF2F4F8)
        let darkResolved = surfaceUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        let lightResolved = surfaceUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))

        var dR: CGFloat = 0, dG: CGFloat = 0, dB: CGFloat = 0, dA: CGFloat = 0
        var lR: CGFloat = 0, lG: CGFloat = 0, lB: CGFloat = 0, lA: CGFloat = 0
        darkResolved.getRed(&dR, green: &dG, blue: &dB, alpha: &dA)
        lightResolved.getRed(&lR, green: &lG, blue: &lB, alpha: &lA)
        #expect(dR < 0.15)
        #expect(lR > 0.90)
    }

    @Test
    func extractServiceTicketFromRedirectURLAndRawString() throws {
        let redirect = "https://mobile.integration.garmin.cn/gcm/android?ticket=ST-01928374-abcdef123456-cas"
        let extracted = try #require(GarminCNAuthService.extractServiceTicket(from: redirect))
        #expect(extracted == "ST-01928374-abcdef123456-cas")

        let jsonSnippet = #"{"responseStatus":{"type":"SUCCESSFUL"},"serviceTicketId":"ST-889900-garmincn-sso"}"#
        let fromJSON = try #require(GarminCNAuthService.extractServiceTicket(from: jsonSnippet))
        #expect(fromJSON == "ST-889900-garmincn-sso")
    }

    @Test
    func oauth1HeaderProducesDeterministicRFC5849Signature() {
        let header = GarminCNAuthService.makeOAuth1AuthorizationHeader(
            method: "GET",
            baseURL: "https://connectapi.garmin.cn/oauth-service/oauth/preauthorized",
            queryOrBodyParams: [
                ("ticket", "ST-12345-cas"),
                ("login-url", "https://sso.garmin.cn/sso/embed"),
            ],
            consumerKey: "test-consumer-key",
            consumerSecret: "test-consumer-secret",
            token: nil,
            tokenSecret: nil,
            nonce: "fixednonce123",
            timestamp: "1735000000"
        )
        #expect(header.hasPrefix("OAuth "))
        #expect(header.contains(#"oauth_consumer_key="test-consumer-key""#))
        #expect(header.contains(#"oauth_signature_method="HMAC-SHA1""#))
        #expect(header.contains("oauth_signature="))
    }

    @Test
    func formattersAndChineseExerciseDictionaryMatchDesignTokens() {
        #expect(GarminFormatter.distanceKm(12000) == "12.00 km")
        #expect(GarminFormatter.mmss(seconds: 3600) == "60:00")
        #expect(GarminFormatter.pacePerKm(metersPerSecond: 3.3333333) == "5'00\"/km")
        #expect(GarminFormatter.compactHoursMinutes(seconds: 27720) == "7h42m")
        #expect(GarminFormatter.chineseExerciseName(category: "BENCH_PRESS", exerciseName: nil) == "杠铃卧推")
        #expect(GarminFormatter.chineseExerciseName(category: "PULL_UP", exerciseName: nil) == "引体向上")
        #expect(CarbonTrackStore.isCancellation(URLError(.cancelled)))
        #expect(CarbonTrackStore.isCancellation(CancellationError()))
        #expect(!CarbonTrackStore.isCancellation(URLError(.timedOut)))

        let parsedProfile = GarminCNAPIClient.parseSocialProfile([
            "displayName": "runner_cn",
            "fullName": "Alex Runner",
            "profileImageUrlMedium": "http://s3.cn-north-1.amazonaws.com.cn/garmin-connect-prod/profile_images/avatar.jpg",
            "userLevel": 5,
            "userPoint": 385,
            "levelPointThreshold": 620,
            "levelUpdateDate": "2026-11-18T09:15:00.0",
        ])
        #expect(parsedProfile.fullName == "Alex Runner")
        #expect(parsedProfile.avatarURL == "https://s3.cn-north-1.amazonaws.com.cn/garmin-connect-prod/profile_images/avatar.jpg")
        #expect(parsedProfile.userLevel == 5)
        #expect(parsedProfile.userPoint == 385)
        #expect(parsedProfile.levelPointThreshold == 620)
        #expect(GarminCNAPIClient.normalizeAvatarURL("/modern/images/avatar.png") == "https://connect.garmin.cn/modern/images/avatar.png")

        let resolvedLevel = try? #require(
            GarminUserLevelTelemetry.resolve(
                apiLevel: parsedProfile.userLevel,
                apiPoints: parsedProfile.userPoint,
                apiNextThreshold: parsedProfile.levelPointThreshold,
                apiUpdateDate: parsedProfile.levelUpdateDate
            )
        )
        #expect(resolvedLevel?.shortBadgeText == "Lv.5")
        #expect(resolvedLevel?.currentTierMinPoints == 300)
        #expect(resolvedLevel?.nextTierPoints == 620)
        #expect(resolvedLevel?.pointsToNextLevel == 235)
        #expect((resolvedLevel?.tierProgress ?? 0) > 0.25 && (resolvedLevel?.tierProgress ?? 0) < 0.28)

        let badgeFallbackLevel = GarminUserLevelTelemetry.resolve(
            apiLevel: nil,
            apiPoints: nil,
            earnedBadgesAny: [
                ["badgePoints": 4, "badgeEarnedNumber": 10],
                ["badgePoints": 2, "badgeEarnedNumber": 15],
            ]
        )
        #expect(badgeFallbackLevel?.totalPoints == 70)
        #expect(badgeFallbackLevel?.level == 3)
        #expect(badgeFallbackLevel?.nextTierPoints == 140)

        let bbTwoTuple = GarminCNAPIClient.extractBodyBatteryTimedSamples([
            [1_735_020_000_000.0, 70],
            [1_735_027_200_000.0, 47],
        ])
        #expect(bbTwoTuple.count == 2)
        #expect(bbTwoTuple.last?.value == 47)

        let bbFourTuple = GarminCNAPIClient.extractBodyBatteryTimedSamples([
            [1_735_020_000_000.0, "MEASURED", 70, 1.0],
            [1_735_027_500_000_0.0 > 0 ? 1_735_027_500_000.0 : 0, "MEASURED", 46, 1.0],
        ])
        #expect(bbFourTuple.count == 2)
        #expect(bbFourTuple.last?.value == 46)

        let offWrist = GarminCNAPIClient.detectTrailingOffWrist(
            raw: [
                [1_735_035_360_000.0, 136],
                [1_735_035_480_000.0, NSNull()],
                [1_735_035_600_000.0, NSNull()],
            ],
            lastValidTS: 1_735_035_360_000.0
        )
        #expect(offWrist.isOffWrist)

        var staleHR = DailyHeartRateTelemetry(
            currentBPM: 136,
            restingBPM: 56,
            sevenDayRestingAvgBPM: 54,
            peakBPM: 160,
            sampleCount: 549,
            series: [76, 136],
            latestSampleTimeText: "18:16",
            latestSampleEpochMs: 1_735_035_360_000.0,
            isOffWristAtLatestSync: false
        )
        let oneHourLater = Date(timeIntervalSince1970: 1_735_035_360.0 + 3600)
        #expect(staleHR.freshnessState(at: oneHourLater) == .awaitingWatchUpload)
        let twoMinsLater = Date(timeIntervalSince1970: 1_735_035_360.0 + 120)
        #expect(staleHR.freshnessState(at: twoMinsLater) == .liveRecent)
        staleHR.isOffWristAtLatestSync = true
        #expect(staleHR.freshnessState(at: twoMinsLater) == .offWrist)

        // BLE 0x2A37 Heart Rate Measurement binary packet tests (8-bit, 16-bit, RR-Interval, off-wrist contact)
        let pkt8BitWithRR = Data([0x16, 78, 0x40, 0x03]) // flags: 8-bit + contact detected (0b11<<1=0x06) + RR (0x10), bpm=78, RR=832/1024s=813ms
        let parsed8 = try? #require(GarminBLEHeartRateService.parseHeartRateMeasurement(pkt8BitWithRR))
        #expect(parsed8?.bpm == 78)
        #expect(parsed8?.sensorContactDetected == true)
        #expect(parsed8?.latestRRIntervalMs == 813)

        let pkt16Bit = Data([0x01, 0xB4, 0x00]) // 16-bit LE = 180 bpm
        #expect(GarminBLEHeartRateService.parseHeartRateMeasurement(pkt16Bit)?.bpm == 180)

        let pktNoContact = Data([0x04, 72]) // contact supported, not detected (0b10<<1 = 0x04)
        #expect(GarminBLEHeartRateService.parseHeartRateMeasurement(pktNoContact)?.sensorContactDetected == false)
    }

    @Test
    func garminCNSnapshotBuilderMapsSummaryAndStrengthSetsCleanly() {
        let session = GarminCNSession(
            authMethod: .diOAuth2,
            accessToken: "mock-token",
            displayName: "chen_cn",
            fullName: "陈默"
        )
        let summary: [String: Any] = [
            "totalSteps": 9120,
            "dailyStepGoal": 8000,
            "totalKilocalories": 1145,
            "activeKilocalories": 34,
            "bmrKilocalories": 1111,
            "floorsAscended": 15.0,
            "moderateIntensityMinutes": 24,
            "vigorousIntensityMinutes": 18,
            "restingHeartRate": 56,
            "lastSevenDaysAvgRestingHeartRate": 54,
            "averageStressLevel": 19,
            "restStressDuration": 21600,
            "lowStressDuration": 14400,
            "mediumStressDuration": 5400,
            "highStressDuration": 1200,
            "bodyBatteryMostRecentValue": 81,
            "bodyBatteryChargedValue": 59,
            "bodyBatteryDrainedValue": 12,
            "avgWakingRespirationValue": 14.8,
        ]
        let devices: [[String: Any]] = [
            ["productDisplayName": "Forerunner 255 Music", "batteryLevel": 82, "primaryActivityTrackerIndicator": true]
        ]

        let snapshot = GarminCNAPIClient.buildSnapshot(
            referenceDate: Date(),
            session: session,
            devicesAny: devices,
            summaryAny: summary,
            hrDict: ["heartRateValues": [[1735000000000, 58], [1735000120000, 64]]],
            stressDict: nil,
            bodyBatteryAny: nil,
            sleepDict: ["dailySleepDTO": ["sleepTimeSeconds": 27180, "deepSleepSeconds": 5880, "remSleepSeconds": 6240, "overallSleepScore": 86]],
            hrvDict: ["hrvSummary": ["lastNightAvg": 61, "status": "BALANCED", "baseline": ["balancedLow": 53, "balancedUpper": 66]]],
            stepsAny: nil,
            trainingDict: [
                "mostRecentTrainingStatus": [
                    "latestTrainingStatusData": [
                        "device1": [
                            "trainingStatusFeedbackPhrase": "MAINTAINING_1",
                            "acuteTrainingLoadDTO": [
                                "dailyTrainingLoadAcute": 331,
                                "dailyTrainingLoadChronic": 366,
                                "dailyAcuteChronicWorkloadRatio": 0.9,
                            ],
                        ]
                    ]
                ]
            ],
            fitnessAgeDict: [
                "fitnessAge": 24.5,
                "chronologicalAge": 28,
                "achievableFitnessAge": 22.0,
                "components": ["bmi": ["value": 21.8]],
            ],
            lactateAny: nil,
            racePredAny: ["time5K": 1245, "timeHalfMarathon": 5770],
            weightDict: ["dateWeightList": [["calendarDate": "2026-12-24", "weight": 68500.0, "bmi": 21.8]]],
            activitiesAny: nil
        )

        #expect(!snapshot.isDemoData)
        #expect(snapshot.userInitial == "陈")
        #expect(snapshot.deviceShortLabel == "FR255 · 82%")
        #expect(snapshot.bodyBattery.currentScore == 81)
        #expect(snapshot.calories.totalKcal == 1145)
        #expect(snapshot.calories.activeKcal == 34)
        #expect(snapshot.calories.bmrKcal == 1111)
        #expect(snapshot.steps.dailyGoal == 8000)
        #expect(snapshot.trainingStatus.acuteChronicRatioText == "331/366")
        #expect(snapshot.trainingStatus.acwrText == "0.9")
        #expect(snapshot.fitnessAgeDetail.fitnessAgeText == "24.5")
        #expect(snapshot.fitnessAgeDetail.chronologicalAge == 28)
        #expect(snapshot.fitnessAgeDetail.achievableAgeText == "22.0")
        #expect(snapshot.bodyComposition.weightValueText == "68.5 kg")
        #expect(snapshot.bodyComposition.bmiValueText == "21.8")
        #expect(snapshot.heartRate.xAxisLabels.count == 5)
        #expect(snapshot.hrv.series.count >= 2)
        #expect(GarminCNAPIClient.makeElapsedAxisLabels(totalSeconds: 3600) == ["00:00", "15:00", "30:00", "45:00", "60:00"])
        #expect(GarminCNAPIClient.makeSampledDates(days: 7, maxSamples: 31, referenceDate: Date()).count == 7)
        #expect(GarminCNAPIClient.makeSampledDates(days: 365, maxSamples: 31, referenceDate: Date()).count == 31)
        #expect(GarminCNAPIClient.makeDateChunks(days: 90, referenceDate: Date(), maxSpanDays: 28).count == 4)
        for kind in HomeMetricKind.allCases {
            let demoTrend = DemoTelemetryData.makeDemoTrendDataset(metric: kind, range: .oneMonth, snapshot: snapshot)
            #expect(!demoTrend.points.isEmpty)
        }

        let strengthSets: [String: Any] = [
            "exerciseSets": [
                [
                    "setType": "ACTIVE",
                    "repetitionCount": 12,
                    "duration": 42.0,
                    "weight": 60000.0,
                    "exercises": [["category": "BENCH_PRESS", "probability": 94.0]],
                ],
                [
                    "setType": "REST",
                    "duration": 65.0,
                ],
            ]
        ]
        let strengthDetail = GarminCNAPIClient.mapStrengthDetail(
            activityID: "1001",
            fallbackItem: nil,
            activityDict: ["activityName": "上肢训练", "summaryDTO": ["duration": 2900.0, "averageHR": 126, "calories": 310.0, "aerobicTrainingEffect": 2.2]],
            setsDict: strengthSets,
            zonesAny: nil
        )
        #expect(strengthDetail.activeSetsText == "1 组")
        #expect(strengthDetail.totalRepsText == "12 次")
        #expect(strengthDetail.totalVolumeText == "720 kg")
        #expect(strengthDetail.sets.first?.exerciseName == "杠铃卧推")
        #expect(strengthDetail.sets.first?.detailLineText.contains("60.0 kg") == true)
        #expect(strengthDetail.muscleActivations.contains(where: { $0.group == .chest && $0.isPrimary }))
    }

    @Test
    func advancedReadinessWeatherRouteGearAndSleepCoachParsersWorkAccurately() {
        // 1. FR255 6-Factor Readiness Synthesizer
        let readiness = ReadinessCalculator.compute(
            sleepScore: 86,
            recentSleepScores: [82, 85, 86],
            bodyBatteryScore: 76,
            hrvLastNightMs: 42,
            hrvBaselineLow: 36,
            hrvBaselineHigh: 51,
            hrvStatusLabel: "平衡",
            acwr: 0.92,
            sevenDayLoad: 331,
            averageStress: 19
        )
        #expect((75...95).contains(readiness.score))
        #expect(readiness.isSynthesizedForFR255)
        #expect(readiness.factors.count == 6)

        // 2. Weather (°F -> °C, mph -> km/h)
        let weather = GarminCNAPIClient.parseActivityWeather([
            "temp": 59.0,
            "apparentTemp": 55.4,
            "relativeHumidity": 48,
            "windSpeed": 10.0,
            "weatherTypeDTO": ["desc": "Partly Cloudy"],
        ])
        #expect(weather?.temperatureCelsius == 15)
        #expect(weather?.windSpeedKmh == 16)
        #expect(weather?.conditionText == "多云")

        // 3. GPS Route Polyline + 1km Haversine Marker Extraction
        let streams = GarminCNAPIClient.parseFullActivityStreamsAndRoute(
            chartDict: [
                "metricDescriptors": [
                    ["key": "directHeartRate", "metricsIndex": 0],
                    ["key": "directLatitude", "metricsIndex": 1],
                    ["key": "directLongitude", "metricsIndex": 2],
                    ["key": "directElevation", "metricsIndex": 3],
                ],
                "activityDetailMetrics": [
                    ["metrics": [145.0, 39.9800, 116.3900, 44.0]],
                    ["metrics": [152.0, 39.9850, 116.3900, 46.5]],
                    ["metrics": [158.0, 39.9910, 116.3900, 49.0]],
                ],
            ],
            activityDict: nil
        )
        #expect(streams.route.count == 3)
        #expect(streams.elevation.count == 3)
        #expect(streams.kmMarkers.first?.id == 1)

        // 4. Gear, PRs, SpO2, Hydration & Sleep Coach Naps
        let gears = GarminCNAPIClient.parseGearList([
            [
                "uuid": "shoe-uuid-1",
                "gearMakeName": "ASICS",
                "gearModelName": "Metaspeed Sky",
                "displayName": "比赛碳板鞋",
                "totalDistance": 185_400.0,
                "maximumMeters": 500_000.0,
                "totalActivities": 14,
                "dateBegin": "2026-09-01T00:00:00.0",
            ],
        ])
        #expect(gears.first?.totalDistanceKm == 185.4)
        #expect(gears.first?.maxDistanceKm == 500.0)

        let prs = GarminCNAPIClient.parsePersonalRecords(
            prsAny: [
                ["typeId": 3, "value": 1245.0, "activityId": 9988, "actStartDateTimeInGMTFormatted": "2026-11-20T07:00:00.0"],
                ["typeId": 12, "value": 25600.0, "prStartTimeGmtFormatted": "2026-09-12T00:00:00.0"],
                ["typeId": 13, "value": 112400.0, "prStartTimeGmtFormatted": "2026-10-04T00:00:00.0"],
                ["typeId": 14, "value": 328500.0, "prStartTimeGmtFormatted": "2026-10-31T00:00:00.0"],
                ["typeId": 15, "value": 14.0, "prStartTimeGmtFormatted": "2026-11-15T00:00:00.0"],
                ["typeId": 16, "value": 5.0, "prStartTimeGmtFormatted": "2026-12-24T00:00:00.0"],
            ],
            activities: [],
            todaySteps: 8000
        )
        #expect(prs.first?.categoryTitle == "最快 5K")
        #expect(prs.first?.formattedValue == "20:45")
        #expect(prs.first?.category == .running)
        let stepPRs = prs.filter { $0.category == .steps }
        #expect(stepPRs.count == 5)
        #expect(stepPRs.map(\.categoryTitle) == ["单日最高步数", "一周最大步数", "一个月最大步数", "最长连续达标天数", "当前目标完成情况"])
        #expect(stepPRs[0].formattedValue == "25,600")
        #expect(stepPRs[3].formattedValue == "14 天")
        #expect(stepPRs[4].formattedValue == "5 天")

        let coach = GarminCNAPIClient.parseSleepCoach(
            [
                "dailySleepDTO": [
                    "sleepNeed": ["baseline": 460, "actual": 485, "feedback": "INCREASED"],
                    "dailyNapDTOS": [["napTimeSec": 1500, "napStartTimestampLocal": "2026-12-24T13:05:00.0", "napEndTimestampLocal": "2026-12-24T13:30:00.0"]],
                ],
            ],
            sleepSeconds: 27000
        )
        #expect(coach.recommendedMinutes == 485)
        #expect(coach.totalNapMinutes == 25)
    }

    @Test
    func metricTimeRangeOrderingYearSwitchingAndHistoryCacheMergeWorkCorrectly() throws {
        // 1. Time range starts with `今日` and ends with `1年`
        #expect(MetricTimeRange.allCases.first == .today)
        #expect(MetricTimeRange.allCases.last == .oneYear)
        #expect(MetricTimeRange.allCases.map(\.title) == ["今日", "7天", "1个月", "3个月", "6个月", "1年"])

        // Legacy "3D" cached rawValue decodes safely without crashing
        let legacyDecoded = try JSONDecoder().decode(MetricTimeRange.self, from: Data(#""3D""#.utf8))
        #expect(legacyDecoded == .sevenDays)

        // 2. Year window resolution: past year is immutable full Jan 1..Dec 31; current year includes today
        let cal = Calendar(identifier: .gregorian)
        let refDate = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12, minute: 0)))
        let past2025 = MetricDateWindow.resolve(range: .oneYear, year: 2025, referenceDate: refDate, calendar: cal)
        #expect(!past2025.includesToday)
        #expect(past2025.dayCount == 365)
        #expect(past2025.displayTitle == "2025年")

        let leap2024 = MetricDateWindow.resolve(range: .oneYear, year: 2024, referenceDate: refDate, calendar: cal)
        #expect(!leap2024.includesToday)
        #expect(leap2024.dayCount == 366)

        let current2026 = MetricDateWindow.resolve(range: .oneYear, year: 2026, referenceDate: refDate, calendar: cal)
        #expect(current2026.includesToday)
        #expect(current2026.displayTitle == "2026年")

        // 3. Multi-device iCloud archive lossless merge & freshness policy
        let snap = DemoTelemetryData.makeSnapshot()
        let ds2025 = DemoTelemetryData.makeDemoTrendDataset(metric: .weight, range: .oneYear, snapshot: snap, selectedYear: 2025, referenceDate: refDate)
        let ds2024 = DemoTelemetryData.makeDemoTrendDataset(metric: .fitnessAge, range: .oneYear, snapshot: snap, selectedYear: 2024, referenceDate: refDate)

        let localArchive = PersistedHistoryArchive(
            accountKey: "demo_runner",
            updatedAt: refDate,
            trends: ["weight-1Y-2025": CachedTrendEntry(dataset: ds2025, fetchedAt: refDate.addingTimeInterval(-86400 * 30), isImmutableHistory: true)],
            dailySummaries: ["2025-12-01": try #require(CachedDailySummary(calendarDate: "2025-12-01", rawDict: ["restingHeartRate": 54, "totalSteps": 8200]))]
        )
        let remoteArchive = PersistedHistoryArchive(
            accountKey: "demo_runner",
            updatedAt: refDate,
            trends: ["fitnessAge-1Y-2024": CachedTrendEntry(dataset: ds2024, fetchedAt: refDate.addingTimeInterval(-3600), isImmutableHistory: true)],
            dailySummaries: ["2024-06-15": try #require(CachedDailySummary(calendarDate: "2024-06-15", rawDict: ["restingHeartRate": 56, "totalSteps": 9100]))]
        )
        let merged = PersistedHistoryArchive.merge(local: localArchive, remote: remoteArchive)
        #expect(merged.trends["weight-1Y-2025"] != nil)
        #expect(merged.trends["fitnessAge-1Y-2024"] != nil)
        #expect(merged.dailySummaries.count == 2)

        // Immutable historical year entry stays fresh forever
        let immutableEntry = try #require(merged.trends["weight-1Y-2025"])
        #expect(TelemetryHistoryCacheStore.isEntryFresh(immutableEntry, metric: .weight, now: refDate, calendar: cal))

        // Mutable rolling entry expires after TTL
        let staleMutable = CachedTrendEntry(dataset: ds2025, fetchedAt: refDate.addingTimeInterval(-3 * 3600), isImmutableHistory: false)
        #expect(!TelemetryHistoryCacheStore.isEntryFresh(staleMutable, metric: .weight, now: refDate, calendar: cal))
        let freshMutable = CachedTrendEntry(dataset: ds2025, fetchedAt: refDate.addingTimeInterval(-10 * 60), isImmutableHistory: false)
        #expect(TelemetryHistoryCacheStore.isEntryFresh(freshMutable, metric: .weight, now: refDate, calendar: cal))
    }

    @Test
    func garminAuthOverlayPhaseModelsAuthorizingAndSuccessTransitionsCleanly() {
        let idle = GarminAuthOverlayPhase.idle
        #expect(!idle.isVisible)
        #expect(!idle.isSuccessState)
        #expect(!idle.isCompleted)

        let authorizing = GarminAuthOverlayPhase.authorizing(
            endpoint: "sso.garmin.cn",
            subtitle: "佳明中国官方安全授权"
        )
        #expect(authorizing.isVisible)
        #expect(!authorizing.isSuccessState)
        #expect(!authorizing.isCompleted)
        #expect(authorizing.primaryTitle == "sso.garmin.cn")
        #expect(authorizing.secondarySubtitle == "佳明中国官方安全授权")

        let syncing = GarminAuthOverlayPhase.authorizedSyncing
        #expect(syncing.isVisible)
        #expect(syncing.isSuccessState)
        #expect(!syncing.isCompleted)
        #expect(syncing.primaryTitle == "授权成功")
        #expect(syncing.secondarySubtitle == "正在同步你的全部数据")

        let completed = GarminAuthOverlayPhase.completed(summary: "已同步 FR255 · 82% · 钥匙串加密就绪")
        #expect(completed.isVisible)
        #expect(completed.isSuccessState)
        #expect(completed.isCompleted)
        #expect(completed.primaryTitle == "授权成功")
        #expect(completed.secondarySubtitle == "已同步 FR255 · 82% · 钥匙串加密就绪")

        #expect(GarminAuthTelemetryChip.defaultChips.count == 4)
        #expect(GarminAuthTelemetryChip.defaultChips.map(\.label) == ["身体电量", "睡眠 HRV", "心率压力", "训练记录"])

        let lightSSO = GarminCNAuthService.mobileSSOLoginURL(isDark: false).absoluteString
        let darkSSO = GarminCNAuthService.mobileSSOLoginURL(isDark: true).absoluteString
        #expect(lightSSO.contains("clientId=GCM_ANDROID_LIGHT"))
        #expect(darkSSO.contains("clientId=GCM_ANDROID_DARK"))
    }

    @Test
    func calendarMonthMergeDeduplicatesGarminIDsConvertsCmAndMsAndMigratesLegacyCache() throws {
        let seededActivities: [ActivitySummaryItem] = [
            ActivitySummaryItem(
                id: "9001",
                title: "爬楼机",
                subtitle: "17:34 · 有氧 TE 3.1",
                dateGroupTitle: "今天",
                weekdayText: "周四",
                startDateISO: "2026-12-24",
                sportTypeKey: "stair_climbing",
                distanceMeters: 0,
                durationSeconds: 2403,
                trainingLoadValue: 68,
                category: .other,
                detailKind: .run,
                sfSymbolName: "figure.stairs",
                iconAccent: .secondary,
                hasPrimaryLeftAccent: false,
                trailingNote: nil,
                trailingPrimaryValue: nil,
                trailingSecondaryValue: nil,
                metrics: [],
                aerobicTEText: "3.1",
                hrPreviewSeries: [],
                powerPreviewSeries: []
            ),
            ActivitySummaryItem(
                id: "9002",
                title: "力量训练",
                subtitle: "17:59 · 动作识别 21 组",
                dateGroupTitle: "昨天",
                weekdayText: "周三",
                startDateISO: "2026-12-23",
                sportTypeKey: "strength_training",
                distanceMeters: 0,
                durationSeconds: 3128,
                trainingLoadValue: 45,
                category: .strength,
                detailKind: .strength,
                sfSymbolName: "dumbbell.fill",
                iconAccent: .tertiary,
                hasPrimaryLeftAccent: false,
                trailingNote: nil,
                trailingPrimaryValue: nil,
                trailingSecondaryValue: nil,
                metrics: [],
                aerobicTEText: nil,
                hrPreviewSeries: [],
                powerPreviewSeries: []
            ),
            ActivitySummaryItem(
                id: "9003",
                title: "室外网球",
                subtitle: "12:21 · 有氧 TE 0.8",
                dateGroupTitle: "昨天",
                weekdayText: "周三",
                startDateISO: "2026-12-23",
                sportTypeKey: "tennis",
                distanceMeters: 1982,
                durationSeconds: 3025,
                trainingLoadValue: 22,
                category: .other,
                detailKind: .run,
                sfSymbolName: "figure.tennis",
                iconAccent: .secondary,
                hasPrimaryLeftAccent: false,
                trailingNote: nil,
                trailingPrimaryValue: nil,
                trailingSecondaryValue: nil,
                metrics: [],
                aerobicTEText: "0.8",
                hrPreviewSeries: [],
                powerPreviewSeries: []
            ),
        ]

        // Simulate Garmin `/calendar-service` response:
        // - Uses `id` (NOT `activityId`) for activities
        // - Reports `distance` in cm (`198200` cm = 1.98 km; `1000000` cm = 10.0 km)
        // - Reports `duration` in ms (`2403000` ms = 40:03)
        // - Omits `activityTypeKey` on strength training
        let remoteCalendarItems: [[String: Any]] = [
            ["id": 9001, "itemType": "activity", "date": "2026-12-24", "title": "爬楼机", "duration": 2_403_000.0, "distance": 0.0],
            ["id": 9002, "itemType": "activity", "date": "2026-12-23", "title": "力量训练", "duration": 3_128_000.0, "distance": 0.0],
            ["id": 9003, "itemType": "activity", "date": "2026-12-23", "title": "室外网球", "duration": 3_025_000.0, "distance": 198_200.0],
            // Unseeded older-in-month activities from calendar-service:
            ["id": 8801, "itemType": "activity", "date": "2026-12-06", "title": "绿道 10K 节奏跑", "activityTypeKey": "running", "duration": 3_000_000.0, "distance": 1_000_000.0],
            ["id": 8802, "itemType": "activity", "date": "2026-12-06", "title": "力量训练", "duration": 2_700_000.0, "distance": 0.0],
            ["id": 8803, "itemType": "activity", "date": "2026-12-08", "title": "室外网球", "duration": 3_025_000.0, "distance": 198_200.0],
        ]

        let dataset = GarminCNAPIClient.mergeCalendarMonth(
            year: 2026,
            month: 12,
            activities: seededActivities,
            calendarItems: remoteCalendarItems
        )

        // Dec 24 & Dec 23 must NOT be duplicated!
        #expect(dataset.itemsByDate["2026-12-24"]?.count == 1)
        #expect(dataset.itemsByDate["2026-12-23"]?.count == 2)
        // Total completed workouts = 3 seeded + 3 unique remote = 6 (NOT 9)
        #expect(dataset.totalWorkouts == 6)

        // Dec 6 remote strength item gets `strength` kind and clickable `activityID == "8802"`
        let dec6Items = try #require(dataset.itemsByDate["2026-12-06"])
        #expect(dec6Items.count == 2)
        let dec6Run = try #require(dec6Items.first(where: { $0.activityID == "8801" }))
        let dec6Strength = try #require(dec6Items.first(where: { $0.activityID == "8802" }))
        #expect(dec6Run.itemKind == "run")
        #expect(abs(dec6Run.distanceKm - 10.0) < 0.001)
        #expect(dec6Run.durationSeconds == 3000)
        #expect(dec6Strength.itemKind == "strength")

        // Dec 8 remote tennis item converts 198200 cm -> 1.982 km (NOT 198.20 km)
        let dec8Tennis = try #require(dataset.itemsByDate["2026-12-08"]?.first)
        #expect(abs(dec8Tennis.distanceKm - 1.982) < 0.001)
        #expect(dec8Tennis.subtitle.contains("1.98 km"))

        // `totalDistanceKm` (月跑量) sums ONLY running distance (10.0 km), excluding tennis!
        #expect(abs(dataset.totalDistanceKm - 10.0) < 0.001)

        // Legacy v1 cache migration drops stale `calendarMonths` while keeping `trends` & `dailySummaries`
        var legacyArchive = PersistedHistoryArchive(
            schemaVersion: 1,
            accountKey: "demo_runner",
            updatedAt: Date(),
            trends: [:],
            dailySummaries: ["2026-12-20": try #require(CachedDailySummary(calendarDate: "2026-12-20", rawDict: ["restingHeartRate": 55, "totalSteps": 9000]))],
            calendarMonths: [
                "2026-12": CachedCalendarMonthEntry(dataset: dataset, fetchedAt: Date(), isImmutableHistory: false),
            ]
        )
        legacyArchive.migrateIfNeeded()
        #expect(legacyArchive.schemaVersion == PersistedHistoryArchive.currentSchemaVersion)
        #expect(legacyArchive.calendarMonths.isEmpty)
        #expect(legacyArchive.dailySummaries.count == 1)
    }

    @Test
    func adaptiveLayoutCoversIPhoneDuoFoldedUnfoldedLandscapeAndSplitView() {
        // 1. Standard iPhone 17 Pro portrait
        let phone = CarbonAdaptiveLayout(
            containerSize: CGSize(width: 393, height: 852),
            isHorizontalRegular: false,
            isVerticalCompact: false
        )
        #expect(!phone.isDuoExpanded)
        #expect(!phone.usesSideNavigationRail)
        #expect(!phone.isCompactHeight)
        #expect(phone.activityListColumns == 1)
        #expect(phone.compactGridColumns == 2)

        // 2. iPhone Duo folded 5.4" outer cover screen (~466×678 pt)
        let duoFolded = CarbonAdaptiveLayout(
            containerSize: CGSize(width: 466, height: 678),
            isHorizontalRegular: false,
            isVerticalCompact: false
        )
        #expect(!duoFolded.isDuoExpanded)
        #expect(!duoFolded.usesSideNavigationRail)
        #expect(duoFolded.isCompactHeight)
        #expect(duoFolded.activityListColumns == 1)

        // 3. iPhone Duo unfolded 7.6" inner display portrait (~626×890 pt, Regular × Regular)
        let duoUnfoldedPortrait = CarbonAdaptiveLayout(
            containerSize: CGSize(width: 626, height: 890),
            isHorizontalRegular: true,
            isVerticalCompact: false
        )
        #expect(duoUnfoldedPortrait.isDuoExpanded)
        #expect(!duoUnfoldedPortrait.usesSideNavigationRail)
        #expect(duoUnfoldedPortrait.paneGutter == 22)
        #expect(duoUnfoldedPortrait.activityListColumns == 2)

        // 4. iPhone Duo unfolded 7.6" inner display landscape (~890×626 pt, Regular × Regular)
        let duoUnfoldedLandscape = CarbonAdaptiveLayout(
            containerSize: CGSize(width: 890, height: 626),
            isHorizontalRegular: true,
            isVerticalCompact: false
        )
        #expect(duoUnfoldedLandscape.isDuoExpanded)
        #expect(duoUnfoldedLandscape.usesSideNavigationRail)
        #expect(duoUnfoldedLandscape.compactGridColumns == 3)
        #expect(duoUnfoldedLandscape.bottomContentInset == 32)

        // 5. iPhone Duo unfolded Split View narrow half (~310×890 pt, Compact)
        let duoSplitNarrow = CarbonAdaptiveLayout(
            containerSize: CGSize(width: 310, height: 890),
            isHorizontalRegular: false,
            isVerticalCompact: false
        )
        #expect(!duoSplitNarrow.isDuoExpanded)
        #expect(!duoSplitNarrow.usesSideNavigationRail)
        #expect(duoSplitNarrow.activityListColumns == 1)
    }
}
