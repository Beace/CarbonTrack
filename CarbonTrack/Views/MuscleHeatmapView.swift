import SwiftUI

// MARK: - 1. Pro Anatomical Muscle Palette (Shared by Live Detail Card & 3x Retina Share Poster)

nonisolated struct AnatomicalMusclePalette: Sendable {
    var primaryHi: Color
    var primaryCore: Color
    var primaryRim: Color
    var secondaryHi: Color
    var secondaryCore: Color
    var secondaryRim: Color
    var baseBodyTop: Color
    var baseBodyBottom: Color
    var inactiveMuscleFill: Color
    var fasciaStroke: Color
    var chassisRimStroke: Color
    var gridHairline: Color

    @MainActor
    static var liveTheme: AnatomicalMusclePalette {
        func dyn(dark: UInt32, light: UInt32) -> Color {
            Color(uiColor: CarbonTheme.dynamicUIColor(dark: dark, light: light))
        }
        return AnatomicalMusclePalette(
            primaryHi: dyn(dark: 0xFF7B67, light: 0xF24941),
            primaryCore: CarbonTheme.primary,
            primaryRim: dyn(dark: 0xFFA494, light: 0xB81611),
            secondaryHi: dyn(dark: 0xFFD089, light: 0xE8941E),
            secondaryCore: CarbonTheme.tertiary,
            secondaryRim: dyn(dark: 0xFFE2B3, light: 0x9E5900),
            baseBodyTop: dyn(dark: 0x23242B, light: 0xDDE2EC),
            baseBodyBottom: dyn(dark: 0x18191F, light: 0xCFD6E3),
            inactiveMuscleFill: dyn(dark: 0x2A2B34, light: 0xD3DAE6),
            fasciaStroke: dyn(dark: 0x121317, light: 0xF3F5FA),
            chassisRimStroke: dyn(dark: 0x3D3F4B, light: 0xB8C1D1),
            gridHairline: CarbonTheme.outlineVariant.opacity(0.42)
        )
    }
}

// MARK: - 2. Garmin × Fitbod Style Sculpted Front & Back Anatomical Muscle Activation Heatmap Card

struct MuscleHeatmapCard: View {
    let activations: [MuscleActivationItem]
    let totalVolumeText: String

    @State private var focusedMuscle: MuscleGroupKind? = nil

    private var formattedVolume: String {
        ActivityPosterBuilder.formatVolumeText(totalVolumeText)
    }

    private var focusedActivation: MuscleActivationItem? {
        guard let focusedMuscle else { return nil }
        return activations.first(where: { $0.group == focusedMuscle })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(tr("全身目标肌群热力图", "Target Muscle Map"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(tr("总容量 \(formattedVolume)", "Vol \(formattedVolume)"))
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.secondary)
            }

            // Dual Front & Back Sculpted Anatomical Silhouettes Stage
            ZStack(alignment: .top) {
                CarbonTheme.surfaceContainerLowest
                CarbonWeaveBackground()

                VStack(spacing: 6) {
                    if let focused = focusedMuscle {
                        HStack(spacing: 6) {
                            Circle()
                                .fill((focusedActivation?.isPrimary ?? false) ? CarbonTheme.primary : CarbonTheme.tertiary)
                                .frame(width: 7, height: 7)
                            Text(focused.chineseName)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(CarbonTheme.onSurface)
                            if let act = focusedActivation {
                                Text("·")
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                Text(act.isPrimary ? tr("主发力", "Primary") : tr("协同辅助", "Secondary"))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(act.isPrimary ? CarbonTheme.primary : CarbonTheme.tertiary)
                                Text(tr("\(act.setsCount)组 · \(act.repsCount)次", "\(act.setsCount)s · \(act.repsCount)r"))
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CarbonTheme.secondary)
                            } else {
                                Text(tr("本次未直接刺激", "Not targeted"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            Spacer(minLength: 4)
                            Button {
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.press) {
                                    focusedMuscle = nil
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(CarbonTheme.surfaceContainerHigh.opacity(0.95), in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CarbonTheme.primary.opacity(0.45), lineWidth: 1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    HStack(spacing: 8) {
                        VStack(spacing: 4) {
                            AnatomicalMuscleFigureView(
                                isFront: true,
                                activations: activations,
                                palette: .liveTheme,
                                focusedGroup: focusedMuscle,
                                showCalibrationGrid: true
                            ) { tapped in
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.press) {
                                    focusedMuscle = (focusedMuscle == tapped) ? nil : tapped
                                }
                            }
                            .frame(height: 214)

                            Text(tr("正面解剖肌群", "ANTERIOR"))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .tracking(0.6)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity)

                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.clear, CarbonTheme.outlineVariant.opacity(0.85), .clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 1, height: 184)

                        VStack(spacing: 4) {
                            AnatomicalMuscleFigureView(
                                isFront: false,
                                activations: activations,
                                palette: .liveTheme,
                                focusedGroup: focusedMuscle,
                                showCalibrationGrid: true
                            ) { tapped in
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.press) {
                                    focusedMuscle = (focusedMuscle == tapped) ? nil : tapped
                                }
                            }
                            .frame(height: 214)

                            Text(tr("背面解剖肌群", "POSTERIOR"))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .tracking(0.6)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, focusedMuscle == nil ? 10 : 2)
                    .padding(.bottom, 10)
                    .padding(.horizontal, 8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                    .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }

            // Legend + Interactive Activated Muscle Chips
            HStack(spacing: CarbonTheme.Spacing.sm) {
                legendBadge(CarbonTheme.primary, tr("主发力肌群", "Primary"))
                legendBadge(CarbonTheme.tertiary, tr("协同辅助肌群", "Secondary"))
                legendBadge(CarbonTheme.surfaceContainerHighest, tr("未刺激", "Inactive"))
                Spacer(minLength: 0)
                Text(tr("点击肌群可定位", "Tap to inspect"))
                    .font(.system(size: 10, design: .monospaced))
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant.opacity(0.8))
            }

            if !activations.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(activations) { item in
                            let isPicked = focusedMuscle == item.group
                            let tint = item.isPrimary ? CarbonTheme.primary : CarbonTheme.tertiary
                            Button {
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.press) {
                                    focusedMuscle = isPicked ? nil : item.group
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(tint)
                                        .frame(width: 7, height: 7)
                                    Text(item.group.chineseName)
                                        .font(CarbonTheme.Typography.labelSm)
                                        .foregroundStyle(CarbonTheme.onSurface)
                                    Text(tr("\(item.setsCount)组 · \(item.repsCount)次", "\(item.setsCount)s · \(item.repsCount)r"))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(isPicked ? tint : CarbonTheme.onSurfaceVariant)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isPicked ? tint.opacity(0.16) : CarbonTheme.surfaceContainerHigh,
                                    in: Capsule()
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(
                                            tint.opacity(isPicked ? 0.95 : 0.45),
                                            lineWidth: isPicked ? 1.4 : 1
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary)
    }

    private func legendBadge(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2.5).fill(color).frame(width: 10, height: 10)
            Text(text)
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
        }
    }
}

// MARK: - 3. Sculpted Multi-Head Cubic-Bézier Anatomical Muscle Renderer (`120 × 240` Normalized Space)

struct AnatomicalMuscleFigureView: View {
    let isFront: Bool
    let activations: [MuscleActivationItem]
    let palette: AnatomicalMusclePalette
    var focusedGroup: MuscleGroupKind? = nil
    var showCalibrationGrid: Bool = false
    var onTapMuscle: ((MuscleGroupKind) -> Void)? = nil

    private func activation(for group: MuscleGroupKind) -> MuscleActivationItem? {
        activations.first(where: { $0.group == group })
    }

    private func activationIntensity(for group: MuscleGroupKind) -> Double {
        activation(for: group)?.intensity ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                drawFigure(context: &context, size: size)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                guard let onTapMuscle else { return }
                if let hit = hitTestMuscle(at: location, in: geo.size) {
                    onTapMuscle(hit)
                }
            }
        }
    }

    private static func layoutMetrics(for size: CGSize) -> (cx: CGFloat, oy: CGFloat, scale: CGFloat) {
        let scale = min(size.width / 104.0, size.height / 236.0)
        let cx = size.width * 0.5
        let oy = (size.height - 236.0 * scale) * 0.5
        return (cx, oy, scale)
    }

    static func hitTest(isFront: Bool, at location: CGPoint, in size: CGSize) -> MuscleGroupKind? {
        let (cx, oy, scale) = layoutMetrics(for: size)
        guard scale > 0 else { return nil }
        let shapes = isFront ? anteriorMuscles : posteriorMuscles
        for spec in shapes.reversed() {
            for sign: CGFloat in [-1.0, 1.0] {
                let path = buildMirroredPath(spec.segments, start: spec.start, sign: sign, cx: cx, oy: oy, scale: scale)
                if path.contains(location) {
                    if let group = spec.group {
                        return group
                    }
                }
            }
        }
        return nil
    }

    static var coveredMuscleGroups: Set<MuscleGroupKind> {
        Set((anteriorMuscles + posteriorMuscles).compactMap(\.group))
    }

    private func layoutTransform(for size: CGSize) -> (cx: CGFloat, oy: CGFloat, scale: CGFloat) {
        Self.layoutMetrics(for: size)
    }

    private func hitTestMuscle(at location: CGPoint, in size: CGSize) -> MuscleGroupKind? {
        Self.hitTest(isFront: isFront, at: location, in: size)
    }

    private func drawFigure(context: inout GraphicsContext, size: CGSize) {
        let (cx, oy, s) = layoutTransform(for: size)

        func p(_ dx: CGFloat, _ y: CGFloat, sign: CGFloat = 1.0) -> CGPoint {
            CGPoint(x: cx + sign * dx * s, y: oy + y * s)
        }

        // Layer 0: Subtle Motorsport Telemetry Calibration Axis & Scan Ticks
        if showCalibrationGrid {
            var axis = Path()
            axis.move(to: p(0, 4))
            axis.addLine(to: p(0, 232))
            context.stroke(axis, with: .color(palette.gridHairline), style: StrokeStyle(lineWidth: 0.7, dash: [2, 4]))

            for yTick: CGFloat in [46, 108, 173] {
                var hTick = Path()
                hTick.move(to: p(-44, yTick))
                hTick.addLine(to: p(44, yTick))
                context.stroke(hTick, with: .color(palette.gridHairline.opacity(0.65)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 5]))
            }
        }

        // Layer 0.5: Bioluminescent Radial Aura Behind Active Muscle Regions
        let activeZones: [(MuscleGroupKind, CGFloat, CGFloat, CGFloat)] = isFront
            ? [
                (.shoulders, 27, 54, 18),
                (.chest, 11, 57, 20),
                (.biceps, 29, 77, 16),
                (.forearms, 32, 106, 14),
                (.core, 8, 88, 22),
                (.quads, 14, 140, 26),
                (.calves, 13, 196, 18),
            ]
            : [
                (.shoulders, 27, 54, 18),
                (.back, 12, 65, 26),
                (.lowerBack, 6, 92, 16),
                (.triceps, 29, 77, 16),
                (.forearms, 32, 106, 14),
                (.glutes, 12, 118, 20),
                (.hamstrings, 13, 150, 23),
                (.calves, 13, 194, 19),
            ]

        for (grp, gx, gy, gr) in activeZones {
            guard let act = activation(for: grp), act.intensity > 0 else { continue }
            if let focusedGroup, focusedGroup != grp { continue }
            let glowColor = act.isPrimary ? palette.primaryCore : palette.secondaryCore
            let val = act.intensity
            let radius = gr * s
            for sign: CGFloat in [-1.0, 1.0] {
                let center = p(gx, gy, sign: sign)
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(colors: [glowColor.opacity(0.24 * val), .clear]),
                        center: center,
                        startRadius: 0,
                        endRadius: radius
                    )
                )
            }
        }

        // Layer 1: Continuous Sculpted Athletic Chassis Silhouette (Head, Neck, Torso, Hands, Knees, Feet)
        let chassisPath = Self.buildSymmetricOutline(Self.fullBodyHalfOutline, start: CGPoint(x: 0, y: 7.0), cx: cx, oy: oy, scale: s)
        context.fill(
            chassisPath,
            with: .linearGradient(
                Gradient(colors: [palette.baseBodyTop, palette.baseBodyBottom]),
                startPoint: CGPoint(x: cx, y: oy + 6 * s),
                endPoint: CGPoint(x: cx, y: oy + 232 * s)
            )
        )
        context.stroke(chassisPath, with: .color(palette.chassisRimStroke), lineWidth: max(0.8, 0.95 * s))

        // Subtle Anatomical Cranial / Jawline / Knee Joint Detail Lines
        for sign: CGFloat in [-1.0, 1.0] {
            var jaw = Path()
            if isFront {
                jaw.move(to: p(0, 34.4, sign: sign))
                jaw.addCurve(
                    to: p(7.6, 28.8, sign: sign),
                    control1: p(3.2, 34.4, sign: sign),
                    control2: p(6.2, 32.2, sign: sign)
                )
            } else {
                jaw.move(to: p(0, 29.8, sign: sign))
                jaw.addCurve(
                    to: p(7.4, 27.2, sign: sign),
                    control1: p(3.0, 29.8, sign: sign),
                    control2: p(5.8, 28.8, sign: sign)
                )
            }
            context.stroke(jaw, with: .color(palette.chassisRimStroke.opacity(0.75)), lineWidth: max(0.6, 0.75 * s))

            // Knee patella / popliteal contour arc
            var knee = Path()
            knee.move(to: p(8.2, 173.5, sign: sign))
            knee.addQuadCurve(to: p(17.6, 173.5, sign: sign), control: p(12.9, isFront ? 177.2 : 171.2, sign: sign))
            context.stroke(knee, with: .color(palette.chassisRimStroke.opacity(0.6)), lineWidth: max(0.55, 0.7 * s))
        }

        // Layer 2: Multi-Head Sculpted Muscle Bellies (Symmetric Left & Right)
        let specs = isFront ? Self.anteriorMuscles : Self.posteriorMuscles
        for spec in specs {
            let matchedActivation: MuscleActivationItem? = if let grp = spec.group {
                activation(for: grp)
            } else if let proxy = spec.synergistGroup {
                activation(for: proxy)
            } else {
                nil
            }
            let isDimmedByFocus: Bool = if let focusedGroup {
                spec.group != focusedGroup
            } else {
                false
            }
            let isFocusedTarget = (focusedGroup != nil && spec.group == focusedGroup)

            for sign: CGFloat in [-1.0, 1.0] {
                let path = Self.buildMirroredPath(spec.segments, start: spec.start, sign: sign, cx: cx, oy: oy, scale: s)
                let bounds = path.boundingRect

                if let act = matchedActivation, act.isPrimary {
                    let opacity = isDimmedByFocus ? 0.34 : 0.96
                    context.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [
                                palette.primaryHi.opacity(opacity),
                                palette.primaryCore.opacity(opacity),
                            ]),
                            startPoint: CGPoint(x: bounds.midX, y: bounds.minY),
                            endPoint: CGPoint(x: bounds.midX, y: bounds.maxY)
                        )
                    )
                    context.stroke(
                        path,
                        with: .color(isFocusedTarget ? .white : palette.primaryRim.opacity(isDimmedByFocus ? 0.35 : 0.88)),
                        lineWidth: max(0.65, (isFocusedTarget ? 1.45 : 0.85) * s)
                    )
                } else if matchedActivation != nil {
                    let opacity = isDimmedByFocus ? 0.28 : 0.86
                    context.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [
                                palette.secondaryHi.opacity(opacity),
                                palette.secondaryCore.opacity(opacity),
                            ]),
                            startPoint: CGPoint(x: bounds.midX, y: bounds.minY),
                            endPoint: CGPoint(x: bounds.midX, y: bounds.maxY)
                        )
                    )
                    context.stroke(
                        path,
                        with: .color(isFocusedTarget ? .white : palette.secondaryRim.opacity(isDimmedByFocus ? 0.30 : 0.78)),
                        lineWidth: max(0.6, (isFocusedTarget ? 1.4 : 0.8) * s)
                    )
                } else {
                    context.fill(path, with: .color(palette.inactiveMuscleFill.opacity(isFocusedTarget ? 0.95 : 0.88)))
                    context.stroke(
                        path,
                        with: .color(isFocusedTarget ? palette.primaryRim : palette.fasciaStroke.opacity(0.85)),
                        lineWidth: max(0.55, (isFocusedTarget ? 1.3 : 0.75) * s)
                    )
                }
            }
        }

        // Layer 3: Fine Internal Anatomical Fiber Striations & Sternal / Spinal Furrow
        var furrow = Path()
        if isFront {
            furrow.move(to: p(0, 45.5))
            furrow.addLine(to: p(0, 108.5))
        } else {
            furrow.move(to: p(0, 38.0))
            furrow.addLine(to: p(0, 106.0))
        }
        context.stroke(furrow, with: .color(palette.fasciaStroke.opacity(0.65)), lineWidth: max(0.6, 0.8 * s))
    }

    // MARK: - Bezier Geometry Primitives

    enum BezierSeg: Sendable {
        case line(CGFloat, CGFloat)
        case quad(CGFloat, CGFloat, cx: CGFloat, cy: CGFloat)
        case cubic(CGFloat, CGFloat, c1x: CGFloat, c1y: CGFloat, c2x: CGFloat, c2y: CGFloat)

        var endPoint: CGPoint {
            switch self {
            case .line(let x, let y): CGPoint(x: x, y: y)
            case .quad(let x, let y, _, _): CGPoint(x: x, y: y)
            case .cubic(let x, let y, _, _, _, _): CGPoint(x: x, y: y)
            }
        }
    }

    struct MuscleSubSpec: Sendable {
        let group: MuscleGroupKind?
        var synergistGroup: MuscleGroupKind? = nil
        var intensityScale: Double = 1.0
        let start: CGPoint
        let segments: [BezierSeg]
    }

    private static func buildMirroredPath(
        _ segments: [BezierSeg],
        start: CGPoint,
        sign: CGFloat,
        cx: CGFloat,
        oy: CGFloat,
        scale s: CGFloat
    ) -> Path {
        func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: cx + sign * x * s, y: oy + y * s)
        }
        var path = Path()
        path.move(to: map(start.x, start.y))
        for seg in segments {
            switch seg {
            case .line(let x, let y):
                path.addLine(to: map(x, y))
            case .quad(let x, let y, let qx, let qy):
                path.addQuadCurve(to: map(x, y), control: map(qx, qy))
            case .cubic(let x, let y, let c1x, let c1y, let c2x, let c2y):
                path.addCurve(to: map(x, y), control1: map(c1x, c1y), control2: map(c2x, c2y))
            }
        }
        path.closeSubpath()
        return path
    }

    private static func buildSymmetricOutline(
        _ halfSegments: [BezierSeg],
        start: CGPoint,
        cx: CGFloat,
        oy: CGFloat,
        scale s: CGFloat
    ) -> Path {
        func map(_ x: CGFloat, _ y: CGFloat, sign: CGFloat) -> CGPoint {
            CGPoint(x: cx + sign * x * s, y: oy + y * s)
        }
        var path = Path()
        path.move(to: map(start.x, start.y, sign: 1))
        for seg in halfSegments {
            switch seg {
            case .line(let x, let y):
                path.addLine(to: map(x, y, sign: 1))
            case .quad(let x, let y, let qx, let qy):
                path.addQuadCurve(to: map(x, y, sign: 1), control: map(qx, qy, sign: 1))
            case .cubic(let x, let y, let c1x, let c1y, let c2x, let c2y):
                path.addCurve(to: map(x, y, sign: 1), control1: map(c1x, c1y, sign: 1), control2: map(c2x, c2y, sign: 1))
            }
        }

        // Mirror back up the left side (-1) in reverse order
        let prevPoints: [CGPoint] = [start] + halfSegments.map(\.endPoint)
        for idx in stride(from: halfSegments.count - 1, through: 0, by: -1) {
            let target = prevPoints[idx]
            switch halfSegments[idx] {
            case .line:
                path.addLine(to: map(target.x, target.y, sign: -1))
            case .quad(_, _, let qx, let qy):
                path.addQuadCurve(to: map(target.x, target.y, sign: -1), control: map(qx, qy, sign: -1))
            case .cubic(_, _, let c1x, let c1y, let c2x, let c2y):
                path.addCurve(
                    to: map(target.x, target.y, sign: -1),
                    control1: map(c2x, c2y, sign: -1),
                    control2: map(c1x, c1y, sign: -1)
                )
            }
        }
        path.closeSubpath()
        return path
    }

    // MARK: - Continuous Half-Body Silhouette (Mirrored for Zero-Gap Human Proportions)

    private static let fullBodyHalfOutline: [BezierSeg] = [
        // Cranium -> Ear -> Jaw -> Neck -> Trapezius
        .cubic(9.8, 17.5, c1x: 6.8, c1y: 7.0, c2x: 10.0, c2y: 11.5),
        .cubic(9.4, 24.2, c1x: 11.2, c1y: 18.8, c2x: 11.0, c2y: 23.4),
        .cubic(5.2, 33.4, c1x: 8.8, c1y: 28.8, c2x: 6.8, c2y: 32.0),
        .cubic(7.2, 39.2, c1x: 5.4, c1y: 35.8, c2x: 6.0, c2y: 37.8),
        .cubic(21.5, 44.2, c1x: 11.2, c1y: 41.2, c2x: 16.5, c2y: 43.0),
        // Deltoid -> Upper Arm -> Forearm -> Sculpted Athletic Hand
        .cubic(34.6, 58.0, c1x: 29.8, c1y: 45.2, c2x: 35.2, c2y: 50.5),
        .cubic(33.6, 91.5, c1x: 35.2, c1y: 69.5, c2x: 35.0, c2y: 82.0),
        .cubic(36.2, 120.5, c1x: 36.2, c1y: 97.5, c2x: 37.2, c2y: 109.0),
        .cubic(37.6, 134.8, c1x: 38.5, c1y: 124.5, c2x: 39.2, c2y: 131.0),
        .cubic(33.2, 128.0, c1x: 35.4, c1y: 137.2, c2x: 33.2, c2y: 133.5),
        .cubic(31.8, 121.0, c1x: 31.0, c1y: 128.2, c2x: 30.5, c2y: 124.2),
        // Inner Forearm -> Inner Upper Arm -> Axilla
        .cubic(27.4, 92.8, c1x: 30.0, c1y: 112.5, c2x: 28.2, c2y: 101.0),
        .cubic(22.6, 63.8, c1x: 25.4, c1y: 83.0, c2x: 24.4, c2y: 71.5),
        // V-Taper Lateral Torso -> Hip -> Outer Thigh -> Knee -> Calf -> Planted Foot
        .cubic(18.6, 99.0, c1x: 22.0, c1y: 74.5, c2x: 19.2, c2y: 87.5),
        .cubic(24.0, 136.0, c1x: 21.0, c1y: 107.0, c2x: 24.4, c2y: 119.5),
        .cubic(19.2, 174.5, c1x: 23.6, c1y: 151.5, c2x: 20.8, c2y: 166.0),
        .cubic(15.6, 217.5, c1x: 21.6, c1y: 185.0, c2x: 20.4, c2y: 202.0),
        .cubic(18.2, 231.2, c1x: 17.5, c1y: 222.5, c2x: 20.4, c2y: 228.8),
        .cubic(7.2, 229.2, c1x: 14.2, c1y: 232.8, c2x: 8.6, c2y: 232.0),
        // Inner Ankle -> Inner Calf -> Inner Knee -> Inner Thigh -> Groin Midline
        .cubic(7.6, 211.0, c1x: 7.4, c1y: 223.8, c2x: 8.2, c2y: 217.5),
        .cubic(6.8, 174.5, c1x: 5.0, c1y: 198.5, c2x: 5.6, c2y: 183.5),
        .cubic(1.5, 123.0, c1x: 5.0, c1y: 161.5, c2x: 3.0, c2y: 141.5),
        .line(0, 122.2),
    ]

    // MARK: - Anterior Sculpted Multi-Head Muscle Definitions (13 Bilateral Bellies = 26 Shapes)

    private static let anteriorMuscles: [MuscleSubSpec] = [
        // 1. Upper Trapezius Collar Slope (Synergist of Back/Shoulders)
        MuscleSubSpec(
            group: nil,
            synergistGroup: .shoulders,
            start: CGPoint(x: 6.8, y: 39.5),
            segments: [
                .cubic(19.8, 44.2, c1x: 10.8, c1y: 41.2, c2x: 15.6, c2y: 42.8),
                .line(12.2, 45.6),
                .quad(6.8, 39.5, cx: 8.5, cy: 43.2),
            ]
        ),
        // 2. Anterior & Lateral Deltoid (`三角肌前中束`)
        MuscleSubSpec(
            group: .shoulders,
            start: CGPoint(x: 19.2, y: 44.6),
            segments: [
                .cubic(34.0, 58.2, c1x: 27.6, c1y: 44.8, c2x: 34.5, c2y: 50.0),
                .cubic(28.4, 67.8, c1x: 33.4, c1y: 62.6, c2x: 31.0, c2y: 66.0),
                .cubic(22.4, 54.0, c1x: 25.0, c1y: 63.2, c2x: 23.6, c2y: 58.5),
                .quad(19.2, 44.6, cx: 21.0, cy: 48.5),
            ]
        ),
        // 3. Pectoralis Major (`胸大肌`)
        MuscleSubSpec(
            group: .chest,
            start: CGPoint(x: 1.6, y: 46.2),
            segments: [
                .cubic(18.8, 45.0, c1x: 7.2, c1y: 45.5, c2x: 13.8, c2y: 44.8),
                .cubic(22.0, 64.5, c1x: 21.8, c1y: 51.2, c2x: 23.2, c2y: 58.5),
                .cubic(1.8, 66.8, c1x: 18.8, c1y: 70.2, c2x: 8.5, c2y: 70.0),
                .line(1.6, 46.2),
            ]
        ),
        // 4. Biceps Brachii (`肱二头肌`)
        MuscleSubSpec(
            group: .biceps,
            start: CGPoint(x: 25.0, y: 63.5),
            segments: [
                .cubic(32.8, 89.8, c1x: 31.2, c1y: 67.5, c2x: 34.0, c2y: 79.0),
                .quad(28.4, 92.0, cx: 30.8, cy: 92.2),
                .cubic(25.0, 63.5, c1x: 25.6, c1y: 85.0, c2x: 24.4, c2y: 73.5),
            ]
        ),
        // 5. Forearm Flexors & Brachioradialis (`前臂肌群`)
        MuscleSubSpec(
            group: .forearms,
            start: CGPoint(x: 28.4, y: 93.6),
            segments: [
                .cubic(35.4, 119.2, c1x: 34.8, c1y: 96.2, c2x: 36.4, c2y: 107.8),
                .line(32.2, 119.8),
                .cubic(28.4, 93.6, c1x: 29.8, c1y: 110.5, c2x: 27.8, c2y: 100.8),
            ]
        ),
        // 6. Rectus Abdominis — Upper Pack (`上腹直肌`)
        MuscleSubSpec(
            group: .core,
            start: CGPoint(x: 1.6, y: 69.2),
            segments: [
                .quad(11.2, 71.2, cx: 6.8, cy: 69.5),
                .quad(10.8, 80.2, cx: 11.4, cy: 75.8),
                .line(1.6, 79.6),
            ]
        ),
        // 7. Rectus Abdominis — Mid Pack (`中腹直肌`)
        MuscleSubSpec(
            group: .core,
            start: CGPoint(x: 1.6, y: 81.4),
            segments: [
                .line(10.6, 82.0),
                .quad(10.0, 91.5, cx: 10.8, cy: 86.8),
                .line(1.6, 91.0),
            ]
        ),
        // 8. Rectus Abdominis — Lower Tapered Pack (`下腹直肌`)
        MuscleSubSpec(
            group: .core,
            start: CGPoint(x: 1.6, y: 92.8),
            segments: [
                .line(9.8, 93.4),
                .cubic(2.4, 110.5, c1x: 9.4, c1y: 100.8, c2x: 6.2, c2y: 107.5),
                .line(1.6, 110.5),
            ]
        ),
        // 9. External Obliques & Serratus (`腹外斜肌与鲨鱼线`)
        MuscleSubSpec(
            group: .core,
            intensityScale: 0.78,
            start: CGPoint(x: 12.6, y: 70.6),
            segments: [
                .quad(20.6, 68.2, cx: 16.8, cy: 70.2),
                .cubic(17.8, 100.5, c1x: 20.6, c1y: 78.5, c2x: 18.4, c2y: 89.5),
                .cubic(10.8, 106.2, c1x: 16.8, c1y: 104.2, c2x: 13.8, c2y: 106.0),
                .cubic(12.6, 70.6, c1x: 11.4, c1y: 95.0, c2x: 12.4, c2y: 82.0),
            ]
        ),
        // 10. Quadriceps — Rectus Femoris (`股直肌`中央束)
        MuscleSubSpec(
            group: .quads,
            start: CGPoint(x: 11.5, y: 111.5),
            segments: [
                .cubic(15.8, 138.0, c1x: 14.8, c1y: 118.0, c2x: 16.4, c2y: 128.0),
                .cubic(13.2, 166.5, c1x: 15.6, c1y: 149.0, c2x: 14.6, c2y: 159.0),
                .cubic(9.6, 138.0, c1x: 10.6, c1y: 158.0, c2x: 9.4, c2y: 148.0),
                .cubic(11.5, 111.5, c1x: 9.8, c1y: 126.5, c2x: 10.4, c2y: 117.5),
            ]
        ),
        // 11. Quadriceps — Vastus Lateralis (`股外侧肌`外弧)
        MuscleSubSpec(
            group: .quads,
            intensityScale: 0.94,
            start: CGPoint(x: 16.4, y: 109.5),
            segments: [
                .cubic(23.2, 138.0, c1x: 20.8, c1y: 115.5, c2x: 23.6, c2y: 126.5),
                .cubic(18.2, 168.0, c1x: 22.8, c1y: 150.5, c2x: 20.6, c2y: 161.5),
                .cubic(14.8, 165.5, c1x: 16.8, c1y: 168.0, c2x: 15.6, c2y: 167.0),
                .cubic(16.4, 109.5, c1x: 17.4, c1y: 147.0, c2x: 17.2, c2y: 125.0),
            ]
        ),
        // 12. Quadriceps — Vastus Medialis Teardrop (`股内侧肌 VMO 水滴形`)
        MuscleSubSpec(
            group: .quads,
            intensityScale: 0.96,
            start: CGPoint(x: 8.6, y: 134.5),
            segments: [
                .cubic(11.6, 166.5, c1x: 10.2, c1y: 144.5, c2x: 11.6, c2y: 156.5),
                .cubic(6.4, 168.2, c1x: 10.2, c1y: 170.2, c2x: 7.6, c2y: 170.0),
                .cubic(8.6, 134.5, c1x: 4.4, c1y: 158.0, c2x: 5.4, c2y: 143.5),
            ]
        ),
        // 13. Upper Inner Thigh Adductor / Sartorius (Synergist of Quads/Glutes)
        MuscleSubSpec(
            group: .quads,
            intensityScale: 0.72,
            start: CGPoint(x: 2.6, y: 118.0),
            segments: [
                .quad(10.0, 112.0, cx: 6.2, cy: 113.5),
                .quad(8.4, 133.2, cx: 9.2, cy: 123.5),
                .quad(2.6, 118.0, cx: 4.2, cy: 128.5),
            ]
        ),
        // 14. Anterior Tibialis & Medial Calf (`胫骨前肌与小腿前内侧`)
        MuscleSubSpec(
            group: .calves,
            start: CGPoint(x: 12.2, y: 179.5),
            segments: [
                .cubic(19.6, 196.0, c1x: 16.8, c1y: 182.0, c2x: 20.0, c2y: 188.5),
                .cubic(14.6, 215.5, c1x: 19.2, c1y: 204.0, c2x: 16.8, c2y: 211.0),
                .line(11.6, 214.8),
                .cubic(12.2, 179.5, c1x: 11.4, c1y: 202.0, c2x: 11.6, c2y: 189.0),
            ]
        ),
        MuscleSubSpec(
            group: .calves,
            intensityScale: 0.86,
            start: CGPoint(x: 7.4, y: 180.5),
            segments: [
                .line(10.6, 180.5),
                .cubic(9.8, 210.5, c1x: 10.6, c1y: 191.0, c2x: 10.4, c2y: 202.0),
                .cubic(7.4, 180.5, c1x: 6.0, c1y: 201.5, c2x: 5.8, c2y: 190.0),
            ]
        ),
    ]

    // MARK: - Posterior Sculpted Multi-Head Muscle Definitions (12 Bilateral Bellies = 24 Shapes)

    private static let posteriorMuscles: [MuscleSubSpec] = [
        // 1. Trapezius Kite Hood (`斜方肌上中下全束`)
        MuscleSubSpec(
            group: .back,
            start: CGPoint(x: 1.4, y: 36.8),
            segments: [
                .cubic(19.2, 44.5, c1x: 7.2, c1y: 39.8, c2x: 14.0, c2y: 42.6),
                .cubic(11.2, 59.5, c1x: 16.8, c1y: 49.8, c2x: 13.6, c2y: 55.2),
                .cubic(1.4, 78.5, c1x: 8.2, c1y: 66.2, c2x: 4.5, c2y: 73.0),
                .line(1.4, 36.8),
            ]
        ),
        // 2. Posterior & Lateral Deltoid (`三角肌后中束`)
        MuscleSubSpec(
            group: .shoulders,
            start: CGPoint(x: 19.6, y: 44.8),
            segments: [
                .cubic(34.0, 58.0, c1x: 28.0, c1y: 45.2, c2x: 34.4, c2y: 50.2),
                .cubic(28.4, 65.8, c1x: 33.4, c1y: 61.8, c2x: 31.2, c2y: 64.5),
                .cubic(19.6, 44.8, c1x: 23.6, c1y: 60.5, c2x: 21.0, c2y: 52.8),
            ]
        ),
        // 3. Infraspinatus & Teres Major (`冈下肌与大圆肌`)
        MuscleSubSpec(
            group: .back,
            intensityScale: 0.92,
            start: CGPoint(x: 12.6, y: 58.2),
            segments: [
                .quad(20.6, 53.5, cx: 16.5, cy: 54.8),
                .quad(22.4, 64.2, cx: 22.2, cy: 59.0),
                .quad(10.6, 66.8, cx: 16.8, cy: 66.5),
                .line(12.6, 58.2),
            ]
        ),
        // 4. Latissimus Dorsi V-Taper Wing (`背阔肌`)
        MuscleSubSpec(
            group: .back,
            start: CGPoint(x: 10.2, y: 68.2),
            segments: [
                .quad(22.2, 65.6, cx: 16.5, cy: 67.8),
                .cubic(18.0, 96.8, c1x: 21.6, c1y: 76.5, c2x: 19.2, c2y: 87.5),
                .cubic(9.8, 95.0, c1x: 15.2, c1y: 98.0, c2x: 12.0, c2y: 97.2),
                .cubic(10.2, 68.2, c1x: 8.6, c1y: 85.0, c2x: 8.8, c2y: 75.5),
            ]
        ),
        // 5. Erector Spinae & Lumbar Columns (`下背竖脊肌`)
        MuscleSubSpec(
            group: .lowerBack,
            intensityScale: 0.84,
            start: CGPoint(x: 1.5, y: 79.5),
            segments: [
                .quad(8.4, 74.5, cx: 5.2, cy: 76.5),
                .cubic(9.0, 103.5, c1x: 8.8, c1y: 84.5, c2x: 9.2, c2y: 94.5),
                .line(1.5, 104.2),
            ]
        ),
        // 6. Triceps Brachii — Lateral & Long Horseshoe Heads (`肱三头肌双头马蹄形`)
        MuscleSubSpec(
            group: .triceps,
            start: CGPoint(x: 28.6, y: 66.2),
            segments: [
                .cubic(33.4, 89.2, c1x: 33.4, c1y: 70.5, c2x: 34.4, c2y: 80.5),
                .line(29.8, 90.5),
                .cubic(28.6, 66.2, c1x: 29.8, c1y: 81.5, c2x: 29.2, c2y: 73.5),
            ]
        ),
        MuscleSubSpec(
            group: .triceps,
            intensityScale: 0.92,
            start: CGPoint(x: 24.4, y: 64.5),
            segments: [
                .line(27.8, 66.2),
                .cubic(28.4, 90.8, c1x: 28.4, c1y: 74.5, c2x: 28.6, c2y: 83.0),
                .cubic(24.4, 64.5, c1x: 25.4, c1y: 84.0, c2x: 24.2, c2y: 73.5),
            ]
        ),
        // 7. Posterior Forearm Extensors (`前臂伸肌`)
        MuscleSubSpec(
            group: .forearms,
            start: CGPoint(x: 28.4, y: 93.6),
            segments: [
                .cubic(35.4, 119.2, c1x: 34.8, c1y: 96.2, c2x: 36.4, c2y: 107.8),
                .line(32.2, 119.8),
                .cubic(28.4, 93.6, c1x: 29.8, c1y: 110.5, c2x: 27.8, c2y: 100.8),
            ]
        ),
        // 8. Gluteus Medius + Gluteus Maximus (`臀中肌 + 臀大肌`)
        MuscleSubSpec(
            group: .glutes,
            intensityScale: 0.82,
            start: CGPoint(x: 10.2, y: 101.0),
            segments: [
                .quad(19.2, 102.5, cx: 15.0, cy: 100.2),
                .quad(21.4, 110.5, cx: 20.8, cy: 106.2),
                .quad(10.2, 106.5, cx: 15.8, cy: 107.5),
            ]
        ),
        MuscleSubSpec(
            group: .glutes,
            start: CGPoint(x: 1.6, y: 106.2),
            segments: [
                .cubic(22.4, 113.0, c1x: 9.5, c1y: 105.5, c2x: 18.8, c2y: 108.0),
                .cubic(21.4, 129.0, c1x: 23.8, c1y: 118.8, c2x: 23.4, c2y: 125.2),
                .cubic(1.6, 126.2, c1x: 16.2, c1y: 132.2, c2x: 6.8, c2y: 131.0),
                .line(1.6, 106.2),
            ]
        ),
        // 9. Hamstrings — Medial Semitendinosus & Lateral Biceps Femoris (`腘绳肌内外双束`)
        MuscleSubSpec(
            group: .hamstrings,
            start: CGPoint(x: 3.6, y: 131.5),
            segments: [
                .quad(11.6, 132.5, cx: 7.8, cy: 132.5),
                .cubic(11.2, 170.5, c1x: 12.2, c1y: 145.5, c2x: 12.0, c2y: 159.5),
                .quad(6.6, 170.5, cx: 8.8, cy: 172.0),
                .cubic(3.6, 131.5, c1x: 4.8, c1y: 158.5, c2x: 3.6, c2y: 144.5),
            ]
        ),
        MuscleSubSpec(
            group: .hamstrings,
            intensityScale: 0.95,
            start: CGPoint(x: 12.8, y: 132.2),
            segments: [
                .quad(21.8, 130.8, cx: 17.5, cy: 132.2),
                .cubic(18.0, 170.8, c1x: 22.4, c1y: 145.5, c2x: 20.4, c2y: 159.5),
                .quad(12.6, 170.2, cx: 15.2, cy: 172.0),
                .cubic(12.8, 132.2, c1x: 12.8, c1y: 158.0, c2x: 13.0, c2y: 144.5),
            ]
        ),
        // 10. Gastrocnemius Twin Diamonds + Soleus (`腓肠肌内外双头钻石形 + 比目鱼肌`)
        MuscleSubSpec(
            group: .calves,
            start: CGPoint(x: 7.2, y: 177.5),
            segments: [
                .quad(12.2, 177.8, cx: 9.8, cy: 177.2),
                .cubic(11.4, 203.5, c1x: 12.6, c1y: 186.8, c2x: 12.4, c2y: 196.5),
                .cubic(6.8, 198.5, c1x: 9.2, c1y: 204.2, c2x: 7.4, c2y: 202.0),
                .cubic(7.2, 177.5, c1x: 5.4, c1y: 191.5, c2x: 5.8, c2y: 183.5),
            ]
        ),
        MuscleSubSpec(
            group: .calves,
            intensityScale: 0.94,
            start: CGPoint(x: 13.2, y: 177.8),
            segments: [
                .cubic(20.0, 193.0, c1x: 17.6, c1y: 180.5, c2x: 20.6, c2y: 186.5),
                .cubic(14.4, 202.8, c1x: 19.6, c1y: 198.2, c2x: 17.2, c2y: 202.0),
                .cubic(13.2, 177.8, c1x: 13.0, c1y: 195.5, c2x: 13.0, c2y: 186.0),
            ]
        ),
        MuscleSubSpec(
            group: .calves,
            intensityScale: 0.76,
            start: CGPoint(x: 8.6, y: 204.2),
            segments: [
                .quad(15.6, 203.8, cx: 12.2, cy: 205.0),
                .cubic(13.4, 218.5, c1x: 15.2, c1y: 209.5, c2x: 14.2, c2y: 214.5),
                .line(9.8, 218.5),
                .cubic(8.6, 204.2, c1x: 9.2, c1y: 214.0, c2x: 8.8, c2y: 209.0),
            ]
        ),
    ]
}

// MARK: - 4. Strength Set Weight & Reps Interactive Editor Sheet

struct StrengthSetEditorSheet: View {
    let store: CarbonTrackStore
    let activityID: String
    let setItem: StrengthExerciseSetItem
    @Environment(\.dismiss) private var dismiss

    @State private var weightKg: Double = 0
    @State private var reps: Int = 10

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(setItem.setNumberText)
                            .font(CarbonTheme.Typography.monoTitleMd)
                            .foregroundStyle(CarbonTheme.primary)
                        Text(tl(setItem.exerciseName))
                            .font(CarbonTheme.Typography.headlineMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                    }
                    Text(tr("修改后将实时重新计算肌肉容量并同步至 \(store.activeGarminRegion.rawValue)", "Updates muscle volume and syncs directly to \(store.activeGarminRegion.rawValue)"))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                // Weight Stepper Card
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                    HStack {
                        Text(tr("器械负重 (kg)", "Weight (kg)"))
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                        Button(tr("清零 (自重)", "Reset (Bodyweight)")) {
                            CarbonHaptics.selection()
                            weightKg = 0
                        }
                        .font(CarbonTheme.Typography.labelSm)
                        .foregroundStyle(CarbonTheme.secondary)
                    }

                    Text(String(format: "%.1f kg", weightKg))
                        .font(CarbonTheme.Typography.displayLgMobile)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(CarbonTheme.primary)
                        .frame(maxWidth: .infinity, alignment: .center)

                    HStack(spacing: 8) {
                        weightDeltaButton("-5", delta: -5)
                        weightDeltaButton("-2.5", delta: -2.5)
                        weightDeltaButton("+2.5", delta: 2.5)
                        weightDeltaButton("+5", delta: 5)
                        weightDeltaButton("+10", delta: 10)
                    }
                }
                .carbonCard(topAccent: CarbonTheme.primary)

                // Reps Stepper Card
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                    Text(tr("完成次数", "Repetitions"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)

                    HStack(spacing: 20) {
                        Button {
                            CarbonHaptics.selection()
                            reps = max(1, reps - 1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(CarbonTheme.onSurface)
                                .frame(width: 48, height: 44)
                                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())

                        Text(tr("\(reps) 次", "\(reps) reps"))
                            .font(CarbonTheme.Typography.monoMetric)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.tertiary)
                            .frame(maxWidth: .infinity)

                        Button {
                            CarbonHaptics.selection()
                            reps += 1
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(CarbonTheme.onSurface)
                                .frame(width: 48, height: 44)
                                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }
                .carbonCard()

                Button {
                    Task {
                        await store.updateStrengthSet(
                            activityID: activityID,
                            setItem: setItem,
                            newWeightKg: weightKg,
                            newReps: reps
                        )
                        dismiss()
                    }
                } label: {
                    Text(tr("保存该组并同步至\(store.activeGarminRegion.displayName)", "Save Set & Sync to \(store.activeGarminRegion.displayName)"))
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(CarbonTheme.primary, in: Capsule())
                }
                .buttonStyle(CarbonPressableStyle())

                Spacer()
            }
            .padding(CarbonTheme.Spacing.pageMargin)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("编辑组负重与次数", "Edit Weight & Reps"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("取消", "Cancel")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
        .onAppear {
            weightKg = setItem.weightKg
            reps = max(1, setItem.repsCount)
        }
    }

    private func weightDeltaButton(_ label: String, delta: Double) -> some View {
        Button {
            CarbonHaptics.selection()
            withAnimation(CarbonTheme.Motion.press) {
                weightKg = max(0, ((weightKg + delta) * 10).rounded() / 10.0)
            }
        } label: {
            Text(label)
                .font(CarbonTheme.Typography.monoSm)
                .foregroundStyle(CarbonTheme.onSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                        .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                }
        }
        .buttonStyle(CarbonPressableStyle())
    }
}
