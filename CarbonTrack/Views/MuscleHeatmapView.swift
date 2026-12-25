import SwiftUI

// MARK: - 1. Garmin-Style Front & Back Anatomical Muscle Activation Heatmap

struct MuscleHeatmapCard: View {
    let activations: [MuscleActivationItem]
    let totalVolumeText: String

    private func intensity(for group: MuscleGroupKind) -> Double {
        activations.first(where: { $0.group == group })?.intensity ?? 0
    }

    private func fillColor(for group: MuscleGroupKind) -> Color {
        let val = intensity(for: group)
        if val >= 0.62 {
            return CarbonTheme.primary.opacity(0.88)
        } else if val > 0.05 {
            return CarbonTheme.tertiary.opacity(0.76)
        } else {
            return CarbonTheme.surfaceContainerHighest.opacity(0.65)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text("全身目标肌群热力图")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text("总容量 \(totalVolumeText)")
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .foregroundStyle(CarbonTheme.secondary)
            }

            // Dual Front & Back Anatomical Silhouettes
            ZStack {
                CarbonTheme.surfaceContainerLowest
                CarbonWeaveBackground()

                HStack(spacing: 12) {
                    VStack(spacing: 4) {
                        AnatomicalBodyCanvas(isFront: true, colorProvider: fillColor)
                            .frame(height: 174)
                        Text("正面肌群")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle()
                        .fill(CarbonTheme.outlineVariant.opacity(0.7))
                        .frame(width: 1, height: 150)

                    VStack(spacing: 4) {
                        AnatomicalBodyCanvas(isFront: false, colorProvider: fillColor)
                            .frame(height: 174)
                        Text("背面肌群")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
            }
            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                    .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }

            // Legend + Activated Muscle Chips
            HStack(spacing: CarbonTheme.Spacing.md) {
                legendBadge(CarbonTheme.primary, "主发力肌群")
                legendBadge(CarbonTheme.tertiary, "协同辅助肌群")
                legendBadge(CarbonTheme.surfaceContainerHighest, "未刺激")
            }

            if !activations.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(activations) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(item.isPrimary ? CarbonTheme.primary : CarbonTheme.tertiary)
                                    .frame(width: 7, height: 7)
                                Text(item.group.chineseName)
                                    .font(CarbonTheme.Typography.labelSm)
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Text("\(item.setsCount)组 · \(item.repsCount)次")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        (item.isPrimary ? CarbonTheme.primary : CarbonTheme.tertiary).opacity(0.45),
                                        lineWidth: 1
                                    )
                            }
                        }
                    }
                }
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary)
    }

    private func legendBadge(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
        }
    }
}

private struct AnatomicalBodyCanvas: View {
    let isFront: Bool
    let colorProvider: (MuscleGroupKind) -> Color

    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.5
            let h = size.height
            let s = min(size.width / 120.0, h / 180.0)

            func rect(_ dx: CGFloat, _ yFrac: CGFloat, _ w: CGFloat, _ heightPt: CGFloat, radius: CGFloat = 4) -> Path {
                let r = CGRect(
                    x: cx + dx * s - (w * s) * 0.5,
                    y: h * yFrac,
                    width: w * s,
                    height: heightPt * s
                )
                return Path(roundedRect: r, cornerRadius: radius * s)
            }

            // Head & Neck neutral silhouette
            let head = Path(ellipseIn: CGRect(x: cx - 10 * s, y: h * 0.03, width: 20 * s, height: 22 * s))
            context.fill(head, with: .color(CarbonTheme.surfaceContainerHigh))
            context.stroke(head, with: .color(CarbonTheme.outline.opacity(0.5)), lineWidth: 1)

            // Left & Right Deltoids (Shoulders)
            let shColor = colorProvider(.shoulders)
            for sign in [-1.0, 1.0] {
                let p = rect(CGFloat(sign) * 24, 0.18, 13, 16, radius: 6)
                context.fill(p, with: .color(shColor))
            }

            if isFront {
                // Chest (Left & Right Pectorals)
                let chestColor = colorProvider(.chest)
                for sign in [-1.0, 1.0] {
                    let p = rect(CGFloat(sign) * 9.5, 0.19, 17, 17, radius: 4)
                    context.fill(p, with: .color(chestColor))
                }

                // Core / Abs (6-pack column)
                let coreColor = colorProvider(.core)
                for row in 0..<3 {
                    for sign in [-1.0, 1.0] {
                        let p = rect(CGFloat(sign) * 6.5, 0.30 + CGFloat(row) * 0.065, 11, 9.5, radius: 2.5)
                        context.fill(p, with: .color(coreColor))
                    }
                }

                // Biceps & Forearms
                let armColor = colorProvider(.biceps)
                for sign in [-1.0, 1.0] {
                    let upper = rect(CGFloat(sign) * 27, 0.28, 10, 22, radius: 5)
                    let fore = rect(CGFloat(sign) * 29, 0.41, 8.5, 20, radius: 4)
                    context.fill(upper, with: .color(armColor))
                    context.fill(fore, with: .color(CarbonTheme.surfaceContainerHigh))
                }

                // Quadriceps (Left & Right Thighs)
                let quadColor = colorProvider(.quads)
                for sign in [-1.0, 1.0] {
                    let p = rect(CGFloat(sign) * 10.5, 0.52, 16, 36, radius: 6)
                    context.fill(p, with: .color(quadColor))
                }

                // Shins / Calves front
                let calfColor = colorProvider(.calves)
                for sign in [-1.0, 1.0] {
                    let p = rect(CGFloat(sign) * 10.5, 0.74, 12, 32, radius: 5)
                    context.fill(p, with: .color(calfColor.opacity(0.85)))
                }
            } else {
                // Upper Back & Lats
                let backColor = colorProvider(.back)
                for sign in [-1.0, 1.0] {
                    let upper = rect(CGFloat(sign) * 10, 0.19, 18, 22, radius: 5)
                    let lower = rect(CGFloat(sign) * 8, 0.33, 14, 18, radius: 4)
                    context.fill(upper, with: .color(backColor))
                    context.fill(lower, with: .color(backColor.opacity(0.88)))
                }

                // Triceps & Forearms
                let triColor = colorProvider(.triceps)
                for sign in [-1.0, 1.0] {
                    let upper = rect(CGFloat(sign) * 27, 0.28, 10.5, 22, radius: 5)
                    let fore = rect(CGFloat(sign) * 29, 0.41, 8.5, 20, radius: 4)
                    context.fill(upper, with: .color(triColor))
                    context.fill(fore, with: .color(CarbonTheme.surfaceContainerHigh))
                }

                // Glutes
                let gluteColor = colorProvider(.glutes)
                for sign in [-1.0, 1.0] {
                    let p = rect(CGFloat(sign) * 9.5, 0.45, 16, 16, radius: 6)
                    context.fill(p, with: .color(gluteColor))
                }

                // Hamstrings
                let hamColor = colorProvider(.hamstrings)
                for sign in [-1.0, 1.0] {
                    let p = rect(CGFloat(sign) * 10.5, 0.56, 15.5, 30, radius: 6)
                    context.fill(p, with: .color(hamColor))
                }

                // Calves (Gastrocnemius)
                let calfColor = colorProvider(.calves)
                for sign in [-1.0, 1.0] {
                    let p = rect(CGFloat(sign) * 10.5, 0.74, 13, 32, radius: 6)
                    context.fill(p, with: .color(calfColor))
                }
            }
        }
    }
}

// MARK: - 2. Strength Set Weight & Reps Interactive Editor Sheet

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
                        Text(setItem.exerciseName)
                            .font(CarbonTheme.Typography.headlineMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                    }
                    Text("修改后将实时重新计算肌肉容量并同步至 garmin.cn")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                // Weight Stepper Card
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                    HStack {
                        Text("器械负重 (kg)")
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                        Button("清零 (自重)") {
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
                    Text("完成次数")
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

                        Text("\(reps) 次")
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
                    Text("保存该组并同步佳明中国")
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
            .navigationTitle("编辑组负重与次数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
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
