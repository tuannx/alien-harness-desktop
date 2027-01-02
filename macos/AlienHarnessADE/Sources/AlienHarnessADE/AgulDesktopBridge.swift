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

public struct AgulInterruptState: Sendable {
  public let phase: String
  public let firstEscMs: Int
  public let haltFrame: Int
  public let lastReason: String
  public let haltPane: String
  public let blockedCount: Int

  public init(phase: String, firstEscMs: Int, haltFrame: Int, lastReason: String, haltPane: String, blockedCount: Int) {
    self.phase = phase
    self.firstEscMs = firstEscMs
    self.haltFrame = haltFrame
    self.lastReason = lastReason
    self.haltPane = haltPane
    self.blockedCount = blockedCount
  }

  public func toDictionary() -> [String: Any] {
    [
      "phase": phase,
      "firstEscMs": firstEscMs,
      "haltFrame": haltFrame,
      "lastReason": lastReason,
      "haltPane": haltPane,
      "blockedCount": blockedCount,
    ]
  }
}

public struct AgulInterruptCheck: Sendable {
  public let allowed: Bool
  public let allPanesBlocked: Bool
  public let state: AgulInterruptState
}

public struct AgulEgressAuditResult: Sendable {
  public let ok: Bool
  public let valid: Bool
  public let rule: String
  public let pluginCount: Int
  public let zeroEgressCount: Int
  public let proof: String
  public let rawJson: String
}

public struct AgulDeciderVerdict: Sendable {
  public let ok: Bool
  public let decision: String
  public let actionClass: String
  public let ambiguity: String
  public let hardSafety: Bool
  public let rule: String
  public let reason: String

  public func toDictionary() -> [String: Any] {
    [
      "ok": ok,
      "decision": decision,
      "actionClass": actionClass,
      "ambiguity": ambiguity,
      "hardSafety": hardSafety,
      "rule": rule,
      "reason": reason,
    ]
  }
}

public struct AgulHookVerdict: Sendable {
  public let ok: Bool
  public let phase: String
  public let decision: String
  public let rule: String
  public let reason: String
  public let block: Bool

  public func toDictionary() -> [String: Any] {
    [
      "ok": ok,
      "phase": phase,
      "decision": decision,
      "rule": rule,
      "reason": reason,
      "block": block,
    ]
  }
}

public struct AgulDxGuide: Sendable {
  public let version: String
  public let policyHash: String
  public let instructions: String
  public let guide: String
  public let intents: [String]
  public let ades: [String]
}

public struct AgulRuleSpec: Sendable {
  public let id: String
  public let source: String
  public let scopeGlob: String
  public let alwaysApply: Bool
  public let dirDepth: Int
  public let body: String

  public init(id: String, source: String, scopeGlob: String, alwaysApply: Bool, dirDepth: Int, body: String) {
    self.id = id
    self.source = source
    self.scopeGlob = scopeGlob
    self.alwaysApply = alwaysApply
    self.dirDepth = dirDepth
    self.body = body
  }

  public func toDictionary() -> [String: Any] {
    [
      "id": id,
      "source": source,
      "scopeGlob": scopeGlob,
      "alwaysApply": alwaysApply,
      "dirDepth": dirDepth,
      "body": body,
    ]
  }
}

public struct AgulRulesResolveResult: @unchecked Sendable {
  public let ok: Bool
  public let path: String
  public let policyHash: String
  public let count: Int
  public let rules: [[String: Any]]
  public let rawJson: String
}

public struct AgulDiagRepairResult: @unchecked Sendable {
  public let ok: Bool
  public let action: String
  public let reason: String
  public let signature: String
  public let nextState: [String: Any]
  public let count: Int
  public let diagnostics: [[String: Any]]
  public let rawJson: String
}

public struct AgulDxRoute: Sendable {
  public let intent: String
  public let tools: [String]
  public let nextAction: String
  public let summary: String
}

public struct AgulDxTemplate: Sendable {
  public let valid: Bool
  public let ade: String
  public let format: String
  public let configPath: String
  public let snippet: String
  public let skillCmd: String
  public let notes: String
}

public struct AgulDxRemediation: Sendable {
  public let code: String
  public let cause: String
  public let nextAction: String
  public let retryable: Bool
}

public struct AgulHunkInfo: Sendable {
  public let index: Int
  public let oldStart: Int
  public let oldCount: Int
  public let newStart: Int
  public let newCount: Int
  public let header: String
  public let lineCount: Int

  public func toDictionary() -> [String: Any] {
    [
      "index": index,
      "oldStart": oldStart,
      "oldCount": oldCount,
      "newStart": newStart,
      "newCount": newCount,
      "header": header,
      "lineCount": lineCount,
    ]
  }
}

public struct AgulHunkListResult: Sendable {
  public let ok: Bool
  public let valid: Bool
  public let error: String
  public let oldPath: String
  public let newPath: String
  public let count: Int
  public let hunks: [AgulHunkInfo]
}

public struct AgulHunkApplyResult: Sendable {
  public let ok: Bool
  public let applied: Bool
  public let error: String
  public let appliedCount: Int
  public let lines: [String]
}

public struct AgulCheckpointRecord: Sendable {
  public let id: String
  public let parentId: String
  public let seq: Int
  public let timestamp: Int
  public let label: String
  public let filesCount: Int
  public let bytesEstimate: Int

  public init(
    id: String,
    parentId: String,
    seq: Int,
    timestamp: Int,
    label: String,
    filesCount: Int,
    bytesEstimate: Int
  ) {
    self.id = id
    self.parentId = parentId
    self.seq = seq
    self.timestamp = timestamp
    self.label = label
    self.filesCount = filesCount
    self.bytesEstimate = bytesEstimate
  }

  public func toDictionary() -> [String: Any] {
    [
      "id": id,
      "parentId": parentId,
      "seq": seq,
      "timestamp": timestamp,
      "label": label,
      "filesCount": filesCount,
      "bytesEstimate": bytesEstimate,
    ]
  }
}

public struct AgulCheckpointVerdict: Sendable {
  public let ok: Bool
  public let allowed: Bool
  public let rule: String
  public let reason: String
}

public struct AgulCheckpointPrunePlan: Sendable {
  public let ok: Bool
  public let valid: Bool
  public let keepIds: [String]
  public let dropIds: [String]
  public let keptBytes: Int
  public let droppedBytes: Int
}

public struct AgulCheckpointRollbackPlan: Sendable {
  public let ok: Bool
  public let valid: Bool
  public let rule: String
  public let targetId: String
  public let restorePath: [String]
  public let droppedIds: [String]
  public let reason: String
}

public struct AgulCheckpointComparePlan: Sendable {
  public let ok: Bool
  public let valid: Bool
  public let rule: String
  public let fromId: String
  public let toId: String
  public let seqDelta: Int
  public let filesDelta: Int
  public let bytesDelta: Int
  public let reason: String
}

/// Thread-safe client for the persistent Pure-Alien AGUL Desktop JSONL kernel
/// (`alien-harness-desktop --serve-kernel`). Uses synchronous line I/O under NSLock
/// so there is no readabilityHandler EOF spin-loop.
public final class AgulDesktopKernel: @unchecked Sendable {
  private let lock = NSLock()
  private let interruptLock = NSLock()
  private var _interruptState = AgulInterruptState(phase: "armed", firstEscMs: -1, haltFrame: -1, lastReason: "armed", haltPane: "", blockedCount: 0)
  private var _interruptFrame: Int = 0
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

  func call(_ payload: [String: Any]) -> [String: Any]? {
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

  public func dxGuide() -> AgulDxGuide {
    if let resp = call(["op": "dx_guide"]),
       let ver = resp["version"] as? String,
       let ins = resp["instructions"] as? String,
       let guide = resp["guide"] as? String,
       let intents = resp["intents"] as? [String],
       let ades = resp["ades"] as? [String] {
      let ph = (resp["policyHash"] as? String) ?? ""
      return AgulDxGuide(version: ver, policyHash: ph, instructions: ins, guide: guide, intents: intents, ades: ades)
    }
    return AgulDxGuide(
      version: "0.0.0-offline",
      policyHash: "",
      instructions: "Alien Harness ADE kernel offline. Rebuild via make macos-app before trusting DX routing.",
      guide: "# Alien Harness ADE Guide (offline)\n\nRebuild the bundled alien-harness-desktop kernel.",
      intents: [],
      ades: []
    )
  }

  public func dxRoute(intent: String) -> AgulDxRoute {
    if let resp = call(["op": "dx_route", "intent": intent]),
       let resolved = resp["intent"] as? String,
       let tools = resp["tools"] as? [String],
       let nextAction = resp["nextAction"] as? String,
       let summary = resp["summary"] as? String {
      return AgulDxRoute(intent: resolved, tools: tools, nextAction: nextAction, summary: summary)
    }
    return AgulDxRoute(
      intent: "offline",
      tools: ["ade_get_started"],
      nextAction: "ade_get_started(format=compact)",
      summary: "Pure-Alien kernel unavailable"
    )
  }

  public func dxTemplate(ade: String, binPath: String, workspace: String) -> AgulDxTemplate {
    if let resp = call([
      "op": "dx_template",
      "ade": ade,
      "binPath": binPath,
      "workspace": workspace,
    ]),
       let valid = resp["valid"] as? Bool,
       let resolved = resp["ade"] as? String,
       let format = resp["format"] as? String,
       let configPath = resp["configPath"] as? String,
       let snippet = resp["snippet"] as? String,
       let skillCmd = resp["skillCmd"] as? String,
       let notes = resp["notes"] as? String {
      return AgulDxTemplate(
        valid: valid,
        ade: resolved,
        format: format,
        configPath: configPath,
        snippet: snippet,
        skillCmd: skillCmd,
        notes: notes
      )
    }
    return AgulDxTemplate(
      valid: false,
      ade: ade,
      format: "error",
      configPath: "",
      snippet: "",
      skillCmd: "",
      notes: "agentic_dx kernel unavailable (fail-closed)"
    )
  }

  public func dxRemediation(code: String, detail: String) -> AgulDxRemediation {
    if let resp = call(["op": "dx_remediate", "code": code, "detail": detail]),
       let c = resp["code"] as? String,
       let cause = resp["cause"] as? String,
       let nextAction = resp["nextAction"] as? String,
       let retryable = resp["retryable"] as? Bool {
      return AgulDxRemediation(code: c, cause: cause, nextAction: nextAction, retryable: retryable)
    }
    return AgulDxRemediation(
      code: "kernel_offline",
      cause: "pure-alien kernel unavailable",
      nextAction: "Rebuild with make macos-app and verify bundled alien-harness-desktop.",
      retryable: false
    )
  }

  public func dxSecretFree(_ text: String) -> Bool {
    if let resp = call(["op": "dx_secret_free", "text": text]),
       let free = resp["secretFree"] as? Bool {
      return free
    }
    return false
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

  // MARK: - Interrupt Guard (H2) & Egress Audit (H3)

  private static let knownAdePanes: Set<String> = [
    "files", "chat", "diff", "approval", "palette", "codegraph",
    "team", "terminal", "sessions", "action-cards", "deliverables",
    "jobs", "plugins",
  ]

  private static func parseInterruptState(_ resp: [String: Any]) -> AgulInterruptState? {
    guard let phase = resp["phase"] as? String,
          let firstEscMs = resp["firstEscMs"] as? Int,
          let haltFrame = resp["haltFrame"] as? Int,
          let lastReason = resp["lastReason"] as? String,
          let haltPane = resp["haltPane"] as? String,
          let blockedCount = resp["blockedCount"] as? Int else {
      return nil
    }
    return AgulInterruptState(
      phase: phase,
      firstEscMs: firstEscMs,
      haltFrame: haltFrame,
      lastReason: lastReason,
      haltPane: haltPane,
      blockedCount: blockedCount
    )
  }

  private func igFields(_ op: String, state: AgulInterruptState, extra: [String: Any] = [:]) -> [String: Any] {
    var payload = state.toDictionary()
    payload["op"] = op
    for (k, v) in extra { payload[k] = v }
    return payload
  }

  private static func monotonicMs() -> Int {
    Int(DispatchTime.now().uptimeNanoseconds / 1_000_000)
  }

  public func interruptStatus() -> AgulInterruptState {
    interruptLock.lock()
    defer { interruptLock.unlock() }
    return _interruptState
  }

  public func interruptEsc(paneId: String = "chat", nowMs: Int? = nil) -> AgulInterruptState {
    interruptLock.lock()
    defer { interruptLock.unlock() }
    _interruptFrame += 1
    let ts = nowMs ?? Self.monotonicMs()
    let cur = _interruptState
    if let resp = call(igFields("ig_on_esc", state: cur, extra: ["nowMs": ts, "frame": _interruptFrame, "paneId": paneId])),
       let next = Self.parseInterruptState(resp) {
      _interruptState = next
      return next
    }
    // Fail-closed local fallback mirroring interrupt_guard.aln.
    if cur.phase == "halted" { return cur }
    if cur.phase == "esc-pending" {
      let delta = ts - cur.firstEscMs
      if delta >= 0 && delta <= 800 {
        _interruptState = AgulInterruptState(phase: "halted", firstEscMs: cur.firstEscMs, haltFrame: _interruptFrame, lastReason: "double-esc", haltPane: paneId, blockedCount: cur.blockedCount)
      } else {
        _interruptState = AgulInterruptState(phase: "esc-pending", firstEscMs: ts, haltFrame: -1, lastReason: "esc-window-expired", haltPane: paneId, blockedCount: cur.blockedCount)
      }
    } else {
      _interruptState = AgulInterruptState(phase: "esc-pending", firstEscMs: ts, haltFrame: -1, lastReason: "esc-pending", haltPane: paneId, blockedCount: cur.blockedCount)
    }
    return _interruptState
  }

  public func interruptHalt(paneId: String = "chat", reason: String = "explicit-halt") -> AgulInterruptState {
    interruptLock.lock()
    defer { interruptLock.unlock() }
    _interruptFrame += 1
    let cur = _interruptState
    if let resp = call(igFields("ig_halt", state: cur, extra: ["frame": _interruptFrame, "paneId": paneId, "reason": reason])),
       let next = Self.parseInterruptState(resp) {
      _interruptState = next
      return next
    }
    if cur.phase == "halted" { return cur }
    let eff = reason.isEmpty ? "explicit-halt" : reason
    _interruptState = AgulInterruptState(phase: "halted", firstEscMs: cur.firstEscMs, haltFrame: _interruptFrame, lastReason: eff, haltPane: paneId, blockedCount: cur.blockedCount)
    return _interruptState
  }

  public func interruptReset(confirmedSafe: Bool) -> AgulInterruptState {
    interruptLock.lock()
    defer { interruptLock.unlock() }
    let cur = _interruptState
    if let resp = call(igFields("ig_reset", state: cur, extra: ["confirmedSafe": confirmedSafe])),
       let next = Self.parseInterruptState(resp) {
      _interruptState = next
      return next
    }
    if confirmedSafe {
      _interruptState = AgulInterruptState(phase: "armed", firstEscMs: -1, haltFrame: -1, lastReason: "armed", haltPane: "", blockedCount: 0)
    }
    return _interruptState
  }

  public func interruptCheck(paneId: String = "chat", plannerState: String = "idle", frame: Int? = nil) -> AgulInterruptCheck {
    interruptLock.lock()
    defer { interruptLock.unlock() }
    let cur = _interruptState
    let effFrame = frame ?? _interruptFrame
    if let resp = call(igFields("ig_check", state: cur, extra: ["paneId": paneId, "plannerState": plannerState, "frame": effFrame])),
       let allowed = resp["allowed"] as? Bool,
       let allBlocked = resp["allPanesBlocked"] as? Bool,
       let next = Self.parseInterruptState(resp) {
      _interruptState = next
      return AgulInterruptCheck(allowed: allowed, allPanesBlocked: allBlocked, state: next)
    }
    let halted = (cur.phase == "halted" || cur.haltFrame >= 0)
    let allowed = !halted && Self.knownAdePanes.contains(paneId) && effFrame >= 0 && (cur.phase == "armed" || cur.phase == "esc-pending")
    if !allowed {
      _interruptState = AgulInterruptState(phase: cur.phase, firstEscMs: cur.firstEscMs, haltFrame: cur.haltFrame, lastReason: cur.lastReason, haltPane: cur.haltPane, blockedCount: cur.blockedCount + 1)
    }
    return AgulInterruptCheck(allowed: allowed, allPanesBlocked: halted, state: _interruptState)
  }

  public func egressAudit() -> AgulEgressAuditResult {
    if let resp = call(["op": "egress_audit"]),
       let valid = resp["valid"] as? Bool,
       let rule = resp["rule"] as? String,
       let pluginCount = resp["pluginCount"] as? Int,
       let zeroCount = resp["zeroEgressCount"] as? Int,
       let proof = resp["capsNoneZeroEgressProof"] as? String,
       let data = try? JSONSerialization.data(withJSONObject: resp, options: [.sortedKeys, .withoutEscapingSlashes]),
       let raw = String(data: data, encoding: .utf8) {
      return AgulEgressAuditResult(
        ok: valid,
        valid: valid,
        rule: rule,
        pluginCount: pluginCount,
        zeroEgressCount: zeroCount,
        proof: proof,
        rawJson: raw
      )
    }
    let raw = "{\"ok\":false,\"valid\":false,\"rule\":\"egress-kernel-offline\",\"pluginCount\":0,\"zeroEgressCount\":0,\"capsNoneZeroEgressProof\":\"unavailable\"}"
    return AgulEgressAuditResult(
      ok: false,
      valid: false,
      rule: "egress-kernel-offline",
      pluginCount: 0,
      zeroEgressCount: 0,
      proof: "unavailable",
      rawJson: raw
    )
  }

  public func egressCheck(
    pluginId: String,
    caps: String,
    actualCaps: String? = nil,
    egressClass: String = "",
    destination: String = "",
    route: String = "",
    disclosure: String = ""
  ) -> (ok: Bool, pass: Bool, rule: String, reason: String) {
    var req: [String: Any] = [
      "op": "egress_check",
      "pluginId": pluginId,
      "caps": caps,
      "egressClass": egressClass,
      "destination": destination,
      "route": route,
      "disclosure": disclosure,
    ]
    if let actualCaps = actualCaps {
      req["actualCaps"] = actualCaps
    }
    if let resp = call(req),
       let pass = resp["pass"] as? Bool,
       let rule = resp["rule"] as? String {
      return (true, pass, rule, (resp["reason"] as? String) ?? "")
    }
    return (false, false, "egress-kernel-offline", "kernel unavailable (fail-closed)")
  }

  // MARK: - Selective Hunk Diff & Shadow Checkpoints

  public func hunkList(diff: String) -> AgulHunkListResult {
    if let resp = call(["op": "hunk_list", "diff": diff]),
       let valid = resp["valid"] as? Bool,
       let error = resp["error"] as? String,
       let oldPath = resp["oldPath"] as? String,
       let newPath = resp["newPath"] as? String,
       let count = resp["count"] as? Int,
       let rawHunks = resp["hunks"] as? [[String: Any]] {
      let hunks = rawHunks.compactMap { h -> AgulHunkInfo? in
        guard let idx = h["index"] as? Int,
              let os = h["oldStart"] as? Int,
              let oc = h["oldCount"] as? Int,
              let ns = h["newStart"] as? Int,
              let nc = h["newCount"] as? Int,
              let hdr = h["header"] as? String,
              let lc = h["lineCount"] as? Int else { return nil }
        return AgulHunkInfo(index: idx, oldStart: os, oldCount: oc, newStart: ns, newCount: nc, header: hdr, lineCount: lc)
      }
      return AgulHunkListResult(ok: true, valid: valid, error: error, oldPath: oldPath, newPath: newPath, count: count, hunks: hunks)
    }
    return AgulHunkListResult(ok: false, valid: false, error: "hunk_diff kernel unavailable", oldPath: "", newPath: "", count: 0, hunks: [])
  }

  public func hunkApply(diff: String, originalLines: [String], selectedIndices: [Int]) -> AgulHunkApplyResult {
    var payload: [String: Any] = [
      "op": "hunk_apply",
      "diff": diff,
      "lineCount": originalLines.count,
      "selCount": selectedIndices.count,
    ]
    for (i, line) in originalLines.enumerated() {
      payload["l\(i)"] = line
    }
    for (i, sel) in selectedIndices.enumerated() {
      payload["sel\(i)"] = sel
    }
    if let resp = call(payload),
       let applied = resp["applied"] as? Bool,
       let error = resp["error"] as? String,
       let appliedCount = resp["appliedCount"] as? Int,
       let lines = resp["lines"] as? [String] {
      return AgulHunkApplyResult(ok: true, applied: applied, error: error, appliedCount: appliedCount, lines: lines)
    }
    return AgulHunkApplyResult(ok: false, applied: false, error: "hunk_diff kernel unavailable", appliedCount: 0, lines: [])
  }

  private func ckptStoreFields(_ op: String, store: [AgulCheckpointRecord], extra: [String: Any] = [:]) -> [String: Any] {
    var payload: [String: Any] = ["op": op, "storeCount": store.count]
    for (i, cp) in store.enumerated() {
      payload["c\(i).id"] = cp.id
      payload["c\(i).parentId"] = cp.parentId
      payload["c\(i).seq"] = cp.seq
      payload["c\(i).timestamp"] = cp.timestamp
      payload["c\(i).label"] = cp.label
      payload["c\(i).filesCount"] = cp.filesCount
      payload["c\(i).bytesEstimate"] = cp.bytesEstimate
    }
    for (k, v) in extra { payload[k] = v }
    return payload
  }

  public func ckptCanAdd(
    store: [AgulCheckpointRecord],
    candidate: AgulCheckpointRecord,
    maxCount: Int,
    maxBytes: Int
  ) -> AgulCheckpointVerdict {
    let extra: [String: Any] = [
      "candId": candidate.id,
      "candParentId": candidate.parentId,
      "candSeq": candidate.seq,
      "candTimestamp": candidate.timestamp,
      "candLabel": candidate.label,
      "candFilesCount": candidate.filesCount,
      "candBytesEstimate": candidate.bytesEstimate,
      "maxCount": maxCount,
      "maxBytes": maxBytes,
    ]
    if let resp = call(ckptStoreFields("ckpt_can_add", store: store, extra: extra)),
       let allowed = resp["allowed"] as? Bool,
       let rule = resp["rule"] as? String,
       let reason = resp["reason"] as? String {
      return AgulCheckpointVerdict(ok: true, allowed: allowed, rule: rule, reason: reason)
    }
    return AgulCheckpointVerdict(ok: false, allowed: false, rule: "ckpt-kernel-offline", reason: "checkpoint_store kernel unavailable")
  }

  public func ckptPrune(store: [AgulCheckpointRecord], maxCount: Int, maxBytes: Int) -> AgulCheckpointPrunePlan {
    let extra: [String: Any] = ["maxCount": maxCount, "maxBytes": maxBytes]
    if let resp = call(ckptStoreFields("ckpt_prune", store: store, extra: extra)),
       let valid = resp["valid"] as? Bool,
       let keepIds = resp["keepIds"] as? [String],
       let dropIds = resp["dropIds"] as? [String],
       let keptBytes = resp["keptBytes"] as? Int,
       let droppedBytes = resp["droppedBytes"] as? Int {
      return AgulCheckpointPrunePlan(ok: true, valid: valid, keepIds: keepIds, dropIds: dropIds, keptBytes: keptBytes, droppedBytes: droppedBytes)
    }
    return AgulCheckpointPrunePlan(ok: false, valid: false, keepIds: [], dropIds: [], keptBytes: 0, droppedBytes: 0)
  }

  public func ckptRollback(store: [AgulCheckpointRecord], targetId: String) -> AgulCheckpointRollbackPlan {
    if let resp = call(ckptStoreFields("ckpt_rollback", store: store, extra: ["targetId": targetId])),
       let valid = resp["valid"] as? Bool,
       let rule = resp["rule"] as? String,
       let tid = resp["targetId"] as? String,
       let restorePath = resp["restorePath"] as? [String],
       let droppedIds = resp["droppedIds"] as? [String],
       let reason = resp["reason"] as? String {
      return AgulCheckpointRollbackPlan(ok: true, valid: valid, rule: rule, targetId: tid, restorePath: restorePath, droppedIds: droppedIds, reason: reason)
    }
    return AgulCheckpointRollbackPlan(ok: false, valid: false, rule: "ckpt-kernel-offline", targetId: targetId, restorePath: [], droppedIds: [], reason: "checkpoint_store kernel unavailable")
  }

  public func ckptCompare(store: [AgulCheckpointRecord], fromId: String, toId: String) -> AgulCheckpointComparePlan {
    if let resp = call(ckptStoreFields("ckpt_compare", store: store, extra: ["fromId": fromId, "toId": toId])),
       let valid = resp["valid"] as? Bool,
       let rule = resp["rule"] as? String,
       let fid = resp["fromId"] as? String,
       let tid = resp["toId"] as? String,
       let seqDelta = resp["seqDelta"] as? Int,
       let filesDelta = resp["filesDelta"] as? Int,
       let bytesDelta = resp["bytesDelta"] as? Int,
       let reason = resp["reason"] as? String {
      return AgulCheckpointComparePlan(ok: true, valid: valid, rule: rule, fromId: fid, toId: tid, seqDelta: seqDelta, filesDelta: filesDelta, bytesDelta: bytesDelta, reason: reason)
    }
    return AgulCheckpointComparePlan(ok: false, valid: false, rule: "ckpt-kernel-offline", fromId: fromId, toId: toId, seqDelta: 0, filesDelta: 0, bytesDelta: 0, reason: "checkpoint_store kernel unavailable")
  }

  // MARK: - Dual-Tier Safety Decider & Hook Envelope (H1)

  private func encodeDeciderRules(_ rules: [[String: String]]?, into payload: inout [String: Any]) {
    guard let rules = rules else { return }
    payload["ruleCount"] = rules.count
    for (idx, r) in rules.enumerated() {
      let act = r["action"] ?? "*"
      let tgt = r["target"] ?? "*"
      let dec = r["decision"] ?? "deny"
      let rid = r["ruleId"] ?? "rule-\(idx)"
      payload["r\(idx)"] = "\(act)|\(tgt)|\(dec)|\(rid)"
    }
  }

  public func deciderEvalRules(
    action: String,
    target: String,
    ambiguity: String = "ambiguous",
    rules: [[String: String]]? = nil
  ) -> AgulDeciderVerdict {
    var payload: [String: Any] = [
      "op": "dtd_eval_rules",
      "action": action,
      "target": target,
      "ambiguity": ambiguity,
    ]
    encodeDeciderRules(rules, into: &payload)
    if let resp = call(payload),
       let decision = resp["decision"] as? String,
       let actionClass = resp["actionClass"] as? String,
       let amb = resp["ambiguity"] as? String,
       let hardSafety = resp["hardSafety"] as? Bool,
       let rule = resp["rule"] as? String,
       let reason = resp["reason"] as? String {
      return AgulDeciderVerdict(
        ok: true,
        decision: decision,
        actionClass: actionClass,
        ambiguity: amb,
        hardSafety: hardSafety,
        rule: rule,
        reason: reason
      )
    }
    return AgulDeciderVerdict(
      ok: false,
      decision: "deny",
      actionClass: "unknown",
      ambiguity: "ambiguous",
      hardSafety: true,
      rule: "dtd-kernel-offline",
      reason: "dual_tier_decider kernel unavailable (fail-closed)"
    )
  }

  public func deciderEvalHook(
    phase: String,
    action: String,
    target: String,
    ambiguity: String = "ambiguous",
    rules: [[String: String]]? = nil,
    exitCode: Int = 0,
    output: String = ""
  ) -> AgulHookVerdict {
    var payload: [String: Any] = [
      "op": "dtd_eval_hook",
      "phase": phase,
      "action": action,
      "target": target,
      "ambiguity": ambiguity,
      "exitCode": exitCode,
      "output": output,
    ]
    encodeDeciderRules(rules, into: &payload)
    if let resp = call(payload),
       let ph = resp["phase"] as? String,
       let decision = resp["decision"] as? String,
       let rule = resp["rule"] as? String,
       let reason = resp["reason"] as? String,
       let block = resp["block"] as? Bool {
      return AgulHookVerdict(
        ok: true,
        phase: ph,
        decision: decision,
        rule: rule,
        reason: reason,
        block: block
      )
    }
    return AgulHookVerdict(
      ok: false,
      phase: phase,
      decision: "deny",
      rule: "dtd-kernel-offline",
      reason: "dual_tier_decider kernel unavailable (fail-closed)",
      block: true
    )
  }

  // MARK: - Scoped Rule Engine & Diagnostics Repair

  private static func encodeDict(_ obj: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]),
          let s = String(data: data, encoding: .utf8) else {
      return "{}"
    }
    return s
  }

  public func rulesGlob(pattern: String, path: String) -> Bool {
    guard let resp = call(["op": "rules_glob", "pattern": pattern, "path": path]),
          let m = resp["match"] as? Bool else {
      return false
    }
    return m
  }

  public func rulesPolicyHash(rules: [AgulRuleSpec] = []) -> String {
    var payload: [String: Any] = ["op": "rules_policy_hash"]
    if !rules.isEmpty {
      payload["rules"] = rules.map { $0.toDictionary() }
    }
    guard let resp = call(payload),
          let ph = resp["policyHash"] as? String else {
      return ""
    }
    return ph
  }

  public func rulesResolve(path: String, rules: [AgulRuleSpec] = []) -> AgulRulesResolveResult {
    var payload: [String: Any] = ["op": "rules_resolve", "path": path]
    if !rules.isEmpty {
      payload["rules"] = rules.map { $0.toDictionary() }
    }
    if let resp = call(payload),
       let ph = resp["policyHash"] as? String,
       let count = resp["count"] as? Int,
       let rows = resp["rules"] as? [[String: Any]] {
      return AgulRulesResolveResult(
        ok: true,
        path: path,
        policyHash: ph,
        count: count,
        rules: rows,
        rawJson: Self.encodeDict(resp)
      )
    }
    let err: [String: Any] = ["ok": false, "error": "rule_engine kernel unavailable (fail-closed)"]
    return AgulRulesResolveResult(ok: false, path: path, policyHash: "", count: 0, rules: [], rawJson: Self.encodeDict(err))
  }

  public func diagParse(tool: String = "auto", text: String, maxCount: Int = 50) -> (ok: Bool, count: Int, signature: String, diagnostics: [[String: Any]], rawJson: String) {
    if let resp = call(["op": "diag_parse", "tool": tool, "text": text, "maxCount": maxCount]),
       let count = resp["count"] as? Int,
       let sig = resp["signature"] as? String,
       let diags = resp["diagnostics"] as? [[String: Any]] {
      return (true, count, sig, diags, Self.encodeDict(resp))
    }
    let err: [String: Any] = ["ok": false, "error": "diag_repair kernel unavailable (fail-closed)"]
    return (false, 0, "", [], Self.encodeDict(err))
  }

  public func diagRepairStep(
    iter: Int = 0,
    maxIters: Int = 3,
    lastSig: String = "",
    prevSig: String = "",
    tool: String = "auto",
    text: String = "",
    errorSig: String = "",
    maxCount: Int = 50
  ) -> AgulDiagRepairResult {
    let payload: [String: Any] = [
      "op": "diag_repair_step",
      "iter": iter,
      "maxIters": maxIters,
      "lastSig": lastSig,
      "prevSig": prevSig,
      "tool": tool,
      "text": text,
      "errorSig": errorSig,
      "maxCount": maxCount,
    ]
    if let resp = call(payload),
       let action = resp["action"] as? String,
       let reason = resp["reason"] as? String,
       let sig = resp["signature"] as? String,
       let ns = resp["nextState"] as? [String: Any],
       let count = resp["count"] as? Int,
       let diags = resp["diagnostics"] as? [[String: Any]] {
      return AgulDiagRepairResult(
        ok: true,
        action: action,
        reason: reason,
        signature: sig,
        nextState: ns,
        count: count,
        diagnostics: diags,
        rawJson: Self.encodeDict(resp)
      )
    }
    let err: [String: Any] = ["ok": false, "error": "diag_repair kernel unavailable (fail-closed)"]
    return AgulDiagRepairResult(ok: false, action: "halt-stuck", reason: "kernel offline", signature: "", nextState: [:], count: 0, diagnostics: [], rawJson: Self.encodeDict(err))
  }

  public func uiAuditTokens() -> (pass: Bool, rule: String, darkTextX100: Int, lightTextX100: Int, darkAccentX100: Int, lightAccentX100: Int) {
    if let resp = call(["op": "ui_audit_tokens"]),
       let pass = resp["pass"] as? Bool,
       let rule = resp["rule"] as? String {
      return (
        pass: pass,
        rule: rule,
        darkTextX100: resp["darkTextRatioX100"] as? Int ?? 0,
        lightTextX100: resp["lightTextRatioX100"] as? Int ?? 0,
        darkAccentX100: resp["darkAccentRatioX100"] as? Int ?? 0,
        lightAccentX100: resp["lightAccentRatioX100"] as? Int ?? 0
      )
    }
    return (pass: false, rule: "kernel-offline", darkTextX100: 0, lightTextX100: 0, darkAccentX100: 0, lightAccentX100: 0)
  }
}
