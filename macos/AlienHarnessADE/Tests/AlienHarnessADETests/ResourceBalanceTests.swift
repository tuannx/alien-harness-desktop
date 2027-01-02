import XCTest
@testable import AlienHarnessADELib

final class ResourceBalanceTests: XCTestCase {
  @MainActor
  func testMDParseCacheBoundedAndClears() {
    let cache = MDParseCache.shared
    cache.clear()
    XCTAssertEqual(cache.counts.blocks, 0)
    XCTAssertEqual(cache.counts.inline, 0)

    for i in 0..<(MDParseCache.maxBlockEntries + 15) {
      cache.warmBlocks(for: "## Heading \(i)\n\nBody paragraph \(i).")
    }
    XCTAssertEqual(cache.counts.blocks, MDParseCache.maxBlockEntries)

    for i in 0..<(MDParseCache.maxInlineEntries + 25) {
      _ = cache.inlineAttributed(for: "Token `sym_\(i)` value **\(i)**")
    }
    XCTAssertEqual(cache.counts.inline, MDParseCache.maxInlineEntries)

    cache.clear()
    XCTAssertEqual(cache.counts.blocks, 0)
    XCTAssertEqual(cache.counts.inline, 0)
  }

  func testBalancedResourcePolicyModes() {
    let gb: UInt64 = 1 << 30
    let free600GB: Int64 = 600 * Int64(gb)

    var autoCfg = ADEResourceConfig()
    autoCfg.mode = .auto
    let autoLimits = ADEResourceLimits.resolve(autoCfg, physicalBytes: 48 * gb, freeDiskBytes: free600GB)
    XCTAssertEqual(autoLimits.memoryMB, 140)
    XCTAssertEqual(autoLimits.warmBytes, 2 * 1_048_576)
    XCTAssertEqual(autoLimits.diskMB, 400)
    XCTAssertEqual(autoLimits.hotLimit, 48)
    XCTAssertEqual(autoLimits.hotKeep, 24)
    XCTAssertEqual(autoLimits.hiddenDelay, 20)

    var ramCfg = ADEResourceConfig()
    ramCfg.mode = .saveMemory
    let ramLimits = ADEResourceLimits.resolve(ramCfg, physicalBytes: 48 * gb, freeDiskBytes: free600GB)
    XCTAssertEqual(ramLimits.warmBytes, 0)
    XCTAssertEqual(ramLimits.hiddenDelay, 10)
    XCTAssertLessThan(ramLimits.hotLimit, autoLimits.hotLimit)

    var diskCfg = ADEResourceConfig()
    diskCfg.mode = .saveDisk
    let diskLimits = ADEResourceLimits.resolve(diskCfg, physicalBytes: 48 * gb, freeDiskBytes: free600GB)
    XCTAssertEqual(diskLimits.diskMB, 0)
    XCTAssertEqual(diskLimits.warmBytes, 4 * 1_048_576)
    XCTAssertEqual(diskLimits.hotLimit, 48)

    let lowDisk = ADEResourceLimits.resolve(autoCfg, physicalBytes: 48 * gb, freeDiskBytes: 2 * Int64(gb))
    XCTAssertEqual(lowDisk.diskMB, 0)
  }

  func testPrecomputedPaletteMatchesRGBDefinitions() {
    XCTAssertEqual(ADEPalette.dark.canvasGroundNSColor, ADEPalette.dark.canvasGroundRGB.nsColor)
    XCTAssertEqual(ADEPalette.light.canvasGroundNSColor, ADEPalette.light.canvasGroundRGB.nsColor)
    XCTAssertTrue(ADEPalette.dark.isDark)
    XCTAssertFalse(ADEPalette.light.isDark)
  }
}
