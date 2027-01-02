import Foundation
import XCTest
@testable import AlienHarnessADELib

final class SessionImporterTests: XCTestCase {
  func testParseIsoFastUtcAndFractionalSeconds() {
    let d1 = SessionScanner.parseIsoFast("2026-01-15T12:30:45Z")
    XCTAssertNotNil(d1)
    let d2 = SessionScanner.parseIsoFast("2026-01-15T12:30:45.250Z")
    XCTAssertNotNil(d2)
    XCTAssertEqual((d2!.timeIntervalSince(d1!)), 0.25, accuracy: 0.001)
  }

  func testParseIsoFastOffsetsAndSpaceSeparator() {
    let utc = SessionScanner.parseIsoFast("2026-06-01T10:00:00Z")
    let plus = SessionScanner.parseIsoFast("2026-06-01T15:30:00+05:30")
    let space = SessionScanner.parseIsoFast("2026-06-01 06:00:00-04:00")
    XCTAssertNotNil(utc)
    XCTAssertEqual(plus?.timeIntervalSince1970 ?? -1, utc!.timeIntervalSince1970, accuracy: 0.001)
    XCTAssertEqual(space?.timeIntervalSince1970 ?? -1, utc!.timeIntervalSince1970, accuracy: 0.001)
  }

  func testParseIsoFastRejectsInvalidInputs() {
    XCTAssertNil(SessionScanner.parseIsoFast(""))
    XCTAssertNil(SessionScanner.parseIsoFast("2026-13-01T00:00:00Z"))
    XCTAssertNil(SessionScanner.parseIsoFast("2026-01-32T00:00:00Z"))
    XCTAssertNil(SessionScanner.parseIsoFast("2026-01-01T25:00:00Z"))
    XCTAssertNil(SessionScanner.parseIsoFast("2026-01-01T00:00:00.Z"))
    XCTAssertNil(SessionScanner.parseIsoFast("not-a-date-at-all-here"))
  }

  func testSortByLastActiveIsStrictDescendingWithTieBreakers() {
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    let items = [
      ImportedSession(id: "b", title: "b", source: .codex, workspace: "w", model: "m", status: "idle", pinned: false, lastActive: t0, messageCount: 2, originPath: "", preview: ""),
      ImportedSession(id: "old", title: "old", source: .codex, workspace: "w", model: "m", status: "idle", pinned: true, lastActive: t0.addingTimeInterval(-60), messageCount: 99, originPath: "", preview: ""),
      ImportedSession(id: "pin", title: "pin", source: .codex, workspace: "w", model: "m", status: "active", pinned: true, lastActive: t0, messageCount: 1, originPath: "", preview: ""),
      ImportedSession(id: "new", title: "new", source: .codex, workspace: "w", model: "m", status: "active", pinned: false, lastActive: t0.addingTimeInterval(60), messageCount: 1, originPath: "", preview: ""),
      ImportedSession(id: "a", title: "a", source: .codex, workspace: "w", model: "m", status: "idle", pinned: false, lastActive: t0, messageCount: 5, originPath: "", preview: ""),
    ]
    let sorted = SessionScanner.sortByLastActive(items)
    XCTAssertEqual(sorted.map(\.id), ["new", "pin", "a", "b", "old"])
  }

  func testAll10SourcesHaveUniqueBadgesAndSymbols() {
    let all = SessionSourceKind.allCases
    XCTAssertEqual(all.count, 10)
    XCTAssertEqual(Set(all.map(\.rawValue)).count, 10)
    XCTAssertEqual(Set(all.map(\.shortBadge)).count, 10)
    XCTAssertEqual(Set(all.map(\.sfSymbol)).count, 10)
  }

  func testScanAndLoadMessagesMaskSecrets() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ade-imp-unit-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let dir = tmp.appendingPathComponent("alien-harness")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let jsonl = """
    {"title":"Debug sk-1234567890","workspace":"alpha","model":"deepseek-flash","status":"active","timestamp":"2026-06-01T10:00:00Z"}
    {"role":"user","content":"Check ghp_abcdefghij12 please","timestamp":"2026-06-01T10:00:01Z"}
    {"role":"assistant","content":"Done AKIAIOSFODNN7EXAMPLE","reasoning":"safe think","timestamp":"2026-06-01T10:00:02Z"}
    """
    try jsonl.write(to: dir.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)

    let scanned = SessionScanner.scan(source: .alienHarness, fixtureRoot: tmp.path)
    XCTAssertEqual(scanned.sessions.count, 1)
    let s = scanned.sessions[0]
    XCTAssertFalse(s.title.contains("sk-1234567890"))
    XCTAssertTrue(s.title.contains("[REDACTED]"))

    let msgs = SessionScanner.loadMessages(for: s)
    XCTAssertEqual(msgs.count, 2)
    XCTAssertFalse(msgs[0].content.contains("ghp_abcdefghij12"))
    XCTAssertFalse(msgs[1].content.contains("AKIAIOSFODNN7EXAMPLE"))
    XCTAssertEqual(msgs[1].reasoning, "safe think")
  }

  func testTimeRangeCutoffDate() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    XCTAssertNil(SessionTimeRange.all.cutoffDate(now: now))
    XCTAssertEqual(SessionTimeRange.lastHour.cutoffDate(now: now), now.addingTimeInterval(-3600))
    XCTAssertEqual(SessionTimeRange.last24h.cutoffDate(now: now), now.addingTimeInterval(-86400))
    XCTAssertEqual(SessionTimeRange.last7d.cutoffDate(now: now), now.addingTimeInterval(-7 * 86400))
    XCTAssertEqual(SessionTimeRange.last30d.cutoffDate(now: now), now.addingTimeInterval(-30 * 86400))
  }
}
