import Foundation
import XCTest
@testable import AlienHarnessADELib

final class MemoryAndPolicyTests: XCTestCase {
  private func makeMessages(_ count: Int) -> [ADEChatMessage] {
    (0..<count).map { i in
      ADEChatMessage(
        role: i % 2 == 0 ? "user" : "assistant",
        content: "message \(i) payload line",
        reasoning: i % 2 == 0 ? "" : "reason \(i)"
      )
    }
  }

  func testTranscriptStoreRoundTripAndOrder() {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-ts-rt-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let store = TranscriptStore(directory: tmp)
    store.setLimits(warm: 4 << 20, disk: 0)
    let msgs = makeMessages(75)
    XCTAssertTrue(store.append(msgs[...]))
    XCTAssertEqual(store.count, 75)
    XCTAssertEqual(store.diskBytes, 0)
    XCTAssertGreaterThan(store.memoryBytes, 0)
    XCTAssertEqual(store.read(0..<75)?.map(\.id), msgs.map(\.id))
    XCTAssertEqual(store.read(28..<35)?.map(\.id), Array(msgs[28..<35].map(\.id)))
    store.discard()
  }

  func testTranscriptStoreDiskOffloadPageInAndPermissions() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-ts-disk-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let store = TranscriptStore(directory: tmp)
    store.setLimits(warm: 0, disk: 10 << 20)
    let msgs = makeMessages(90)
    XCTAssertTrue(store.append(msgs[...]))
    XCTAssertEqual(store.memoryBytes, 0)
    XCTAssertGreaterThan(store.diskBytes, 0)

    let files = try FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)
    XCTAssertEqual(files.count, 1)
    let mode = try FileManager.default.attributesOfItem(atPath: files[0].path)[.posixPermissions] as? Int
    XCTAssertEqual(mode, 0o600)

    XCTAssertEqual(store.read(0..<90)?.map(\.id), msgs.map(\.id))
    store.discard()
    XCTAssertTrue((try FileManager.default.contentsOfDirectory(atPath: tmp.path)).isEmpty)
  }

  func testTranscriptStoreByteCapKeepsOverflowInRam() {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-ts-cap-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let store = TranscriptStore(directory: tmp)
    store.setLimits(warm: 0, disk: 1_500)
    let msgs = makeMessages(180)
    XCTAssertTrue(store.append(msgs[...]))
    XCTAssertGreaterThan(store.diskBytes, 0)
    XCTAssertLessThanOrEqual(store.diskBytes, 1_500)
    XCTAssertGreaterThan(store.memoryBytes, 0)
    XCTAssertEqual(store.read(0..<180)?.map(\.id), msgs.map(\.id))
    store.discard()
  }

  func testTranscriptStorePullFromDiskWhenDiskDisabled() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-ts-pull-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let store = TranscriptStore(directory: tmp)
    store.setLimits(warm: 4 << 20, disk: 10 << 20)
    let msgs = makeMessages(60)
    XCTAssertTrue(store.append(msgs[...]))
    store.flush()
    let spilled = store.diskBytes
    XCTAssertGreaterThan(spilled, 0)
    XCTAssertEqual(store.memoryBytes, 0)

    store.setLimits(warm: 4 << 20, disk: 0)
    XCTAssertEqual(store.diskBytes, 0)
    XCTAssertEqual(store.memoryBytes, spilled)
    XCTAssertTrue((try FileManager.default.contentsOfDirectory(atPath: tmp.path)).isEmpty)
    XCTAssertEqual(store.read(0..<60)?.map(\.id), msgs.map(\.id))
    store.discard()
  }

  func testTranscriptStoreRemoveStaleOnlyDeletesDeadPids() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-ts-stale-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let stale = tmp.appendingPathComponent("999999-old.pages")
    let live = tmp.appendingPathComponent("\(getpid())-cur.pages")
    let other = tmp.appendingPathComponent("keep.txt")
    for f in [stale, live, other] { try Data("x".utf8).write(to: f) }
    TranscriptStore.removeStale(directory: tmp)
    XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: live.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
  }

  func testResourceLimitsModesAndClamping() {
    let gb: UInt64 = 1 << 30
    func resolve(_ mode: ADEResourceMode, ramGB: UInt64, freeGB: Int64, edit: (inout ADEResourceConfig) -> Void = { _ in }) -> ADEResourceLimits {
      var c = ADEResourceConfig()
      c.mode = mode
      edit(&c)
      return .resolve(c, physicalBytes: ramGB * gb, freeDiskBytes: freeGB << 30)
    }
    let autoBig = resolve(.auto, ramGB: 48, freeGB: 600)
    let autoSmall = resolve(.auto, ramGB: 8, freeGB: 600)
    XCTAssertEqual(autoBig.diskMB, 400)
    XCTAssertLessThan(autoSmall.memoryMB, autoBig.memoryMB)
    XCTAssertEqual(resolve(.auto, ramGB: 48, freeGB: 4).diskMB, 0)
    XCTAssertEqual(resolve(.saveDisk, ramGB: 48, freeGB: 600).diskMB, 0)
    XCTAssertLessThan(resolve(.saveMemory, ramGB: 48, freeGB: 600).hotLimit, autoBig.hotLimit)

    let clamped = resolve(.custom, ramGB: 48, freeGB: 600) {
      $0.customMemoryMB = -10
      $0.customDiskMB = 999_999
    }
    XCTAssertEqual(clamped.memoryMB, 96)
    XCTAssertEqual(clamped.diskMB, 2048)
  }

  func testResourceConfigSaveLoadAndDamagedFallback() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-rc-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let url = tmp.appendingPathComponent("resources.json")
    var cfg = ADEResourceConfig()
    cfg.mode = .custom
    cfg.customMemoryMB = 180
    cfg.customDiskMB = 64
    try cfg.save(to: url)
    XCTAssertEqual(ADEResourceConfig.load(from: url), cfg)

    try Data("{bad-json".utf8).write(to: url)
    XCTAssertEqual(ADEResourceConfig.load(from: url), ADEResourceConfig())
  }

  @MainActor
  func testHarnessRpcClientParkTrimsEvenWhenAlreadyParked() {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-park-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let repoRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .path
    let kernel = AgulDesktopKernel(workspacePath: repoRoot)
    defer { kernel.shutdown() }
    let client = HarnessRpcClient(workspacePath: repoRoot, agulKernel: kernel, transcriptDirectory: tmp)
    client.applyLimits(ADEResourceLimits(memoryMB: 140, diskMB: 100, warmBytes: 0, hotLimit: 60, hotKeep: 30, hiddenDelay: 30, reason: ""))
    client.replaceMessages(makeMessages(40))
    client.park()
    XCTAssertEqual(client.messages.count, 2)
    XCTAssertEqual(client.totalMessageCount, 40)

    // Simulate streaming while parked (adds 6 messages without triggering auto-offload at 10)
    for t in 0..<6 {
      client.handleLine(#"{"type":"message_start","message":{"role":"assistant"}}"#)
      client.handleLine(#"{"type":"message_update","assistantMessageEvent":{"type":"text_delta","delta":"tok\#(t)"}}"#)
    }
    XCTAssertGreaterThan(client.messages.count, 2)
    let totalBefore = client.totalMessageCount

    // Calling park() again must trim back down to 2 without losing messages
    client.park()
    XCTAssertEqual(client.messages.count, 2)
    XCTAssertEqual(client.totalMessageCount, totalBefore)
    client.discardTranscriptCache()
  }
}
