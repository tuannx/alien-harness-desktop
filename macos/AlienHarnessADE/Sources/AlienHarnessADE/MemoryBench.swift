import AppKit
import CryptoKit
import Darwin
import Foundation

/// Process memory as Activity Monitor reports it (includes compressed/swapped pages, unlike RSS).
public enum ADEMemoryVitals {
  public static func footprintBytes() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return kr == KERN_SUCCESS ? info.phys_footprint : 0
  }

  /// This app plus its direct helpers (harness, AGUL kernel).
  public static func footprintWithHelpers() -> UInt64 {
    var pids = [pid_t](repeating: 0, count: 64)
    let n = proc_listchildpids(getpid(), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var total = footprintBytes()
    for pid in pids.prefix(max(0, min(Int(n), pids.count))) where pid > 0 {
      var info = rusage_info_v4()
      let rc = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
      }
      if rc == 0 { total += info.ri_phys_footprint }
    }
    return total
  }

  public static func footprintMiB() -> Double {
    (Double(footprintBytes()) / 1_048_576.0 * 10).rounded() / 10
  }
}

/// `--bench-memory <turns>`: replays synthetic RPC turns through the real window and reports footprint.
@MainActor
enum ADEMemoryBench {
  static func run(client: HarnessRpcClient, window: NSWindow, turns: Int) async {
    await settle(1.0)
    let empty = ADEMemoryVitals.footprintMiB()
    let feedStart = Date()
    for t in 0..<turns {
      feedTurn(client, t)
      if t % 5 == 0 { await settle(0.02) }
    }
    let feedMs = Int(Date().timeIntervalSince(feedStart) * 1000)
    await settle(1.5)
    let active = ADEMemoryVitals.footprintMiB()
    NSApplication.shared.hide(nil)
    await settle(3.0)
    let hidden = ADEMemoryVitals.footprintMiB()
    let hiddenVisible = window.occlusionState.contains(.visible)
    let hiddenInMemory = client.messages.count
    let digest = transcriptDigest(client)
    NSApplication.shared.unhide(nil)
    window.makeKeyAndOrderFront(nil)
    await settle(1.5)
    let result: [String: Any] = [
      "turns": turns,
      "emptyMiB": empty,
      "activeMiB": active,
      "hiddenMiB": hidden,
      "reopenedMiB": ADEMemoryVitals.footprintMiB(),
      "messages": digest.count,
      "sha256": digest.sha,
      "windowVisibleWhenHidden": hiddenVisible,
      "inMemoryHidden": hiddenInMemory,
      "reopenedVisible": window.occlusionState.contains(.visible),
      "reopenedActive": NSApplication.shared.isActive,
      "inMemory": client.messages.count,
      "feedMs": feedMs,
      "compressedKB": client.transcriptUsage.memory / 1024,
      "diskKB": client.transcriptUsage.disk / 1024,
    ]
    if let d = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) {
      print(String(decoding: d, as: UTF8.self))
    }
  }

  private static func settle(_ sec: Double) async {
    try? await Task.sleep(for: .seconds(sec))
  }

  private static func emit(_ client: HarnessRpcClient, _ obj: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return }
    client.handleLine(String(decoding: d, as: UTF8.self))
  }

  private static func feedTurn(_ client: HarnessRpcClient, _ t: Int) {
    autoreleasepool {
      client.sendPrompt("bench prompt \(t)")
      emit(client, ["type": "message_start", "message": ["role": "assistant"]])
      let think = (0..<30).map { "Reasoning step \($0) of turn \(t): inspect module and compare results." }.joined(separator: "\n")
      emit(client, ["type": "message_update", "assistantMessageEvent": ["type": "thinking_delta", "delta": think]])
      emit(client, ["type": "tool_execution_start", "toolName": "read", "toolCallId": "c\(t)", "args": ["path": "src/file\(t).aln"]])
      let out = String(repeating: "line of tool output for turn \(t)\n", count: 60)
      emit(client, ["type": "tool_execution_end", "toolName": "read", "toolCallId": "c\(t)", "result": ["content": [["text": out]]]])
      let body = (0..<12).map { "- **Item \($0)** of turn \(t): `symbol_\($0)` was checked and the result is recorded here." }.joined(separator: "\n")
      let text = "## Turn \(t)\n\n\(body)\n\n```bash\necho turn-\(t)\n```\n"
      emit(client, ["type": "message_update", "assistantMessageEvent": ["type": "text_delta", "delta": text]])
      emit(client, ["type": "agent_end"])
    }
  }

  private static func transcriptDigest(_ client: HarnessRpcClient) -> (count: Int, sha: String) {
    var count = 0
    var h = SHA256()
    let complete = client.forEachMessage { m in
      autoreleasepool {
        count += 1
        h.update(data: Data("\(m.role)|\(m.content)|\(m.reasoning)|\(m.toolCalls.map { $0.id + $0.status + $0.output }.joined())\n".utf8))
      }
    }
    return (complete ? count : -1, h.finalize().map { String(format: "%02x", $0) }.joined())
  }
}
