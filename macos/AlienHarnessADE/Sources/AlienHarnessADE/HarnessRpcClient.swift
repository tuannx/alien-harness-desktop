import Foundation
import Observation

public struct ADEToolCallStep: Identifiable, Codable, Sendable {
  public let id: String
  public let name: String
  public var argsSummary: String
  public var status: String // "running", "ok", "error"
  public var output: String

  public init(id: String, name: String, argsSummary: String = "", status: String = "running", output: String = "") {
    self.id = id
    self.name = name
    self.argsSummary = argsSummary
    self.status = status
    self.output = output
  }
}

public struct ADEChatMessage: Identifiable, Codable, Sendable {
  public let id: UUID
  public let role: String
  public var content: String
  public var reasoning: String
  public var toolCalls: [ADEToolCallStep]
  public var modelLabel: String
  public var turnCostUsd: Double
  public var turnCachePct: Int
  public var isStreaming: Bool
  public let timestamp: Date

  public init(
    role: String,
    content: String,
    reasoning: String = "",
    toolCalls: [ADEToolCallStep] = [],
    modelLabel: String = "",
    turnCostUsd: Double = 0.0,
    turnCachePct: Int = 0,
    isStreaming: Bool = false
  ) {
    self.id = UUID()
    self.role = role
    self.content = content
    self.reasoning = reasoning
    self.toolCalls = toolCalls
    self.modelLabel = modelLabel
    self.turnCostUsd = turnCostUsd
    self.turnCachePct = turnCachePct
    self.isStreaming = isStreaming
    self.timestamp = Date()
  }
}

public struct ADEActionCard: Identifiable, Sendable {
  public let id: String
  public let title: String
  public let tool: String
  public let risk: String
  public var status: String
  public var selectedOption: Int
  public let options: [String]
}

public struct ADEPluginItem: Identifiable, Sendable {
  public let id: String
  public let title: String
  public let slot: String
  public let core: Bool
  public let tier: String
  public var enabled: Bool
  public let contract: String
}

public struct ADECommandItem: Identifiable, Sendable {
  public var id: String { name }
  public let name: String
  public let description: String
  public let source: String
}

public struct ADEGoalProgress: Sendable {
  public var goalId: String = "none"
  public var objective: String = ""
  public var round: Int = 0
  public var maxRounds: Int = 8
  public var checksPassed: Int = 0
  public var checksRequired: Int = 4
  public var status: String = "idle"
  public var spentMicroUsd: Int = 0
  public var budgetMicroUsd: Int = 50000

  public var percent: Double {
    guard checksRequired > 0 else { return 0 }
    return min(100.0, max(0.0, Double(checksPassed) * 100.0 / Double(checksRequired)))
  }
}

public struct ADELaneStatus: Identifiable, Sendable {
  public let id: String
  public let role: String
  public let state: String
  public let model: String
}

public struct ADETraceEvent: Identifiable, Sendable {
  public let id = UUID()
  public let lane: String // "Input", "Model", "Tools"
  public let badge: String // "USER", "SYSTEM", "THINK", "ASST", "TOOL"
  public let label: String
  public let detail: String
  public let turnIndex: Int
  public let timestamp: Date
}

public enum ADESecretMasker {
  private static let prefixes = ["sk-", "ghp_", "AIza", "AKIA"]

  public static func mask(_ input: String) -> String {
    guard !input.isEmpty else { return input }
    var out = input
    for pfx in prefixes {
      if out.contains(pfx) {
        out = maskPrefix(out, prefix: pfx, replacement: "[REDACTED]")
      }
    }
    if out.contains("Bearer ") {
      out = maskPrefix(out, prefix: "Bearer ", replacement: "Bearer [REDACTED]")
    }
    return out
  }

  private static func isTokenChar(_ c: Character) -> Bool {
    guard let a = c.asciiValue else { return false }
    return (a >= 65 && a <= 90)
      || (a >= 97 && a <= 122)
      || (a >= 48 && a <= 57)
      || a == 46 || a == 95 || a == 45
  }

  private static func isAlnum(_ c: Character) -> Bool {
    guard let a = c.asciiValue else { return false }
    return (a >= 65 && a <= 90)
      || (a >= 97 && a <= 122)
      || (a >= 48 && a <= 57)
  }

  private static func maskPrefix(_ text: String, prefix: String, replacement: String) -> String {
    var result = ""
    var idx = text.startIndex
    while idx < text.endIndex {
      let atWordBoundary = (idx == text.startIndex) || !isAlnum(text[text.index(before: idx)])
      if atWordBoundary && text[idx...].hasPrefix(prefix) {
        let tokStart = text.index(idx, offsetBy: prefix.count)
        var tokEnd = tokStart
        while tokEnd < text.endIndex && isTokenChar(text[tokEnd]) {
          tokEnd = text.index(after: tokEnd)
        }
        let tokLen = text.distance(from: tokStart, to: tokEnd)
        if tokLen >= 8 {
          result.append(replacement)
          idx = tokEnd
          continue
        }
      }
      result.append(text[idx])
      idx = text.index(after: idx)
    }
    return result
  }
}

public enum ADERpcRouteKind: String, Sendable {
  case assistantStart = "assistant-start"
  case chatStream = "chat-stream"
  case chatReasoning = "chat-reasoning"
  case chatMessageEnd = "chat-message-end"
  case approvalModal = "approval-modal"
  case toolActivity = "tool-activity"
  case statusBusy = "status-busy"
  case statusIdle = "status-idle"
  case response = "response"
  case ignore = "ignore"
  case invalid = "invalid"
}

public enum ADERpcParser {
  public static func classify(_ line: String) -> (ADERpcRouteKind, [String: Any]?) {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return (.ignore, nil) }
    guard let data = trimmed.data(using: .utf8),
          let raw = try? JSONSerialization.jsonObject(with: data),
          let obj = raw as? [String: Any],
          let type = obj["type"] as? String else {
      return (.invalid, nil)
    }
    switch type {
    case "response":
      return (.response, obj)
    case "agent_start", "turn_start":
      return (.statusBusy, obj)
    case "agent_settled":
      return (.statusIdle, obj)
    case "agent_end", "turn_end":
      return (.chatMessageEnd, obj)
    case "tool_execution_start", "tool_execution_end":
      return (.toolActivity, obj)
    case "approval_request":
      return (.approvalModal, obj)
    case "message_start":
      if let msg = obj["message"] as? [String: Any],
         (msg["role"] as? String) == "assistant" {
        return (.assistantStart, obj)
      }
      return (.ignore, obj)
    case "message_update":
      if let ame = obj["assistantMessageEvent"] as? [String: Any],
         let kind = ame["type"] as? String {
        if kind == "thinking_delta" { return (.chatReasoning, obj) }
        if kind == "text_delta" { return (.chatStream, obj) }
      }
      return (.ignore, obj)
    default:
      return (.ignore, obj)
    }
  }
}

@MainActor
@Observable
public final class HarnessRpcClient {
  public var connected: Bool = false
  public var liveLlmEnabled: Bool = false
  public var busy: Bool = false
  public var sessionId: String = "disconnected"
  public var modelId: String = "deepseek-flash"
  public var provider: String = "deepseek"
  public var apiBase: String = "https://api.deepseek.com"
  public var apiDialect: String = "openai"
  public var apiKeyEnv: String = "DEEPSEEK_API_KEY"
  public var thinkingLevel: String = "high"
  public var activeMode: String = "plan"
  public var permissionPreset: String = "plan"
  public var agentPreset: String = "architect"
  public var allowBash: Bool = true
  public var sandboxMode: String = "auto"
  public var sandboxNetAllow: Bool = false
  public var skillsDir: String = ""
  public var allowWebFetch: Bool = true
  public var invalidEventCount: Int = 0
  public var interruptPhase: String = "armed"
  public var lastError: String = ""
  public var totalCostUsd: Double = 0.0
  public var totalInputTokens: Int = 0
  public var totalOutputTokens: Int = 0
  public var totalCacheReadTokens: Int = 0
  public var cacheHitPct: Int = 0

  /// In-memory tail of the transcript. Older messages live in `store`; use `suffixMessages` or
  /// `forEachMessage` when the whole history matters.
  public private(set) var messages: [ADEChatMessage] = []
  /// Number of transcript messages before `messages.first`.
  public private(set) var hiddenMessageCount: Int = 0
  public var totalMessageCount: Int { hiddenMessageCount + messages.count }
  /// True while the window is not visible; the UI drops its message views.
  public private(set) var isParked: Bool = false
  public var actionCards: [ADEActionCard] = []
  public var plugins: [ADEPluginItem] = [
    ADEPluginItem(id: "files", title: "Workspace Files", slot: "left", core: true, tier: "read", enabled: true, contract: "workspace-files"),
    ADEPluginItem(id: "sessions", title: "Sessions & Worktrees", slot: "left", core: true, tier: "read", enabled: true, contract: "session-panel"),
    ADEPluginItem(id: "plugins", title: "Plugin Manager", slot: "left", core: true, tier: "read", enabled: true, contract: "plugin-manager"),
    ADEPluginItem(id: "chat", title: "Streaming Chat", slot: "center", core: true, tier: "read", enabled: true, contract: "chat-thread"),
    ADEPluginItem(id: "action-cards", title: "Action Cards", slot: "right", core: true, tier: "write", enabled: true, contract: "action-cards"),
    ADEPluginItem(id: "codegraph", title: "CodeGraph Explorer", slot: "right", core: false, tier: "read", enabled: true, contract: "codegraph-view"),
    ADEPluginItem(id: "goal", title: "Goal Round Driver", slot: "right", core: false, tier: "write", enabled: true, contract: "goal-driver"),
    ADEPluginItem(id: "team", title: "Agent Team Lanes", slot: "bottom", core: false, tier: "read", enabled: true, contract: "agent-team"),
    ADEPluginItem(id: "terminal", title: "Terminal Host", slot: "bottom", core: false, tier: "exec", enabled: true, contract: "terminal-host"),
    ADEPluginItem(id: "alien-k8s", title: "alien-k8s Sandbox", slot: "bottom", core: false, tier: "exec", enabled: true, contract: "alien-k8s-sandbox"),
    ADEPluginItem(id: "grailguard", title: "GrailGuard Policy", slot: "modal", core: true, tier: "exec", enabled: true, contract: "grailguard-policy"),
    ADEPluginItem(id: "approval", title: "Approval Guard", slot: "modal", core: true, tier: "exec", enabled: true, contract: "approval-guard"),
  ]
  public var commands: [ADECommandItem] = []
  public var workspaceFiles: [String] = []
  public var toolLog: [String] = [] {
    didSet { if Self.logOverflows(toolLog) { toolLog = Array(toolLog.suffix(Self.logLimit)) } }
  }
  public var terminalLines: [String] = ["$ alien-harness --mode rpc --no-session"] {
    didSet { if Self.logOverflows(terminalLines) { terminalLines = Array(terminalLines.suffix(Self.logLimit)) } }
  }
  public var lanes: [ADELaneStatus] = [
    ADELaneStatus(id: "lead", role: "Coordinator", state: "ready", model: "gemini-2.5-pro"),
    ADELaneStatus(id: "graph", role: "CodeGraph", state: "idle", model: "local-db.graph"),
    ADELaneStatus(id: "guard", role: "Policy Gate", state: "armed", model: "caps-none"),
  ]
  public var goal: ADEGoalProgress = ADEGoalProgress()
  public var pendingApproval: ADEActionCard? = nil
  public var traceEvents: [ADETraceEvent] = []
  public var traceSearch: String = ""
  public var turnCount: Int = 0
  public var reviewDiffText: String = ""
  public var reviewFilesCount: Int = 0
  public var reviewAddedLines: Int = 0
  public var reviewRemovedLines: Int = 0

  private static let parkedKeep = 2
  public static let pageSize = TranscriptStore.pageSize
  @ObservationIgnored private var hotLimit = 60
  @ObservationIgnored private var hotKeep = 30
  private static let logLimit = 500
  @ObservationIgnored private let store: TranscriptStore
  /// Last user prompt before the in-memory tail, so Retry still works on a long turn.
  @ObservationIgnored public private(set) var promptBeforeWindow: String?
  @ObservationIgnored private var toolEventCounter = 0
  private var process: Process?
  private var stdinHandle: FileHandle?
  private var stdoutHandle: FileHandle?
  private var stderrHandle: FileHandle?
  private var stdoutBuffer: String = ""
  private var reqCounter: Int = 0
  private var lastHarnessPath: String?
  private var lastApiKeyOverride: String?
  private var expectingNewAssistantBubble: Bool = false
  public private(set) var workspacePath: String
  public let agulKernel: AgulDesktopKernel

  nonisolated public static let preferredHarnessBinary = "/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness-v0.10.0"
  nonisolated public static let fallbackHarnessBinary = "/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness"

  nonisolated public static func defaultHarnessBinaryPath() -> String {
    if FileManager.default.isExecutableFile(atPath: preferredHarnessBinary) {
      return preferredHarnessBinary
    }
    return fallbackHarnessBinary
  }

  nonisolated public static let localSlashCommands: Set<String> = [
    "/graph", "/map", "/cost", "/fleet", "/recall", "/recall-hybrid", "/note",
    "/branches", "/fork", "/switch", "/diff", "/merge", "/rewind", "/checkpoint",
    "/worktree", "/index", "/fuzzy", "/verify", "/mode", "/budget", "/tree",
    "/todo", "/pair", "/trajectory", "/principles", "/mcp", "/hooks", "/sandbox",
    "/skills", "/help", "/spawn", "/spawn-branch", "/stop", "/reset", "/crash",
    "/msg", "/lock", "/webfetch",
  ]

  public init(
    workspacePath: String = FileManager.default.currentDirectoryPath,
    agulKernel: AgulDesktopKernel? = nil,
    transcriptDirectory: URL? = nil
  ) {
    self.store = TranscriptStore(directory: transcriptDirectory ?? TranscriptStore.defaultDirectory)
    self.workspacePath = workspacePath
    self.agulKernel = agulKernel ?? AgulDesktopKernel(workspacePath: workspacePath)
    self.reloadWorkspaceFiles()
  }

  /// Trim in batches so a chatty stream does not copy the array on every line.
  private static func logOverflows(_ log: [String]) -> Bool { log.count > logLimit + 100 }

  // MARK: - Transcript memory

  private func appendMessage(_ msg: ADEChatMessage) {
    messages.append(msg)
    if isParked {
      // Streaming in the background: keep the finished part on disk.
      if messages.count > Self.parkedKeep + 8 { offload(keeping: Self.parkedKeep) }
    } else if messages.count > hotLimit {
      offload(keeping: hotKeep)
    }
  }

  public func replaceMessages(_ next: [ADEChatMessage]) {
    store.reset()
    hiddenMessageCount = 0
    promptBeforeWindow = nil
    messages = next
    if isParked {
      offload(keeping: Self.parkedKeep)
    } else if next.count > hotLimit {
      offload(keeping: hotKeep)
    }
  }

  /// Bytes of off-screen history: compressed in RAM, on disk, and written since launch.
  public var transcriptUsage: (memory: Int, disk: Int, written: Int) {
    (store.memoryBytes, store.diskBytes, store.writtenBytes)
  }

  public func applyLimits(_ limits: ADEResourceLimits) {
    let shrinks = limits.hotLimit < hotLimit
    hotLimit = limits.hotLimit
    hotKeep = limits.hotKeep
    store.setLimits(warm: limits.warmBytes, disk: limits.diskMB * 1_048_576)
    if shrinks && !isParked && messages.count > hotLimit { offload(keeping: hotKeep) }
  }

  /// Moves compressed history from RAM to disk as far as the disk limit allows.
  public func flushTranscript() { store.flush() }

  /// Moves all but the last `keep` messages to the store. Only the last message is ever mutated,
  /// so everything before it is final. If storing fails, messages stay as they are.
  private func offload(keeping keep: Int) {
    let drop = messages.count - max(1, keep)
    guard drop > 0 else { return }
    let newStart = hiddenMessageCount + drop
    let firstUnsaved = max(0, store.count - hiddenMessageCount)
    if firstUnsaved < drop, !store.append(messages[firstUnsaved..<drop]) { return }
    if let p = messages[..<drop].last(where: { $0.role == "user" }) { promptBeforeWindow = p.content }
    // A fresh array, so the old storage is released.
    messages = Array(messages[drop...])
    hiddenMessageCount = newStart
  }

  /// Pages older messages back in from disk.
  public func loadEarlierMessages(count: Int = HarnessRpcClient.pageSize) {
    let lo = max(0, hiddenMessageCount - count)
    guard lo < hiddenMessageCount else { return }
    guard let page = store.read(lo..<hiddenMessageCount) else {
      lastError = "Could not read earlier messages from the transcript cache."
      return
    }
    messages = page + messages
    hiddenMessageCount = lo
    promptBeforeWindow = nil
    if lo > 0, let before = store.read(max(0, lo - Self.pageSize)..<lo) {
      promptBeforeWindow = before.last(where: { $0.role == "user" })?.content
    }
  }

  /// Last `n` messages, reading from disk when they are not in memory.
  public func suffixMessages(_ n: Int) -> [ADEChatMessage] {
    let missing = min(hiddenMessageCount, max(0, n - messages.count))
    guard missing > 0, let older = store.read((hiddenMessageCount - missing)..<hiddenMessageCount) else {
      return Array(messages.suffix(max(0, n)))
    }
    return older + messages
  }

  /// Visits the whole transcript in order, one page in memory at a time. False if a page is unreadable.
  public func forEachMessage(_ body: (ADEChatMessage) -> Void) -> Bool {
    var i = 0
    while i < hiddenMessageCount {
      let end = min(hiddenMessageCount, i + Self.pageSize)
      guard let page = store.read(i..<end) else { return false }
      page.forEach(body)
      i = end
    }
    messages.forEach(body)
    return true
  }

  /// App is quitting: delete the on-disk transcript.
  public func discardTranscriptCache() {
    store.discard()
    hiddenMessageCount = 0
  }

  /// Window hidden: keep only the newest messages in memory.
  public func park() {
    guard !isParked else { return }
    isParked = true
    offload(keeping: Self.parkedKeep)
  }

  /// Window visible again: load the recent tail back.
  public func unpark() {
    guard isParked else { return }
    if messages.count < hotKeep { loadEarlierMessages(count: hotKeep - messages.count) }
    isParked = false
  }

  /// Window visible but unused, or the system is low on memory: drop pages the user scrolled back to.
  public func trimToRecent() {
    if !isParked { offload(keeping: hotKeep) }
  }

  public func reloadWorkspaceFiles() {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(atPath: workspacePath) else { return }
    self.workspaceFiles = items.filter { !$0.hasPrefix(".") }.sorted()
  }

  private static func isWritableMode(_ mode: String) -> Bool {
    mode == "act" || mode == "architect"
  }

  private static func effectiveKey(provider: String, apiKeyEnv: String, override: String?) -> String {
    if let ov = override?.trimmingCharacters(in: .whitespacesAndNewlines), !ov.isEmpty {
      return ov
    }
    if !apiKeyEnv.isEmpty,
       let envVal = ProcessInfo.processInfo.environment[apiKeyEnv]?.trimmingCharacters(in: .whitespacesAndNewlines),
       !envVal.isEmpty {
      return envVal
    }
    if provider == "ollama" {
      return "ollama-local"
    }
    return ""
  }

  /// Read-only MCP address given to the agent at connect. nil: no extra tools.
  @ObservationIgnored var agentMcpUrl: (() -> String?)?

  public func connect(
    harnessPath: String,
    provider: String? = nil,
    model: String? = nil,
    apiBase: String? = nil,
    apiDialect: String? = nil,
    apiKeyEnv: String? = nil,
    apiKeyOverride: String? = nil,
    mode: String? = nil,
    allowBash: Bool? = nil,
    sandboxMode: String? = nil,
    sandboxNetAllow: Bool? = nil,
    skillsDir: String? = nil,
    allowWebFetch: Bool? = nil
  ) {
    disconnect()
    guard FileManager.default.isExecutableFile(atPath: harnessPath) else {
      lastError = "Harness binary not executable at \(harnessPath)"
      return
    }
    let effProvider = provider ?? self.provider
    let effModel = model ?? self.modelId
    let effBase = apiBase ?? self.apiBase
    let effDialect = apiDialect ?? self.apiDialect
    let effEnv = apiKeyEnv ?? self.apiKeyEnv
    let effMode = mode ?? self.activeMode
    let effAllowBash = allowBash ?? self.allowBash
    let effSandboxMode = sandboxMode ?? self.sandboxMode
    let effSandboxNet = sandboxNetAllow ?? self.sandboxNetAllow
    let effSkillsDir = skillsDir ?? self.skillsDir
    let effWebFetch = allowWebFetch ?? self.allowWebFetch
    let resolvedKey = Self.effectiveKey(provider: effProvider, apiKeyEnv: effEnv, override: apiKeyOverride)
    let plan = agulKernel.planConnect(
      provider: effProvider,
      model: effModel,
      apiBase: effBase,
      apiDialect: effDialect,
      apiKeyEnv: effEnv,
      hasKey: !resolvedKey.isEmpty,
      mode: effMode,
      workspace: workspacePath,
      allowBash: effAllowBash,
      sandboxMode: effSandboxMode,
      sandboxNetAllow: effSandboxNet,
      skillsDir: effSkillsDir,
      allowWebFetch: effWebFetch
    )
    let enableLive = plan.liveLlmEnabled

    self.provider = effProvider
    self.modelId = effModel
    self.apiBase = effBase
    self.apiDialect = effDialect
    self.apiKeyEnv = effEnv
    self.activeMode = effMode
    self.allowBash = effAllowBash
    self.sandboxMode = effSandboxMode
    self.sandboxNetAllow = effSandboxNet
    self.skillsDir = effSkillsDir
    self.allowWebFetch = effWebFetch
    self.lastHarnessPath = harnessPath
    self.lastApiKeyOverride = resolvedKey.isEmpty ? nil : resolvedKey
    self.liveLlmEnabled = enableLive

    var args = plan.args
    if let url = agentMcpUrl?() {
      // The harness skips a server it cannot reach, so keep that wait short.
      args += ["--mcp-http", "ade=\(url)", "--mcp-timeout-ms", "3000"]
    }

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: harnessPath)
    let dev = ADEDevTools.harnessAttachment(plan: plan.args, workspace: workspacePath)
    proc.arguments = args + dev.args
    var env = ProcessInfo.processInfo.environment.merging(dev.env) { _, new in new }
    if enableLive && !effEnv.isEmpty {
      env[effEnv] = resolvedKey
    }
    proc.environment = env

    let inPipe = Pipe()
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardInput = inPipe
    proc.standardOutput = outPipe
    proc.standardError = errPipe

    outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let chunk = handle.availableData
      if chunk.isEmpty {
        handle.readabilityHandler = nil
        return
      }
      if let text = String(data: chunk, encoding: .utf8) {
        Task { @MainActor in
          self?.ingestStdout(text)
        }
      }
    }

    errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let chunk = handle.availableData
      if chunk.isEmpty {
        handle.readabilityHandler = nil
        return
      }
      if let text = String(data: chunk, encoding: .utf8) {
        let masked = ADESecretMasker.mask(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !masked.isEmpty else { return }
        Task { @MainActor in
          guard let self = self, self.process === proc else { return }
          for line in masked.split(whereSeparator: \.isNewline) {
            let trimmed = String(line).trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
              self.terminalLines.append("[rpc:stderr] \(trimmed)")
              self.lastError = trimmed
            }
          }
        }
      }
    }

    proc.terminationHandler = { [weak self] terminated in
      Task { @MainActor in
        guard let self = self, self.process === terminated else { return }
        self.stdoutHandle?.readabilityHandler = nil
        self.stderrHandle?.readabilityHandler = nil
        self.stdoutHandle = nil
        self.stderrHandle = nil
        self.process = nil
        self.stdinHandle = nil
        self.connected = false
        self.busy = false
        self.terminalLines.append("[rpc] exited status=\(terminated.terminationStatus)")
      }
    }

    do {
      try proc.run()
      self.process = proc
      self.stdinHandle = inPipe.fileHandleForWriting
      self.stdoutHandle = outPipe.fileHandleForReading
      self.stderrHandle = errPipe.fileHandleForReading
      self.connected = true
      self.lastError = ""
      let modeTag = enableLive ? "live-llm" : "local-only"
      self.terminalLines.append("[rpc] connected pid=\(proc.processIdentifier) model=\(effProvider)/\(effModel) mode=\(effMode) (\(modeTag))")
      self.sendCommand(type: "get_state")
      self.sendCommand(type: "get_commands")
    } catch {
      self.lastError = "Failed to launch harness: \(error.localizedDescription)"
      self.connected = false
      self.liveLlmEnabled = false
    }
  }

  public func switchModel(
    provider: String,
    model: String,
    apiBase: String,
    apiDialect: String,
    apiKeyEnv: String,
    apiKeyOverride: String?
  ) {
    let resolvedKey = Self.effectiveKey(provider: provider, apiKeyEnv: apiKeyEnv, override: apiKeyOverride)
    let wouldEnableLive = !resolvedKey.isEmpty
    let needsReconnect =
      apiBase != self.apiBase
      || apiDialect != self.apiDialect
      || apiKeyEnv != self.apiKeyEnv
      || wouldEnableLive != self.liveLlmEnabled
      || (wouldEnableLive && resolvedKey != (self.lastApiKeyOverride ?? ""))

    if needsReconnect, let h = lastHarnessPath {
      connect(
        harnessPath: h,
        provider: provider,
        model: model,
        apiBase: apiBase,
        apiDialect: apiDialect,
        apiKeyEnv: apiKeyEnv,
        apiKeyOverride: resolvedKey.isEmpty ? nil : resolvedKey,
        mode: self.activeMode
      )
      return
    }

    self.provider = provider
    self.modelId = model
    self.apiBase = apiBase
    self.apiDialect = apiDialect
    self.apiKeyEnv = apiKeyEnv
    if connected {
      sendCommand(type: "set_model", extra: ["provider": provider, "modelId": model])
    }
  }

  public func applyPolicyAndReconnect(
    allowBash: Bool,
    sandboxMode: String,
    sandboxNetAllow: Bool,
    skillsDir: String,
    allowWebFetch: Bool,
    apiKeyOverride: String? = nil
  ) {
    let changed =
      allowBash != self.allowBash
      || sandboxMode != self.sandboxMode
      || sandboxNetAllow != self.sandboxNetAllow
      || skillsDir != self.skillsDir
      || allowWebFetch != self.allowWebFetch
    self.allowBash = allowBash
    self.sandboxMode = sandboxMode
    self.sandboxNetAllow = sandboxNetAllow
    self.skillsDir = skillsDir
    self.allowWebFetch = allowWebFetch
    if changed, let h = lastHarnessPath {
      connect(
        harnessPath: h,
        provider: self.provider,
        model: self.modelId,
        apiBase: self.apiBase,
        apiDialect: self.apiDialect,
        apiKeyEnv: self.apiKeyEnv,
        apiKeyOverride: apiKeyOverride ?? self.lastApiKeyOverride,
        mode: self.activeMode,
        allowBash: allowBash,
        sandboxMode: sandboxMode,
        sandboxNetAllow: sandboxNetAllow,
        skillsDir: skillsDir,
        allowWebFetch: allowWebFetch
      )
    }
  }

  public func applyModeChange(_ newMode: String, apiKeyOverride: String?) {
    let prevWritable = Self.isWritableMode(self.activeMode)
    let nextWritable = Self.isWritableMode(newMode)
    self.activeMode = newMode
    if prevWritable != nextWritable, let h = lastHarnessPath {
      connect(
        harnessPath: h,
        provider: self.provider,
        model: self.modelId,
        apiBase: self.apiBase,
        apiDialect: self.apiDialect,
        apiKeyEnv: self.apiKeyEnv,
        apiKeyOverride: apiKeyOverride,
        mode: newMode
      )
    }
  }

  public func switchWorkspace(_ newPath: String, mode: String? = nil, apiKeyOverride: String? = nil) -> Bool {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: newPath, isDirectory: &isDir), isDir.boolValue else {
      lastError = "Workspace directory does not exist: \(newPath)"
      return false
    }
    let resolved = URL(fileURLWithPath: newPath).standardizedFileURL.path
    self.workspacePath = resolved
    self.reloadWorkspaceFiles()
    let effMode = mode ?? self.activeMode
    self.activeMode = effMode
    let effKey = (apiKeyOverride?.isEmpty == false) ? apiKeyOverride : self.lastApiKeyOverride
    if let h = lastHarnessPath {
      connect(
        harnessPath: h,
        provider: self.provider,
        model: self.modelId,
        apiBase: self.apiBase,
        apiDialect: self.apiDialect,
        apiKeyEnv: self.apiKeyEnv,
        apiKeyOverride: effKey,
        mode: effMode
      )
    }
    self.terminalLines.append("[workspace] switched -> \(resolved) (mode=\(effMode), live=\(liveLlmEnabled))")
    appendMessage(
      ADEChatMessage(
        role: "system",
        content: "Switched workspace to `\(resolved)` (mode: \(effMode), \(liveLlmEnabled ? "Live LLM" : "Local Only"))."
      )
    )
    return true
  }

  public func disconnect() {
    let oldProc = process
    let oldIn = stdinHandle
    stdoutHandle?.readabilityHandler = nil
    stderrHandle?.readabilityHandler = nil
    stdoutHandle = nil
    stderrHandle = nil
    process = nil
    stdinHandle = nil
    connected = false
    busy = false
    try? oldIn?.close()
    if let proc = oldProc, proc.isRunning {
      proc.terminate()
    }
  }

  public func handleEscapeKey(paneId: String = "chat", nowMs: Int? = nil) -> AgulInterruptState {
    let st = agulKernel.interruptEsc(paneId: paneId, nowMs: nowMs)
    interruptPhase = st.phase
    if st.phase == "halted" {
      busy = false
      terminalLines.append("[interrupt] HALTED by double-Esc on pane=\(paneId) frame=\(st.haltFrame)")
      messages.append(ADEChatMessage(role: "system", content: "Hard stop latched (double-Esc on `\(paneId)`). Action dispatch is blocked until explicitly reset."))
    }
    return st
  }

  public func haltExecution(paneId: String = "chat", reason: String = "explicit-halt") -> AgulInterruptState {
    let st = agulKernel.interruptHalt(paneId: paneId, reason: reason)
    interruptPhase = st.phase
    busy = false
    terminalLines.append("[interrupt] HALTED reason=\(st.lastReason) pane=\(paneId) frame=\(st.haltFrame)")
    messages.append(ADEChatMessage(role: "system", content: "Hard stop latched (`\(st.lastReason)` on `\(paneId)`). Action dispatch is blocked until explicitly reset."))
    return st
  }

  public func resetInterrupt(confirmedSafe: Bool) -> AgulInterruptState {
    let st = agulKernel.interruptReset(confirmedSafe: confirmedSafe)
    interruptPhase = st.phase
    if st.phase == "armed" {
      terminalLines.append("[interrupt] reset confirmed; guard armed")
    }
    return st
  }

  public func sendCommand(type: String, extra: [String: Any] = [:]) {
    if type == "prompt" || type == "compact" {
      let check = agulKernel.interruptCheck(paneId: "chat", plannerState: busy ? "executing" : "idle")
      interruptPhase = check.state.phase
      if !check.allowed {
        lastError = "Dispatch blocked by interrupt guard (\(check.state.lastReason))"
        terminalLines.append("[interrupt] blocked command=\(type) phase=\(check.state.phase) blocked=\(check.state.blockedCount)")
        return
      }
    }
    reqCounter += 1
    var payload: [String: Any] = ["id": String(reqCounter), "type": type]
    for (k, v) in extra { payload[k] = v }
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          var line = String(data: data, encoding: .utf8) else { return }
    line.append("\n")
    guard let out = stdinHandle, let bytes = line.data(using: .utf8) else { return }
    do {
      try out.write(contentsOf: bytes)
    } catch {
      lastError = "RPC write failed: \(error.localizedDescription)"
    }
  }

  public func sendPrompt(_ text: String) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    let check = agulKernel.interruptCheck(paneId: "chat", plannerState: busy ? "executing" : "idle")
    interruptPhase = check.state.phase
    if !check.allowed {
      lastError = "Dispatch blocked by interrupt guard (\(check.state.lastReason))"
      messages.append(ADEChatMessage(
        role: "system",
        content: "Dispatch blocked: interrupt guard is halted (\(check.state.lastReason)). Confirm safe and reset before sending new actions."
      ))
      terminalLines.append("[interrupt] blocked prompt phase=\(check.state.phase) blocked=\(check.state.blockedCount)")
      return
    }
    let masked = agulKernel.maskSecrets(trimmed)
    appendMessage(ADEChatMessage(role: "user", content: masked))
    turnCount += 1
    appendTrace(lane: "Input", badge: "USER", label: "prompt", detail: String(masked.prefix(120)))
    expectingNewAssistantBubble = true

    let nextRound = (goal.status == "running") ? min(goal.maxRounds, goal.round + 1) : 1
    let route = agulKernel.routePrompt(
      prompt: trimmed,
      liveLlmEnabled: liveLlmEnabled,
      workspace: workspacePath,
      goalRound: nextRound,
      goalMaxRounds: goal.maxRounds
    )

    switch route.action {
    case "empty":
      return
    case "cmd-compact":
      sendCommand(type: "compact")
    case "goal-usage":
      appendMessage(ADEChatMessage(
        role: "assistant",
        content: "Usage: /goal <objective> — example: /goal Audit cache hit across 10 turns"
      ))
    case "send-live-goal":
      let isContinuation = (goal.status == "running" && goal.objective == route.objective)
      goal.goalId = isContinuation ? goal.goalId : "goal-\(Int(Date().timeIntervalSince1970) % 10000)"
      goal.objective = route.objective
      goal.round = isContinuation ? min(goal.maxRounds, goal.round + 1) : 1
      goal.checksPassed = isContinuation ? goal.checksPassed : 0
      goal.checksRequired = 4
      goal.status = "running"
      if !connected {
        appendMessage(ADEChatMessage(
          role: "assistant",
          content: "[offline preview] Connect alien-harness --mode rpc to run live /goal turns."
        ))
        return
      }
      sendCommand(type: "prompt", extra: ["message": route.message])
    case "send-local-slash":
      if connected {
        sendCommand(type: "prompt", extra: ["message": route.message])
      } else {
        appendMessage(ADEChatMessage(role: "assistant", content: "[offline preview] Connect alien-harness --mode rpc to run \(route.message)."))
      }
    case "send-live-prompt":
      if !connected {
        appendMessage(ADEChatMessage(role: "assistant", content: "[offline preview] Connect alien-harness --mode rpc to run live prompts."))
      } else {
        sendCommand(type: "prompt", extra: ["message": route.message])
      }
    default:
      if !route.objective.isEmpty {
        goal.goalId = "goal-\(Int(Date().timeIntervalSince1970) % 10000)"
        goal.objective = route.objective
        goal.round = 1
        goal.checksPassed = 0
        goal.checksRequired = 4
        goal.status = "awaiting-key"
      }
      if !connected {
        appendMessage(ADEChatMessage(role: "assistant", content: "[offline preview] Connect alien-harness --mode rpc to run live prompts."))
      } else {
        appendMessage(ADEChatMessage(role: "assistant", content: missingApiKeyMessage()))
      }
    }
  }

  private func missingApiKeyMessage() -> String {
    "Live LLM is paused because \(apiKeyEnv) is not configured for \(provider)/\(modelId).\n\nClick \"Configure \(apiKeyEnv)\" in the banner above (or open Providers & Models) to enter your key. Keys are saved locally at ~/.config/alien-harness-desktop/secrets.json with chmod 0600.\n\nLocal commands still work offline: /graph audit, /map, /fleet, /cost, /recall <terms>."
  }

  public func togglePlugin(id: String) {
    guard let idx = plugins.firstIndex(where: { $0.id == id }) else { return }
    if plugins[idx].enabled && plugins[idx].core { return }
    plugins[idx].enabled.toggle()
  }

  public func decideCard(id: String, approve: Bool, optionIndex: Int = 0) {
    guard let idx = actionCards.firstIndex(where: { $0.id == id }) else { return }
    guard actionCards[idx].status == "pending" else { return }
    actionCards[idx].status = approve ? "approved" : "denied"
    actionCards[idx].selectedOption = approve ? optionIndex : -1
    if pendingApproval?.id == id { pendingApproval = nil }
    toolLog.append("[card] \(id) -> \(actionCards[idx].status)")
  }

  public func appendTrace(lane: String, badge: String, label: String, detail: String) {
    traceEvents.append(ADETraceEvent(
      lane: lane,
      badge: badge,
      label: label,
      detail: ADESecretMasker.mask(detail),
      turnIndex: max(1, turnCount),
      timestamp: Date()
    ))
    if traceEvents.count > 200 {
      traceEvents.removeFirst(traceEvents.count - 200)
    }
  }

  public func refreshWorkspaceDiff() {
    let ws = self.workspacePath
    Task.detached(priority: .utility) { [weak self] in
      let proc = Process()
      proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
      proc.arguments = ["-C", ws, "diff", "--no-color"]
      let outPipe = Pipe()
      proc.standardOutput = outPipe
      proc.standardError = Pipe()
      var rawDiff = ""
      if (try? proc.run()) != nil {
        let data = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
        proc.waitUntilExit()
        rawDiff = String(decoding: data, as: UTF8.self)
      }
      let safeDiff = ADESecretMasker.mask(String(rawDiff.prefix(24_000)))
      await MainActor.run {
        guard let self = self else { return }
        let stats = self.agulKernel.diffStats(diffText: safeDiff)
        self.reviewDiffText = safeDiff
        self.reviewFilesCount = stats.files
        self.reviewAddedLines = stats.added
        self.reviewRemovedLines = stats.removed
      }
    }
  }

  public func ingestStdout(_ chunk: String) {
    stdoutBuffer.append(chunk)
    while let nl = stdoutBuffer.firstIndex(of: "\n") {
      let line = String(stdoutBuffer[..<nl])
      stdoutBuffer = String(stdoutBuffer[stdoutBuffer.index(after: nl)...])
      handleLine(line)
    }
  }

  public func handleLine(_ line: String) {
    let (route, obj) = ADERpcParser.classify(line)
    switch route {
    case .invalid:
      invalidEventCount += 1
      terminalLines.append("[rpc:invalid] malformed JSONL rejected (fail-closed)")
    case .ignore:
      break
    case .statusBusy:
      busy = true
    case .statusIdle:
      busy = false
    case .assistantStart:
      expectingNewAssistantBubble = true
    case .chatMessageEnd:
      busy = false
      if (obj?["type"] as? String) == "turn_end",
         let msg = obj?["message"] as? [String: Any],
         let usage = msg["usage"] as? [String: Any] {
        let inTok = Self.intValue(usage["input"])
        let outTok = Self.intValue(usage["output"])
        let cacheR = Self.intValue(usage["cacheRead"])
        let costObj = usage["cost"] as? [String: Any]
        let turnCost = Self.doubleValue(costObj?["total"])
        totalInputTokens += inTok
        totalOutputTokens += outTok
        totalCacheReadTokens += cacheR
        totalCostUsd += turnCost
        let turnCache = agulKernel.computeCacheHitPct(inputTokens: inTok, cacheReadTokens: cacheR)
        cacheHitPct = agulKernel.computeCacheHitPct(inputTokens: totalInputTokens, cacheReadTokens: totalCacheReadTokens)
        if let lastIdx = messages.indices.last, messages[lastIdx].role == "assistant" {
          messages[lastIdx].isStreaming = false
          messages[lastIdx].turnCostUsd = turnCost
          messages[lastIdx].turnCachePct = turnCache
          if messages[lastIdx].modelLabel.isEmpty {
            messages[lastIdx].modelLabel = "\(provider)/\(modelId)"
          }
        }
        if goal.status == "running" {
          goal.checksPassed = min(goal.checksRequired, goal.checksPassed + 1)
          goal.spentMicroUsd = Int((totalCostUsd * 1_000_000.0).rounded())
        }
        appendTrace(lane: "Model", badge: "ASST", label: "turn_end", detail: "in=\(inTok) out=\(outTok) cache=\(turnCache)%")
        refreshWorkspaceDiff()
      } else if let lastIdx = messages.indices.last, messages[lastIdx].role == "assistant" {
        messages[lastIdx].isStreaming = false
      }
    case .chatStream:
      if let ame = obj?["assistantMessageEvent"] as? [String: Any],
         let delta = ame["delta"] as? String {
        let masked = ADESecretMasker.mask(delta)
        if !expectingNewAssistantBubble && messages.last?.role == "assistant" {
          messages[messages.count - 1].content.append(masked)
          messages[messages.count - 1].isStreaming = true
        } else {
          expectingNewAssistantBubble = false
          appendMessage(ADEChatMessage(role: "assistant", content: masked, modelLabel: "\(provider)/\(modelId)", isStreaming: true))
        }
      }
    case .chatReasoning:
      if let ame = obj?["assistantMessageEvent"] as? [String: Any],
         let delta = ame["delta"] as? String {
        let masked = ADESecretMasker.mask(delta)
        if !expectingNewAssistantBubble && messages.last?.role == "assistant" {
          messages[messages.count - 1].reasoning.append(masked)
          messages[messages.count - 1].isStreaming = true
        } else {
          expectingNewAssistantBubble = false
          appendMessage(ADEChatMessage(role: "assistant", content: "", reasoning: masked, modelLabel: "\(provider)/\(modelId)", isStreaming: true))
        }
      }
    case .toolActivity:
      let tn = (obj?["toolName"] as? String) ?? "tool"
      let ev = (obj?["type"] as? String) ?? "tool"
      let cid = (obj?["toolCallId"] as? String) ?? "\(tn)-\(toolEventCounter)"
      toolEventCounter += 1
      toolLog.append("[\(ev)] \(tn)")
      if ev == "tool_execution_start" {
        var argsSummary = ""
        if let argsObj = obj?["args"] as? [String: Any],
           let d = try? JSONSerialization.data(withJSONObject: argsObj, options: [.sortedKeys, .withoutEscapingSlashes]),
           let s = String(data: d, encoding: .utf8) {
          argsSummary = ADESecretMasker.mask(s.count > 140 ? String(s.prefix(140)) + "..." : s)
        }
        appendTrace(lane: "Tools", badge: "TOOL", label: tn, detail: argsSummary)
        let step = ADEToolCallStep(id: cid, name: tn, argsSummary: argsSummary, status: "running", output: "")
        if !expectingNewAssistantBubble && messages.last?.role == "assistant" {
          messages[messages.count - 1].toolCalls.append(step)
          messages[messages.count - 1].isStreaming = true
        } else {
          expectingNewAssistantBubble = false
          appendMessage(ADEChatMessage(role: "assistant", content: "", toolCalls: [step], modelLabel: "\(provider)/\(modelId)", isStreaming: true))
        }
      } else if ev == "tool_execution_end", let lastIdx = messages.indices.last, messages[lastIdx].role == "assistant" {
        let isErr = (obj?["isError"] as? Bool) ?? false
        var outText = ""
        if let resObj = obj?["result"] as? [String: Any],
           let contentArr = resObj["content"] as? [[String: Any]],
           let firstText = contentArr.compactMap({ $0["text"] as? String }).first {
          outText = ADESecretMasker.mask(firstText.count > 2000 ? String(firstText.prefix(2000)) + "\n..." : firstText)
        }
        if let tIdx = messages[lastIdx].toolCalls.firstIndex(where: { $0.id == cid }) {
          messages[lastIdx].toolCalls[tIdx].status = isErr ? "error" : "ok"
          messages[lastIdx].toolCalls[tIdx].output = outText
        } else if let tIdx = messages[lastIdx].toolCalls.lastIndex(where: { $0.name == tn && $0.status == "running" }) {
          messages[lastIdx].toolCalls[tIdx].status = isErr ? "error" : "ok"
          messages[lastIdx].toolCalls[tIdx].output = outText
        }
      }
    case .approvalModal:
      let cid = (obj?["id"] as? String) ?? UUID().uuidString
      let tool = (obj?["toolName"] as? String) ?? "exec"
      let summary = ADESecretMasker.mask((obj?["summary"] as? String) ?? "Tool execution requires approval")
      let card = ADEActionCard(id: cid, title: summary, tool: tool, risk: "high", status: "pending", selectedOption: -1, options: ["Approve", "Deny"])
      actionCards.insert(card, at: 0)
      pendingApproval = card
    case .response:
      handleResponse(obj ?? [:])
    }
  }

  private static func intValue(_ any: Any?) -> Int {
    if let i = any as? Int { return i }
    if let n = any as? NSNumber { return n.intValue }
    return 0
  }

  private static func doubleValue(_ any: Any?) -> Double {
    if let d = any as? Double { return d }
    if let n = any as? NSNumber { return n.doubleValue }
    return 0.0
  }

  private func handleResponse(_ obj: [String: Any]) {
    let cmd = (obj["command"] as? String) ?? ""
    if let ok = obj["success"] as? Bool, !ok {
      let err = ADESecretMasker.mask((obj["error"] as? String) ?? "RPC command failed")
      self.lastError = err
      self.busy = false
      terminalLines.append("[rpc:error] \(cmd): \(err)")
      return
    }
    guard let data = obj["data"] as? [String: Any] else { return }
    if cmd == "get_state" {
      if let sid = data["sessionId"] as? String { self.sessionId = sid }
      if let th = data["thinkingLevel"] as? String { self.thinkingLevel = th }
      if let m = data["model"] as? [String: Any] {
        self.modelId = (m["id"] as? String) ?? self.modelId
        self.provider = (m["provider"] as? String) ?? self.provider
      }
      terminalLines.append("[rpc:state] session=\(sessionId) model=\(provider)/\(modelId)")
    } else if cmd == "get_commands" {
      if let arr = data["commands"] as? [[String: Any]] {
        self.commands = arr.compactMap { item in
          guard let name = item["name"] as? String else { return nil }
          return ADECommandItem(
            name: "/\(name)",
            description: (item["description"] as? String) ?? "",
            source: (item["source"] as? String) ?? "extension"
          )
        }
        terminalLines.append("[rpc:commands] loaded \(commands.count) commands")
      }
    }
  }
}
