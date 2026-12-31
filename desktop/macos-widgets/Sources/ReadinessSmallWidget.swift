import SwiftUI
import WidgetKit

struct ReadinessSmallWidgetView: View {
    let entry: CarbonTrackEntry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var palette: CarbonWidgetPalette {
        CarbonWidgetPalette(
            isDark: colorScheme == .dark,
            isAccented: renderingMode != .fullColor
        )
    }

    private var snap: WidgetTelemetrySnapshot { entry.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Header: Watch & Sync Time
            HStack(spacing: 4) {
                Circle()
                    .fill(snap.isConnected ? palette.emerald : palette.amber)
                    .frame(width: 5.5, height: 5.5)
                    .widgetAccentable()
                Text(snap.watchModel)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(snap.syncedAtText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textMuted)
            }

            Spacer(minLength: 4)

            // Center Hero: Readiness Ring + Tier Pill
            HStack(spacing: 10) {
                PrecisionReadinessRing(
                    score: snap.readinessScore,
                    hasScore: snap.readinessHasScore,
                    size: 62,
                    lineWidth: 6,
                    palette: palette
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(snap.tr("准备度", "Readiness"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.textSecondary)

                    Text(snap.readinessTier)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.readinessColor(score: snap.readinessScore, hasScore: snap.readinessHasScore))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .widgetAccentable()

                    Text("HRV \(snap.hrvMs)ms")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            // Bottom Dual Metric Strip: Body Battery + Resting HR
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 3) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(palette.emerald)
                            .widgetAccentable()
                        Text(snap.tr("电量", "Battery"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(snap.bodyBattery)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text("%")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.tileFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.hairline, lineWidth: 0.75)
                        )
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(palette.coral)
                            .widgetAccentable()
                        Text(snap.tr("静息", "RHR"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(snap.restingHr)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text("bpm")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.tileFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.hairline, lineWidth: 0.75)
                        )
                )
            }
        }
        .padding(13)
        .widgetURL(URL(string: "carbontrack://open?tab=today"))
        .containerBackground(for: .widget) {
            WidgetBackgroundSurface(palette: palette)
        }
    }
}

struct CarbonTrackReadinessWidget: Widget {
    static let kind = "com.beace.carbontrack.widget.readiness"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: CarbonTrackTimelineProvider()) { entry in
            ReadinessSmallWidgetView(entry: entry)
        }
        .configurationDisplayName("准备度与身体电量 · Readiness")
        .description("单格展示训练准备度圆环、身体电量、静息心率与夜间 HRV。")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}
