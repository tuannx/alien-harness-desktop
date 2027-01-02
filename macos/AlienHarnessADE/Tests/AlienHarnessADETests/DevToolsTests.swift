import Foundation
import XCTest
@testable import AlienHarnessADELib

final class DevToolsTests: XCTestCase {
  private static func repoRoot() -> String {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .path
  }

  func testIsTestClassifiesPathsAccurately() {
    XCTAssertTrue(ADEDevTools.isTest("a/tests/x.c"))
    XCTAssertTrue(ADEDevTools.isTest("a/foo_test.go"))
    XCTAssertTrue(ADEDevTools.isTest("test_x.py"))
    XCTAssertTrue(ADEDevTools.isTest("a.spec.ts"))
    XCTAssertFalse(ADEDevTools.isTest("src/latest.c"))
    XCTAssertFalse(ADEDevTools.isTest("contest/a.c"))
    XCTAssertFalse(ADEDevTools.isTest("attest.py"))
    XCTAssertFalse(ADEDevTools.isTest("spec/engine.py"))
  }

  func testCallReturnsNilForUnknownTool() {
    let kernel = AgulDesktopKernel(workspacePath: Self.repoRoot())
    defer { kernel.shutdown() }
    let tools = ADEDevTools(kernel: kernel)
    XCTAssertNil(tools.call(name: "unknown_dev_tool", args: [:], workspace: Self.repoRoot()))
  }

  func testCallRejectsPathOutsideWorkspace() {
    let kernel = AgulDesktopKernel(workspacePath: Self.repoRoot())
    defer { kernel.shutdown() }
    let tools = ADEDevTools(kernel: kernel)
    let r = tools.call(name: "ade_complexity", args: ["path": "/etc/hosts"], workspace: Self.repoRoot())
    XCTAssertEqual(r?.isError, true)
    XCTAssertTrue(r?.text.contains("outside the workspace") == true)
  }

  func testCallRejectsSymlinkEscapingWorkspace() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-dt-sym-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: tmp.appendingPathComponent("escape.c").path, withDestinationPath: "/etc/hosts")

    let kernel = AgulDesktopKernel(workspacePath: Self.repoRoot())
    defer { kernel.shutdown() }
    let tools = ADEDevTools(kernel: kernel)
    let r = tools.call(name: "ade_complexity", args: ["path": "escape.c"], workspace: tmp.path)
    XCTAssertEqual(r?.isError, true)
    XCTAssertTrue(r?.text.contains("outside the workspace") == true)
  }

  func testCallRejectsNulInArguments() {
    let kernel = AgulDesktopKernel(workspacePath: Self.repoRoot())
    defer { kernel.shutdown() }
    let tools = ADEDevTools(kernel: kernel)
    let r = tools.call(name: "ade_complexity", args: ["base": "HEAD\0x"], workspace: Self.repoRoot())
    XCTAssertEqual(r?.isError, true)
    XCTAssertTrue(r?.text.contains("NUL") == true)
  }

  func testReadOnlySchemaExcludesMemCheck() {
    let names = ADEDevTools.readOnlySchema.compactMap { $0["name"] as? String }
    XCTAssertEqual(Set(names), Set(["ade_codegraph", "ade_complexity"]))
    XCTAssertFalse(names.contains("ade_mem_check"))
  }
}
