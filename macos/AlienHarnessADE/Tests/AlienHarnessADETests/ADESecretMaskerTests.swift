import XCTest
@testable import AlienHarnessADELib

final class ADESecretMaskerTests: XCTestCase {
  func testMasksSkPrefix() {
    XCTAssertEqual(ADESecretMasker.mask("key=sk-1234567890abcdef"), "key=[REDACTED]")
  }

  func testMasksGhpPrefix() {
    XCTAssertEqual(ADESecretMasker.mask("token ghp_abcdefghij12"), "token [REDACTED]")
  }

  func testMasksAIzaPrefix() {
    XCTAssertEqual(ADESecretMasker.mask("AIzaSyD1234567890"), "[REDACTED]")
  }

  func testMasksAKIAPrefix() {
    XCTAssertEqual(ADESecretMasker.mask("aws=AKIAIOSFODNN7EXAMPLE"), "aws=[REDACTED]")
  }

  func testMasksBearerPrefixPreservingScheme() {
    XCTAssertEqual(ADESecretMasker.mask("Authorization: Bearer tok_abcdef12345"), "Authorization: Bearer [REDACTED]")
  }

  func testRespectsWordBoundaries() {
    let input = "ask-1234567890 xghp_1234567890 fooAIza123456789 barAKIA123456789 myBearer abcdefghij"
    XCTAssertEqual(ADESecretMasker.mask(input), input)
  }

  func testLeavesShortTokensUnredacted() {
    let input = "sk-short ghp_12345 AIza123 AKIA123 Bearer 1234567"
    XCTAssertEqual(ADESecretMasker.mask(input), input)
  }

  func testPreservesBenignTextAndEmptyString() {
    XCTAssertEqual(ADESecretMasker.mask(""), "")
    let benign = "task-1234567890 cache=81% path=src/plugins/rule_engine.aln"
    XCTAssertEqual(ADESecretMasker.mask(benign), benign)
  }

  func testMasksMultipleSecretsInOneLine() {
    let input = "a=sk-1234567890 b=ghp_9876543210 Bearer tok_12345678 task-1234567890"
    XCTAssertEqual(ADESecretMasker.mask(input), "a=[REDACTED] b=[REDACTED] Bearer [REDACTED] task-1234567890")
  }
}
