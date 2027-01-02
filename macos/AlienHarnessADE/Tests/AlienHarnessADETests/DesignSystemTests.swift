import XCTest
@testable import AlienHarnessADELib

final class DesignSystemTests: XCTestCase {
  func testDarkPaletteMeetsWCAG22AA() {
    let p = ADEPalette.dark
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.sidebarSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.elevatedSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.composerSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.userBubbleSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.codeSurfaceRGB), 4.5)

    XCTAssertGreaterThanOrEqual(p.fgSecondaryRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgSecondaryRGB.contrastRatio(against: p.sidebarSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgSecondaryRGB.contrastRatio(against: p.elevatedSurfaceRGB), 4.5)

    XCTAssertGreaterThanOrEqual(p.fgMutedRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgMutedRGB.contrastRatio(against: p.sidebarSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgMutedRGB.contrastRatio(against: p.elevatedSurfaceRGB), 4.5)

    XCTAssertGreaterThanOrEqual(p.onAccentSolidRGB.contrastRatio(against: p.accentSolidBgRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.accentHeroRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.accentHeroRGB.contrastRatio(against: p.accentSoftBgRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.focusRingRGB.contrastRatio(against: p.canvasGroundRGB), 3.0)
    XCTAssertGreaterThanOrEqual(p.focusRingRGB.contrastRatio(against: p.composerSurfaceRGB), 3.0)

    XCTAssertGreaterThanOrEqual(p.statusSuccessRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.statusWarningRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.statusDangerRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.statusInfoRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
  }

  func testLightPaletteMeetsWCAG22AA() {
    let p = ADEPalette.light
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.sidebarSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.elevatedSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.composerSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.userBubbleSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgPrimaryRGB.contrastRatio(against: p.codeSurfaceRGB), 4.5)

    XCTAssertGreaterThanOrEqual(p.fgSecondaryRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgSecondaryRGB.contrastRatio(against: p.sidebarSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgSecondaryRGB.contrastRatio(against: p.elevatedSurfaceRGB), 4.5)

    XCTAssertGreaterThanOrEqual(p.fgMutedRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgMutedRGB.contrastRatio(against: p.sidebarSurfaceRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.fgMutedRGB.contrastRatio(against: p.elevatedSurfaceRGB), 4.5)

    XCTAssertGreaterThanOrEqual(p.onAccentSolidRGB.contrastRatio(against: p.accentSolidBgRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.accentHeroRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.accentHeroRGB.contrastRatio(against: p.accentSoftBgRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.focusRingRGB.contrastRatio(against: p.canvasGroundRGB), 3.0)
    XCTAssertGreaterThanOrEqual(p.focusRingRGB.contrastRatio(against: p.composerSurfaceRGB), 3.0)

    XCTAssertGreaterThanOrEqual(p.statusSuccessRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.statusWarningRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.statusDangerRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
    XCTAssertGreaterThanOrEqual(p.statusInfoRGB.contrastRatio(against: p.canvasGroundRGB), 4.5)
  }

  func testNoPurpleBlueAITellAccent() {
    XCTAssertFalse(ADEPalette.dark.accentHeroRGB.isPurpleBlueAITell)
    XCTAssertFalse(ADEPalette.light.accentHeroRGB.isPurpleBlueAITell)
    XCTAssertFalse(ADEPalette.dark.accentSolidBgRGB.isPurpleBlueAITell)
    XCTAssertFalse(ADEPalette.light.accentSolidBgRGB.isPurpleBlueAITell)

    // Positive check: legacy periwinkle/indigo hues must be rejected
    XCTAssertTrue(ADERGBColor(143, 166, 235).isPurpleBlueAITell)
    XCTAssertTrue(ADERGBColor(99, 102, 241).isPurpleBlueAITell)
    XCTAssertTrue(ADERGBColor(139, 92, 246).isPurpleBlueAITell)
    XCTAssertTrue(ADERGBColor(92, 115, 173).isPurpleBlueAITell)
  }

  func testThemeModeCLIParsingAndPersistence() {
    XCTAssertEqual(ADEThemeMode.parseCLI("dark"), .dark)
    XCTAssertEqual(ADEThemeMode.parseCLI("LIGHT"), .light)
    XCTAssertEqual(ADEThemeMode.parseCLI(" system "), .system)
    XCTAssertNil(ADEThemeMode.parseCLI("neon"))
    XCTAssertNil(ADEThemeMode.parseCLI(nil))

    let suiteName = "ade.tests.theme.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    XCTAssertEqual(ADEThemeMode.loadPersisted(from: defaults), .dark)
    ADEThemeMode.light.persist(to: defaults)
    XCTAssertEqual(ADEThemeMode.loadPersisted(from: defaults), .light)
    ADEThemeMode.system.persist(to: defaults)
    XCTAssertEqual(ADEThemeMode.loadPersisted(from: defaults), .system)
    XCTAssertEqual(ADEThemeMode.system.next, .dark)
    XCTAssertEqual(ADEThemeMode.dark.next, .light)
    XCTAssertEqual(ADEThemeMode.light.next, .system)
  }

  func testPureAlienUiAuditTokensOp() throws {
    let repoRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    let kernel = AgulDesktopKernel(workspacePath: repoRoot.path)
    defer { kernel.shutdown() }
    let res = kernel.uiAuditTokens()
    // Note: if the rebuilt alien-harness-desktop binary isn't built yet during standalone unit test,
    // verify only when the kernel reports ui_audit_tokens.
    if res.rule != "kernel-offline" && res.rule != "unknown" {
      XCTAssertTrue(res.pass, "Expected ui_audit_tokens to pass, got rule=\(res.rule)")
      XCTAssertEqual(res.rule, "ui-audit-ok")
      XCTAssertGreaterThanOrEqual(res.darkTextX100, 450)
      XCTAssertGreaterThanOrEqual(res.lightTextX100, 450)
      XCTAssertGreaterThanOrEqual(res.darkAccentX100, 300)
      XCTAssertGreaterThanOrEqual(res.lightAccentX100, 300)
    }
  }
}
