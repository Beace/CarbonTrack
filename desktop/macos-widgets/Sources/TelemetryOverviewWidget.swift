import SwiftUI
import WidgetKit

struct TelemetryOverviewWidgetView: View {
    let entry: CarbonTrackEntry
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var envFamily
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var family: WidgetFamily {
        familyOverride ?? envFamily
    }

    private var palette: CarbonWidgetPalette {
        CarbonWidgetPalette(
            isDark: colorScheme == .dark,
            isAccented: renderingMode != .fullColor
        )
    }

    private var snap: WidgetTelemetrySnapshot { entry.snapshot }

    var body: some View {
        Group {
            if family == .systemLarge {
                largeLayout
            } else {
                mediumLayout
            }
        }
        .widgetURL(URL(string: "carbontrack://open?tab=today"))
        .containerBackground(for: .widget) {
            WidgetBackgroundSurface(palette: palette)
        }
    }

    private var compactSleepDuration: String {
        snap.sleepDurationText
            .replacingOccurrences(of: "时", with: "h")
            .replacingOccurrences(of: "分", with: "m")
            .replacingOccurrences(of: " ", with: "")
    }

    // MARK: - Medium (2×1 Desktop Cockpit)

    private var mediumLayout: some View {
        HStack(spacing: 9) {
            // Left Hero Column: Readiness Ring + HRV + Sync Badge
            VStack(alignment: .center, spacing: 4) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(snap.isConnected ? palette.emerald : palette.amber)
                        .frame(width: 5, height: 5)
                        .widgetAccentable()
                    Text("CarbonTrack")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                PrecisionReadinessRing(
                    score: snap.readinessScore,
                    hasScore: snap.readinessHasScore,
                    size: 62,
                    lineWidth: 6,
                    palette: palette
                )

                Text(snap.readinessTier)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(palette.readinessColor(score: snap.readinessScore, hasScore: snap.readinessHasScore))
                    .lineLimit(1)
                    .widgetAccentable()

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Text("HRV \(snap.hrvMs)")
                    Text("·")
                    Text(snap.syncedAtText)
                }
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .frame(width: 96)
            .padding(.vertical, 8)
            .padding(.horizontal, 5)
            .background(tileBackground(cornerRadius: 12))

            // Right 2×2 Metric Matrix
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    // 1. Resting HR + Mini 4h Sparkline
                    metricTile(
                        icon: "heart.fill",
                        iconColor: palette.coral,
                        label: snap.tr("心率", "HR"),
                        trailing: "\(snap.minHr)–\(snap.peakHr)"
                    ) {
                        HStack(alignment: .bottom, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(snap.restingHr)")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text("bpm")
                                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .layoutPriority(1)
                            MiniTelemetrySparkline(
                                values: snap.hrSeries,
                                strokeColor: palette.coral,
                                showFill: true
                            )
                            .frame(minWidth: 34, maxWidth: .infinity, minHeight: 18, maxHeight: 18)
                        }
                    }

                    // 2. Body Battery
                    metricTile(
                        icon: "bolt.fill",
                        iconColor: palette.emerald,
                        label: snap.tr("电量", "Battery"),
                        trailing: "+\(snap.bodyBatteryCharge)/-\(snap.bodyBatteryDrain)"
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(snap.bodyBattery)")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text("/100")
                                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                                    .lineLimit(1)
                            }
                            progressTrack(fraction: Double(snap.bodyBattery) / 100.0, tint: palette.emerald)
                        }
                    }
                }

                HStack(spacing: 7) {
                    // 3. Daily Steps
                    metricTile(
                        icon: "figure.walk",
                        iconColor: palette.coral,
                        label: snap.tr("步数", "Steps"),
                        trailing: "\(snap.stepsPercent)%"
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(formattedNumber(snap.steps))
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            progressTrack(
                                fraction: snap.stepsProgress,
                                tint: snap.stepsPercent >= 100 ? palette.emerald : palette.coral
                            )
                        }
                    }

                    // 4. Last Sleep
                    metricTile(
                        icon: "moon.stars.fill",
                        iconColor: palette.emerald,
                        label: snap.tr("睡眠", "Sleep"),
                        trailing: compactSleepDuration
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(snap.sleepScore)")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(snap.tr("分", "pts"))
                                    .font(.system(size: 8.5, weight: .medium))
                                    .foregroundStyle(palette.textMuted)
                                    .lineLimit(1)
                            }
                            SleepHypnogramBar(stages: snap.sleepStages, palette: palette)
                        }
                    }
                }
            }
        }
        .padding(11)
    }

    // MARK: - Large (2×2 Full Telemetry Cockpit)

    private var largeLayout: some View {
        VStack(spacing: 9) {
            // Row 1: Readiness Hero Banner
            HStack(spacing: 12) {
                PrecisionReadinessRing(
                    score: snap.readinessScore,
                    hasScore: snap.readinessHasScore,
                    size: 62,
                    lineWidth: 6,
                    palette: palette
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(snap.tr("训练准备度", "Training Readiness"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)

                        Text(snap.readinessTier)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.readinessColor(score: snap.readinessScore, hasScore: snap.readinessHasScore))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(
                                    palette.readinessColor(score: snap.readinessScore, hasScore: snap.readinessHasScore).opacity(0.14)
                                )
                            )
                            .widgetAccentable()

                        Spacer(minLength: 4)

                        Text("\(snap.watchModel) · \(snap.syncedAtText)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textMuted)
                    }

                    Text(snap.readinessAdvice)
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)

                    HStack(spacing: 12) {
                        Text("HRV \(snap.hrvMs) ms · \(snap.hrvStatus)")
                        Text("ACWR \(String(format: "%.2f", snap.acwr))")
                        Text(snap.tr("压力 \(snap.stressAvg)", "Stress \(snap.stressAvg)"))
                    }
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textMuted)
                }
            }
            .padding(10)
            .background(tileBackground(cornerRadius: 13))

            // Row 2: 2×2 Rich Metric Grid
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    // Heart Rate with 4h curve
                    metricTile(
                        icon: "heart.fill",
                        iconColor: palette.coral,
                        label: snap.tr("心率", "Heart Rate"),
                        trailing: snap.tr("最新 \(snap.currentHr)", "Now \(snap.currentHr)")
                    ) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(snap.restingHr)")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                Text(snap.tr("bpm 静息", "bpm rest"))
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.textMuted)
                                Spacer(minLength: 2)
                                Text("\(snap.minHr)–\(snap.peakHr)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                            }
                            MiniTelemetrySparkline(
                                values: snap.hrSeries,
                                strokeColor: palette.coral,
                                showFill: true
                            )
                            .frame(height: 26)
                        }
                    }

                    // Body Battery with intraday spline
                    metricTile(
                        icon: "bolt.fill",
                        iconColor: palette.emerald,
                        label: snap.tr("身体电量", "Body Battery"),
                        trailing: "+\(snap.bodyBatteryCharge) / -\(snap.bodyBatteryDrain)"
                    ) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(snap.bodyBattery)")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                Text("/100")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                                Spacer(minLength: 2)
                                Text("\(snap.bodyBatteryLow)–\(snap.bodyBatteryHigh)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                            }
                            MiniTelemetrySparkline(
                                values: snap.bodyBatterySeries,
                                strokeColor: palette.emerald,
                                showFill: true
                            )
                            .frame(height: 26)
                        }
                    }
                }

                HStack(spacing: 8) {
                    // Steps + Goal Progress
                    metricTile(
                        icon: "figure.walk",
                        iconColor: palette.coral,
                        label: snap.tr("今日步数", "Daily Steps"),
                        trailing: "\(snap.stepsPercent)%"
                    ) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(formattedNumber(snap.steps))
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                Text("/ \(formattedNumber(snap.stepsGoal))")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                            }
                            progressTrack(
                                fraction: snap.stepsProgress,
                                tint: snap.stepsPercent >= 100 ? palette.emerald : palette.coral
                            )
                            Text(
                                snap.tr(
                                    "\(String(format: "%.1f", snap.distanceKm)) km · 近7天达标 \(snap.stepsWeekHit)/\(snap.stepsWeekTotal)",
                                    "\(String(format: "%.1f", snap.distanceKm)) km · \(snap.stepsWeekHit)/\(snap.stepsWeekTotal) hit"
                                )
                            )
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                        }
                    }

                    // Sleep Score + Stage Hypnogram
                    metricTile(
                        icon: "moon.stars.fill",
                        iconColor: palette.emerald,
                        label: snap.tr("昨晚睡眠", "Last Sleep"),
                        trailing: snap.localizedSleepDuration
                    ) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("\(snap.sleepScore)")
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                Text(snap.tr("分", "pts"))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(palette.textMuted)
                                Spacer(minLength: 2)
                                Text("\(snap.sleepBedtime)–\(snap.sleepWakeTime)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(palette.textMuted)
                            }
                            SleepHypnogramBar(stages: snap.sleepStages, palette: palette)
                            Text(
                                snap.tr(
                                    "深 \(snap.deepText) · REM \(snap.remText)",
                                    "Deep \(snap.deepText) · REM \(snap.remText)"
                                )
                            )
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                        }
                    }
                }
            }

            // Row 3: 28D Rhythm Heatmap + Latest Workout Link
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    RhythmHeatmapStrip(cells: snap.rhythm28Days, palette: palette)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.tr("28天节律", "28D Rhythm"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        Text(snap.tr("\(snap.sessions28d) 次训练", "\(snap.sessions28d) sessions"))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(tileBackground(cornerRadius: 11))

                if let latest = snap.latestActivity {
                    let latestCard = HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snap.tr("最近运动 · \(latest.dateText)", "Latest · \(latest.dateText)"))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(1)
                            Text(latest.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(latest.metricText)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.emerald)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .widgetAccentable()
                            Text(latest.durationText)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(tileBackground(cornerRadius: 11))

                    if familyOverride == nil {
                        Link(destination: URL(string: "carbontrack://open?tab=activities")!) {
                            latestCard
                        }
                    } else {
                        latestCard
                    }
                }
            }
        }
        .padding(12)
    }

    // MARK: - Helpers

    @ViewBuilder
    private func metricTile<Content: View>(
        icon: String,
        iconColor: Color,
        label: String,
        trailing: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .widgetAccentable()
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(trailing)
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(1)
            }
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(tileBackground(cornerRadius: 11))
    }

    private func tileBackground(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(palette.tileFill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(palette.hairline, lineWidth: 0.75)
            )
    }

    private func progressTrack(fraction: Double, tint: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.hairline.opacity(1.5))
                Capsule()
                    .fill(tint)
                    .frame(width: max(4, geo.size.width * min(max(fraction, 0), 1)))
                    .widgetAccentable()
            }
        }
        .frame(height: 5)
    }

    private func formattedNumber(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

struct CarbonTrackOverviewWidget: Widget {
    static let kind = "com.beace.carbontrack.widget.overview"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: CarbonTrackTimelineProvider()) { entry in
            TelemetryOverviewWidgetView(entry: entry)
        }
        .configurationDisplayName("CarbonTrack 综合遥测卡")
        .description("桌面常驻展示训练准备度、静息心率曲线、身体电量、今日步数与昨晚睡眠。")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
