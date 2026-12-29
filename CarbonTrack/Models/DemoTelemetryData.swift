import Foundation

/// Realistic FR255 telemetry baseline covering all 9 Garmin Overview metrics + multi-range demo history.
enum DemoTelemetryData {
    static func makeSnapshot() -> TelemetrySnapshot {
        let runID = "demo-run-treadmill-12k"
        let strengthID = "demo-strength-upper-16s"

        let runHRPreview: [Double] = [132, 144, 151, 154, 158, 161, 165, 169, 167]
        let runPowerPreview: [Double] = [244, 255, 260, 265, 265, 272, 275, 281, 278]

        let activities: [ActivitySummaryItem] = [
            ActivitySummaryItem(
                id: runID,
                title: "室内跑步机 · 12 圈",
                subtitle: "06:42 · 1,815 采样点",
                dateGroupTitle: "今天 · 12月24日",
                weekdayText: "周四",
                category: .run,
                detailKind: .run,
                sfSymbolName: "figure.run",
                iconAccent: .primary,
                hasPrimaryLeftAccent: true,
                trailingNote: nil,
                trailingPrimaryValue: nil,
                trailingSecondaryValue: nil,
                metrics: [
                    ActivityMetricPair(id: "dist", label: "距离", value: "12.00 km", accentRole: .neutral),
                    ActivityMetricPair(id: "dur", label: "用时", value: "60:00", accentRole: .neutral),
                    ActivityMetricPair(id: "pwr", label: "腕部功率", value: "268 W", accentRole: .primary),
                    ActivityMetricPair(id: "hr", label: "平均心率", value: "154 bpm", accentRole: .hr),
                ],
                aerobicTEText: "有氧 TE 3.8 · 无氧 TE 1.6",
                hrPreviewSeries: runHRPreview,
                powerPreviewSeries: runPowerPreview
            ),
            ActivitySummaryItem(
                id: "demo-moveiq-walk",
                title: "Move IQ · 午间散步",
                subtitle: "12:35 · 自动识别事件",
                dateGroupTitle: "今天 · 12月24日",
                weekdayText: "周四",
                category: .other,
                detailKind: .none,
                sfSymbolName: "figure.walk",
                iconAccent: .secondary,
                hasPrimaryLeftAccent: false,
                trailingNote: nil,
                trailingPrimaryValue: "35:00",
                trailingSecondaryValue: "3,120 步",
                metrics: [],
                aerobicTEText: nil,
                hrPreviewSeries: [],
                powerPreviewSeries: []
            ),
            ActivitySummaryItem(
                id: strengthID,
                title: "力量训练 · 上肢推拉",
                subtitle: "19:15 · 动作识别 16 组",
                dateGroupTitle: "昨天 · 12月23日",
                weekdayText: "周三",
                category: .strength,
                detailKind: .strength,
                sfSymbolName: "dumbbell.fill",
                iconAccent: .tertiary,
                hasPrimaryLeftAccent: false,
                trailingNote: nil,
                trailingPrimaryValue: nil,
                trailingSecondaryValue: nil,
                metrics: [
                    ActivityMetricPair(id: "dur", label: "用时", value: "48:20", accentRole: .neutral),
                    ActivityMetricPair(id: "reps", label: "总次数", value: "192 次", accentRole: .tertiary),
                    ActivityMetricPair(id: "hr", label: "平均心率", value: "124 bpm", accentRole: .hr),
                ],
                aerobicTEText: nil,
                hrPreviewSeries: [],
                powerPreviewSeries: []
            ),
        ]

        let runRoute: [ActivityRoutePoint] = (0..<24).map { idx in
            let angle = Double(idx) / 23.0 * .pi * 2.0
            let lat = 39.9925 + sin(angle) * 0.0085
            let lon = 116.3910 + cos(angle) * 0.0110
            return ActivityRoutePoint(
                id: idx,
                latitude: lat,
                longitude: lon,
                speedMetersPerSecond: 3.20 + sin(Double(idx) * 0.4) * 0.35,
                heartRate: 142 + Double(idx) * 1.1,
                altitudeMeters: 46 + sin(Double(idx) * 0.5) * 8
            )
        }

        let runDetail = RunningActivityDetail(
            activityID: runID,
            title: "城市绿道晨间节奏跑",
            subtitle: "今天 06:42 · 1,815 采样点",
            badgeText: "12 圈",
            distanceText: "12.00 km",
            movingDurationText: "60:00",
            avgPaceText: "5'00\"/km",
            primaryBenefitText: "节奏训练 · Tempo",
            aerobicTEScore: 3.8,
            anaerobicTEScore: 1.6,
            caloriesText: "742 kcal",
            elevationGainText: "68 m",
            maxHRText: "172 bpm",
            chartSummaryText: "154 bpm · 268 W",
            hrRangeLegend: "● 心率 (128–172 bpm)",
            powerRangeLegend: "● 腕部功率 (240–295 W)",
            hrSeries: [128, 139, 149, 154, 158, 161, 164, 167, 171, 169],
            powerSeries: [240, 251, 259, 263, 265, 271, 275, 281, 292, 286],
            paceSpeedSeries: [11.2, 11.8, 12.1, 12.0, 12.3, 12.4, 12.2, 12.5, 12.8, 12.4],
            elevationSeries: [44, 46, 51, 53, 49, 45, 48, 54, 50, 46],
            cadenceSeries: [172, 175, 178, 178, 180, 179, 181, 182, 184, 180],
            gctSeries: [258, 252, 249, 248, 246, 245, 244, 242, 239, 244],
            routePoints: runRoute,
            kmMarkers: [
                ActivityKilometerMarker(id: 3, latitude: runRoute[6].latitude, longitude: runRoute[6].longitude),
                ActivityKilometerMarker(id: 6, latitude: runRoute[12].latitude, longitude: runRoute[12].longitude),
                ActivityKilometerMarker(id: 9, latitude: runRoute[18].latitude, longitude: runRoute[18].longitude),
            ],
            weather: ActivityWeatherInfo(
                temperatureCelsius: 8,
                apparentCelsius: 6,
                humidityPct: 48,
                windSpeedKmh: 9,
                conditionText: "晴朗",
                sfSymbol: "sun.max.fill"
            ),
            hrZones: [
                HeartRateZoneBucket(id: "z5", zoneLabel: "Z5", seconds: 192, fraction: 0.09, accentRole: .hr),
                HeartRateZoneBucket(id: "z4", zoneLabel: "Z4", seconds: 1120, fraction: 0.34, accentRole: .tertiary),
                HeartRateZoneBucket(id: "z3", zoneLabel: "Z3", seconds: 1758, fraction: 0.50, accentRole: .secondary),
                HeartRateZoneBucket(id: "z2", zoneLabel: "Z2", seconds: 530, fraction: 0.17, accentRole: .primary),
            ],
            linkedGearUUID: "demo-gear-novablast4",
            gearSummaryText: "ASICS Novablast 4 · 312 km",
            cadenceStrideText: "178 spm · 1.12 m",
            groundContactOscillationText: "248 ms · 8.4 cm",
            totalLapsText: "共 12 圈",
            splits: [
                LapSplitItem(id: 1, lapIndex: 1, paceText: "5'12\"", avgHR: 138, avgPowerText: "252 W", isFastest: false),
                LapSplitItem(id: 2, lapIndex: 2, paceText: "5'02\"", avgHR: 149, avgPowerText: "264 W", isFastest: false),
                LapSplitItem(id: 3, lapIndex: 3, paceText: "4'56\"", avgHR: 156, avgPowerText: "272 W", isFastest: false),
                LapSplitItem(id: 4, lapIndex: 4, paceText: "4'54\"", avgHR: 160, avgPowerText: "276 W", isFastest: true),
            ]
        )

        let demoMuscles = MuscleMapMapper.computeActivations(from: [
            ("BENCH_PRESS", 12),
            ("PULL_UP", 10),
            ("SHOULDER_PRESS", 12),
        ])

        let strengthDetail = StrengthActivityDetail(
            activityID: strengthID,
            title: "力量训练 · 上肢推拉",
            subtitle: "昨天 19:15 · 16 组动作识别",
            durationBadgeText: "48:20",
            activeSetsText: "16 组",
            totalRepsText: "192 次",
            totalVolumeText: "720 kg",
            avgHRText: "124 bpm",
            teAndCaloriesText: "有氧 TE 2.1 · 295 kcal",
            weightStatusNote: "点击任意组可直接录入/同步器械重量",
            workDurationText: "做功 18:40",
            muscleActivations: demoMuscles,
            sets: [
                StrengthExerciseSetItem(
                    id: 1,
                    rawArrayIndex: 0,
                    setNumberText: "#01",
                    rawCategory: "BENCH_PRESS",
                    exerciseName: "杠铃卧推",
                    confidenceText: "92%",
                    weightKg: 60,
                    repsCount: 12,
                    workSeconds: 42,
                    restSeconds: 65,
                    detailLineText: "做功 42s · 休息 65s · 负重 60.0 kg",
                    repsText: "12 次",
                    isHighlighted: true
                ),
                StrengthExerciseSetItem(
                    id: 2,
                    rawArrayIndex: 2,
                    setNumberText: "#02",
                    rawCategory: "PULL_UP",
                    exerciseName: "引体向上",
                    confidenceText: "88%",
                    weightKg: 0,
                    repsCount: 10,
                    workSeconds: 38,
                    restSeconds: 80,
                    detailLineText: "做功 38s · 休息 80s · 负重 0 kg",
                    repsText: "10 次",
                    isHighlighted: false
                ),
            ],
            hrZones: [
                HeartRateZoneBucket(id: "sz4", zoneLabel: "Z4", seconds: 220, fraction: 0.09, accentRole: .tertiary),
                HeartRateZoneBucket(id: "sz3", zoneLabel: "Z3", seconds: 735, fraction: 0.25, accentRole: .secondary),
                HeartRateZoneBucket(id: "sz2", zoneLabel: "Z2", seconds: 1350, fraction: 0.50, accentRole: .primary),
                HeartRateZoneBucket(id: "sz1", zoneLabel: "Z1", seconds: 595, fraction: 0.20, accentRole: .neutral),
            ]
        )

        return TelemetrySnapshot(
            isDemoData: true,
            lastUpdated: Date(),
            userInitial: "陈",
            userFullName: "陈默 · 演示档案",
            userLevel: GarminUserLevelTelemetry.resolve(
                apiLevel: 4,
                apiPoints: 215,
                apiNextThreshold: 300,
                apiUpdateDate: "2026-12-10"
            ),
            deviceShortLabel: "FR255 · 78%",
            deviceModelCode: "FR255",
            dateHeaderText: "12月24日 周四",
            shortDateText: "12月24日",
            bodyBattery: BodyBatteryTelemetry(
                currentScore: 76,
                highestScore: 89,
                lowestScore: 28,
                statusLabel: "充沛",
                sleepCharge: 59,
                activityDrain: 12
            ),
            trainingStatus: TrainingLoadTelemetry(
                shortStatusWord: "最佳",
                statusLabel: "维持 · 最佳通道",
                acwr: 0.90,
                sevenDayLoad: 331,
                chronicLoad: 366,
                fitnessAge: 25,
                lowAerobicPct: 42,
                highAerobicPct: 43,
                anaerobicPct: 15
            ),
            heartRate: DailyHeartRateTelemetry(
                currentBPM: 62,
                restingBPM: 56,
                sevenDayRestingAvgBPM: 54,
                peakBPM: 172,
                minBPM: 49,
                sampleCount: 687,
                series: [54, 52, 56, 172, 164, 78, 92, 108, 76, 84, 71, 62],
                lastFourHoursSeries: [74, 82, 71, 68, 79, 75, 65, 69, 60, 72, 68, 77, 64, 62]
            ),
            calories: DailyCaloriesTelemetry(
                totalKcal: 1845,
                activeKcal: 534,
                bmrKcal: 1311
            ),
            stress: DailyStressTelemetry(
                averageScore: 19,
                maxScore: 68,
                restDurationText: "9h00m",
                lowDurationText: "4h20m",
                mediumDurationText: "1h48m",
                highDurationText: "22m",
                restFraction: 0.58,
                lowFraction: 0.28,
                mediumHighFraction: 0.14,
                stressSeries: [14, 16, 18, 22, 19, 34, 29, 17, 21, 18],
                bodyBatterySeries: [38, 66, 89, 82, 78, 74, 71, 70]
            ),
            sleep: SleepTelemetry(
                score: 86,
                totalDurationText: "7h33m",
                chineseDurationText: "7时 33分",
                deepDurationText: "1h38m",
                lightDurationText: "4h11m",
                remDurationText: "1h44m",
                bedtimeText: "00:34",
                wakeTimeText: "08:22",
                restlessMoments: 28,
                stages: [
                    SleepStageBlock(id: "s1", kind: .light, weight: 1.5),
                    SleepStageBlock(id: "s2", kind: .deep, weight: 1.2),
                    SleepStageBlock(id: "s3", kind: .light, weight: 1.3),
                    SleepStageBlock(id: "s4", kind: .awake, weight: 0.15),
                    SleepStageBlock(id: "s5", kind: .deep, weight: 1.4),
                    SleepStageBlock(id: "s6", kind: .light, weight: 1.6),
                    SleepStageBlock(id: "s7", kind: .rem, weight: 1.5),
                    SleepStageBlock(id: "s8", kind: .light, weight: 1.8),
                    SleepStageBlock(id: "s9", kind: .rem, weight: 1.4),
                    SleepStageBlock(id: "s10", kind: .light, weight: 0.8),
                ]
            ),
            hrv: NightHRVTelemetry(
                lastNightAvgMs: 58,
                statusLabel: "平衡",
                baselineText: "基线 52–64 ms",
                series: [49, 53, 59, 55, 62, 58, 64, 59, 62, 60]
            ),
            steps: DailyStepsTelemetry(
                totalSteps: 8420,
                dailyGoal: 8000,
                distanceKm: 6.5,
                floorsClimbed: 12,
                intensityMinutes: 46,
                activeSegments: 96,
                bars: [
                    StepBarBucket(id: 0, steps: 40, tier: .light),
                    StepBarBucket(id: 1, steps: 50, tier: .light),
                    StepBarBucket(id: 2, steps: 1420, tier: .vigorous),
                    StepBarBucket(id: 3, steps: 1510, tier: .vigorous),
                    StepBarBucket(id: 4, steps: 1380, tier: .vigorous),
                    StepBarBucket(id: 5, steps: 1240, tier: .vigorous),
                    StepBarBucket(id: 6, steps: 110, tier: .light),
                    StepBarBucket(id: 7, steps: 440, tier: .active),
                    StepBarBucket(id: 8, steps: 980, tier: .active),
                    StepBarBucket(id: 9, steps: 1120, tier: .active),
                    StepBarBucket(id: 10, steps: 360, tier: .light),
                ],
                recentWeekDays: [
                    StepGoalDayItem(id: "d1", shortWeekday: "五", steps: 6120, goal: 8000, isToday: false),
                    StepGoalDayItem(id: "d2", shortWeekday: "六", steps: 5890, goal: 8000, isToday: false),
                    StepGoalDayItem(id: "d3", shortWeekday: "日", steps: 9240, goal: 8000, isToday: false),
                    StepGoalDayItem(id: "d4", shortWeekday: "一", steps: 8310, goal: 8000, isToday: false),
                    StepGoalDayItem(id: "d5", shortWeekday: "二", steps: 8790, goal: 8000, isToday: false),
                    StepGoalDayItem(id: "d6", shortWeekday: "三", steps: 10210, goal: 8000, isToday: false),
                    StepGoalDayItem(id: "d7", shortWeekday: "四", steps: 8420, goal: 8000, isToday: true),
                ]
            ),
            bodyComposition: BodyCompositionTelemetry(
                weightKg: 68.5,
                goalWeightKg: nil,
                deltaKg: 0.0,
                bmi: 21.8,
                bodyFatPct: nil,
                updatedDateText: "更新于 12月24日",
                noteText: "最近称重记录 · 佳明中国已同步",
                respirationBrpm: 15
            ),
            fitnessAgeDetail: FitnessAgeTelemetry(
                fitnessAge: 24.5,
                chronologicalAge: 28,
                achievableAge: 22.0,
                rhr: 54,
                bmi: 21.8,
                vigorousMinutesAvg: 46,
                updatedDateText: "更新于 12月24日"
            ),
            performance: PerformancePredictionTelemetry(
                vo2MaxValue: 51.0,
                vo2MaxSubtitle: "VO2 Max 51.0",
                ltPaceText: "4'28\"/km",
                ltHeartRateText: "168 bpm",
                fiveKPredictionText: "20:45",
                fiveKPaceText: "4'09\"/km",
                tenKPredictionText: "43:18",
                tenKPaceText: "4'19\"/km",
                halfMarathonPredictionText: "1:36:10",
                halfMarathonPaceText: "4'33\"/km",
                marathonPredictionText: "3:24:40",
                marathonPaceText: "4'51\"/km"
            ),
            weeklyOverview: WeeklyTrainingOverview(
                acwr: 0.90,
                workoutCount: 4,
                totalDurationText: "3h35m",
                sevenDayLoad: 331
            ),
            moveIQSummaryText: "Move IQ 午间散步 35分",
            gearItems: [
                GarminGearItem(
                    id: "demo-gear-novablast4",
                    brandName: "ASICS",
                    modelName: "Novablast 4",
                    displayName: "日常有氧主力",
                    gearType: "SHOES",
                    totalDistanceKm: 312.4,
                    maxDistanceKm: 650,
                    totalActivities: 38,
                    firstUseDateText: "2026-08-12",
                    isRetired: false
                ),
                GarminGearItem(
                    id: "demo-gear-metaspeed",
                    brandName: "ASICS",
                    modelName: "Metaspeed Sky Paris",
                    displayName: "碳板竞速鞋",
                    gearType: "SHOES",
                    totalDistanceKm: 128.0,
                    maxDistanceKm: 450,
                    totalActivities: 11,
                    firstUseDateText: "2026-10-03",
                    isRetired: false
                ),
            ],
            personalRecords: [
                // 步数个人纪录（对标佳明个人纪录全部 5 项）
                PersonalRecordItem(id: "pr-12", categoryTitle: "单日最高步数", formattedValue: "25,600", paceOrNoteText: "单日步数巅峰", achievedDateText: "2026-09-12", activityID: nil, sfSymbol: "shoeprints.fill", category: .steps),
                PersonalRecordItem(id: "pr-13", categoryTitle: "一周最大步数", formattedValue: "112,400", paceOrNoteText: "自然周累计巅峰", achievedDateText: "2026-10-04", activityID: nil, sfSymbol: "calendar.badge.checkmark", category: .steps),
                PersonalRecordItem(id: "pr-14", categoryTitle: "一个月最大步数", formattedValue: "328,500", paceOrNoteText: "自然月累计巅峰", achievedDateText: "2026-10-31", activityID: nil, sfSymbol: "calendar", category: .steps),
                PersonalRecordItem(id: "pr-15", categoryTitle: "最长连续达标天数", formattedValue: "14 天", paceOrNoteText: "历史最长连胜", achievedDateText: "2026-11-15", activityID: nil, sfSymbol: "flame.fill", category: .steps),
                PersonalRecordItem(id: "pr-16", categoryTitle: "当前目标完成情况", formattedValue: "5 天", paceOrNoteText: "当前连续达标", achievedDateText: "2026-12-24", activityID: nil, sfSymbol: "checkmark.seal.fill", category: .steps),
                // 跑步 PB
                PersonalRecordItem(id: "pr-1", categoryTitle: "最快 1 公里", formattedValue: "3:48", paceOrNoteText: "3'48\"/km", achievedDateText: "2026-11-18", activityID: runID, sfSymbol: "bolt.fill", category: .running),
                PersonalRecordItem(id: "pr-3", categoryTitle: "最快 5K", formattedValue: "21:12", paceOrNoteText: "4'14\"/km", achievedDateText: "2026-11-02", activityID: runID, sfSymbol: "medal.fill", category: .running),
                PersonalRecordItem(id: "pr-4", categoryTitle: "最快 10K", formattedValue: "44:36", paceOrNoteText: "4'27\"/km", achievedDateText: "2026-10-19", activityID: runID, sfSymbol: "trophy.fill", category: .running),
                PersonalRecordItem(id: "pr-5", categoryTitle: "最快半程马拉松", formattedValue: "1:38:45", paceOrNoteText: "4'41\"/km", achievedDateText: "2026-11-24", activityID: runID, sfSymbol: "flag.checkered", category: .running),
            ],
            earnedBadges: [
                EarnedBadgeItem(id: "b1", name: "半马破百挑战者", points: 4, earnedDateText: "2026-11-24", earnedCount: 1, sfSymbol: "shield.checkered"),
                EarnedBadgeItem(id: "b2", name: "月度百公里跑者", points: 2, earnedDateText: "2026-12-15", earnedCount: 5, sfSymbol: "flame.circle.fill"),
                EarnedBadgeItem(id: "b3", name: "连续7天睡眠优享", points: 2, earnedDateText: "2026-12-21", earnedCount: 3, sfSymbol: "moon.stars.fill"),
            ],
            structuredWorkouts: [
                StructuredWorkoutItem(
                    id: "wk-800x6",
                    name: "亚索 800m × 6 间歇课表",
                    sportKey: "running",
                    estimatedDurationText: "52 分钟",
                    stepsSummaryText: "热身 10分 · 6×(800m @ 4'30\" + 慢跑 2分) · 冷身 10分",
                    stepCount: 4
                ),
                StructuredWorkoutItem(
                    id: "wk-tempo-40",
                    name: "节奏跑",
                    sportKey: "running",
                    estimatedDurationText: "40 分钟",
                    stepsSummaryText: "乳酸阈值巡航 · Z3–Z4 稳态配速",
                    stepCount: 3
                ),
                StructuredWorkoutItem(
                    id: "wk-z1-30",
                    name: "30 分钟强度：心率区间 1",
                    sportKey: "running",
                    estimatedDurationText: "30 分钟",
                    stepsSummaryText: "低心率主动恢复 · Z1–Z2 轻松跑",
                    stepCount: 1
                ),
                StructuredWorkoutItem(
                    id: "wk-base-25",
                    name: "基准跑",
                    sportKey: "running",
                    estimatedDurationText: "25 分钟",
                    stepsSummaryText: "有氧耐力打底 · Z2 轻松巡航",
                    stepCount: 2
                ),
                StructuredWorkoutItem(
                    id: "wk-strength-core",
                    name: "核心与下肢力量强化",
                    sportKey: "strength_training",
                    estimatedDurationText: "35 分钟",
                    stepsSummaryText: "力量抗阻 · 4 组复合动作编排",
                    stepCount: 4
                ),
            ],
            hrvBaselineTrend: [
                DailyHRVBaselinePoint(id: "2026-12-18", dateLabel: "12/18", hrvMs: 42, restingHR: 54, baselineLow: 36, baselineHigh: 51, statusText: "平衡"),
                DailyHRVBaselinePoint(id: "2026-12-19", dateLabel: "12/19", hrvMs: 45, restingHR: 53, baselineLow: 36, baselineHigh: 51, statusText: "平衡"),
                DailyHRVBaselinePoint(id: "2026-12-20", dateLabel: "12/20", hrvMs: 38, restingHR: 56, baselineLow: 36, baselineHigh: 51, statusText: "平衡"),
                DailyHRVBaselinePoint(id: "2026-12-21", dateLabel: "12/21", hrvMs: 35, restingHR: 57, baselineLow: 36, baselineHigh: 51, statusText: "偏低"),
                DailyHRVBaselinePoint(id: "2026-12-22", dateLabel: "12/22", hrvMs: 41, restingHR: 55, baselineLow: 36, baselineHigh: 51, statusText: "平衡"),
                DailyHRVBaselinePoint(id: "2026-12-23", dateLabel: "12/23", hrvMs: 44, restingHR: 54, baselineLow: 36, baselineHigh: 51, statusText: "平衡"),
                DailyHRVBaselinePoint(id: "2026-12-24", dateLabel: "12/24", hrvMs: 40, restingHR: 56, baselineLow: 36, baselineHigh: 51, statusText: "平衡"),
            ],
            weeklyVolumes: [
                WeeklyVolumeBucket(id: "w1", weekLabel: "12/01", runDistanceKm: 24.5, totalDurationMinutes: 195, workoutCount: 4, intensityMinutes: 162),
                WeeklyVolumeBucket(id: "w2", weekLabel: "12/08", runDistanceKm: 31.2, totalDurationMinutes: 240, workoutCount: 5, intensityMinutes: 198),
                WeeklyVolumeBucket(id: "w3", weekLabel: "12/15", runDistanceKm: 28.0, totalDurationMinutes: 210, workoutCount: 4, intensityMinutes: 175),
                WeeklyVolumeBucket(id: "w4", weekLabel: "本周", runDistanceKm: 18.6, totalDurationMinutes: 158, workoutCount: 3, intensityMinutes: 142),
            ],
            activities: activities,
            runDetailsByID: [runID: runDetail],
            strengthDetailsByID: [strengthID: strengthDetail]
        )
    }

    static func makeTodayTrendDataset(
        metric: HomeMetricKind,
        snapshot: TelemetrySnapshot,
        referenceDate: Date = Date()
    ) -> MetricTrendDataset {
        let idFmt = DateFormatter()
        idFmt.locale = Locale(identifier: "en_US_POSIX")
        idFmt.dateFormat = "yyyy-MM-dd"
        let todayISO = idFmt.string(from: referenceDate)

        func makeIntradayPoints(
            series: [Double],
            labels: [String],
            formatSummary: (String, Double) -> String
        ) -> [MetricTrendPoint] {
            let vals = series.filter { $0 > 0 }
            guard !vals.isEmpty else { return [] }
            let count = vals.count
            return vals.enumerated().map { idx, val in
                let label: String
                if !labels.isEmpty && count > 1 {
                    let frac = Double(idx) / Double(count - 1)
                    let hour = Int((frac * 24.0).rounded(.down))
                    let min = Int(((frac * 24.0 - Double(hour)) * 60.0).rounded()) % 60
                    label = String(format: "%02d:%02d", Swift.min(23, hour), min)
                } else {
                    label = tr("今日", "Today")
                }
                return MetricTrendPoint(
                    id: "\(todayISO)T\(String(format: "%03d", idx))",
                    dateLabel: label,
                    primaryValue: val,
                    summaryText: formatSummary(label, val)
                )
            }
        }

        let pts: [MetricTrendPoint]
        switch metric {
        case .heartRate:
            let base = snapshot.heartRate.series.isEmpty
                ? [Double(snapshot.heartRate.restingBPM), Double(snapshot.heartRate.currentBPM)]
                : snapshot.heartRate.series
            pts = makeIntradayPoints(series: base, labels: snapshot.heartRate.xAxisLabels) { lbl, v in
                tr("\(lbl) · 心率 \(Int(v.rounded())) bpm", "\(lbl) · HR \(Int(v.rounded())) bpm")
            }
        case .stress:
            let base = snapshot.stress.stressSeries.isEmpty
                ? [Double(snapshot.stress.averageScore)]
                : snapshot.stress.stressSeries
            pts = makeIntradayPoints(series: base, labels: snapshot.stress.xAxisLabels) { lbl, v in
                tr("\(lbl) · 压力 \(Int(v.rounded()))", "\(lbl) · Stress \(Int(v.rounded()))")
            }
        case .bodyBattery:
            let base = snapshot.stress.bodyBatterySeries.isEmpty
                ? [Double(snapshot.bodyBattery.highestScore), Double(snapshot.bodyBattery.currentScore)]
                : snapshot.stress.bodyBatterySeries
            pts = makeIntradayPoints(series: base, labels: snapshot.stress.xAxisLabels) { lbl, v in
                tr("\(lbl) · 身体电量 \(Int(v.rounded()))", "\(lbl) · Body Battery \(Int(v.rounded()))")
            }
        case .spo2:
            let base = snapshot.spo2Respiration.spo2Series.isEmpty
                ? [Double(snapshot.spo2Respiration.averageSpO2)]
                : snapshot.spo2Respiration.spo2Series
            pts = makeIntradayPoints(series: base, labels: snapshot.spo2Respiration.xAxisLabels) { lbl, v in
                tr("\(lbl) · 血氧 \(Int(v.rounded()))%", "\(lbl) · SpO2 \(Int(v.rounded()))%")
            }
        case .weight:
            let w = snapshot.bodyComposition.weightKg ?? 68.5
            let prev = ((w - snapshot.bodyComposition.deltaKg) * 10).rounded() / 10.0
            pts = [
                MetricTrendPoint(id: "\(todayISO)-prev", dateLabel: tr("上次", "Prev"), primaryValue: prev, goalValue: snapshot.bodyComposition.goalWeightKg, summaryText: tr(String(format: "上次 · %.1f kg", prev), String(format: "Prev · %.1f kg", prev))),
                MetricTrendPoint(id: todayISO, dateLabel: tr("今日", "Today"), primaryValue: w, goalValue: snapshot.bodyComposition.goalWeightKg, summaryText: tr(String(format: "今日 · %.1f kg", w), String(format: "Today · %.1f kg", w))),
            ]
        case .fitnessAge:
            let age = snapshot.fitnessAgeDetail.fitnessAge
            let goal = snapshot.fitnessAgeDetail.achievableAge
            pts = [
                MetricTrendPoint(id: "\(todayISO)-actual", dateLabel: tr("实际", "Actual"), primaryValue: Double(max(18, snapshot.fitnessAgeDetail.chronologicalAge)), secondaryValue: goal > 10 ? goal : nil, summaryText: tr("实际年龄 · \(snapshot.fitnessAgeDetail.chronologicalAge) 岁", "Actual Age · \(snapshot.fitnessAgeDetail.chronologicalAge) yrs")),
                MetricTrendPoint(id: todayISO, dateLabel: tr("身体年龄", "Fit Age"), primaryValue: age, secondaryValue: goal > 10 ? goal : nil, summaryText: tr(String(format: "今日 · 身体年龄 %.1f · 目标 %.1f", age, goal), String(format: "Today · Fit Age %.1f · Goal %.1f", age, goal))),
            ]
        case .steps:
            let bars = snapshot.steps.bars
            if !bars.isEmpty {
                pts = bars.map { b in
                    let lbl = String(format: "%02d:00", b.id % 24)
                    return MetricTrendPoint(id: "\(todayISO)-\(b.id)", dateLabel: lbl, primaryValue: Double(b.steps), goalValue: Double(snapshot.steps.dailyGoal), summaryText: tr("\(lbl) · \(GarminFormatter.groupedInteger(b.steps)) 步", "\(lbl) · \(GarminFormatter.groupedInteger(b.steps)) steps"))
                }
            } else {
                pts = [MetricTrendPoint(id: todayISO, dateLabel: tr("今日", "Today"), primaryValue: Double(snapshot.steps.totalSteps), goalValue: Double(snapshot.steps.dailyGoal), summaryText: tr("今日 · \(snapshot.steps.formattedSteps) 步", "Today · \(snapshot.steps.formattedSteps) steps"))]
            }
        case .calories:
            pts = [
                MetricTrendPoint(id: "\(todayISO)-bmr", dateLabel: tr("静息", "BMR"), primaryValue: Double(snapshot.calories.bmrKcal), secondaryValue: 0, summaryText: tr("静息基础代谢 · \(snapshot.calories.bmrKcal) kcal", "Resting BMR · \(snapshot.calories.bmrKcal) kcal")),
                MetricTrendPoint(id: todayISO, dateLabel: tr("今日总计", "Total"), primaryValue: Double(snapshot.calories.totalKcal), secondaryValue: Double(snapshot.calories.activeKcal), summaryText: tr("今日总计 · \(snapshot.calories.formattedTotal) · 运动 \(snapshot.calories.activeKcal) kcal", "Total · \(snapshot.calories.formattedTotal) · Active \(snapshot.calories.activeKcal) kcal")),
            ]
        case .sleep:
            pts = [
                MetricTrendPoint(id: todayISO, dateLabel: tr("昨晚", "Last Night"), primaryValue: Double(snapshot.sleep.score), summaryText: tr("昨晚 · \(snapshot.sleep.score) 分 · \(snapshot.sleep.chineseDurationText)", "Last Night · \(snapshot.sleep.score) pts · \(snapshot.sleep.totalDurationText)"))
            ]
        case .trainingLoad:
            pts = [
                MetricTrendPoint(id: todayISO, dateLabel: tr("今日", "Today"), primaryValue: Double(snapshot.trainingStatus.sevenDayLoad), secondaryValue: Double(snapshot.trainingStatus.chronicLoad), summaryText: tr("今日 · 短期 \(snapshot.trainingStatus.sevenDayLoad) / 长期 \(snapshot.trainingStatus.chronicLoad)", "Today · Acute \(snapshot.trainingStatus.sevenDayLoad) / Chronic \(snapshot.trainingStatus.chronicLoad)"))
            ]
        case .hydration:
            pts = [
                MetricTrendPoint(id: todayISO, dateLabel: tr("今日", "Today"), primaryValue: Double(snapshot.hydration.intakeML), secondaryValue: Double(snapshot.hydration.goalML), goalValue: Double(snapshot.hydration.goalML), summaryText: tr("今日 · \(snapshot.hydration.intakeML) / \(snapshot.hydration.goalML) ml", "Today · \(snapshot.hydration.intakeML) / \(snapshot.hydration.goalML) ml"))
            ]
        }

        var ds = summarizeTrendPoints(metric: metric, range: .today, points: pts, snapshot: snapshot, selectedYear: nil)
        ds.fetchedAt = Date()
        ds.isHistoricalYear = false
        return ds
    }

    static func makeDemoTrendDataset(
        metric: HomeMetricKind,
        range: MetricTimeRange,
        snapshot: TelemetrySnapshot,
        selectedYear: Int? = nil,
        referenceDate: Date = Date()
    ) -> MetricTrendDataset {
        if range == .today {
            return makeTodayTrendDataset(metric: metric, snapshot: snapshot, referenceDate: referenceDate)
        }

        let window = MetricDateWindow.resolve(range: range, year: selectedYear, referenceDate: referenceDate)
        let count = min(window.dayCount, 48)
        let cal = Calendar(identifier: .gregorian)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = range.dayCount >= 180 ? "yy/MM/dd" : "MM/dd"
        let idFmt = DateFormatter()
        idFmt.locale = Locale(identifier: "en_US_POSIX")
        idFmt.dateFormat = "yyyy-MM-dd"

        let currentYear = cal.component(.year, from: referenceDate)
        let yearOffset = Double(currentYear - (window.selectedYear ?? currentYear))
        let step = Double(max(1, window.dayCount - 1)) / Double(max(1, count - 1))

        var pts: [MetricTrendPoint] = []
        for idx in 0..<count {
            let dayOffset = Int((Double(idx) * step).rounded())
            let d = cal.date(byAdding: .day, value: dayOffset, to: window.startDate) ?? window.endDate
            let revIdx = count - 1 - idx
            let wave = sin(Double(idx) * 0.65 + yearOffset * 1.1)
            let label = fmt.string(from: d)
            let key = idFmt.string(from: d)

            switch metric {
            case .heartRate:
                let rhr = Double(snapshot.heartRate.sevenDayRestingAvgBPM) + (yearOffset * 1.0) + (wave * 2.5).rounded()
                let maxHR = 128.0 + (cos(Double(idx) * 0.8) * 26.0).rounded()
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: rhr, secondaryValue: maxHR, summaryText: "\(label) · 静息 \(Int(rhr)) · 最高 \(Int(maxHR)) bpm"))
            case .calories:
                let bmr = Double(max(1100, snapshot.calories.bmrKcal))
                let active = max(40.0, 320.0 + (wave * 240.0).rounded())
                let total = bmr + active
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: total, secondaryValue: active, summaryText: "\(label) · 总计 \(Int(total)) · 运动 \(Int(active)) kcal"))
            case .stress:
                let avg = max(12.0, Double(snapshot.stress.averageScore) + (wave * 5.0).rounded())
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: avg, summaryText: "\(label) · 均压 \(Int(avg))"))
            case .weight:
                let base = (snapshot.bodyComposition.weightKg ?? 68.5) + yearOffset * 1.4
                let w = ((base + Double(revIdx) * 0.03 + wave * 0.28) * 10).rounded() / 10.0
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: w, goalValue: snapshot.bodyComposition.goalWeightKg, summaryText: String(format: "%@ · %.1f kg", label, w)))
            case .steps:
                let goal = Double(snapshot.steps.dailyGoal)
                let s = max(1500.0, 7400.0 + (wave * 2800.0).rounded())
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: s, goalValue: goal, summaryText: "\(label) · \(GarminFormatter.groupedInteger(Int(s))) 步"))
            case .bodyBattery:
                let high = min(100.0, max(55.0, 82.0 + (wave * 12.0).rounded()))
                let low = max(12.0, 26.0 + (cos(Double(idx)) * 9.0).rounded())
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: high, secondaryValue: low, summaryText: "\(label) · 峰值 \(Int(high)) · 谷值 \(Int(low))"))
            case .sleep:
                let sc = min(98.0, max(62.0, Double(snapshot.sleep.score) + (wave * 7.0).rounded()))
                let hrs = ((7.3 + wave * 0.6) * 10).rounded() / 10.0
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: sc, secondaryValue: hrs * 10, summaryText: String(format: "%@ · %d 分 · %.1fh", label, Int(sc), hrs)))
            case .fitnessAge:
                let age = ((snapshot.fitnessAgeDetail.fitnessAge + yearOffset * 0.6 + Double(revIdx) * 0.02 + wave * 0.2) * 10).rounded() / 10.0
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: age, secondaryValue: snapshot.fitnessAgeDetail.achievableAge, summaryText: String(format: "%@ · 身体年龄 %.1f", label, age)))
            case .trainingLoad:
                let acute = max(120.0, Double(snapshot.trainingStatus.sevenDayLoad) + (wave * 85.0).rounded())
                let chronic = max(180.0, Double(snapshot.trainingStatus.chronicLoad) + (cos(Double(idx) * 0.3) * 28.0).rounded())
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: acute, secondaryValue: chronic, summaryText: "\(label) · 短期 \(Int(acute)) / 长期 \(Int(chronic))"))
            case .spo2:
                let spo2 = min(99.0, max(92.0, Double(snapshot.spo2Respiration.averageSpO2) + (wave * 1.5).rounded()))
                let resp = ((snapshot.spo2Respiration.sleepRespiration + cos(Double(idx)) * 0.8) * 10).rounded() / 10.0
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: spo2, secondaryValue: resp, summaryText: String(format: "%@ · 血氧 %d%% · 呼吸 %.1f", label, Int(spo2), resp)))
            case .hydration:
                let ml = max(800.0, Double(max(1500, snapshot.hydration.intakeML)) + (wave * 550.0).rounded())
                let goal = Double(max(2000, snapshot.hydration.goalML))
                pts.append(MetricTrendPoint(id: key, dateLabel: label, primaryValue: ml, secondaryValue: goal, goalValue: goal, summaryText: "\(label) · \(Int(ml)) / \(Int(goal)) ml"))
            }
        }

        var ds = summarizeTrendPoints(
            metric: metric,
            range: range,
            points: pts,
            snapshot: snapshot,
            selectedYear: window.selectedYear
        )
        ds.fetchedAt = Date()
        ds.isHistoricalYear = !window.includesToday
        return ds
    }

    static func summarizeTrendPoints(
        metric: HomeMetricKind,
        range: MetricTimeRange,
        points: [MetricTrendPoint],
        snapshot: TelemetrySnapshot,
        selectedYear: Int? = nil
    ) -> MetricTrendDataset {
        let prim = points.map(\.primaryValue)
        let avg = prim.isEmpty ? 0 : prim.reduce(0, +) / Double(prim.count)
        let hi = prim.max() ?? 0
        let lo = prim.min() ?? 0

        var result: MetricTrendDataset
        switch metric {
        case .heartRate:
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: range == .today ? "● 今日连续心率 (bpm)" : "● 每日静息心率 (bpm)",
                secondaryLegend: points.contains(where: { ($0.secondaryValue ?? 0) > 0 }) ? "● 每日峰值心率 (bpm)" : nil,
                averageLabel: range == .today ? "今日均心率" : "周期静息均值", averageValue: prim.isEmpty ? "--" : "\(Int(avg.rounded())) bpm",
                highLabel: range == .today ? "今日峰值" : "最高静息", highValue: prim.isEmpty ? "--" : "\(Int(hi.rounded())) bpm",
                lowLabel: range == .today ? "今日最低" : "最低静息", lowValue: prim.isEmpty ? "--" : "\(Int(lo.rounded())) bpm",
                extraLabel: range == .today ? "采样点数" : "有效天数", extraValue: range == .today ? "\(points.count) 点" : "\(points.count) 天"
            )
        case .calories:
            let activeAvg = points.compactMap(\.secondaryValue)
            let actMean = activeAvg.isEmpty ? 0 : Int((activeAvg.reduce(0, +) / Double(activeAvg.count)).rounded())
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 每日总消耗 (kcal)",
                secondaryLegend: "● 运动活跃消耗 (kcal)",
                averageLabel: "日均总消耗", averageValue: prim.isEmpty ? "--" : "\(GarminFormatter.groupedInteger(Int(avg.rounded()))) kcal",
                highLabel: "单日最高", highValue: prim.isEmpty ? "--" : "\(GarminFormatter.groupedInteger(Int(hi.rounded()))) kcal",
                lowLabel: "日均运动消耗", lowValue: "\(GarminFormatter.groupedInteger(actMean)) kcal",
                extraLabel: "周期累计", extraValue: "\(GarminFormatter.groupedInteger(Int(prim.reduce(0, +).rounded()))) kcal"
            )
        case .stress:
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: range == .today ? "● 今日压力采样" : "● 每日平均压力",
                secondaryLegend: points.contains(where: { ($0.secondaryValue ?? 0) > 0 }) ? "● 每日最高压力" : nil,
                averageLabel: range == .today ? "今日均压" : "周期均压", averageValue: prim.isEmpty ? "--" : "\(Int(avg.rounded()))",
                highLabel: "最高压力", highValue: prim.isEmpty ? "--" : "\(Int(hi.rounded()))",
                lowLabel: "最低压力", lowValue: prim.isEmpty ? "--" : "\(Int(lo.rounded()))",
                extraLabel: range == .today ? "采样点数" : "采样天数", extraValue: range == .today ? "\(points.count) 点" : "\(points.count) 天"
            )
        case .weight:
            let delta = (points.last?.primaryValue ?? 0) - (points.first?.primaryValue ?? 0)
            let sign = delta > 0.04 ? "+" : ""
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 体重变化曲线 (kg)",
                secondaryLegend: nil,
                averageLabel: "周期均值", averageValue: prim.isEmpty ? "--" : String(format: "%.1f kg", avg),
                highLabel: "周期最高", highValue: prim.isEmpty ? "--" : String(format: "%.1f kg", hi),
                lowLabel: "周期最低", lowValue: prim.isEmpty ? "--" : String(format: "%.1f kg", lo),
                extraLabel: "区间变化", extraValue: prim.count >= 2 ? String(format: "%@%.1f kg", sign, delta) : "0.0 kg"
            )
        case .steps:
            let metCount = points.filter { pt in
                let g = pt.goalValue ?? Double(snapshot.steps.dailyGoal)
                return g > 0 && pt.primaryValue >= g
            }.count
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 每日总步数",
                secondaryLegend: "● 每日目标线",
                averageLabel: "日均步数", averageValue: prim.isEmpty ? "--" : GarminFormatter.groupedInteger(Int(avg.rounded())),
                highLabel: "单日最高", highValue: prim.isEmpty ? "--" : GarminFormatter.groupedInteger(Int(hi.rounded())),
                lowLabel: "达标天数", lowValue: "\(metCount) / \(points.count) 天",
                extraLabel: "周期总步数", extraValue: GarminFormatter.groupedInteger(Int(prim.reduce(0, +).rounded()))
            )
        case .bodyBattery:
            let lows = points.compactMap(\.secondaryValue)
            let lowMean = lows.isEmpty ? 0 : Int((lows.reduce(0, +) / Double(lows.count)).rounded())
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: range == .today ? "● 今日身体电量" : "● 每日最高电量",
                secondaryLegend: range == .today ? nil : "● 每日最低电量",
                averageLabel: range == .today ? "今日均值" : "平均峰值", averageValue: prim.isEmpty ? "--" : "\(Int(avg.rounded()))",
                highLabel: "最高充能至", highValue: prim.isEmpty ? "--" : "\(Int(hi.rounded()))",
                lowLabel: range == .today ? "今日最低" : "平均谷值", lowValue: range == .today ? (prim.isEmpty ? "--" : "\(Int(lo.rounded()))") : (lowMean > 0 ? "\(lowMean)" : "--"),
                extraLabel: range == .today ? "采样点数" : "统计天数", extraValue: range == .today ? "\(points.count) 点" : "\(points.count) 天"
            )
        case .sleep:
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 睡眠分数 (0–100)",
                secondaryLegend: nil,
                averageLabel: "平均睡眠分", averageValue: prim.isEmpty ? "--" : "\(Int(avg.rounded())) 分",
                highLabel: "最佳睡眠分", highValue: prim.isEmpty ? "--" : "\(Int(hi.rounded())) 分",
                lowLabel: "最低睡眠分", lowValue: prim.isEmpty ? "--" : "\(Int(lo.rounded())) 分",
                extraLabel: "记录晚数", extraValue: "\(points.count) 晚"
            )
        case .fitnessAge:
            let delta = (points.last?.primaryValue ?? 0) - (points.first?.primaryValue ?? 0)
            let sign = delta > 0.04 ? "+" : ""
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 身体年龄趋势",
                secondaryLegend: "● 目标可达成年龄",
                averageLabel: "周期均值", averageValue: prim.isEmpty ? "--" : String(format: "%.1f 岁", avg),
                highLabel: "最高记录", highValue: prim.isEmpty ? "--" : String(format: "%.1f 岁", hi),
                lowLabel: "最佳记录", lowValue: prim.isEmpty ? "--" : String(format: "%.1f 岁", lo),
                extraLabel: "区间变化", extraValue: prim.count >= 2 ? String(format: "%@%.1f 岁", sign, delta) : "0.0 岁"
            )
        case .trainingLoad:
            let chronics = points.compactMap(\.secondaryValue)
            let chrAvg = chronics.isEmpty ? 0 : Int((chronics.reduce(0, +) / Double(chronics.count)).rounded())
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 短期负荷 (7日 Acute)",
                secondaryLegend: "● 长期负荷 (28日 Chronic)",
                averageLabel: "平均短期负荷", averageValue: prim.isEmpty ? "--" : "\(Int(avg.rounded()))",
                highLabel: "峰值短期负荷", highValue: prim.isEmpty ? "--" : "\(Int(hi.rounded()))",
                lowLabel: "平均长期负荷", lowValue: chrAvg > 0 ? "\(chrAvg)" : "--",
                extraLabel: "当前负荷比", extraValue: snapshot.trainingStatus.acwrText
            )
        case .spo2:
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 每日平均血氧 SpO2 (%)",
                secondaryLegend: points.contains(where: { ($0.secondaryValue ?? 0) > 0 }) ? "● 每日最低血氧 (%)" : nil,
                averageLabel: "周期平均血氧", averageValue: prim.isEmpty ? "--" : "\(Int(avg.rounded()))%",
                highLabel: "最高日均", highValue: prim.isEmpty ? "--" : "\(Int(hi.rounded()))%",
                lowLabel: "最低日均", lowValue: prim.isEmpty ? "--" : "\(Int(lo.rounded()))%",
                extraLabel: "睡眠呼吸均值", extraValue: String(format: "%.1f 次/分", snapshot.spo2Respiration.sleepRespiration)
            )
        case .hydration:
            let metCount = points.filter { pt in
                let g = pt.goalValue ?? Double(snapshot.hydration.goalML)
                return g > 0 && pt.primaryValue >= g
            }.count
            result = MetricTrendDataset(
                metric: metric, range: range, points: points,
                primaryLegend: "● 每日饮水量 (ml)",
                secondaryLegend: "● 饮水目标线 (ml)",
                averageLabel: "日均饮水", averageValue: prim.isEmpty ? "--" : "\(GarminFormatter.groupedInteger(Int(avg.rounded()))) ml",
                highLabel: "单日最高", highValue: prim.isEmpty ? "--" : "\(GarminFormatter.groupedInteger(Int(hi.rounded()))) ml",
                lowLabel: "达标天数", lowValue: "\(metCount) / \(points.count) 天",
                extraLabel: "今日汗液估算", extraValue: "\(snapshot.hydration.sweatLossML) ml"
            )
        }
        result.selectedYear = selectedYear
        return result
    }
}
