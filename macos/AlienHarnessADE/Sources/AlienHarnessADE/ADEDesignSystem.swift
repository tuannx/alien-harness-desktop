import AppKit
import SwiftUI

// MARK: - Theme Mode (Persisted, CLI-Overridable)

public enum ADEThemeMode: String, CaseIterable, Identifiable, Sendable {
  case system
  case dark
  case light

  public static let defaultsKey = "ade.themeMode"

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .system: return "System"
    case .dark: return "Dark"
    case .light: return "Light"
    }
  }

  public var icon: String {
    switch self {
    case .system: return "circle.lefthalf.filled"
    case .dark: return "moon.fill"
    case .light: return "sun.max.fill"
    }
  }

  public var colorScheme: ColorScheme? {
    switch self {
    case .system: return nil
    case .dark: return .dark
    case .light: return .light
    }
  }

  public var nsAppearance: NSAppearance? {
    switch self {
    case .system: return nil
    case .dark: return NSAppearance(named: .darkAqua)
    case .light: return NSAppearance(named: .aqua)
    }
  }

  public var next: ADEThemeMode {
    switch self {
    case .system: return .dark
    case .dark: return .light
    case .light: return .system
    }
  }

  public static func parseCLI(_ raw: String?) -> ADEThemeMode? {
    guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
      return nil
    }
    return ADEThemeMode(rawValue: s)
  }

  public static func loadPersisted(from defaults: UserDefaults = .standard) -> ADEThemeMode {
    guard let raw = defaults.string(forKey: defaultsKey),
          let mode = ADEThemeMode(rawValue: raw) else {
      return .dark
    }
    return mode
  }

  public func persist(to defaults: UserDefaults = .standard) {
    defaults.set(rawValue, forKey: Self.defaultsKey)
  }
}

// MARK: - Exact sRGB Color & WCAG 2.2 Contrast Math

public struct ADERGBColor: Equatable, Sendable {
  public let r: Int
  public let g: Int
  public let b: Int

  public init(_ r: Int, _ g: Int, _ b: Int) {
    self.r = max(0, min(255, r))
    self.g = max(0, min(255, g))
    self.b = max(0, min(255, b))
  }

  public var swiftUIColor: Color {
    Color(
      .sRGB,
      red: Double(r) / 255.0,
      green: Double(g) / 255.0,
      blue: Double(b) / 255.0,
      opacity: 1.0
    )
  }

  public var nsColor: NSColor {
    NSColor(
      srgbRed: CGFloat(r) / 255.0,
      green: CGFloat(g) / 255.0,
      blue: CGFloat(b) / 255.0,
      alpha: 1.0
    )
  }

  public var relativeLuminance: Double {
    func linearize(_ channel: Int) -> Double {
      let c = Double(channel) / 255.0
      return c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
  }

  public func contrastRatio(against other: ADERGBColor) -> Double {
    let l1 = max(relativeLuminance, other.relativeLuminance)
    let l2 = min(relativeLuminance, other.relativeLuminance)
    return (l1 + 0.05) / (l2 + 0.05)
  }

  /// Mirrors `ui_tokens.aln/is-purple-ai-tell-p`.
  /// Flags purple/violet/indigo/periwinkle AI-tell hues; allows neutral grays and emerald-teal.
  public var isPurpleBlueAITell: Bool {
    let spread = b - min(r, g)
    return b > r && b > g && spread >= 35 && (r >= g || (b - g >= 25 && r >= g - 30))
  }
}

// MARK: - 60/30/10 Semantic Palette (Apple Native Minimalism & Swiss Editorial Precision)

public struct ADEPalette: Sendable {
  public let isDark: Bool

  // Exposed raw sRGB values for programmatic WCAG 2.2 AA verification
  public let canvasGroundRGB: ADERGBColor
  public let sidebarSurfaceRGB: ADERGBColor
  public let elevatedSurfaceRGB: ADERGBColor
  public let composerSurfaceRGB: ADERGBColor
  public let userBubbleSurfaceRGB: ADERGBColor
  public let codeSurfaceRGB: ADERGBColor
  public let codeHeaderSurfaceRGB: ADERGBColor
  public let borderSubtleRGB: ADERGBColor
  public let borderStrongRGB: ADERGBColor
  public let meterTrackRGB: ADERGBColor

  public let fgPrimaryRGB: ADERGBColor
  public let fgSecondaryRGB: ADERGBColor
  public let fgMutedRGB: ADERGBColor

  // Single 10% hero accent: Grounded Emerald-Teal (zero purple-blue AI tell)
  public let accentHeroRGB: ADERGBColor
  public let accentSolidBgRGB: ADERGBColor
  public let onAccentSolidRGB: ADERGBColor
  public let accentSoftBgRGB: ADERGBColor

  // Semantic status tokens (always paired with icon + text label)
  public let statusSuccessRGB: ADERGBColor
  public let statusWarningRGB: ADERGBColor
  public let statusDangerRGB: ADERGBColor
  public let statusInfoRGB: ADERGBColor

  public let focusRingRGB: ADERGBColor

  // SwiftUI Colors
  public var canvasGround: Color { canvasGroundRGB.swiftUIColor }
  public var sidebarSurface: Color { sidebarSurfaceRGB.swiftUIColor }
  public var elevatedSurface: Color { elevatedSurfaceRGB.swiftUIColor }
  public var composerSurface: Color { composerSurfaceRGB.swiftUIColor }
  public var userBubbleSurface: Color { userBubbleSurfaceRGB.swiftUIColor }
  public var codeSurface: Color { codeSurfaceRGB.swiftUIColor }
  public var codeHeaderSurface: Color { codeHeaderSurfaceRGB.swiftUIColor }
  public var borderSubtle: Color { borderSubtleRGB.swiftUIColor }
  public var borderStrong: Color { borderStrongRGB.swiftUIColor }
  public var meterTrack: Color { meterTrackRGB.swiftUIColor }

  public var fgPrimary: Color { fgPrimaryRGB.swiftUIColor }
  public var fgSecondary: Color { fgSecondaryRGB.swiftUIColor }
  public var fgMuted: Color { fgMutedRGB.swiftUIColor }

  public var accentHero: Color { accentHeroRGB.swiftUIColor }
  public var accentSolidBg: Color { accentSolidBgRGB.swiftUIColor }
  public var onAccentSolid: Color { onAccentSolidRGB.swiftUIColor }
  public var accentSoftBg: Color { accentSoftBgRGB.swiftUIColor }

  public var statusSuccess: Color { statusSuccessRGB.swiftUIColor }
  public var statusWarning: Color { statusWarningRGB.swiftUIColor }
  public var statusDanger: Color { statusDangerRGB.swiftUIColor }
  public var statusInfo: Color { statusInfoRGB.swiftUIColor }

  public var focusRing: Color { focusRingRGB.swiftUIColor }

  // Translucent interactive state overlays adapted per theme
  public var surfaceSubtle: Color {
    isDark
      ? Color.white.opacity(0.05)
      : Color(.sRGB, red: 0.08, green: 0.09, blue: 0.10, opacity: 0.045)
  }

  public var surfaceHover: Color {
    isDark
      ? Color.white.opacity(0.085)
      : Color(.sRGB, red: 0.08, green: 0.09, blue: 0.10, opacity: 0.08)
  }

  public var surfaceActive: Color {
    isDark
      ? Color.white.opacity(0.115)
      : Color(.sRGB, red: 0.08, green: 0.09, blue: 0.10, opacity: 0.115)
  }

  public var shadowColor: Color {
    isDark ? Color.black.opacity(0.32) : Color.black.opacity(0.10)
  }

  public static let dark = ADEPalette(
    isDark: true,
    canvasGroundRGB: ADERGBColor(20, 21, 23),       // #141517 warm charcoal
    sidebarSurfaceRGB: ADERGBColor(27, 29, 32),     // #1B1D20
    elevatedSurfaceRGB: ADERGBColor(34, 37, 42),    // #22252A
    composerSurfaceRGB: ADERGBColor(30, 33, 38),    // #1E2126
    userBubbleSurfaceRGB: ADERGBColor(38, 42, 48),  // #262A30
    codeSurfaceRGB: ADERGBColor(23, 25, 29),        // #17191D
    codeHeaderSurfaceRGB: ADERGBColor(31, 34, 40),  // #1F2228
    borderSubtleRGB: ADERGBColor(44, 48, 55),       // #2C3037
    borderStrongRGB: ADERGBColor(63, 69, 80),       // #3F4550
    meterTrackRGB: ADERGBColor(47, 52, 61),         // #2F343D
    fgPrimaryRGB: ADERGBColor(243, 244, 246),       // #F3F4F6 (>16:1)
    fgSecondaryRGB: ADERGBColor(180, 186, 196),     // #B4BAC4 (>9:1)
    fgMutedRGB: ADERGBColor(142, 149, 162),         // #8E95A2 (>5.8:1 AA)
    accentHeroRGB: ADERGBColor(45, 212, 191),       // #2DD4BF Emerald-Teal (>10:1)
    accentSolidBgRGB: ADERGBColor(15, 118, 110),    // #0F766E
    onAccentSolidRGB: ADERGBColor(255, 255, 255),   // #FFFFFF (>5.4:1 on #0F766E)
    accentSoftBgRGB: ADERGBColor(19, 52, 50),       // #133432
    statusSuccessRGB: ADERGBColor(52, 211, 153),    // #34D399
    statusWarningRGB: ADERGBColor(251, 191, 36),    // #FBBF24
    statusDangerRGB: ADERGBColor(248, 113, 113),    // #F87171
    statusInfoRGB: ADERGBColor(56, 189, 248),       // #38BDF8
    focusRingRGB: ADERGBColor(45, 212, 191)         // #2DD4BF
  )

  public static let light = ADEPalette(
    isDark: false,
    canvasGroundRGB: ADERGBColor(247, 246, 242),    // #F7F6F2 warm alabaster paper
    sidebarSurfaceRGB: ADERGBColor(239, 237, 231),  // #EFEDE7
    elevatedSurfaceRGB: ADERGBColor(255, 255, 255), // #FFFFFF
    composerSurfaceRGB: ADERGBColor(255, 255, 255), // #FFFFFF
    userBubbleSurfaceRGB: ADERGBColor(231, 228, 220), // #E7E4DC
    codeSurfaceRGB: ADERGBColor(240, 238, 232),     // #F0EEE8
    codeHeaderSurfaceRGB: ADERGBColor(231, 228, 220), // #E7E4DC
    borderSubtleRGB: ADERGBColor(220, 216, 204),    // #DCD8CC
    borderStrongRGB: ADERGBColor(185, 179, 163),    // #B9B3A3
    meterTrackRGB: ADERGBColor(221, 217, 206),      // #DDD9CE
    fgPrimaryRGB: ADERGBColor(22, 24, 26),          // #16181A (>16:1)
    fgSecondaryRGB: ADERGBColor(73, 78, 86),        // #494E56 (>7.5:1)
    fgMutedRGB: ADERGBColor(99, 105, 115),          // #636973 (>5.0:1 AA)
    accentHeroRGB: ADERGBColor(15, 118, 110),       // #0F766E (>5.0:1 on ground)
    accentSolidBgRGB: ADERGBColor(15, 118, 110),    // #0F766E
    onAccentSolidRGB: ADERGBColor(255, 255, 255),   // #FFFFFF (>5.4:1 on #0F766E)
    accentSoftBgRGB: ADERGBColor(221, 243, 240),    // #DDF3F0
    statusSuccessRGB: ADERGBColor(4, 120, 87),      // #047857
    statusWarningRGB: ADERGBColor(180, 83, 9),      // #B45309
    statusDangerRGB: ADERGBColor(185, 28, 28),      // #B91C1C
    statusInfoRGB: ADERGBColor(3, 105, 161),        // #0369A1
    focusRingRGB: ADERGBColor(15, 118, 110)         // #0F766E
  )

  public static func forScheme(_ scheme: ColorScheme) -> ADEPalette {
    scheme == .light ? .light : .dark
  }

  @MainActor
  public static func forThemeOrSystem(_ mode: ADEThemeMode) -> ADEPalette {
    switch mode {
    case .light: return .light
    case .dark: return .dark
    case .system:
      let best = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
      return best == .aqua ? .light : .dark
    }
  }
}

// MARK: - Motion Helpers (Reduced-Motion Safe)

public enum ADEMotion {
  public static func quick(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .easeOut(duration: 0.07)
  }

  public static func enter(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .easeOut(duration: 0.18)
  }

  public static func exit(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .easeIn(duration: 0.12)
  }
}

// MARK: - Typography Constants (SF Pro + SF Mono only)

public enum ADETypography {
  public static let proseMaxWidth: CGFloat = 720
  public static let bodyLineSpacing: CGFloat = 5
  public static let radiusSmall: CGFloat = 6
  public static let radiusMedium: CGFloat = 10
  public static let radiusLarge: CGFloat = 14
}

// MARK: - Tactile Press Button Style (<80ms feedback, reduced-motion safe)

public struct ADEPressableButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  public init() {}

  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
      .opacity(configuration.isPressed ? 0.86 : 1.0)
      .animation(ADEMotion.quick(reduceMotion: reduceMotion), value: configuration.isPressed)
  }
}

// MARK: - Accessible Status Pill (Icon + Label + Semantic Color)

public struct ADEStatusPill: View {
  let icon: String
  let label: String
  let tint: Color

  public init(icon: String, label: String, tint: Color) {
    self.icon = icon
    self.label = label
    self.tint = tint
  }

  public var body: some View {
    HStack(spacing: 4) {
      Image(systemName: icon)
        .font(.system(size: 9.5, weight: .semibold))
      Text(label)
        .font(.system(size: 10.5, weight: .semibold))
        .monospacedDigit()
    }
    .foregroundStyle(tint)
    .padding(.horizontal, 7)
    .padding(.vertical, 2.5)
    .background(tint.opacity(0.14))
    .clipShape(Capsule())
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Window Appearance Sync for macOS Titlebar Chrome

public struct ADEThemeWindowSync: NSViewRepresentable {
  let themeMode: ADEThemeMode
  let canvasNSColor: NSColor

  public init(themeMode: ADEThemeMode, canvasNSColor: NSColor) {
    self.themeMode = themeMode
    self.canvasNSColor = canvasNSColor
  }

  public func makeNSView(context: Context) -> NSView {
    let view = NSView()
    DispatchQueue.main.async {
      apply(to: view.window)
    }
    return view
  }

  public func updateNSView(_ nsView: NSView, context: Context) {
    DispatchQueue.main.async {
      apply(to: nsView.window)
    }
  }

  private func apply(to window: NSWindow?) {
    guard let win = window else { return }
    if win.appearance?.name != themeMode.nsAppearance?.name {
      win.appearance = themeMode.nsAppearance
    }
    win.backgroundColor = canvasNSColor
  }
}
