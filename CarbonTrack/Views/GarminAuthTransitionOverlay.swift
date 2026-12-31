import SwiftUI

// MARK: - Garmin Authorization & Telemetry Sync State Machine

nonisolated enum GarminAuthOverlayPhase: Equatable, Sendable {
    case idle
    case authorizing(endpoint: String, subtitle: String)
    case authorizedSyncing
    case completed(summary: String)

    var isVisible: Bool {
        self != .idle
    }

    var isSuccessState: Bool {
        switch self {
        case .authorizedSyncing, .completed:
            true
        case .idle, .authorizing:
            false
        }
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var primaryTitle: String {
        switch self {
        case .idle:
            ""
        case let .authorizing(endpoint, _):
            endpoint
        case .authorizedSyncing, .completed:
            tr("授权成功", "Authorized")
        }
    }

    var secondarySubtitle: String {
        switch self {
        case .idle:
            ""
        case let .authorizing(_, subtitle):
            subtitle
        case .authorizedSyncing:
            tr("正在同步你的全部数据", "Syncing all your telemetry")
        case let .completed(summary):
            summary
        }
    }
}

nonisolated struct GarminAuthTelemetryChip: Identifiable, Equatable, Sendable {
    let id: String
    let sfSymbol: String
    let label: String

    static var defaultChips: [GarminAuthTelemetryChip] {
        [
            GarminAuthTelemetryChip(id: "battery", sfSymbol: "bolt.fill", label: tr("身体电量", "Body Battery")),
            GarminAuthTelemetryChip(id: "hrv", sfSymbol: "moon.zzz.fill", label: tr("睡眠 HRV", "Sleep HRV")),
            GarminAuthTelemetryChip(id: "hr", sfSymbol: "heart.fill", label: tr("心率压力", "HR & Stress")),
            GarminAuthTelemetryChip(id: "workout", sfSymbol: "figure.run", label: tr("训练记录", "Activities")),
        ]
    }
}

// MARK: - Full-Sheet Smoked Obsidian Authorization -> Success HUD Overlay

struct GarminAuthTransitionOverlay: View {
    let phase: GarminAuthOverlayPhase

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var spinOrigin = Date()
    @State private var lockedAngleDegrees: Double? = nil
    @State private var ringCompletion: CGFloat = 0.0
    @State private var successBlend: Double = 0.0
    @State private var checkmarkTrim: CGFloat = 0.0
    @State private var checkmarkScale: CGFloat = 0.88
    @State private var pulseWave1: CGFloat = 0.0
    @State private var pulseWave2: CGFloat = 0.0
    @State private var litChipCount: Int = 0
    @State private var chipCascadeTask: Task<Void, Never>? = nil

    private let carbonRed = Color(hex: 0xFF5541)
    private let carbonCrimson = Color(hex: 0xCC0000)
    private let garminEmerald = Color(hex: 0x4EDEA3)
    private let garminEmeraldDeep = Color(hex: 0x00A572)

    private let dialDiameter: CGFloat = 132
    private let calibrationDiameter: CGFloat = 104
    private let chamberDiameter: CGFloat = 90
    private let ringStrokeWidth: CGFloat = 6.2

    var body: some View {
        ZStack {
            backdropLayer

            VStack(spacing: 26) {
                concentricDialAssembly

                typographyAndStatusStack
            }
            .padding(.horizontal, 24)
            .offset(y: -14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(phase.primaryTitle)，\(phase.secondarySubtitle)")
        .onAppear {
            applyPhase(phase, isInitialAppear: true)
        }
        .onChange(of: phase) { oldPhase, newPhase in
            guard oldPhase != newPhase else { return }
            applyPhase(newPhase, isInitialAppear: false)
        }
        .onDisappear {
            chipCascadeTask?.cancel()
            chipCascadeTask = nil
        }
    }

    // MARK: - Translucent Smoked Obsidian Scrim + Radial Ambient Glow

    private var backdropLayer: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .opacity(colorScheme == .dark ? 0.58 : 0.72)

            Color(hex: 0x07080C)
                .opacity(colorScheme == .dark ? 0.85 : 0.79)

            // Cross-fading Carbon Red -> Garmin Emerald atmospheric radial glow behind dial
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                carbonRed.opacity(0.20),
                                carbonCrimson.opacity(0.07),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 175
                        )
                    )
                    .opacity(1.0 - successBlend)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                garminEmerald.opacity(0.24),
                                garminEmeraldDeep.opacity(0.08),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 185
                        )
                    )
                    .opacity(successBlend)
            }
            .frame(width: 350, height: 350)
            .offset(y: -48)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Concentric Dual-Ring Telemetry Security Dial

    private var concentricDialAssembly: some View {
        ZStack {
            // 1. Expanding Emerald Sonar Sync Waves on authorization completion
            if !reduceMotion {
                Circle()
                    .stroke(garminEmerald.opacity(Double(1.0 - pulseWave1) * 0.54 * successBlend), lineWidth: 2.0)
                    .frame(width: dialDiameter, height: dialDiameter)
                    .scaleEffect(1.0 + pulseWave1 * 0.72)

                Circle()
                    .stroke(garminEmerald.opacity(Double(1.0 - pulseWave2) * 0.36 * successBlend), lineWidth: 1.4)
                    .frame(width: dialDiameter, height: dialDiameter)
                    .scaleEffect(1.0 + pulseWave2 * 0.94)
            }

            // 2. Outer machined circular track groove
            Circle()
                .stroke(Color.white.opacity(0.09), lineWidth: ringStrokeWidth)
                .frame(width: dialDiameter, height: dialDiameter)

            // 3. Concentric inner calibration ring + tachometer micro-ticks (100% centered)
            Circle()
                .strokeBorder(
                    Color.white.opacity(0.10 + 0.06 * successBlend),
                    lineWidth: 1.0
                )
                .frame(width: calibrationDiameter, height: calibrationDiameter)

            GarminDialMicroTicksShape(cardinalsOnly: false)
                .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                .frame(width: dialDiameter - 14, height: dialDiameter - 14)

            GarminDialMicroTicksShape(cardinalsOnly: true)
                .stroke(
                    (phase.isSuccessState ? garminEmerald : Color.white).opacity(0.24),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                )
                .frame(width: dialDiameter - 14, height: dialDiameter - 14)

            // 4. Inner frosted obsidian shield medallion
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (phase.isSuccessState ? Color(hex: 0x102A21) : Color(hex: 0x1D1517)).opacity(0.92),
                            Color(hex: 0x0C0D11, opacity: 0.96),
                        ],
                        center: .center,
                        startRadius: 4,
                        endRadius: chamberDiameter * 0.55
                    )
                )
                .frame(width: chamberDiameter, height: chamberDiameter)
                .overlay {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.22),
                                    (phase.isSuccessState ? garminEmerald : carbonRed).opacity(0.34),
                                    Color.white.opacity(0.05),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.1
                        )
                }

            // 5. Continuous orbital sweeping arc -> 360° Emerald lock ring (zero angle jump)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion || lockedAngleDegrees != nil)) { timeline in
                let activeAngle = lockedAngleDegrees ?? currentSpinAngle(at: timeline.date)
                let currentTrimEnd = 0.72 + 0.28 * ringCompletion

                ZStack {
                    Circle()
                        .trim(from: 0.0, to: currentTrimEnd)
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(stops: [
                                    .init(color: carbonCrimson.opacity(0.34), location: 0.00),
                                    .init(color: carbonCrimson.opacity(0.42), location: 0.04),
                                    .init(color: carbonCrimson, location: 0.26),
                                    .init(color: carbonRed, location: 0.58),
                                    .init(color: Color(hex: 0xFF8B7B), location: 0.72),
                                    .init(color: carbonRed.opacity(0.65), location: 0.86),
                                    .init(color: carbonCrimson.opacity(0.34), location: 0.96),
                                    .init(color: carbonCrimson.opacity(0.34), location: 1.00),
                                ]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: ringStrokeWidth, lineCap: .round)
                        )
                        .shadow(color: carbonRed.opacity(0.45), radius: 8)
                        .opacity(1.0 - successBlend)

                    Circle()
                        .trim(from: 0.0, to: currentTrimEnd)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color(hex: 0x82FFD0),
                                    garminEmerald,
                                    Color(hex: 0x1CC68D),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: ringStrokeWidth, lineCap: .round)
                        )
                        .shadow(color: garminEmerald.opacity(0.48), radius: 10)
                        .opacity(successBlend)
                }
                .frame(width: dialDiameter, height: dialDiameter)
                .rotationEffect(.degrees(activeAngle))
            }

            // 6. Center Security Shield -> Stroke-Drawn Emerald Checkmark Morph
            ZStack {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .white.opacity(0.20), radius: 6)
                    .scaleEffect(phase.isSuccessState ? (reduceMotion ? 1.0 : 0.82) : 1.0)
                    .blur(radius: (phase.isSuccessState && !reduceMotion) ? 3.0 : 0.0)
                    .opacity(phase.isSuccessState ? 0.0 : 1.0)

                GarminAuthCheckmarkShape()
                    .trim(from: 0.0, to: checkmarkTrim)
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: 0x80FFCF), garminEmerald],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 5.4, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 38, height: 38)
                    .shadow(color: garminEmerald.opacity(0.48), radius: 7)
                    .scaleEffect(checkmarkScale)
                    .opacity(phase.isSuccessState ? 1.0 : 0.0)
            }
        }
        .frame(width: dialDiameter + 28, height: dialDiameter + 28)
    }

    // MARK: - Two-Line Typography & Telemetry Convergence Pills

    private var typographyAndStatusStack: some View {
        VStack(spacing: 16) {
            VStack(spacing: 7) {
                ZStack {
                    Text(phase.primaryTitle)
                        .id(phase.primaryTitle)
                        .font(.system(size: 24, weight: .bold, design: .default))
                        .tracking(-0.3)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .transition(textGlideTransition)
                }
                .animation(CarbonTheme.Motion.surfaceEnter, value: phase.primaryTitle)

                ZStack {
                    Text(phase.secondarySubtitle)
                        .id(phase.secondarySubtitle)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(
                            phase.isSuccessState
                                ? (phase.isCompleted ? Color.white.opacity(0.82) : garminEmerald.opacity(0.94))
                                : Color.white.opacity(0.64)
                        )
                        .multilineTextAlignment(.center)
                        .transition(textGlideTransition)
                }
                .animation(CarbonTheme.Motion.surfaceEnter, value: phase.secondarySubtitle)
            }

            // Fixed-height bottom status slot so layout never shifts vertically across phases
            ZStack {
                if phase.isSuccessState {
                    HStack(spacing: 6) {
                        ForEach(Array(GarminAuthTelemetryChip.defaultChips.enumerated()), id: \.element.id) { index, chip in
                            let isLit = index < litChipCount
                            HStack(spacing: 4) {
                                Image(systemName: chip.sfSymbol)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(isLit ? garminEmerald : Color.white.opacity(0.38))
                                Text(chip.label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isLit ? Color.white.opacity(0.92) : Color.white.opacity(0.46))
                            }
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 5.5)
                            .background {
                                ZStack {
                                    Capsule(style: .continuous)
                                        .fill(Color(hex: 0x101319, opacity: 0.88))
                                    if isLit {
                                        Capsule(style: .continuous)
                                            .fill(garminEmerald.opacity(0.15))
                                    }
                                }
                            }
                            .overlay {
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        isLit ? garminEmerald.opacity(0.45) : Color.white.opacity(0.11),
                                        lineWidth: 0.85
                                    )
                            }
                        }
                    }
                    .transition(
                        .opacity.combined(
                            with: .scale(scale: reduceMotion ? 1.0 : 0.96)
                        )
                    )
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "key.horizontal.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(carbonRed)
                        Text(tr("TLS 安全通道 · 令牌加密存入 iOS 钥匙串", "TLS Secure · Encrypted in iOS Keychain"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.56))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: 0x111319, opacity: 0.88), in: Capsule(style: .continuous))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: 34)
            .animation(CarbonTheme.Motion.stateChange, value: phase.isSuccessState)
            .animation(CarbonTheme.Motion.stateChange, value: litChipCount)
        }
    }

    private var textGlideTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 6)).combined(with: .scale(scale: 0.97)),
            removal: .opacity.combined(with: .offset(y: -6))
        )
    }

    // MARK: - Phase Choreography & Velocity-Continuous Handoff

    private func currentSpinAngle(at date: Date) -> Double {
        guard !reduceMotion else { return -90.0 }
        let elapsed = date.timeIntervalSince(spinOrigin)
        return -90.0 + elapsed * 432.0
    }

    private func applyPhase(_ target: GarminAuthOverlayPhase, isInitialAppear: Bool) {
        switch target {
        case .idle:
            chipCascadeTask?.cancel()
            chipCascadeTask = nil

        case .authorizing:
            chipCascadeTask?.cancel()
            chipCascadeTask = nil
            spinOrigin = Date()
            lockedAngleDegrees = nil
            ringCompletion = 0.0
            successBlend = 0.0
            checkmarkTrim = 0.0
            checkmarkScale = 0.88
            pulseWave1 = 0.0
            pulseWave2 = 0.0
            litChipCount = 0

        case .authorizedSyncing:
            triggerSuccessTransition(markAllChipsImmediately: false, isInitialAppear: isInitialAppear)

        case .completed:
            if !isInitialAppear, ringCompletion >= 0.95 {
                chipCascadeTask?.cancel()
                chipCascadeTask = nil
                withAnimation(CarbonTheme.Motion.stateChange) {
                    litChipCount = GarminAuthTelemetryChip.defaultChips.count
                }
            } else {
                triggerSuccessTransition(markAllChipsImmediately: true, isInitialAppear: isInitialAppear)
            }
        }
    }

    private func triggerSuccessTransition(markAllChipsImmediately: Bool, isInitialAppear: Bool) {
        if lockedAngleDegrees == nil {
            lockedAngleDegrees = isInitialAppear ? -90.0 : currentSpinAngle(at: Date())
        }

        if !isInitialAppear {
            CarbonHaptics.success()
        }

        if reduceMotion || isInitialAppear {
            withAnimation(.easeOut(duration: isInitialAppear ? 0.0 : 0.18)) {
                ringCompletion = 1.0
                successBlend = 1.0
                checkmarkTrim = 1.0
                checkmarkScale = 1.0
            }
        } else {
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.38)) {
                ringCompletion = 1.0
                successBlend = 1.0
            }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                checkmarkScale = 1.0
            }
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28).delay(0.07)) {
                checkmarkTrim = 1.0
            }

            pulseWave1 = 0.0
            pulseWave2 = 0.0
            withAnimation(.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 1.05)) {
                pulseWave1 = 1.0
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 1.15).delay(0.20)) {
                pulseWave2 = 1.0
            }
        }

        chipCascadeTask?.cancel()
        let totalChips = GarminAuthTelemetryChip.defaultChips.count
        if markAllChipsImmediately || reduceMotion {
            litChipCount = totalChips
        } else {
            litChipCount = 1
            chipCascadeTask = Task { @MainActor in
                for count in 2...totalChips {
                    try? await Task.sleep(for: .milliseconds(160))
                    guard !Task.isCancelled else { return }
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        litChipCount = count
                    }
                }
            }
        }
    }
}

// MARK: - Pure Vector Shapes (Nonisolated GPU-Friendly Path Builders)

private nonisolated struct GarminDialMicroTicksShape: Shape {
    let cardinalsOnly: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerR = min(rect.width, rect.height) * 0.5

        for step in 0..<12 {
            let isCardinal = (step % 3 == 0)
            if cardinalsOnly != isCardinal { continue }

            let radians = Double(step) * (.pi / 6.0) - (.pi * 0.5)
            let innerR = isCardinal ? (outerR - 6.0) : (outerR - 3.8)
            let p1 = CGPoint(
                x: center.x + CGFloat(cos(radians)) * innerR,
                y: center.y + CGFloat(sin(radians)) * innerR
            )
            let p2 = CGPoint(
                x: center.x + CGFloat(cos(radians)) * outerR,
                y: center.y + CGFloat(sin(radians)) * outerR
            )
            path.move(to: p1)
            path.addLine(to: p2)
        }
        return path
    }
}

private nonisolated struct GarminAuthCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = CGPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.53)
        let vertex = CGPoint(x: rect.minX + rect.width * 0.43, y: rect.minY + rect.height * 0.78)
        let end = CGPoint(x: rect.minX + rect.width * 0.85, y: rect.minY + rect.height * 0.24)
        path.move(to: start)
        path.addLine(to: vertex)
        path.addLine(to: end)
        return path
    }
}

#Preview("Authorizing · sso.garmin.cn") {
    GarminAuthTransitionOverlay(
        phase: .authorizing(
            endpoint: "sso.garmin.cn",
            subtitle: "佳明中国官方安全授权"
        )
    )
}

#Preview("Authorized · Success") {
    GarminAuthTransitionOverlay(
        phase: .authorizedSyncing
    )
}
