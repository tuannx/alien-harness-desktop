import AppKit
import Foundation
import SwiftUI

/// `--smoke-vitals`: measuring, advice, dismissal, history, and what the agent can reach over MCP.
@MainActor
enum ADEVitalsSmoke {
  static func run(harnessPath: String, workspace: String, snapshotPath: String?) async -> Int32 {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("ade-vitals-smoke-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: root) }
    var checks: [String: Bool] = [:]
    let kernel = AgulDesktopKernel(workspacePath: workspace)
    defer { kernel.shutdown() }
    checks["kernel"] = kernel.isPureAlienActive

    let client = HarnessRpcClient(workspacePath: workspace, agulKernel: kernel)
    let resources = ADEResourceGovernor(client: client, configUrl: root.appendingPathComponent("resources.json"))
    let advisor = ADEVitalsAdvisor(client: client, resources: resources, directory: root)

    // Real measurement, and its cost on the main thread.
    var scanner = ADEServerScanner()
    let t0 = Date()
    let found = scanner.scan(now: 0)
    let scanMs = Date().timeIntervalSince(t0) * 1000
    checks["scanFast"] = scanMs < 100
    checks["firstScanNotIdle"] = found.allSatisfy { $0.idleMinutes == 0 && $0.memoryMB >= 1024 }

    // Idle time counts only while CPU use stays under 1%.
    let s: UInt64 = 1_000_000_000
    checks["idleKept"] = ADEServerScanner.lastActive(oldCpuNs: 0, oldAt: 100, oldActiveAt: 5, cpuNs: s / 2, now: 160) == 5
    checks["busyResets"] = ADEServerScanner.lastActive(oldCpuNs: 0, oldAt: 100, oldActiveAt: 5, cpuNs: s, now: 160) == 160
    checks["appsAreNotServers"] = !ADEServerScanner.isServerPath("/Applications/X.app/Contents/MacOS/X")
      && ADEServerScanner.isServerPath("/Applications/Ollama.app/Contents/Resources/ollama")
      && ADEServerScanner.isServerPath("/opt/homebrew/bin/llama-server") && !ADEServerScanner.isServerPath("/System/Library/x")

    // A listening child of our own: found on its port, then quit by the same code the button runs.
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
    child.arguments = ["-l", "127.0.0.1", "17399"]
    try? child.run()
    defer { if child.isRunning { child.terminate() } }
    try? await Task.sleep(for: .milliseconds(400))
    var small = ADEServerScanner(minBytes: 1)
    let mine = small.scan(now: 0).first { $0.pid == child.processIdentifier }
    checks["findsPort"] = mine?.port == 17399 && mine?.name == "nc"
    // Fed through a pipe, as MCP servers are; and one reading from a file, which is not a server.
    let piped = Process(), plain = Process()
    for p in [piped, plain] { p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["20"] }
    piped.standardInput = Pipe()
    plain.standardInput = FileHandle.nullDevice
    try? piped.run()
    try? plain.run()
    let both = small.scan(now: 0)
    checks["findsPiped"] = both.first { $0.pid == piped.processIdentifier }?.port == 0
    checks["skipsPlain"] = plain.isRunning && !both.contains { $0.pid == plain.processIdentifier }
    piped.terminate()
    plain.terminate()
    if let mine {
      var reused = mine
      reused.startedAt += 1
      advisor.quit(reused)
      try? await Task.sleep(for: .milliseconds(200))
      checks["refusesReusedPid"] = child.isRunning
      advisor.quit(mine)
      try? await Task.sleep(for: .milliseconds(300))
      checks["quitsServer"] = !child.isRunning
    }

    // Swift to Alien and back.
    let now = Int(Date().timeIntervalSince1970)
    var req: [String: Any] = [
      "appMb": 150, "limitMb": 140, "historyCount": 3, "h0": 150, "h1": 150, "h2": 150, "ramMb": 48_000, "swapMb": 0,
      "freeDiskGb": 600, "serverCount": 1, "s0.name": "tên \"lạ\" (port 1)", "s0.pid": 7, "s0.mb": 4886, "s0.idleMin": 45, "nowSec": now,
    ]
    let advice = kernel.adviseVitals(req)
    checks["advice"] = advice.map(\.id) == ["idle-server-7", "ade-over-limit"] && advice.first?.subject == "tên \"lạ\" (port 1)"
      && advice.first?.action == .quitServer && advice.first?.isWarning == true
    req["dAt.idle-server-7"] = now - 60
    req["dMetric.idle-server-7"] = 4886
    checks["dismissed"] = kernel.adviseVitals(req).map(\.id) == ["ade-over-limit"]
    req["dAt.idle-server-7"] = now - 86_400
    checks["returnsNextDay"] = kernel.adviseVitals(req).count == 2

    // History: one record per 10 minutes, survives a restart, private, and none in Save disk.
    advisor.check()
    let base = advisor.history.last?.t ?? 0
    advisor.record(now: base + 599)
    advisor.record(now: base + 600)
    checks["historyPaced"] = advisor.history.count == 2
    let again = ADEVitalsAdvisor(client: client, resources: resources, directory: root)
    checks["historySurvives"] = again.history == advisor.history
    let mode = (try? fm.attributesOfItem(atPath: advisor.historyUrl.path)[.posixPermissions]) as? Int
    checks["historyPrivate"] = mode == 0o600
    for i in 2..<1200 { advisor.record(now: base + i * 600) }
    let lines = (try? String(contentsOf: advisor.historyUrl, encoding: .utf8))?.split(separator: "\n").count ?? 0
    checks["historyCapped"] = advisor.history.count <= 1008 && lines == advisor.history.count
    let before = try? Data(contentsOf: advisor.historyUrl)
    resources.update { $0.mode = .saveDisk }
    advisor.record(now: base + 2_000 * 600)
    checks["saveDiskWritesNothing"] = (try? Data(contentsOf: advisor.historyUrl)) == before
    resources.update { $0.mode = .auto }

    // The agent endpoint offers one read-only tool and refuses the rest.
    let router = DualProtocolRouter(
      harnessPath: harnessPath, workspacePath: workspace, agulKernel: kernel,
      vitalsProvider: { n in DispatchQueue.main.sync { MainActor.assumeIsolated { advisor.report(historyCount: n) } } })
    func ask(_ body: String, agent: Bool) async -> String {
      await Task.detached { router.handleMcpLine(body, only: agent ? DualProtocolRouter.agentTools : nil).responses.first ?? "" }.value
    }
    let list = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}"
    func call(_ n: String) -> String { "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"\(n)\",\"arguments\":{\"command\":\"true\",\"history\":2}}}" }
    let agentList = await ask(list, agent: true)
    let fullList = await ask(list, agent: false)
    checks["agentSeesOneTool"] = agentList.components(separatedBy: "\"name\":").count == 2 && agentList.contains("ade_vitals")
    checks["othersSeeAll"] = fullList.contains("ade_run_terminal") && fullList.contains("ade_vitals")
    checks["agentRefused"] = await ask(call("ade_run_terminal"), agent: true).contains("Unknown tool")
    let report = await ask(call("ade_vitals"), agent: true)
    checks["report"] = report.contains("swapMB") && report.contains("suggestions") && report.contains("\"isError\":false")

    // The real harness connects over HTTP and gets exactly that tool.
    let servers = ProtocolServerManager(router: router)
    servers.mcpPort = 17343
    checks["noUrlBeforeListening"] = servers.agentMcpUrl == nil
    servers.startMcp()
    for _ in 0..<40 where !servers.mcpRunning { try? await Task.sleep(for: .milliseconds(25)) }
    client.agentMcpUrl = { servers.agentMcpUrl }
    client.connect(harnessPath: harnessPath, provider: "deepseek", model: "deepseek-flash", apiKeyEnv: "ADE_VITALS_SMOKE_NO_KEY", mode: "plan")
    for _ in 0..<80 where !servers.eventLog.contains(where: { $0.contains("tools/list") }) { try? await Task.sleep(for: .milliseconds(50)) }
    client.sendPrompt("/mcp")
    for _ in 0..<60 where client.messages.last?.content.contains("discovered tools") != true { try? await Task.sleep(for: .milliseconds(50)) }
    let mcpReply = client.messages.last?.content ?? ""
    checks["harnessConnected"] = mcpReply.contains("(3 discovered tools)")
      && mcpReply.contains("ade_vitals")
      && mcpReply.contains("ade_codegraph")
      && mcpReply.contains("ade_complexity")
      && !mcpReply.contains("ade_mem_check")
      && !mcpReply.contains("ade_run_terminal")
      && client.connected
    client.disconnect()
    servers.stopMcp()

    if let snapshotPath {
      advisor.preview(kernel.adviseVitals(req.merging(["swapMb": 35_000]) { $1 }))
      let host = NSHostingView(rootView: ADEResourcePopover(resources: resources, advisor: advisor).background(Color(white: 0.13)).environment(\.colorScheme, .dark))
      host.appearance = NSAppearance(named: .darkAqua)
      host.frame = NSRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: snapshotPath))
      }
    }

    let ok = checks.values.allSatisfy { $0 }
    let out: [String: Any] = [
      "ok": ok, "checks": checks, "scanMs": (scanMs * 10).rounded() / 10, "mcpReply": String(mcpReply.prefix(300)),
      "servers": found.map { "\($0.label) \($0.memoryMB) MB" }, "suggestionsNow": advisor.suggestions.map(\.evidence),
    ]
    if let d = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .withoutEscapingSlashes]) { print(String(decoding: d, as: UTF8.self)) }
    return ok ? 0 : 1
  }
}
