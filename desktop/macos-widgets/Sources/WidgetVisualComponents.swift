import SwiftUI
import WidgetKit

struct PrecisionReadinessRing: View {
    let score: Int
    let hasScore: Bool
    let size: CGFloat
    let lineWidth: CGFloat
    let palette: CarbonWidgetPalette

    private var fraction: Double {
        guard hasScore && score > 0 else { return 0 }
        return min(max(Double(score) / 100.0, 0.04), 1.0)
    }

    private var accentColor: Color {
        palette.readinessColor(score: score, hasScore: hasScore)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(palette.hairline.opacity(1.5), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: fraction)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [accentColor.opacity(0.65), accentColor]),
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .widgetAccentable()

            VStack(spacing: 0) {
                Text(hasScore && score > 0 ? "\(score)" : "--")
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .minimumScaleFactor(0.75)
                Text("/100")
                    .font(.system(size: max(8.5, size * 0.13), weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textMuted)
            }
        }
        .frame(width: size, height: size)
    }
}

struct MiniTelemetrySparkline: View {
    let values: [Double]
    let strokeColor: Color
    let showFill: Bool

    var body: some View {
        GeometryReader { geo in
            let pts = normalizedPoints(in: geo.size)
            if pts.count >= 2 {
                ZStack {
                    if showFill {
                        Path { path in
                            path.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                            path.addLine(to: pts[0])
                            for pt in pts.dropFirst() {
                                path.addLine(to: pt)
                            }
                            path.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: geo.size.height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [strokeColor.opacity(0.24), strokeColor.opacity(0.01)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }

                    Path { path in
                        path.move(to: pts[0])
                        for pt in pts.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(strokeColor, style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
                    .widgetAccentable()

                    if let last = pts.last {
                        Circle()
                            .fill(strokeColor)
                            .frame(width: 4.5, height: 4.5)
                            .position(last)
                            .widgetAccentable()
                    }
                }
            } else {
                Capsule()
                    .fill(strokeColor.opacity(0.25))
                    .frame(height: 2)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
        }
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard values.count >= 2, size.width > 4, size.height > 4 else { return [] }
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 1
        let span = max(maxVal - minVal, 1.0)
        let padY: CGFloat = 2.5
        let usableH = max(size.height - padY * 2, 1)

        return values.enumerated().map { idx, v in
            let x = CGFloat(idx) / CGFloat(values.count - 1) * size.width
            let norm = (v - minVal) / span
            let y = size.height - padY - CGFloat(norm) * usableH
            return CGPoint(x: x, y: y)
        }
    }
}

struct SleepHypnogramBar: View {
    let stages: [WidgetSleepStage]
    let palette: CarbonWidgetPalette

    var body: some View {
        let total = max(stages.reduce(0.0) { $0 + max($1.weight, 0.1) }, 0.1)
        GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(Array(stages.enumerated()), id: \.offset) { _, st in
                    let frac = max(st.weight, 0.1) / total
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(stageColor(st.kind))
                        .frame(width: max(2, (geo.size.width - CGFloat(max(0, stages.count - 1)) * 1.5) * frac))
                }
            }
        }
        .frame(height: 6)
    }

    private func stageColor(_ kind: String) -> Color {
        switch kind {
        case "deep": return palette.deepBlue
        case "rem": return palette.emerald
        case "awake": return palette.amber
        default: return palette.textMuted.opacity(0.45)
        }
    }
}

struct RhythmHeatmapStrip: View {
    let cells: [Int]
    let palette: CarbonWidgetPalette

    var body: some View {
        let normalized = cells.count == 28 ? cells : Array(repeating: 0, count: 28)
        VStack(spacing: 2.5) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 2.5) {
                    ForEach(0..<7, id: \.self) { col in
                        let level = normalized[row * 7 + col]
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(cellColor(level))
                            .frame(width: 9, height: 6)
                    }
                }
            }
        }
    }

    private func cellColor(_ level: Int) -> Color {
        switch level {
        case 4: return palette.emerald
        case 3: return palette.emerald.opacity(0.76)
        case 2: return palette.emerald.opacity(0.50)
        case 1: return palette.emerald.opacity(0.28)
        default: return palette.hairline.opacity(1.2)
        }
    }
}

struct WidgetBackgroundSurface: View {
    let palette: CarbonWidgetPalette

    var body: some View {
        LinearGradient(
            colors: [palette.backgroundTop, palette.backgroundBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
