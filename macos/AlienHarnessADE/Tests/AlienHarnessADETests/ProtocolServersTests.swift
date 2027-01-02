import Foundation
import XCTest
@testable import AlienHarnessADELib

final class ProtocolServersTests: XCTestCase {
  private static func repoRoot() -> String {
    // Tests live at <repo>/macos/AlienHarnessADE/Tests/AlienHarnessADETests/ProtocolServersTests.swift
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .path
  }

  private func makeRouter() -> (DualProtocolRouter, AgulDesktopKernel) {
    let root = Self.repoRoot()
    let kernel = AgulDesktopKernel(workspacePath: root)
    let router = DualProtocolRouter(
      harnessPath: "/usr/bin/false",
      workspacePath: root,
      catalogProviders: MainActor.assumeIsolated { ModelCatalogStore.builtinDefaults },
      defaultProvider: "deepseek",
      defaultModel: "deepseek-flash",
      agulKernel: kernel
    )
    return (router, kernel)
  }

  private func parseJSON(_ s: String?) -> [String: Any]? {
    guard let s, let d = s.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
  }

  private func callTool(_ router: DualProtocolRouter, name: String, args: [String: Any] = [:]) -> (obj: [String: Any]?, text: String, isError: Bool) {
    let payload: [String: Any] = [
      "jsonrpc": "2.0",
      "id": 1,
      "method": "tools/call",
      "params": ["name": name, "arguments": args],
    ]
    let lineData = try! JSONSerialization.data(withJSONObject: payload)
    let out = router.handleMcpLine(String(decoding: lineData, as: UTF8.self))
    let res = parseJSON(out.responses.first)?["result"] as? [String: Any]
    let isErr = (res?["isError"] as? Bool) ?? false
    let text = ((res?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    return (parseJSON(text), text, isErr)
  }

  func testMcpToolsSchemaHas29UniqueTools() {
    let names = DualProtocolRouter.mcpToolsSchema.compactMap { $0["name"] as? String }
    XCTAssertEqual(names.count, 29)
    XCTAssertEqual(Set(names).count, 29)
  }

  func testInitializeInstructionsIncludePolicyHashAndAreSecretFree() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    XCTAssertTrue(kernel.isPureAlienActive)
    let hash = kernel.rulesPolicyHash()
    XCTAssertEqual(hash.count, 16)
    let out = router.handleMcpLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#)
    let res = parseJSON(out.responses.first)?["result"] as? [String: Any]
    let instr = (res?["instructions"] as? String) ?? ""
    XCTAssertTrue(instr.contains("v1.0.0"))
    XCTAssertTrue(instr.contains("policyHash=\(hash)"))
    XCTAssertTrue(kernel.dxSecretFree(instr))
  }

  func testGetStartedCompactAndJsonMatchPolicyHash() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let hash = kernel.rulesPolicyHash()
    let compact = callTool(router, name: "ade_get_started", args: ["intent": "security", "format": "compact"])
    XCTAssertFalse(compact.isError)
    XCTAssertTrue(compact.text.contains("ade_grailguard_check"))
    XCTAssertTrue(compact.text.contains("policyHash=\(hash)"))

    let json = callTool(router, name: "ade_get_started", args: ["intent": "codegraph", "format": "json"])
    XCTAssertFalse(json.isError)
    XCTAssertEqual(json.obj?["policyHash"] as? String, hash)
    XCTAssertEqual(json.obj?["intent"] as? String, "codegraph")
    XCTAssertTrue((json.obj?["tools"] as? [String])?.contains("ade_codegraph") == true)
  }

  func testGetStartedRejectsInvalidFormatAndSecretIntent() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let badFmt = callTool(router, name: "ade_get_started", args: ["format": "xml"])
    XCTAssertTrue(badFmt.isError)
    XCTAssertEqual(badFmt.obj?["code"] as? String, "invalid_args")

    let sec = callTool(router, name: "ade_get_started", args: ["intent": "sk-1234567890"])
    XCTAssertTrue(sec.isError)
    XCTAssertEqual(sec.obj?["code"] as? String, "secret_rejected")
    XCTAssertFalse(sec.text.contains("sk-1234567890"))
  }

  func testIntegrationKitAll7AdesAndZeroSecrets() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let ades = ["antigravity", "claude-code", "cursor", "windsurf", "zed", "codex", "gemini-cli"]
    for ade in ades {
      let r = callTool(router, name: "ade_integration_kit", args: ["ade": ade])
      XCTAssertFalse(r.isError, "failed for \(ade)")
      XCTAssertEqual(r.obj?["ade"] as? String, ade)
      let snippet = (r.obj?["snippet"] as? String) ?? ""
      XCTAssertTrue(kernel.dxSecretFree(snippet), "secret found in \(ade)")
      if ade == "codex" {
        XCTAssertEqual(r.obj?["format"] as? String, "toml")
        XCTAssertTrue(snippet.contains("[mcp_servers.alien_harness]"))
      } else {
        XCTAssertEqual(r.obj?["format"] as? String, "json")
        XCTAssertNotNil(parseJSON(snippet))
      }
    }
    let unknown = callTool(router, name: "ade_integration_kit", args: ["ade": "vim"])
    XCTAssertTrue(unknown.isError)
    XCTAssertEqual(unknown.obj?["code"] as? String, "unknown_ade")
  }

  func testDeciderEvalAllowAndCredentialDeny() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let allow = callTool(router, name: "ade_decider_eval", args: [
      "action": "read",
      "target": "src/plugins/rule_engine.aln",
      "ambiguity": "explicit",
    ])
    XCTAssertFalse(allow.isError)
    XCTAssertEqual(allow.obj?["decision"] as? String, "allow")

    let cred = callTool(router, name: "ade_decider_eval", args: [
      "action": "read",
      "target": "~/.ssh/id_rsa",
      "ambiguity": "explicit",
    ])
    XCTAssertTrue(cred.isError)
    XCTAssertEqual(cred.obj?["decision"] as? String, "deny")
    XCTAssertEqual(cred.obj?["rule"] as? String, "dtd-credential-deny")

    let hook = callTool(router, name: "ade_decider_eval", args: [
      "phase": "PreToolUse",
      "action": "read",
      "target": "src/a.aln",
      "ambiguity": "explicit",
    ])
    XCTAssertFalse(hook.isError)
    XCTAssertEqual(hook.obj?["block"] as? Bool, false)
  }

  func testEgressAudit22Of22() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let res = callTool(router, name: "ade_egress_audit")
    XCTAssertFalse(res.isError)
    XCTAssertEqual(res.obj?["pluginCount"] as? Int, 22)
    XCTAssertEqual(res.obj?["zeroEgressCount"] as? Int, 22)
    XCTAssertEqual(res.obj?["rule"] as? String, "egress-ok")
    XCTAssertEqual(res.obj?["capsNoneZeroEgressProof"] as? String, "caps-none-zero-egress-verified")
  }

  func testHunkReviewValidOverflowAndTraversal() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let diff = "--- a/demo.txt\n+++ b/demo.txt\n@@ -1,3 +1,3 @@\n one\n-two\n+TWO\n three\n"
    let listed = callTool(router, name: "ade_hunk_review", args: ["action": "list", "diff": diff])
    XCTAssertFalse(listed.isError)
    XCTAssertEqual(listed.obj?["count"] as? Int, 1)

    let applied = callTool(router, name: "ade_hunk_review", args: [
      "action": "apply",
      "diff": diff,
      "lines": ["one", "two", "three"],
      "selected": [0],
    ])
    XCTAssertFalse(applied.isError)
    XCTAssertEqual(applied.obj?["lines"] as? [String], ["one", "TWO", "three"])

    let trav = callTool(router, name: "ade_hunk_review", args: [
      "action": "list",
      "diff": "--- a/../secret\n+++ b/demo.txt\n@@ -1,1 +1,1 @@\n-a\n+b\n",
    ])
    XCTAssertTrue(trav.isError)

    let overflow = callTool(router, name: "ade_hunk_review", args: [
      "action": "list",
      "diff": "--- a/x.txt\n+++ b/x.txt\n@@ -9999999999999999999999999,1 +1,1 @@\n-a\n+b\n",
    ])
    XCTAssertTrue(overflow.isError)
  }

  func testCheckpointValidAndCycleRejection() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let c1 = callTool(router, name: "ade_checkpoint", args: ["action": "create", "id": "c1", "filesCount": 1, "bytesEstimate": 100, "maxCount": 2, "maxBytes": 1000])
    let c2 = callTool(router, name: "ade_checkpoint", args: ["action": "create", "id": "c2", "filesCount": 2, "bytesEstimate": 250, "maxCount": 2, "maxBytes": 1000])
    let c3 = callTool(router, name: "ade_checkpoint", args: ["action": "create", "id": "c3", "filesCount": 3, "bytesEstimate": 50, "maxCount": 2, "maxBytes": 1000])
    XCTAssertFalse(c1.isError)
    XCTAssertFalse(c2.isError)
    XCTAssertTrue(c3.isError)
    XCTAssertEqual(c3.obj?["rule"] as? String, "ckpt-count-cap")

    let cmp = callTool(router, name: "ade_checkpoint", args: ["action": "compare", "fromId": "c1", "toId": "c2"])
    XCTAssertFalse(cmp.isError)
    XCTAssertEqual(cmp.obj?["bytesDelta"] as? Int, 150)

    let cyc = [
      AgulCheckpointRecord(id: "a", parentId: "b", seq: 1, timestamp: 1, label: "a", filesCount: 1, bytesEstimate: 10),
      AgulCheckpointRecord(id: "b", parentId: "a", seq: 2, timestamp: 2, label: "b", filesCount: 1, bytesEstimate: 10),
    ]
    let rb = kernel.ckptRollback(store: cyc, targetId: "a")
    XCTAssertFalse(rb.valid)
    XCTAssertEqual(rb.rule, "ckpt-corrupt-dag")
  }

  func testResolveRulesDepthAndWindsurfRuleBeatsMemory() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let rules: [[String: Any]] = [
      ["id": "mem-deep", "source": "windsurf-memory", "scopeGlob": "", "alwaysApply": true, "dirDepth": 5, "body": "mem"],
      ["id": "ws-rule", "source": "windsurf-rule", "scopeGlob": "", "alwaysApply": true, "dirDepth": 0, "body": "rule"],
      ["id": "codex-root", "source": "codex-agents", "scopeGlob": "", "alwaysApply": true, "dirDepth": 0, "body": "root"],
      ["id": "codex-deep", "source": "codex-agents", "scopeGlob": "", "alwaysApply": true, "dirDepth": 2, "body": "deep"],
      ["id": "mdc-always", "source": "cursor-mdc", "scopeGlob": "", "alwaysApply": true, "dirDepth": 0, "body": "always"],
      ["id": "mdc-scoped", "source": "cursor-mdc", "scopeGlob": "src/plugins/*.aln", "alwaysApply": false, "dirDepth": 0, "body": "scoped"],
      ["id": "mdc-miss", "source": "cursor-mdc", "scopeGlob": "macos/*.swift", "alwaysApply": false, "dirDepth": 0, "body": "miss"],
    ]
    let res = callTool(router, name: "ade_resolve_rules", args: ["path": "src/plugins/rule_engine.aln", "rules": rules])
    XCTAssertFalse(res.isError)
    let matchedIds = ((res.obj?["rules"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
    XCTAssertEqual(matchedIds, ["codex-deep", "ws-rule", "mdc-scoped", "mdc-always", "codex-root", "mem-deep"])
  }

  func testDiagRepairDetectsOscillationAndParsesDiagnostics() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let osc = callTool(router, name: "ade_diag_repair", args: [
      "iter": 2, "maxIters": 3, "lastSig": "B", "prevSig": "A", "errorSig": "A",
    ])
    XCTAssertFalse(osc.isError)
    XCTAssertEqual(osc.obj?["action"] as? String, "halt-oscillation")

    let parsed = callTool(router, name: "ade_diag_repair", args: [
      "tool": "auto",
      "text": "Sources/App.swift:12:4: error: missing return\nsrc/x.aln:3:1: warning[W001]: unused",
    ])
    XCTAssertFalse(parsed.isError)
    XCTAssertEqual(parsed.obj?["count"] as? Int, 2)
  }

  func testUnknownToolReturnsRemediationJson() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    let r = callTool(router, name: "no_such_tool")
    XCTAssertTrue(r.isError)
    XCTAssertEqual(r.obj?["ok"] as? Bool, false)
    XCTAssertEqual(r.obj?["code"] as? String, "unknown_tool")
    XCTAssertEqual(r.obj?["retryable"] as? Bool, false)
    XCTAssertFalse(((r.obj?["next_action"] as? String) ?? "").isEmpty)
  }

  func testInterruptGuardBlocksDispatchUntilConfirmedReset() {
    let (router, kernel) = makeRouter()
    defer { kernel.shutdown() }
    _ = callTool(router, name: "ade_interrupt_control", args: ["action": "esc", "paneId": "chat", "nowMs": 1000])
    let esc2 = callTool(router, name: "ade_interrupt_control", args: ["action": "esc", "paneId": "terminal", "nowMs": 1300])
    XCTAssertEqual(esc2.obj?["phase"] as? String, "halted")

    let acp = router.handleAcpLine(#"{"jsonrpc":"2.0","id":1,"method":"session/prompt","params":{"sessionId":"s1","prompt":[{"type":"text","text":"blocked"}]}}"#)
    XCTAssertTrue(acp.responses.first?.contains("-32001") == true)

    let chat = callTool(router, name: "ade_send_chat", args: ["prompt": "blocked"])
    XCTAssertTrue(chat.isError)
    XCTAssertEqual(chat.obj?["blocked"] as? Bool, true)

    let term = callTool(router, name: "ade_run_terminal", args: ["command": "echo hi"])
    XCTAssertTrue(term.isError)
    XCTAssertEqual(term.obj?["blocked"] as? Bool, true)

    let resetNo = callTool(router, name: "ade_interrupt_control", args: ["action": "reset", "confirmedSafe": false])
    XCTAssertTrue(resetNo.isError)
    XCTAssertEqual(resetNo.obj?["phase"] as? String, "halted")

    let resetYes = callTool(router, name: "ade_interrupt_control", args: ["action": "reset", "confirmedSafe": true])
    XCTAssertFalse(resetYes.isError)
    XCTAssertEqual(resetYes.obj?["phase"] as? String, "armed")
  }

  func testIsLocalRequestRejectsRemoteAndRebinding() {
    let local = ["POST /mcp HTTP/1.1", "Host: 127.0.0.1:7342"]
    XCTAssertTrue(ProtocolServerManager.isLocalRequest(local))
    XCTAssertTrue(ProtocolServerManager.isLocalRequest(local + ["Origin: http://localhost:3000"]))
    XCTAssertFalse(ProtocolServerManager.isLocalRequest(local + ["Origin: https://example.com"]))
    XCTAssertFalse(ProtocolServerManager.isLocalRequest(local + ["Origin: null"]))
    XCTAssertFalse(ProtocolServerManager.isLocalRequest(["POST /mcp HTTP/1.1", "Host: evil.example:7342"]))
    XCTAssertFalse(ProtocolServerManager.isLocalRequest(local + ["Origin: http://127.0.0.1.evil.example"]))
  }
}
