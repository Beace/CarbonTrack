import SwiftUI
import UIKit

// MARK: - Top Ducati Corse Laser Accent Strip (with Live Sync Shimmer)

struct DucatiTopAccentLine: View {
    var isSyncing: Bool = false
    @State private var shimmerPhase: CGFloat = -0.4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [CarbonTheme.primaryContainer, CarbonTheme.primary, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                if isSyncing {
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.85), CarbonTheme.primary, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.38)
                    .offset(x: proxy.size.width * shimmerPhase)
                }
            }
        }
        .frame(height: 2)
        .clipped()
        .onChange(of: isSyncing) { _, active in
            if active {
                shimmerPhase = -0.4
                withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                    shimmerPhase = 1.15
                }
            } else {
                withAnimation(.easeOut(duration: 0.2)) {
                    shimmerPhase = -0.4
                }
            }
        }
    }
}

// MARK: - User Avatar (Garmin Profile Photo + Level XP Progress Ring + Corner `Lv.X` Badge)

struct CarbonAvatarView: View {
    let imageData: Data?
    let fallbackInitial: String
    var size: CGFloat = 40
    var userLevel: GarminUserLevelTelemetry? = nil

    private var ringWidth: CGFloat {
        size >= 50 ? 2.4 : 1.8
    }

    private var innerDiameter: CGFloat {
        userLevel != nil ? max(20, size - (ringWidth * 2 + 2.4)) : size
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                if let userLevel {
                    Circle()
                        .stroke(CarbonTheme.outlineVariant.opacity(0.9), lineWidth: ringWidth)

                    Circle()
                        .trim(from: 0, to: userLevel.tierProgress)
                        .stroke(
                            LinearGradient(
                                colors: [CarbonTheme.primaryContainer, CarbonTheme.primary, CarbonTheme.tertiary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(CarbonTheme.Motion.gaugeLoad, value: userLevel.tierProgress)
                }

                avatarCore
            }
            .frame(width: size, height: size)

            if let userLevel {
                Text(userLevel.shortBadgeText)
                    .font(Font(UIFont.monospacedSystemFont(ofSize: size >= 50 ? 10 : 8.5, weight: .heavy)))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .padding(.horizontal, size >= 50 ? 5.5 : 4.2)
                    .padding(.vertical, size >= 50 ? 1.8 : 1.1)
                    .background(
                        LinearGradient(
                            colors: [CarbonTheme.primaryContainer, CarbonTheme.primary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(CarbonTheme.tertiary.opacity(0.6), lineWidth: 0.6)
                    }
                    .padding(1.5)
                    .background(CarbonTheme.surface, in: Capsule())
                    .fixedSize()
                    .offset(x: size >= 50 ? 5 : 4, y: 3)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(CarbonTheme.Motion.stateChange, value: imageData != nil)
        .animation(CarbonTheme.Motion.stateChange, value: userLevel?.level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            userLevel.map { "佳明头像，等级 \($0.shortBadgeText)，\($0.totalPoints) 积分" } ?? "佳明头像"
        )
    }

    @ViewBuilder
    private var avatarCore: some View {
        if let imageData, let uiImage = UIImage(data: imageData) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: innerDiameter, height: innerDiameter)
                .clipShape(Circle())
                .overlay {
                    if userLevel == nil {
                        Circle()
                            .strokeBorder(CarbonTheme.primary, lineWidth: 1.5)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
        } else {
            ZStack {
                Circle()
                    .fill(CarbonTheme.primaryContainer)
                    .frame(width: innerDiameter, height: innerDiameter)
                Text(fallbackInitial)
                    .font(.system(size: innerDiameter * 0.40, weight: .semibold))
                    .foregroundStyle(CarbonTheme.onPrimaryContainer)
            }
        }
    }
}

// MARK: - Garmin Round 5-Button Sports Watch Vector Icon (Forerunner / Fenix Silhouette)

struct GarminRoundWatchIcon: View {
    var tint: Color = CarbonTheme.secondary
    var dialBackground: Color = CarbonTheme.surfaceContainerHigh

    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let r: CGFloat = 5.3

            // 1. Top & bottom watch strap lugs
            let strapW: CGFloat = 5.2
            let topStrap = Path(
                roundedRect: CGRect(x: cx - strapW * 0.5, y: 0.4, width: strapW, height: 3.4),
                cornerRadius: 1.3
            )
            let bottomStrap = Path(
                roundedRect: CGRect(x: cx - strapW * 0.5, y: size.height - 3.8, width: strapW, height: 3.4),
                cornerRadius: 1.3
            )
            context.fill(topStrap, with: .color(tint.opacity(0.62)))
            context.fill(bottomStrap, with: .color(tint.opacity(0.62)))

            // 2. Signature Garmin 5 physical side buttons (3 left, 2 right with larger 2-o'clock START key)
            let leftButtons: [CGFloat] = [cy - 2.3, cy - 0.65, cy + 1.0]
            for by in leftButtons {
                let btn = Path(roundedRect: CGRect(x: cx - r - 1.45, y: by, width: 1.5, height: 1.3), cornerRadius: 0.5)
                context.fill(btn, with: .color(tint.opacity(0.85)))
            }
            let startBtn = Path(roundedRect: CGRect(x: cx + r - 0.1, y: cy - 2.5, width: 1.75, height: 1.9), cornerRadius: 0.6)
            let backBtn = Path(roundedRect: CGRect(x: cx + r - 0.05, y: cy + 0.95, width: 1.5, height: 1.3), cornerRadius: 0.5)
            context.fill(startBtn, with: .color(tint))
            context.fill(backBtn, with: .color(tint.opacity(0.85)))

            // 3. Round watch case & bezel
            let dialRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            let dialCircle = Path(ellipseIn: dialRect)
            context.fill(dialCircle, with: .color(dialBackground))
            context.stroke(dialCircle, with: .color(tint), lineWidth: 1.55)

            // 4. Crisp analog / chrono dial hands inside round face
            var hands = Path()
            hands.move(to: CGPoint(x: cx, y: cy - 2.7))
            hands.addLine(to: CGPoint(x: cx, y: cy))
            hands.addLine(to: CGPoint(x: cx + 2.2, y: cy + 0.8))
            context.stroke(
                hands,
                with: .color(tint),
                style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: 16, height: 17)
        .accessibilityHidden(true)
    }
}

// MARK: - Top App Header (with Tactile Press, Garmin Avatar, Level Badge & Round Garmin Watch Chip)

struct CarbonTopHeader: View {
    let avatarImageData: Data?
    let avatarText: String
    let userName: String?
    var userLevel: GarminUserLevelTelemetry? = nil
    let title: String
    let syncSubtitle: String
    let isLiveSynced: Bool
    let isSyncing: Bool
    let deviceLabel: String
    var languageMode: CarbonLanguageMode = .system
    var resolvedLanguage: CarbonLanguage = .zhHans
    var onSelectLanguageMode: ((CarbonLanguageMode) -> Void)? = nil
    let onTapAccount: () -> Void
    let onTapDevice: () -> Void

    var body: some View {
        HStack(spacing: CarbonTheme.Spacing.sm) {
            Button(action: onTapAccount) {
                HStack(spacing: 14) {
                    CarbonAvatarView(
                        imageData: avatarImageData,
                        fallbackInitial: avatarText,
                        size: 40,
                        userLevel: userLevel
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(title)
                                .font(CarbonTheme.Typography.headlineMd)
                                .foregroundStyle(CarbonTheme.onSurface)
                                .contentTransition(.opacity)
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                                .layoutPriority(1)

                            if let userName, !userName.isEmpty {
                                Text("· \(userName)")
                                    .font(CarbonTheme.Typography.labelLg)
                                    .foregroundStyle(isLiveSynced ? CarbonTheme.primary : CarbonTheme.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                        }

                        HStack(spacing: CarbonTheme.Spacing.xs) {
                            ZStack {
                                if isSyncing {
                                    Circle()
                                        .fill(CarbonTheme.primary.opacity(0.35))
                                        .frame(width: 12, height: 12)
                                }
                                Circle()
                                    .fill(isSyncing ? CarbonTheme.primary : (isLiveSynced ? CarbonTheme.secondary : CarbonTheme.tertiary))
                                    .frame(width: 8, height: 8)
                            }
                            Text(syncSubtitle)
                                .font(CarbonTheme.Typography.bodySm)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                .contentTransition(.opacity)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .buttonStyle(CarbonPressableStyle(pressedScale: 0.96))
            .contextMenu {
                if let onSelectLanguageMode {
                    Section(tr("显示语言 / Language", "Language / 显示语言")) {
                        ForEach(CarbonLanguageMode.allCases) { mode in
                            Button {
                                onSelectLanguageMode(mode)
                            } label: {
                                Label(
                                    mode.pillTitle(resolved: resolvedLanguage),
                                    systemImage: languageMode == mode ? "checkmark.circle.fill" : "globe"
                                )
                            }
                        }
                    }
                }
                Button(action: onTapAccount) {
                    Label(tr("账号与佳明同步...", "Account & Garmin Sync..."), systemImage: "person.crop.circle")
                }
            }

            Spacer(minLength: 4)

            Button(action: onTapDevice) {
                HStack(spacing: 5) {
                    if isSyncing {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(CarbonTheme.secondary)
                    } else {
                        GarminRoundWatchIcon(
                            tint: CarbonTheme.secondary,
                            dialBackground: CarbonTheme.surfaceContainerHigh
                        )
                    }
                    Text(deviceLabel)
                        .font(CarbonTheme.Typography.labelSm)
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                .padding(.horizontal, CarbonTheme.Spacing.md)
                .padding(.vertical, 6)
                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(isSyncing ? CarbonTheme.primary.opacity(0.6) : CarbonTheme.outlineVariant, lineWidth: 1)
                }
            }
            .buttonStyle(CarbonPressableStyle(pressedScale: 0.94))
        }
        .padding(.horizontal, CarbonTheme.Spacing.pageMargin)
        .padding(.vertical, CarbonTheme.Spacing.md)
        .background(CarbonTheme.surface.opacity(0.94))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CarbonTheme.outlineVariant)
                .frame(height: 1)
        }
    }
}

// MARK: - Contextual Detail Header

struct CarbonDetailHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    let onBack: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: CarbonTheme.Spacing.sm) {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(CarbonTheme.onSurface)
                    .frame(width: 40, height: 40)
                    .background(CarbonTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(CarbonPressableStyle(pressedScale: 0.92))
            .accessibilityLabel(tr("返回", "Back"))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(CarbonTheme.Typography.headlineMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(subtitle)
                    .font(CarbonTheme.Typography.bodySm)
                    .monospacedDigit()
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            trailing()
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, CarbonTheme.Spacing.pageMargin)
        .padding(.vertical, CarbonTheme.Spacing.md)
        .background(CarbonTheme.surface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CarbonTheme.outlineVariant)
                .frame(height: 1)
        }
    }
}

// MARK: - Status Capsule Badge

struct CarbonStatusBadge: View {
    let text: String
    var background: Color = CarbonTheme.secondaryContainer
    var foreground: Color = CarbonTheme.onSecondaryContainer

    var body: some View {
        Text(CarbonTelemetryTranslator.localize(text))
            .font(CarbonTheme.Typography.labelSm)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(foreground)
            .padding(.horizontal, CarbonTheme.Spacing.sm)
            .padding(.vertical, CarbonTheme.Spacing.xs)
            .background(background, in: Capsule())
    }
}

// MARK: - Concentric Floating Glass Capsule Bottom Dock (`iOS Liquid Glass` × Motorsport Tactile Switch)

enum CarbonTab: String, CaseIterable, Identifiable, Sendable {
    case today
    case activities
    case trends
    case hub

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: tr("今日", "My Day")
        case .activities: tr("运动", "Activities")
        case .trends: tr("趋势", "Trends")
        case .hub: tr("训练", "Training")
        }
    }

    func iconName(isSelected: Bool) -> String {
        switch self {
        case .today:
            isSelected ? "square.grid.2x2.fill" : "square.grid.2x2"
        case .activities:
            "figure.run"
        case .trends:
            "waveform.path.ecg"
        case .hub:
            "flag.checkered"
        }
    }
}

struct CarbonBottomNav: View {
    @Binding var selectedTab: CarbonTab
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.carbonAdaptiveLayout) private var layout
    @Namespace private var navNamespace

    var body: some View {
        let isDark = colorScheme == .dark

        tabRowContent(isDark: isDark)
            .padding(5)
            .modifier(CarbonFloatingDockGlassModifier(isDark: isDark))
            .frame(maxWidth: layout.isDuoExpanded ? 420 : .infinity)
            .padding(.horizontal, 20)
            .padding(.bottom, layout.isCompactHeight ? 8 : 13)
    }

    private func tabRowContent(isDark: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(CarbonTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    guard selectedTab != tab else { return }
                    CarbonHaptics.selection()
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.iconName(isSelected: isSelected))
                            .font(.system(size: 17.5, weight: isSelected ? .bold : .medium))
                            .symbolEffect(.bounce, value: isSelected)
                            .frame(height: 20)

                        Text(tab.title)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    }
                    .foregroundStyle(
                        isSelected
                            ? CarbonTheme.primary
                            : (isDark ? Color(hex: 0xAEACB4) : Color(hex: 0x2F3542))
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: isDark
                                            ? [Color(hex: 0x25252B, opacity: 0.80), Color(hex: 0x19191E, opacity: 0.88)]
                                            : [Color.white.opacity(0.62), Color.white.opacity(0.38)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay {
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: isDark
                                                    ? [CarbonTheme.primary.opacity(0.30), Color.white.opacity(0.06)]
                                                    : [Color.white.opacity(0.92), Color.black.opacity(0.06)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 0.85
                                        )
                                }
                                .shadow(
                                    color: .black.opacity(isDark ? 0.34 : 0.06),
                                    radius: 5,
                                    x: 0,
                                    y: 2
                                )
                                .matchedGeometryEffect(id: "bottomNavActiveCapsule", in: navNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(CarbonPressableStyle(pressedScale: 0.94, hapticOnTap: false))
            }
        }
    }
}

/// Wide-Screen Leading Navigation Rail for iPhone Duo Unfolded Landscape (`>= 740pt`) & iPad.
/// Frees full vertical viewport height for telemetry curves while keeping Ducati motorsport tactility.
struct CarbonSideRail: View {
    @Binding var selectedTab: CarbonTab
    let onTapAccount: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var railNamespace

    var body: some View {
        let isDark = colorScheme == .dark
        VStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [CarbonTheme.primaryContainer, CarbonTheme.primary],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 28, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 6)

            ForEach(CarbonTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    guard selectedTab != tab else { return }
                    CarbonHaptics.selection()
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.iconName(isSelected: isSelected))
                            .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                            .symbolEffect(.bounce, value: isSelected)
                            .frame(height: 22)
                        Text(tab.title)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    }
                    .foregroundStyle(
                        isSelected
                            ? CarbonTheme.primary
                            : (isDark ? Color(hex: 0xAEACB4) : Color(hex: 0x2F3542))
                    )
                    .frame(width: 62, height: 54)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(
                                    isDark
                                        ? Color(hex: 0x25252B, opacity: 0.90)
                                        : Color.white.opacity(0.85)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(CarbonTheme.primary.opacity(0.35), lineWidth: 1)
                                }
                                .matchedGeometryEffect(id: "sideRailActivePill", in: railNamespace)
                        }
                    }
                }
                .buttonStyle(CarbonPressableStyle(pressedScale: 0.94, hapticOnTap: false))
            }

            Spacer(minLength: 8)

            Button(action: onTapAccount) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .frame(width: 44, height: 44)
                    .background(CarbonTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(CarbonPressableStyle(pressedScale: 0.92))
            .padding(.bottom, 12)
            .accessibilityLabel(tr("同步与设置", "Account & Preferences"))
        }
        .padding(.horizontal, 6)
        .frame(width: 78)
        .frame(maxHeight: .infinity)
        .background(CarbonTheme.surfaceContainerLow.opacity(isDark ? 0.96 : 0.98))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(CarbonTheme.outlineVariant)
                .frame(width: 1)
        }
    }
}

/// Adaptive Dock Glass Material:
/// - **Dark Mode**: Deep smoked obsidian frosted glass (`.ultraThinMaterial` + `56%` `#0B0B0F` carbon tint) — matches `#131316` / `#1F1F22` seamlessly while softly blurring vivid red/emerald telemetry underneath.
/// - **Light Mode**: Calibrated `38%`-intensity GPU Gaussian backdrop blur (`~8pt` radius, low milky haze, high crystal transparency) — softly defocuses text beneath icons without heavy fog.
private struct CarbonFloatingDockGlassModifier: ViewModifier {
    let isDark: Bool

    func body(content: Content) -> some View {
        content
            .background {
                if isDark {
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(.ultraThinMaterial)
                        Capsule(style: .continuous)
                            .fill(Color(hex: 0x0B0B0F, opacity: 0.56))
                    }
                } else {
                    ZStack {
                        CalibratedLightBlurView(intensity: 0.26)
                            .clipShape(Capsule(style: .continuous))
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.10), Color.white.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }
                }
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.15), Color.white.opacity(0.04)]
                                : [Color.white.opacity(0.88), Color.black.opacity(0.09)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            }
            .shadow(
                color: .black.opacity(isDark ? 0.42 : 0.08),
                radius: 15,
                x: 0,
                y: 6
            )
    }
}

/// Hardware `CABackdropLayer` calibrated Gaussian blur for Light Mode (`intensity` in `0.0...1.0`)
/// avoiding `.systemUltraThinMaterialLight`'s heavy 22pt milky fog while cleanly defocusing sharp text behind tab icons.
private struct CalibratedLightBlurView: UIViewRepresentable {
    let intensity: CGFloat

    func makeUIView(context: Context) -> CalibratedBlurContainerView {
        CalibratedBlurContainerView(intensity: intensity)
    }

    func updateUIView(_ uiView: CalibratedBlurContainerView, context: Context) {
        uiView.setIntensity(intensity)
    }
}

private final class CalibratedBlurContainerView: UIView {
    private let effectView = UIVisualEffectView(effect: nil)
    private var animator: UIViewPropertyAnimator?
    private var targetIntensity: CGFloat

    init(intensity: CGFloat) {
        self.targetIntensity = intensity
        super.init(frame: .zero)
        backgroundColor = .clear
        effectView.frame = bounds
        effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(effectView)
        rebuildAnimator()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setIntensity(_ value: CGFloat) {
        guard abs(targetIntensity - value) > 0.005 else { return }
        targetIntensity = value
        animator?.fractionComplete = value
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            rebuildAnimator()
        }
    }

    private func rebuildAnimator() {
        animator?.stopAnimation(true)
        effectView.effect = nil
        let anim = UIViewPropertyAnimator(duration: 1.0, curve: .linear) { [weak effectView] in
            effectView?.effect = UIBlurEffect(style: .systemUltraThinMaterialLight)
        }
        anim.pausesOnCompletion = true
        anim.fractionComplete = targetIntensity
        animator = anim
    }

    deinit {
        animator?.stopAnimation(true)
    }
}

// MARK: - Ducati TFT Tachometer-Inspired Arc Gauge (with Glowing Tip & Smooth Sweep)

struct DucatiArcGauge: View {
    let score: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appearProgress: Double = 0

    private var clampedFraction: Double {
        min(1.0, max(0.0, Double(score) / 100.0))
    }

    var body: some View {
        let liveFraction = clampedFraction * appearProgress

        ZStack(alignment: .bottom) {
            DucatiGaugeArcShape(startFraction: 0.0, endFraction: 1.0)
                .stroke(
                    CarbonTheme.surfaceContainerHighest,
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                )

            DucatiGaugeArcShape(startFraction: 0.80, endFraction: 1.0)
                .stroke(
                    CarbonTheme.primary.opacity(0.45),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                )

            DucatiGaugeArcShape(startFraction: 0.0, endFraction: liveFraction)
                .stroke(
                    LinearGradient(
                        colors: [CarbonTheme.secondary.opacity(0.75), CarbonTheme.secondary],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                )

            DucatiGaugeTicksShape()
                .stroke(
                    CarbonTheme.outline,
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )

            // Outer soft glow + solid tip dot
            DucatiGaugeTipDotShape(activeFraction: liveFraction, dotRadius: 7.5)
                .fill(CarbonTheme.secondary.opacity(0.24))

            DucatiGaugeTipDotShape(activeFraction: liveFraction, dotRadius: 3.5)
                .fill(CarbonTheme.secondary)

            Text("\(Int((Double(score) * appearProgress).rounded()))%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .padding(.bottom, 6)
        }
        .frame(width: 128, height: 64)
        .onAppear {
            if reduceMotion {
                appearProgress = 1.0
            } else {
                withAnimation(CarbonTheme.Motion.gaugeLoad) {
                    appearProgress = 1.0
                }
            }
        }
    }
}

private struct DucatiGaugeArcShape: Shape {
    var startFraction: Double
    var endFraction: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(startFraction, endFraction) }
        set {
            startFraction = newValue.first
            endFraction = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.width * 0.5, y: rect.height * 0.84)
        let radius = min(rect.width * 0.37, rect.height * 0.69)
        let startDeg = 192.0
        let sweepDeg = 156.0

        var p = Path()
        guard endFraction > startFraction + 0.002 else { return p }
        p.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(startDeg + sweepDeg * startFraction),
            endAngle: .degrees(startDeg + sweepDeg * endFraction),
            clockwise: false
        )
        return p
    }
}

private struct DucatiGaugeTicksShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let center = CGPoint(x: rect.width * 0.5, y: rect.height * 0.84)
        let radius = min(rect.width * 0.37, rect.height * 0.69)
        let startDeg = 192.0
        let sweepDeg = 156.0

        for fraction in [0.08, 0.32, 0.58, 0.84] {
            let rad = (startDeg + sweepDeg * fraction) * .pi / 180.0
            let innerR = radius - 9
            let outerR = radius - 4
            p.move(to: CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR))
            p.addLine(to: CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR))
        }
        return p
    }
}

private struct DucatiGaugeTipDotShape: Shape {
    var activeFraction: Double
    var dotRadius: CGFloat = 3.5

    var animatableData: Double {
        get { activeFraction }
        set { activeFraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let center = CGPoint(x: rect.width * 0.5, y: rect.height * 0.84)
        let radius = min(rect.width * 0.37, rect.height * 0.69)
        let startDeg = 192.0
        let sweepDeg = 156.0

        let tipRad = (startDeg + sweepDeg * activeFraction) * .pi / 180.0
        let tipCenter = CGPoint(
            x: center.x + cos(tipRad) * radius,
            y: center.y + sin(tipRad) * radius
        )
        p.addEllipse(
            in: CGRect(
                x: tipCenter.x - dotRadius,
                y: tipCenter.y - dotRadius,
                width: dotRadius * 2,
                height: dotRadius * 2
            )
        )
        return p
    }
}

// MARK: - Progressive-Reveal + Left Y-Axis + Bottom X-Axis + 1:1 Haptic Scrubbing Telemetry Chart

struct HorizontalRevealClipShape: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(1.0, max(0.0, progress))
        return Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * clamped, height: rect.height))
    }
}

struct TelemetryCurveCanvas: View {
    struct Series: Sendable {
        let values: [Double]
        let color: Color
        var lineWidth: CGFloat = 2.5
        var isDashed: Bool = false
        var unitSuffix: String = ""
        var showAreaFill: Bool = false
    }

    let series: [Series]
    var showHorizontalGrid: Bool = true
    var showAxes: Bool = true
    var xAxisLabels: [String] = []
    var highlightBandRange: ClosedRange<Double>? = nil
    var highlightBandColor: Color = CarbonTheme.secondary
    var enableScrubbing: Bool = false
    var animateInitialReveal: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealProgress: CGFloat
    @State private var scrubFraction: CGFloat? = nil
    @State private var lastHapticIndex: Int? = nil

    init(
        series: [Series],
        showHorizontalGrid: Bool = true,
        showAxes: Bool = true,
        xAxisLabels: [String] = [],
        highlightBandRange: ClosedRange<Double>? = nil,
        highlightBandColor: Color = CarbonTheme.secondary,
        enableScrubbing: Bool = false,
        animateInitialReveal: Bool = true
    ) {
        self.series = series
        self.showHorizontalGrid = showHorizontalGrid
        self.showAxes = showAxes
        self.xAxisLabels = xAxisLabels
        self.highlightBandRange = highlightBandRange
        self.highlightBandColor = highlightBandColor
        self.enableScrubbing = enableScrubbing
        self.animateInitialReveal = animateInitialReveal
        self._revealProgress = State(initialValue: animateInitialReveal ? 0.0 : 1.0)
    }

    var body: some View {
        let primaryValues = series.first?.values ?? []
        let rawMin = primaryValues.min() ?? 0
        let rawMax = primaryValues.max() ?? 100
        let pMin: Double = (rawMax - rawMin < 2.0) ? max(0, rawMin - 4.0) : rawMin
        let pMax: Double = (rawMax - rawMin < 2.0) ? (rawMax + 4.0) : rawMax
        let pMid = (pMin + pMax) * 0.5
        let hasXAxis = showAxes && !xAxisLabels.isEmpty

        GeometryReader { geo in
            let padLeft: CGFloat = showAxes ? 38 : 8
            let padRight: CGFloat = 12
            let padTop: CGFloat = 12
            let padBottom: CGFloat = hasXAxis ? 22 : 10

            ZStack(alignment: .top) {
                CarbonTheme.surfaceContainerLowest
                CarbonWeaveBackground()

                // Layer 1: Unclipped Static Instrumentation Grid + Left Y-Axis + Bottom X-Axis
                Canvas { context, size in
                    let plotW = max(1, size.width - padLeft - padRight)
                    let plotH = max(1, size.height - padTop - padBottom)
                    let isExpanded = size.width >= 520 || size.height >= 195
                    let vSegments = isExpanded ? 8 : 4
                    let axisFontSize: CGFloat = isExpanded ? 10.5 : 9.5

                    for idx in 1..<vSegments {
                        let x = padLeft + plotW * CGFloat(idx) / CGFloat(vSegments)
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: x, y: padTop))
                        vLine.addLine(to: CGPoint(x: x, y: padTop + plotH))
                        context.stroke(
                            vLine,
                            with: .color(CarbonTheme.outlineVariant.opacity(0.8)),
                            style: StrokeStyle(lineWidth: 1, dash: [2, 4])
                        )
                    }

                    let yTicks: [(CGFloat, Double)] = isExpanded
                        ? [
                            (0.0, pMax),
                            (0.25, pMin + (pMax - pMin) * 0.75),
                            (0.5, pMid),
                            (0.75, pMin + (pMax - pMin) * 0.25),
                            (1.0, pMin),
                        ]
                        : [
                            (0.0, pMax),
                            (0.5, pMid),
                            (1.0, pMin),
                        ]
                    for (normFromTop, val) in yTicks {
                        let y = padTop + plotH * normFromTop
                        if showHorizontalGrid || showAxes {
                            var hLine = Path()
                            hLine.move(to: CGPoint(x: padLeft, y: y))
                            hLine.addLine(to: CGPoint(x: padLeft + plotW, y: y))
                            context.stroke(
                                hLine,
                                with: .color(CarbonTheme.outlineVariant),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                            )
                        }
                        if showAxes && !primaryValues.isEmpty {
                            let labelStr = "\(Int(val.rounded()))"
                            context.draw(
                                Text(labelStr)
                                    .font(.system(size: axisFontSize, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant),
                                at: CGPoint(x: padLeft - 6, y: y),
                                anchor: .trailing
                            )
                        }
                    }

                    if hasXAxis {
                        let count = xAxisLabels.count
                        for (idx, label) in xAxisLabels.enumerated() {
                            let frac = count == 1 ? 0.5 : CGFloat(idx) / CGFloat(count - 1)
                            let x = padLeft + plotW * frac
                            let anchor: UnitPoint = idx == 0 ? .leading : (idx == count - 1 ? .trailing : .center)
                            context.draw(
                                Text(label)
                                    .font(.system(size: axisFontSize, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant),
                                at: CGPoint(x: x, y: size.height - 9),
                                anchor: anchor
                            )
                        }
                    }

                    if let band = highlightBandRange {
                        let topY = padTop + plotH * (1.0 - band.upperBound)
                        let bottomY = padTop + plotH * (1.0 - band.lowerBound)
                        let rect = CGRect(x: padLeft, y: topY, width: plotW, height: max(2, bottomY - topY))
                        context.fill(Path(rect), with: .color(highlightBandColor.opacity(0.10)))
                    }
                }

                // Layer 2: 120Hz GPU-Revealed Telemetry Curves & Area Gradients
                Canvas { context, size in
                    let plotW = max(1, size.width - padLeft - padRight)
                    let plotH = max(1, size.height - padTop - padBottom)

                    for (seriesIdx, item) in series.enumerated() where !item.values.isEmpty {
                        let effectiveValues = item.values.count == 1 ? [item.values[0], item.values[0]] : item.values
                        let rawLo = effectiveValues.min() ?? 0
                        let rawHi = effectiveValues.max() ?? 1
                        let minV = (rawHi - rawLo < 2.0) ? max(0, rawLo - 4.0) : rawLo
                        let maxV = (rawHi - rawLo < 2.0) ? (rawHi + 4.0) : rawHi
                        let span = max(0.001, maxV - minV)

                        var points: [CGPoint] = []
                        points.reserveCapacity(effectiveValues.count)
                        var line = Path()
                        for (idx, val) in effectiveValues.enumerated() {
                            let progress = CGFloat(idx) / CGFloat(effectiveValues.count - 1)
                            let norm = (val - minV) / span
                            let pt = CGPoint(
                                x: padLeft + progress * plotW,
                                y: padTop + (1.0 - CGFloat(norm)) * plotH
                            )
                            points.append(pt)
                            if idx == 0 {
                                line.move(to: pt)
                            } else {
                                line.addLine(to: pt)
                            }
                        }

                        if (item.showAreaFill || seriesIdx == 0) && !item.isDashed {
                            var area = line
                            if let lastPt = points.last, let firstPt = points.first {
                                area.addLine(to: CGPoint(x: lastPt.x, y: padTop + plotH))
                                area.addLine(to: CGPoint(x: firstPt.x, y: padTop + plotH))
                                area.closeSubpath()
                            }
                            context.fill(
                                area,
                                with: .linearGradient(
                                    Gradient(colors: [item.color.opacity(0.22), item.color.opacity(0.0)]),
                                    startPoint: CGPoint(x: 0, y: padTop),
                                    endPoint: CGPoint(x: 0, y: padTop + plotH)
                                )
                            )
                        }

                        let strokeStyle = StrokeStyle(
                            lineWidth: item.lineWidth,
                            lineCap: .round,
                            lineJoin: .round,
                            dash: item.isDashed ? [4, 3] : []
                        )
                        context.stroke(line, with: .color(item.color), style: strokeStyle)
                    }
                }
                .clipShape(HorizontalRevealClipShape(progress: revealProgress))

                // Layer 3: Active 1:1 Finger Scrubbing Crosshair & Halo Dots
                if let scrub = scrubFraction {
                    Canvas { context, size in
                        let plotW = max(1, size.width - padLeft - padRight)
                        let plotH = max(1, size.height - padTop - padBottom)
                        let cursorX = padLeft + scrub * plotW

                        var cursor = Path()
                        cursor.move(to: CGPoint(x: cursorX, y: padTop))
                        cursor.addLine(to: CGPoint(x: cursorX, y: padTop + plotH))
                        context.stroke(
                            cursor,
                            with: .color(CarbonTheme.primary.opacity(0.85)),
                            style: StrokeStyle(lineWidth: 1.2)
                        )

                        for item in series where !item.values.isEmpty {
                            let effectiveValues = item.values.count == 1 ? [item.values[0], item.values[0]] : item.values
                            let rawLo = effectiveValues.min() ?? 0
                            let rawHi = effectiveValues.max() ?? 1
                            let minV = (rawHi - rawLo < 2.0) ? max(0, rawLo - 4.0) : rawLo
                            let maxV = (rawHi - rawLo < 2.0) ? (rawHi + 4.0) : rawHi
                            let span = max(0.001, maxV - minV)

                            let sampleIdx = min(effectiveValues.count - 1, max(0, Int((scrub * CGFloat(effectiveValues.count - 1)).rounded())))
                            let progress = CGFloat(sampleIdx) / CGFloat(effectiveValues.count - 1)
                            let norm = (effectiveValues[sampleIdx] - minV) / span
                            let pt = CGPoint(
                                x: padLeft + progress * plotW,
                                y: padTop + (1.0 - CGFloat(norm)) * plotH
                            )
                            let haloRect = CGRect(x: pt.x - 7, y: pt.y - 7, width: 14, height: 14)
                            let coreRect = CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)
                            context.fill(Path(ellipseIn: haloRect), with: .color(item.color.opacity(0.28)))
                            context.fill(Path(ellipseIn: coreRect), with: .color(item.color))
                        }
                    }
                }

                if let scrub = scrubFraction {
                    let readings = scrubbedReadout(at: scrub)
                    if !readings.isEmpty {
                        HStack(spacing: 8) {
                            if let timeHint = scrubbedTimeHint(at: scrub) {
                                Text(timeHint)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            ForEach(Array(readings.enumerated()), id: \.offset) { _, pair in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(pair.1)
                                        .frame(width: 6, height: 6)
                                    Text(pair.0)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(CarbonTheme.onSurface)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(CarbonTheme.surfaceContainerHigh.opacity(0.95), in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CarbonTheme.primary.opacity(0.55), lineWidth: 1)
                        }
                        .padding(.top, 5)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: enableScrubbing ? 8 : 10_000)
                    .onChanged { value in
                        guard enableScrubbing else { return }
                        let plotW = max(1, geo.size.width - padLeft - padRight)
                        let fraction = min(1.0, max(0.0, (value.location.x - padLeft) / plotW))
                        scrubFraction = fraction

                        if let primaryCount = series.first?.values.count, primaryCount > 1 {
                            let idx = Int((fraction * CGFloat(primaryCount - 1)).rounded())
                            if idx != lastHapticIndex {
                                lastHapticIndex = idx
                                CarbonHaptics.selection()
                            }
                        }
                    }
                    .onEnded { _ in
                        guard enableScrubbing else { return }
                        withAnimation(CarbonTheme.Motion.press) {
                            scrubFraction = nil
                            lastHapticIndex = nil
                        }
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                .strokeBorder(scrubFraction != nil ? CarbonTheme.primary.opacity(0.6) : CarbonTheme.outlineVariant, lineWidth: 1)
        }
        .task {
            guard revealProgress < 1.0 else { return }
            if reduceMotion || !animateInitialReveal {
                revealProgress = 1.0
                return
            }
            try? await Task.sleep(for: .milliseconds(24))
            withAnimation(CarbonTheme.Motion.chartReveal) {
                revealProgress = 1.0
            }
            try? await Task.sleep(for: .milliseconds(720))
            if revealProgress < 1.0 {
                revealProgress = 1.0
            }
        }
    }

    private func scrubbedTimeHint(at fraction: CGFloat) -> String? {
        guard xAxisLabels.count >= 2,
              let startMin = parseHHMMMinutes(xAxisLabels.first),
              let endMin = parseHHMMMinutes(xAxisLabels.last),
              endMin >= startMin
        else { return nil }
        let interp = Int((Double(startMin) + Double(endMin - startMin) * Double(fraction)).rounded())
        return String(format: "%02d:%02d", (interp / 60) % 24, interp % 60)
    }

    private func parseHHMMMinutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let parts = text.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    private func scrubbedReadout(at fraction: CGFloat) -> [(String, Color)] {
        var out: [(String, Color)] = []
        for item in series where !item.values.isEmpty {
            let idx = min(item.values.count - 1, max(0, Int((fraction * CGFloat(item.values.count - 1)).rounded())))
            let val = Int(item.values[idx].rounded())
            let suffix = item.unitSuffix.isEmpty ? "" : " \(item.unitSuffix)"
            out.append(("\(val)\(suffix)", item.color))
        }
        return out
    }
}

// MARK: - Animated Multi-Segment Proportional Bar (`TrainingLoad` / `Stress` / `SleepStages`)

struct AnimatedSegmentedBar: View {
    struct Segment: Identifiable {
        let id: String
        let weight: Double
        let color: Color
    }

    let segments: [Segment]
    var height: CGFloat = 8
    var cornerRadius: CGFloat = 999
    var interSegmentSpacing: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fillProgress: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let total = max(0.001, segments.reduce(0.0) { $0 + max(0, $1.weight) })
            let totalGaps = interSegmentSpacing * CGFloat(max(0, segments.count - 1))
            let usableW = max(1, (proxy.size.width - totalGaps) * fillProgress)

            HStack(spacing: interSegmentSpacing) {
                ForEach(segments) { seg in
                    Rectangle()
                        .fill(seg.color)
                        .frame(width: max(2, usableW * CGFloat(max(0, seg.weight) / total)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: height)
        .background(
            CarbonTheme.surfaceContainerHigh,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .onAppear {
            if reduceMotion {
                fillProgress = 1.0
            } else {
                withAnimation(CarbonTheme.Motion.gaugeLoad) {
                    fillProgress = 1.0
                }
            }
        }
    }
}

// MARK: - Animated Heart Rate Zone Bar Row (Z1–Z5)

struct HeartRateZoneRow: View {
    let zoneLabel: String
    let fraction: Double
    let durationText: String
    let barColor: Color
    var delayIndex: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barProgress: Double = 0

    var body: some View {
        HStack(spacing: CarbonTheme.Spacing.sm) {
            Text(zoneLabel)
                .font(CarbonTheme.Typography.monoSm)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .frame(width: 36, alignment: .leading)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(CarbonTheme.surfaceContainerHigh)
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(6, proxy.size.width * min(1.0, max(0.02, fraction)) * barProgress))
                }
            }
            .frame(height: 10)

            Text(durationText)
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .foregroundStyle(CarbonTheme.onSurface)
                .frame(width: 54, alignment: .trailing)
        }
        .onAppear {
            if reduceMotion {
                barProgress = 1.0
            } else {
                withAnimation(CarbonTheme.Motion.gaugeLoad.delay(Double(delayIndex) * 0.05)) {
                    barProgress = 1.0
                }
            }
        }
    }
}

// MARK: - Restore Native iOS Interactive Edge-Swipe Pop Gesture When System Nav Bar Is Hidden

private struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> HelperViewController {
        let vc = HelperViewController()
        vc.onAttach = { nav in
            context.coordinator.attach(to: nav)
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: HelperViewController, context: Context) {
        if let nav = uiViewController.navigationController {
            context.coordinator.attach(to: nav)
        }
    }

    final class HelperViewController: UIViewController {
        var onAttach: ((UINavigationController) -> Void)?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            attachIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachIfNeeded()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attachIfNeeded()
        }

        private func attachIfNeeded() {
            if let nav = navigationController {
                onAttach?(nav)
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var navController: UINavigationController?

        func attach(to nav: UINavigationController) {
            navController = nav
            guard let pop = nav.interactivePopGestureRecognizer else { return }
            pop.isEnabled = true
            if pop.delegate !== self {
                pop.delegate = self
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navController else { return false }
            return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

extension View {
    func enableNativeInteractivePop() -> some View {
        background(
            InteractivePopGestureEnabler()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}
