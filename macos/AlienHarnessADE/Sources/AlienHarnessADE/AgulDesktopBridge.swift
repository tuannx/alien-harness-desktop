import Foundation

public struct AgulConnectPlan: Sendable {
  public let liveLlmEnabled: Bool
  public let writable: Bool
  public let args: [String]
}

public struct AgulPromptRoute: Sendable {
  public let action: String
  public let message: String
  public let objective: String
}

public struct AgulLayoutResult: Sendable {
  public let valid: Bool
  public let leftWidth: Int
  public let centerWidth: Int
  public let rightWidth: Int
}

public struct AgulProtocolPromptPlan: Sendable {
  public let action: String
  public let message: String
  public let objective: String
  public let liveLlmEnabled: Bool
  public let args: [String]
}

public struct AgulGuardVerdict: Sendable {
  public let decision: String
  public let risk: String
  public let ruleId: String
  public let reason: String
}

public struct AgulSandboxPlan: Sendable {
  public let allowed: Bool
  public let backend: String
  public let argv: [String]
  public let reason: String
}

/// Thread-safe client for the persistent Pure-Alien AGUL Desktop JSONL kernel
/// (`alien-harness-desktop --serve-kernel`). Uses synchronous line I/O under NSLock
/// so there is no readabilityHandler EOF spin-loop.
public final class AgulDesktopKernel: @unchecked Sendable {
  private let lock = NSLock()
  private var process: Process?
  private var stdinHandle: FileHandle?
  private var stdoutHandle: FileHandle?
  private var readBuf = Data()
  private var reqCounter: Int = 0
  private var active: Bool = false
  private let binaryPath: String?

  public init(workspacePath: String, explicitPath: String? = nil) {
    self.binaryPath = Self.locateBinary(workspacePath: workspacePath, explicitPath: explicitPath)
    if self.binaryPath != nil {
      self.startLockedIfNeeded()
    }
  }

  /// Uses only the kernel shipped with the app, or the one named by the person starting it. The usual
  /// lookup also tries the workspace, which would let a checked-out repository supply its own judge.
  init(shippedOnly explicitPath: String?) {
    let options = [explicitPath, Bundle.main.resourceURL?.appendingPathComponent("alien-harness-desktop").path]
    self.binaryPath = options.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }
    if self.binaryPath != nil {
      self.startLockedIfNeeded()
    }
  }

  deinit {
    shutdown()
  }

  public var isPureAlienActive: Bool {
    lock.lock()
    let v = active
    lock.unlock()
    return v
  }

  public static func locateBinary(workspacePath: String, explicitPath: String? = nil) -> String? {
    let fm = FileManager.default
    var candidates: [String] = []
    if let ex = explicitPath, !ex.isEmpty { candidates.append(ex) }
    if let res = Bundle.main.resourceURL?.appendingPathComponent("alien-harness-desktop").path {
      candidates.append(res)
    }
    candidates.append(URL(fileURLWithPath: workspacePath).appendingPathComponent("build/alien-harness-desktop").path)
    candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("build/alien-harness-desktop").path)
    for c in candidates where fm.isExecutableFile(atPath: c) {
      return c
    }
    return nil
  }

  public func shutdown() {
    lock.lock()
    shutdownLocked()
    lock.unlock()
  }

  private func shutdownLocked() {
    active = false
    let oldProc = process
    let oldIn = stdinHandle
    process = nil
    stdinHandle = nil
    stdoutHandle = nil
    readBuf.removeAll(keepingCapacity: false)
    try? oldIn?.close()
    if let p = oldProc, p.isRunning {
      p.terminate()
    }
  }

  private func startLockedIfNeeded() {
    if let p = process, p.isRunning, active { return }
    guard let bin = binaryPath, FileManager.default.isExecutableFile(atPath: bin) else {
      active = false
      return
    }
    shutdownLocked()

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: bin)
    proc.arguments = ["--serve-kernel"]
    let inPipe = Pipe()
    inPipe.ignoreSigpipe()
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardInput = inPipe
    proc.standardOutput = outPipe
    proc.standardError = errPipe

    do {
      try proc.run()
      self.process = proc
      self.stdinHandle = inPipe.fileHandleForWriting
      self.stdoutHandle = outPipe.fileHandleForReading
      self.readBuf.removeAll(keepingCapacity: true)
      if let pong = callRawLocked(["op": "ping"]),
         (pong["ok"] as? Bool) == true,
         (pong["engine"] as? String) == "agul-desktop-pure-alien" {
        self.active = true
      } else {
        shutdownLocked()
      }
    } catch {
      shutdownLocked()
    }
  }

  private func readLineLocked() -> String? {
    guard let out = stdoutHandle else { return nil }
    while true {
      if let nl = readBuf.firstIndex(of: 10) {
        let lineData = readBuf[..<nl]
        readBuf.removeSubrange(...nl)
        return String(decoding: lineData, as: UTF8.self)
      }
      let chunk = out.availableData
      if chunk.isEmpty {
        return nil
      }
      readBuf.append(chunk)
    }
  }

  private func callRawLocked(_ payload: [String: Any]) -> [String: Any]? {
    guard let inH = stdinHandle else { return nil }
    reqCounter += 1
    var body = payload
    body["id"] = String(reqCounter)
    guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.withoutEscapingSlashes]) else {
      return nil
    }
    var framed = data
    framed.append(10)
    do {
      try inH.write(contentsOf: framed)
    } catch {
      active = false
      return nil
    }
    guard let line = readLineLocked(),
          let respData = line.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: respData)) as? [String: Any] else {
      active = false
      return nil
    }
    return obj
  }

  private func call(_ payload: [String: Any]) -> [String: Any]? {
    lock.lock()
    defer { lock.unlock() }
    startLockedIfNeeded()
    guard let obj = callRawLocked(payload), (obj["ok"] as? Bool) == true else {
      return nil
    }
    return obj
  }

  public func planConnect(
    provider: String,
    model: String,
    apiBase: String,
    apiDialect: String,
    apiKeyEnv: String,
    hasKey: Bool,
    mode: String,
    workspace: String,
    allowBash: Bool = false,
    sandboxMode: String = "off",
    sandboxNetAllow: Bool = false,
    skillsDir: String = "",
    allowWebFetch: Bool = false
  ) -> AgulConnectPlan {
    if let resp = call([
      "op": "plan_connect",
      "provider": provider,
      "model": model,
      "apiBase": apiBase,
      "apiDialect": apiDialect,
      "apiKeyEnv": apiKeyEnv,
      "hasKey": hasKey,
      "mode": mode,
      "workspace": workspace,
      "allowBash": allowBash,
      "sandboxMode": sandboxMode,
      "sandboxNetAllow": sandboxNetAllow,
      "skillsDir": skillsDir,
      "allowWebFetch": allowWebFetch,
    ]),
       let live = resp["liveLlmEnabled"] as? Bool,
       let writable = resp["writable"] as? Bool,
       let args = resp["args"] as? [String] {
      return AgulConnectPlan(liveLlmEnabled: live, writable: writable, args: args)
    }
    // Fail-closed minimal fallback only if kernel binary is absent.
    let live = hasKey || provider == "ollama"
    let writable = (mode == "act" || mode == "architect")
    var args = ["--mode", "rpc", "--no-session", "--provider", provider, "--model", model, "--api-dialect", apiDialect, "--workspace", workspace]
    if live {
      if !apiBase.isEmpty { args.append(contentsOf: ["--api-base", apiBase]) }
      if !apiKeyEnv.isEmpty { args.append(contentsOf: ["--api-key-env", apiKeyEnv]) }
      args.append("--live-llm")
    }
    if writable { args.append("--allow-write") }
    if writable || allowBash { args.append("--allow-bash") }
    if sandboxMode == "auto" || sandboxMode == "strict" {
      args.append(contentsOf: ["--sandbox", sandboxMode, "--sandbox-net", sandboxNetAllow ? "allow" : "deny"])
    }
    if !skillsDir.isEmpty { args.append(contentsOf: ["--skills-dir", skillsDir]) }
    if allowWebFetch { args.append("--allow-web-fetch") }
    return AgulConnectPlan(liveLlmEnabled: live, writable: writable, args: args)
  }

  /// Ask the developer gate rules (dev_gate.aln). Nil means the kernel is down; callers must treat that as a failure.
  func devGate(_ op: String, _ fields: [String: Any]) -> [String: Any]? {
    call(fields.merging(["op": op]) { _, new in new })
  }

  public func ggCheckCommand(
    command: String,
    allowTerminal: Bool,
    sandboxActive: Bool
  ) -> AgulGuardVerdict {
    if let resp = call([
      "op": "gg_check_command",
      "command": command,
      "allowTerminal": allowTerminal,
      "sandboxActive": sandboxActive,
    ]),
       let decision = resp["decision"] as? String,
       let risk = resp["risk"] as? String,
       let ruleId = resp["ruleId"] as? String,
       let reason = resp["reason"] as? String {
      return AgulGuardVerdict(decision: decision, risk: risk, ruleId: ruleId, reason: reason)
    }
    return AgulGuardVerdict(decision: "deny", risk: "critical", ruleId: "gg-kernel-offline", reason: "grailguard kernel unavailable (fail-closed)")
  }

  public func ggVetSkill(
    skillId: String,
    sourceUrl: String,
    body: String,
    autoInstall: Bool
  ) -> AgulGuardVerdict {
    if let resp = call([
      "op": "gg_vet_skill",
      "skillId": skillId,
      "sourceUrl": sourceUrl,
      "body": body,
      "autoInstall": autoInstall,
    ]),
       let decision = resp["decision"] as? String,
       let risk = resp["risk"] as? String,
       let ruleId = resp["ruleId"] as? String,
       let reason = resp["reason"] as? String {
      return AgulGuardVerdict(decision: decision, risk: risk, ruleId: ruleId, reason: reason)
    }
    return AgulGuardVerdict(decision: "deny", risk: "critical", ruleId: "gg-kernel-offline", reason: "grailguard kernel unavailable (fail-closed)")
  }

  public func ggScanText(text: String) -> AgulGuardVerdict {
    if let resp = call([
      "op": "gg_scan_text",
      "text": text,
    ]),
       let decision = resp["decision"] as? String,
       let risk = resp["risk"] as? String,
       let ruleId = resp["ruleId"] as? String,
       let reason = resp["reason"] as? String {
      return AgulGuardVerdict(decision: decision, risk: risk, ruleId: ruleId, reason: reason)
    }
    return AgulGuardVerdict(decision: "deny", risk: "critical", ruleId: "gg-kernel-offline", reason: "grailguard kernel unavailable (fail-closed)")
  }

  public func ggPlanSandbox(
    backend: String,
    systemName: String,
    workspace: String,
    profile: String,
    writable: Bool,
    netAllow: Bool
  ) -> AgulSandboxPlan {
    if let resp = call([
      "op": "gg_plan_sandbox",
      "backend": backend,
      "systemName": systemName,
      "workspace": workspace,
      "profile": profile,
      "writable": writable,
      "netAllow": netAllow,
    ]),
       let allowed = resp["allowed"] as? Bool,
       let be = resp["backend"] as? String,
       let argv = resp["argv"] as? [String],
       let reason = resp["reason"] as? String {
      return AgulSandboxPlan(allowed: allowed, backend: be, argv: argv, reason: reason)
    }
    return AgulSandboxPlan(allowed: false, backend: "denied", argv: [], reason: "grailguard kernel unavailable (fail-closed)")
  }

  public func schedValidate(
    id: String,
    title: String,
    cron: String,
    prompt: String,
    enabled: Bool,
    intervalSec: Int
  ) -> (valid: Bool, reason: String) {
    if let resp = call([
      "op": "sched_validate",
      "schedId": id,
      "title": title,
      "cron": cron,
      "prompt": prompt,
      "enabled": enabled,
      "lastRun": 0,
      "intervalSec": intervalSec,
    ]),
       let valid = resp["valid"] as? Bool,
       let reason = resp["reason"] as? String {
      return (valid, reason)
    }
    return (false, "scheduler kernel unavailable (fail-closed)")
  }

  public func schedDue(enabled: Bool, lastRun: Int, intervalSec: Int, nowSec: Int) -> Bool {
    if let resp = call([
      "op": "sched_due",
      "enabled": enabled,
      "lastRun": lastRun,
      "intervalSec": intervalSec,
      "nowSec": nowSec,
    ]),
       let due = resp["due"] as? Bool {
      return due
    }
    return false
  }

  public func diffStats(diffText: String) -> (files: Int, added: Int, removed: Int) {
    if let resp = call(["op": "diff_stats", "diff": diffText]),
       let f = resp["files"] as? Int,
       let a = resp["added"] as? Int,
       let r = resp["removed"] as? Int {
      return (f, a, r)
    }
    var files = 0, added = 0, removed = 0
    for line in diffText.split(separator: "\n", omittingEmptySubsequences: false) {
      if line.hasPrefix("diff --git ") { files += 1 }
      else if line.hasPrefix("+") && !line.hasPrefix("+++ ") { added += 1 }
      else if line.hasPrefix("-") && !line.hasPrefix("--- ") { removed += 1 }
    }
    return (files, added, removed)
  }

  public func routePrompt(
    prompt: String,
    liveLlmEnabled: Bool,
    workspace: String,
    goalRound: Int,
    goalMaxRounds: Int
  ) -> AgulPromptRoute {
    if let resp = call([
      "op": "route_prompt",
      "prompt": prompt,
      "liveLlmEnabled": liveLlmEnabled,
      "workspace": workspace,
      "goalRound": goalRound,
      "goalMaxRounds": goalMaxRounds,
    ]),
       let action = resp["action"] as? String,
       let message = resp["message"] as? String,
       let objective = resp["objective"] as? String {
      return AgulPromptRoute(action: action, message: message, objective: objective)
    }
    return AgulPromptRoute(action: liveLlmEnabled ? "send-live-prompt" : "missing-key", message: liveLlmEnabled ? prompt : "", objective: "")
  }

  public func solveLayout(
    width: Int,
    leftWidth: Int,
    rightWidth: Int,
    showLeft: Bool = true,
    showRight: Bool = true
  ) -> AgulLayoutResult {
    if let resp = call([
      "op": "solve_layout",
      "width": width,
      "leftWidth": leftWidth,
      "rightWidth": rightWidth,
      "showLeft": showLeft,
      "showRight": showRight,
    ]),
       let valid = resp["valid"] as? Bool,
       let lw = resp["leftWidth"] as? Int,
       let cw = resp["centerWidth"] as? Int,
       let rw = resp["rightWidth"] as? Int {
      return AgulLayoutResult(valid: valid, leftWidth: lw, centerWidth: cw, rightWidth: rw)
    }
    let tw = max(960, width)
    let lw = showLeft ? min(max(leftWidth, 220), 360) : 0
    let rw = showRight ? min(max(rightWidth, 260), 440) : 0
    let divs = (showLeft ? 5 : 0) + (showRight ? 5 : 0)
    let raw = tw - lw - rw - divs
    return AgulLayoutResult(valid: raw >= 360, leftWidth: lw, centerWidth: max(360, raw), rightWidth: rw)
  }

  public func maskSecrets(_ text: String) -> String {
    if let resp = call(["op": "mask_secrets", "text": text]),
       let masked = resp["text"] as? String {
      return masked
    }
    return ADESecretMasker.mask(text)
  }

  public func computeCacheHitPct(inputTokens: Int, cacheReadTokens: Int) -> Int {
    if let resp = call([
      "op": "usage_calc",
      "inputTokens": inputTokens,
      "cacheReadTokens": cacheReadTokens,
    ]),
       let pct = resp["cacheHitPct"] as? Int {
      return pct
    }
    let denom = max(0, inputTokens) + max(0, cacheReadTokens)
    guard denom > 0 else { return 0 }
    return Int((Double(max(0, cacheReadTokens)) * 100.0 / Double(denom)).rounded())
  }

  public func planProtocolPrompt(
    prompt: String,
    provider: String,
    model: String,
    apiBase: String,
    apiDialect: String,
    apiKeyEnv: String,
    hasKey: Bool,
    workspace: String
  ) -> AgulProtocolPromptPlan {
    if let resp = call([
      "op": "protocol_plan",
      "prompt": prompt,
      "provider": provider,
      "model": model,
      "apiBase": apiBase,
      "apiDialect": apiDialect,
      "apiKeyEnv": apiKeyEnv,
      "hasKey": hasKey,
      "workspace": workspace,
    ]),
       let action = resp["action"] as? String,
       let message = resp["message"] as? String,
       let objective = resp["objective"] as? String,
       let live = resp["liveLlmEnabled"] as? Bool,
       let args = resp["args"] as? [String] {
      return AgulProtocolPromptPlan(
        action: action,
        message: message,
        objective: objective,
        liveLlmEnabled: live,
        args: args
      )
    }
    let rt = routePrompt(prompt: prompt, liveLlmEnabled: hasKey || provider == "ollama", workspace: workspace, goalRound: 1, goalMaxRounds: 8)
    let useLive = (rt.action == "send-live-goal" || rt.action == "send-live-prompt")
    let pl = planConnect(provider: provider, model: model, apiBase: apiBase, apiDialect: apiDialect, apiKeyEnv: apiKeyEnv, hasKey: useLive && hasKey, mode: "plan", workspace: workspace)
    return AgulProtocolPromptPlan(action: rt.action, message: rt.message, objective: rt.objective, liveLlmEnabled: pl.liveLlmEnabled, args: pl.args)
  }
}
