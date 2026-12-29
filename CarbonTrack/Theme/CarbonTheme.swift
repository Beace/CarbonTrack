import SwiftUI
import UIKit

// MARK: - Appearance Mode (Defaults to Following iOS System Theme)

nonisolated enum CarbonAppearanceMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: tr("跟随系统", "System")
        case .light: tr("赛道钛白", "Light")
        case .dark: tr("碳纤暗黑", "Dark")
        }
    }

    var menuTitle: String {
        switch self {
        case .system: tr("跟随系统（默认）", "Follow System (Default)")
        case .light: tr("浅色 · 赛道钛白", "Light · Titanium")
        case .dark: tr("深色 · 碳纤暗黑", "Dark · Carbon")
        }
    }

    var sfSymbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var uiInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum CarbonAppearanceController {
    nonisolated private static let storageKey = "carbontrack.appearance_mode"

    nonisolated static func loadSavedMode(from defaults: UserDefaults = .standard) -> CarbonAppearanceMode {
        guard let raw = defaults.string(forKey: storageKey),
              let mode = CarbonAppearanceMode(rawValue: raw)
        else {
            return .system
        }
        return mode
    }

    nonisolated static func persistMode(_ mode: CarbonAppearanceMode, to defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: storageKey)
    }

    static func apply(_ mode: CarbonAppearanceMode, animated: Bool = true) {
        let style = mode.uiInterfaceStyle
        var foundWindow = false
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                foundWindow = true
                guard window.overrideUserInterfaceStyle != style else { continue }
                if animated {
                    UIView.transition(
                        with: window,
                        duration: 0.24,
                        options: [.transitionCrossDissolve, .allowAnimatedContent]
                    ) {
                        window.overrideUserInterfaceStyle = style
                    }
                } else {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
        if !foundWindow, style != .unspecified {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(30))
                for scene in UIApplication.shared.connectedScenes {
                    guard let ws = scene as? UIWindowScene else { continue }
                    for w in ws.windows where w.overrideUserInterfaceStyle != style {
                        w.overrideUserInterfaceStyle = style
                    }
                }
            }
        }
    }
}

/// CarbonTrack Dual-Appearance Design System:
/// - **Dark (`碳纤暗黑`)**: Ducati Corse `#CC0000`/`#FF5541` × Matte Carbon Black `#131316`/`#1F1F22`
/// - **Light (`赛道钛白`)**: Ducati Panigale Factory Red `#D91E18` × Pearl Ceramic White `#FFFFFF` & Machined Alabaster Titanium `#F2F4F8`
enum CarbonTheme {
    nonisolated static func dynamicUIColor(dark darkHex: UInt32, light lightHex: UInt32) -> UIColor {
        let darkColor = UIColor(hex: darkHex)
        let lightColor = UIColor(hex: lightHex)
        return UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        }
    }

    private static func dynamic(dark darkHex: UInt32, light lightHex: UInt32) -> Color {
        Color(uiColor: dynamicUIColor(dark: darkHex, light: lightHex))
    }

    // MARK: - Core Tonal Surfaces (Carbon Black <-> Pearl Ceramic & Titanium Alabaster)
    static let background = dynamic(dark: 0x131316, light: 0xF2F4F8)
    static let surface = dynamic(dark: 0x131316, light: 0xF2F4F8)
    static let surfaceContainerLowest = dynamic(dark: 0x0E0E11, light: 0xE9ECF2)
    static let surfaceContainerLow = dynamic(dark: 0x1B1B1E, light: 0xF9FAFC)
    static let surfaceContainer = dynamic(dark: 0x1F1F22, light: 0xFFFFFF)
    static let surfaceContainerHigh = dynamic(dark: 0x2A2A2D, light: 0xE5E8F0)
    static let surfaceContainerHighest = dynamic(dark: 0x353438, light: 0xD3D8E3)

    // MARK: - Text & Outlines (WCAG AA+ Daylight & Night Contrast)
    static let onSurface = dynamic(dark: 0xE4E1E6, light: 0x13151A)
    static let onSurfaceVariant = dynamic(dark: 0xB5B3B7, light: 0x5A606D)
    static let outline = dynamic(dark: 0x929094, light: 0x858B99)
    static let outlineVariant = dynamic(dark: 0x353438, light: 0xDCE0EA)

    // MARK: - Brand & Domain Telemetry Accents
    static let primary = dynamic(dark: 0xFF5541, light: 0xD91E18)
    static let onPrimary = dynamic(dark: 0x0E0E11, light: 0xFFFFFF)
    static let primaryContainer = dynamic(dark: 0xCC0000, light: 0xB80D0D)
    static let onPrimaryContainer = dynamic(dark: 0xFFDAD4, light: 0xFFFFFF)

    static let secondary = dynamic(dark: 0x4EDEA3, light: 0x009663)
    static let onSecondary = dynamic(dark: 0x003824, light: 0xFFFFFF)
    static let secondaryContainer = dynamic(dark: 0x00A572, light: 0xD6F5E8)
    static let onSecondaryContainer = dynamic(dark: 0x002114, light: 0x005C3B)

    static let tertiary = dynamic(dark: 0xFFB95F, light: 0xC47000)
    static let onTertiary = dynamic(dark: 0x472A00, light: 0xFFFFFF)
    static let tertiaryContainer = dynamic(dark: 0x8E5900, light: 0xFFE8C2)
    static let onTertiaryContainer = dynamic(dark: 0xFFDDB8, light: 0x693A00)

    static let hr = dynamic(dark: 0xFF8A78, light: 0xDC2626)
    static let onHr = dynamic(dark: 0x410000, light: 0xFFFFFF)
    static let hrContainer = dynamic(dark: 0x930014, light: 0xFFE2E0)
    static let onHrContainer = dynamic(dark: 0xFFDAD7, light: 0x7F1D1D)

    static let sleep = dynamic(dark: 0xBDC2FF, light: 0x4A54D1)
    static let onSleep = dynamic(dark: 0x131E8C, light: 0xFFFFFF)
    static let sleepContainer = dynamic(dark: 0x2F3AA3, light: 0xE4E7FF)
    static let onSleepContainer = dynamic(dark: 0xE0E0FF, light: 0x1E2785)

    static let error = dynamic(dark: 0xFFB4AB, light: 0xC62828)
    static let errorContainer = dynamic(dark: 0x93000A, light: 0xFDE8E8)
    static let onErrorContainer = dynamic(dark: 0xFFDAD6, light: 0x7F1D1D)

    // MARK: - Spacing & Radii (`4pt` base unit)
    nonisolated enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let section: CGFloat = 24
        static let pageMargin: CGFloat = 16
    }

    nonisolated enum Radius {
        static let sm: CGFloat = 4
        static let base: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    // MARK: - Typography
    enum Typography {
        static let displayLgMobile = Font(UIFont.monospacedSystemFont(ofSize: 32, weight: .bold))
        static let headlineLg = Font.system(size: 24, weight: .semibold, design: .default)
        static let headlineMd = Font.system(size: 20, weight: .semibold, design: .default)
        static let titleMd = Font.system(size: 16, weight: .semibold, design: .default)
        static let monoTitleMd = Font(UIFont.monospacedSystemFont(ofSize: 16, weight: .bold))
        static let bodyMd = Font.system(size: 14, weight: .regular, design: .default)
        static let bodySm = Font.system(size: 12, weight: .regular, design: .default)
        static let labelLg = Font.system(size: 14, weight: .semibold, design: .default)
        static let labelSm = Font.system(size: 12, weight: .semibold, design: .default)
        static let monoMetric = Font(UIFont.monospacedSystemFont(ofSize: 28, weight: .bold))
        static let monoSm = Font(UIFont.monospacedSystemFont(ofSize: 13, weight: .semibold))
    }

    // MARK: - Fluid Physical Motion System
    enum Motion {
        /// Instant touch-down & release feedback (140ms critically damped spring)
        static let press = Animation.spring(response: 0.18, dampingFraction: 0.84)
        /// Sliding indicator pills & chip selection (interruptible mid-flight)
        static let stateChange = Animation.spring(response: 0.28, dampingFraction: 0.86)
        /// Page & tab content morphing (<240ms strong ease-out)
        static let surfaceEnter = Animation.timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.22)
        /// Tachometer arc, zone bars & histogram ignition sweep
        static let gaugeLoad = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.62)
        /// Telemetry curve progressive draw
        static let chartReveal = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.68)
        /// Critically damped card cascade entrance
        static func stagger(index: Int) -> Animation {
            Animation.spring(response: 0.40, dampingFraction: 0.88)
                .delay(Double(min(index, 8)) * 0.042)
        }
    }
}

// MARK: - Synchronized Haptics (`apple-design` §13 Harmony)

enum CarbonHaptics {
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private static let selectionGen = UISelectionFeedbackGenerator()
    private static let notificationGen = UINotificationFeedbackGenerator()

    static func tapLight() {
        lightImpact.impactOccurred(intensity: 0.75)
    }

    static func tapSoft() {
        softImpact.impactOccurred(intensity: 0.65)
    }

    static func selection() {
        selectionGen.selectionChanged()
    }

    static func success() {
        notificationGen.notificationOccurred(.success)
    }

    static func error() {
        notificationGen.notificationOccurred(.error)
    }
}

// MARK: - iPhone Duo & Foldable / Multitasking Adaptive Layout Metrics

/// Container-driven layout metrics following Apple HIG for **iPhone Duo** (Folded 5.4" Cover Screen,
/// Unfolded 7.6" Regular × Regular Inner Display in Portrait & Landscape, and Split View Multitasking).
/// Never queries `UIScreen.main.bounds` or `UIDevice.current.orientation`.
nonisolated struct CarbonAdaptiveLayout: Equatable, Sendable {
    var containerSize: CGSize = CGSize(width: 393, height: 852)
    var isHorizontalRegular: Bool = false
    var isVerticalCompact: Bool = false

    /// Expanded dual-pane canvas (iPhone Duo unfolded 626×890pt / 890×626pt, or iPad).
    var isDuoExpanded: Bool {
        isHorizontalRegular || containerSize.width >= 580
    }

    /// Wide unfolded / landscape canvas (>= 740pt): promotes bottom dock to a leading vertical navigation rail.
    var usesSideNavigationRail: Bool {
        isDuoExpanded && containerSize.width >= 740
    }

    /// Shorter vertical viewport (iPhone Duo folded 5.4" cover ~678pt or compact landscape).
    var isCompactHeight: Bool {
        isVerticalCompact || containerSize.height < 690
    }

    /// Center gutter flanking the iPhone Duo book-style vertical crease so cards never straddle the fold.
    var paneGutter: CGFloat {
        isDuoExpanded ? 22 : CarbonTheme.Spacing.md
    }

    var horizontalPadding: CGFloat {
        isDuoExpanded ? 24 : CarbonTheme.Spacing.pageMargin
    }

    var bottomContentInset: CGFloat {
        usesSideNavigationRail ? 32 : 84
    }

    var compactGridColumns: Int {
        containerSize.width >= 780 ? 3 : 2
    }

    var activityListColumns: Int {
        isDuoExpanded ? 2 : 1
    }

    var readableContentMaxWidth: CGFloat {
        isDuoExpanded ? 1040 : .infinity
    }
}

extension EnvironmentValues {
    @Entry var carbonAdaptiveLayout: CarbonAdaptiveLayout = CarbonAdaptiveLayout()
}

// MARK: - Tactile Touch-Down Button Styles (`scale(0.972)` on pointer-down)

struct CarbonPressableStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.972
    var hapticOnTap: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let pressBrightness = colorScheme == .dark ? 0.035 : -0.022
        return configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .brightness(configuration.isPressed ? pressBrightness : 0.0)
            .animation(CarbonTheme.Motion.press, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed && hapticOnTap {
                    CarbonHaptics.tapSoft()
                }
            }
    }
}

// MARK: - Staggered Ignition Entrance Modifier (Respects `accessibilityReduceMotion`)

struct CarbonStaggerModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1.0 : 0.0)
            .offset(y: (isVisible || reduceMotion) ? 0 : 12)
            .scaleEffect((isVisible || reduceMotion) ? 1.0 : 0.982)
            .onAppear {
                guard !isVisible else { return }
                if reduceMotion {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isVisible = true
                    }
                } else {
                    withAnimation(CarbonTheme.Motion.stagger(index: index)) {
                        isVisible = true
                    }
                }
            }
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// Subtle 135-degree repeating carbon-fiber / brushed-titanium weave pattern adapting to Light & Dark schemes.
struct CarbonWeaveBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let weaveTint: Color = colorScheme == .dark
            ? .white.opacity(0.028)
            : .black.opacity(0.022)
        Canvas { context, size in
            let step: CGFloat = 8
            let diagonal = size.width + size.height
            var path = Path()
            var offset: CGFloat = -size.height
            while offset < diagonal {
                path.move(to: CGPoint(x: offset, y: 0))
                path.addLine(to: CGPoint(x: offset + size.height, y: size.height))
                offset += step
            }
            context.stroke(path, with: .color(weaveTint), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }
}

/// Standard CarbonTrack elevated / interactive card container with optional Ducati Red top or left accent border.
struct CarbonCardModifier: ViewModifier {
    var topAccent: Color? = nil
    var leftAccent: Color? = nil
    var hasCarbonWeave: Bool = false
    var padding: CGFloat = CarbonTheme.Spacing.lg
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    CarbonTheme.surfaceContainer
                    if hasCarbonWeave {
                        CarbonWeaveBackground()
                    }
                }
            }
            .overlay(alignment: .top) {
                if let topAccent {
                    Rectangle()
                        .fill(topAccent)
                        .frame(height: 2)
                }
            }
            .overlay(alignment: .leading) {
                if let leftAccent {
                    Rectangle()
                        .fill(leftAccent)
                        .frame(width: 2)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous)
                    .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }
            .shadow(
                color: .black.opacity(colorScheme == .light ? 0.045 : 0.0),
                radius: 10,
                x: 0,
                y: 3
            )
    }
}

extension View {
    func carbonCard(
        topAccent: Color? = nil,
        leftAccent: Color? = nil,
        hasCarbonWeave: Bool = false,
        padding: CGFloat = CarbonTheme.Spacing.lg
    ) -> some View {
        modifier(
            CarbonCardModifier(
                topAccent: topAccent,
                leftAccent: leftAccent,
                hasCarbonWeave: hasCarbonWeave,
                padding: padding
            )
        )
    }

    func carbonStagger(_ index: Int) -> some View {
        modifier(CarbonStaggerModifier(index: index))
    }
}
