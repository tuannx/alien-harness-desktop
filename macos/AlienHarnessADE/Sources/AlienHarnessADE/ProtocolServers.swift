import Foundation
import Network
import Observation

public struct ProtocolHandleOutput: Sendable {
  public let responses: [String]
  public let summary: String
}

public struct ADEProtocolRuntimeConfig: Sendable {
  public let provider: String
  public let model: String
  public let apiBase: String
  public let apiDialect: String
  public let apiKeyEnv: String
  public let apiKey: String

  public init(
    provider: String,
    model: String,
    apiBase: String = "https://api.deepseek.com",
    apiDialect: String = "openai",
    apiKeyEnv: String = "DEEPSEEK_API_KEY",
    apiKey: String = ""
  ) {
    self.provider = provider
    self.model = model
    self.apiBase = apiBase
    self.apiDialect = apiDialect
    self.apiKeyEnv = apiKeyEnv
    self.apiKey = apiKey
  }
}

public struct ADELiveControlBridge: Sendable {
  public let switchWorkspace: @Sendable (String, String?) -> (ok: Bool, workspace: String, mode: String, liveLlm: Bool, message: String)
  public let sendLiveChat: @Sendable (String, Bool, Double) -> (ok: Bool, reply: String, busy: Bool, liveLlm: Bool, costUsd: Double, cacheHitPct: Int)
  public let getLiveChat: @Sendable (Int) -> String
  public let openSessionInUi: @Sendable (ImportedSession, [ImportedChatMessage]) -> Bool

  public init(
    switchWorkspace: @escaping @Sendable (String, String?) -> (ok: Bool, workspace: String, mode: String, liveLlm: Bool, message: String),
    sendLiveChat: @escaping @Sendable (String, Bool, Double) -> (ok: Bool, reply: String, busy: Bool, liveLlm: Bool, costUsd: Double, cacheHitPct: Int),
    getLiveChat: @escaping @Sendable (Int) -> String,
    openSessionInUi: @escaping @Sendable (ImportedSession, [ImportedChatMessage]) -> Bool
  ) {
    self.switchWorkspace = switchWorkspace
    self.sendLiveChat = sendLiveChat
    self.getLiveChat = getLiveChat
    self.openSessionInUi = openSessionInUi
  }
}

public struct ADEReviewBridge: Sendable {
  public let getDiff: @Sendable () -> String
  public let getTrajectory: @Sendable (Int) -> String

  public init(
    getDiff: @escaping @Sendable () -> String,
    getTrajectory: @escaping @Sendable (Int) -> String
  ) {
    self.getDiff = getDiff
    self.getTrajectory = getTrajectory
  }
}

public final class DualProtocolRouter: @unchecked Sendable {
  public let harnessPath: String
  private var _workspacePath: String
  public var workspacePath: String {
    lock.lock()
    let v = _workspacePath
    lock.unlock()
    return v
  }
  private let lock = NSLock()
  private var acpSessions: [String: (cwd: String, mode: String, model: String, cancelled: Bool)] = [:]
  private var shadowCheckpoints: [AgulCheckpointRecord] = []
  private let catalogProviders: [CatalogProvider]
  private let defaultProvider: String
  private let defaultModel: String
  private let runtimeConfigProvider: @Sendable () -> ADEProtocolRuntimeConfig
  private let sessionSnapshotProvider: @Sendable () -> [ImportedSession]
  private let liveBridge: ADELiveControlBridge?
  private let governanceBridge: ADEGovernanceBridge?
  private let scheduleBridge: ADEScheduleBridge?
  private let reviewBridge: ADEReviewBridge?
  private let vitalsProvider: (@Sendable (Int) -> String)?
  public let agulKernel: AgulDesktopKernel
  private let devTools: ADEDevTools

  public init(
    harnessPath: String,
    workspacePath: String,
    catalogProviders: [CatalogProvider] = [],
    defaultProvider: String = "deepseek",
    defaultModel: String = "deepseek-flash",
    agulKernel: AgulDesktopKernel? = nil,
    runtimeConfigProvider: (@Sendable () -> ADEProtocolRuntimeConfig)? = nil,
    sessionSnapshotProvider: @escaping @Sendable () -> [ImportedSession] = { [] },
    liveBridge: ADELiveControlBridge? = nil,
    governanceBridge: ADEGovernanceBridge? = nil,
    scheduleBridge: ADEScheduleBridge? = nil,
    reviewBridge: ADEReviewBridge? = nil,
    vitalsProvider: (@Sendable (Int) -> String)? = nil
  ) {
    self.harnessPath = harnessPath
    self._workspacePath = workspacePath
    self.catalogProviders = catalogProviders
    self.defaultProvider = defaultProvider
    self.defaultModel = defaultModel
    let kernel = agulKernel ?? AgulDesktopKernel(workspacePath: workspacePath)
    self.agulKernel = kernel
    self.devTools = ADEDevTools(kernel: kernel)
    self.liveBridge = liveBridge
    self.governanceBridge = governanceBridge
    self.scheduleBridge = scheduleBridge
    self.reviewBridge = reviewBridge
    self.vitalsProvider = vitalsProvider
    self.runtimeConfigProvider = runtimeConfigProvider ?? {
      let envVar = defaultProvider == "deepseek" ? "DEEPSEEK_API_KEY" : "\(defaultProvider.uppercased())_API_KEY"
      return ADEProtocolRuntimeConfig(
        provider: defaultProvider,
        model: defaultModel,
        apiBase: defaultProvider == "deepseek" ? "https://api.deepseek.com" : "",
        apiDialect: defaultProvider == "anthropic" ? "anthropic" : (defaultProvider == "google" ? "google" : "openai"),
        apiKeyEnv: envVar,
        apiKey: ProcessInfo.processInfo.environment[envVar] ?? ""
      )
    }
    self.sessionSnapshotProvider = sessionSnapshotProvider
  }

  private func jsonString(_ obj: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]),
          let s = String(data: data, encoding: .utf8) else {
      return "{}"
    }
    return s
  }

  private func rpcResult(id: Any?, result: Any) -> String {
    var payload: [String: Any] = ["jsonrpc": "2.0", "result": result]
    payload["id"] = id ?? NSNull()
    return jsonString(payload)
  }

  private func rpcError(id: Any?, code: Int, message: String, data: Any? = nil) -> String {
    var errObj: [String: Any] = ["code": code, "message": message]
    if let data = data {
      errObj["data"] = data
    }
    var payload: [String: Any] = [
      "jsonrpc": "2.0",
      "error": errObj,
    ]
    payload["id"] = id ?? NSNull()
    return jsonString(payload)
  }

  private func remediationPayload(code: String, detail: String) -> [String: Any] {
    let rem = agulKernel.dxRemediation(code: code, detail: detail)
    return [
      "ok": false,
      "code": rem.code,
      "cause": rem.cause,
      "next_action": rem.nextAction,
      "retryable": rem.retryable,
    ]
  }

  private func remediationJson(code: String, detail: String) -> String {
    jsonString(remediationPayload(code: code, detail: detail))
  }

  public func resolvedExecutablePath() -> String {
    if let bundleExe = Bundle.main.executablePath, FileManager.default.isExecutableFile(atPath: bundleExe) {
      return bundleExe
    }
    let arg0 = CommandLine.arguments.first ?? "AlienHarnessADE"
    if arg0.hasPrefix("/") {
      return URL(fileURLWithPath: arg0).standardizedFileURL.path
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(arg0).standardizedFileURL.path
  }

  public func exportAdeConfig(ade: String, binPath: String? = nil, workspace: String? = nil) -> (text: String, ok: Bool) {
    let target = ade.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let effTarget = target.isEmpty ? "all" : target
    let effBin = (binPath?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? resolvedExecutablePath()
    let effWs = (workspace?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? workspacePath
    if !agulKernel.dxSecretFree(effBin) || !agulKernel.dxSecretFree(effWs) {
      return (remediationJson(code: "secret_rejected", detail: "config input contains secret pattern"), false)
    }
    if effTarget == "all" {
      let guide = agulKernel.dxGuide()
      var templates: [String: Any] = [:]
      for name in guide.ades {
        let tpl = agulKernel.dxTemplate(ade: name, binPath: effBin, workspace: effWs)
        if !tpl.valid {
          return (remediationJson(code: "secret_rejected", detail: tpl.notes), false)
        }
        templates[name] = [
          "ade": tpl.ade,
          "format": tpl.format,
          "configPath": tpl.configPath,
          "snippet": tpl.snippet,
          "skillInstallCmd": tpl.skillCmd,
          "notes": tpl.notes,
          "secretFree": agulKernel.dxSecretFree(tpl.snippet),
        ] as [String: Any]
      }
      return (jsonString([
        "ok": true,
        "ades": guide.ades,
        "templates": templates,
        "skillInstallCmd": "\"\(effBin)\" --install-ade-skills",
        "secretFree": true,
      ]), true)
    }
    let tpl = agulKernel.dxTemplate(ade: effTarget, binPath: effBin, workspace: effWs)
    guard tpl.valid else {
      let code = tpl.notes.contains("secret") ? "secret_rejected" : (tpl.ade == "unknown" ? "unknown_ade" : "invalid_args")
      return (remediationJson(code: code, detail: effTarget), false)
    }
    return (jsonString([
      "ok": true,
      "ade": tpl.ade,
      "format": tpl.format,
      "configPath": tpl.configPath,
      "snippet": tpl.snippet,
      "skillInstallCmd": tpl.skillCmd,
      "notes": tpl.notes,
      "secretFree": agulKernel.dxSecretFree(tpl.snippet),
    ]), true)
  }

  private func rpcNotification(method: String, params: Any) -> String {
    jsonString(["jsonrpc": "2.0", "method": method, "params": params])
  }

  // MARK: - ACP v1 (https://agentclientprotocol.com)

  public func handleAcpLine(_ rawLine: String) -> ProtocolHandleOutput {
    let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return ProtocolHandleOutput(responses: [], summary: "acp:empty") }
    guard let data = trimmed.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let method = obj["method"] as? String else {
      return ProtocolHandleOutput(
        responses: [rpcError(id: nil, code: -32700, message: "Parse error")],
        summary: "acp:parse_error"
      )
    }

    let reqId = obj["id"]
    let params = (obj["params"] as? [String: Any]) ?? [:]

    switch method {
    case "initialize":
      let result: [String: Any] = [
        "protocolVersion": 1,
        "agentCapabilities": [
          "loadSession": true,
          "promptCapabilities": ["image": true, "embeddedContext": false],
        ],
        "agentInfo": [
          "name": "alien-harness-desktop",
          "title": "Alien Harness ADE",
          "version": "0.2.0",
        ],
        "authMethods": [] as [Any],
      ]
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: result)], summary: "acp:initialize")

    case "authenticate":
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: [:] as [String: Any])], summary: "acp:authenticate")

    case "session/new":
      let sid = "acp-\(UUID().uuidString.prefix(8).lowercased())"
      let cwd = (params["cwd"] as? String) ?? workspacePath
      let modelId = "\(defaultProvider)/\(defaultModel)"
      lock.lock()
      acpSessions[sid] = (cwd: cwd, mode: "plan", model: modelId, cancelled: false)
      lock.unlock()
      let result: [String: Any] = [
        "sessionId": sid,
        "modes": [
          "currentModeId": "plan",
          "availableModes": [
            ["id": "plan", "name": "Plan (read-only)", "description": "Denies write and bash mutations"],
            ["id": "ask", "name": "Ask", "description": "Prompts before write/bash mutations"],
            ["id": "auto", "name": "Auto", "description": "Auto-approves within startup policy ceiling"],
          ],
        ],
        "models": [
          "currentModelId": modelId,
          "availableModels": [
            ["modelId": "deepseek/deepseek-flash", "name": "DeepSeek V4.1 Flash"],
            ["modelId": "deepseek/deepseek-v4-pro", "name": "DeepSeek V4 Pro"],
            ["modelId": "anthropic/claude-sonnet-5", "name": "Claude Sonnet 5"],
            ["modelId": "openai/gpt-5.4", "name": "GPT-5.4"],
            ["modelId": "google/gemini-3.8-flash", "name": "Gemini 3.8 Flash"],
          ],
        ],
      ]
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: result)], summary: "acp:session/new:\(sid)")

    case "session/load":
      guard let sid = params["sessionId"] as? String, !sid.isEmpty else {
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Missing sessionId")], summary: "acp:session/load:invalid")
      }
      lock.lock()
      let exists = (acpSessions[sid] != nil)
      lock.unlock()
      if !exists {
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Unknown sessionId")], summary: "acp:session/load:missing")
      }
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: ["sessionId": sid])], summary: "acp:session/load:\(sid)")

    case "session/set_mode":
      guard let sid = params["sessionId"] as? String,
            let modeId = params["modeId"] as? String else {
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Missing sessionId or modeId")], summary: "acp:set_mode:invalid")
      }
      lock.lock()
      if var entry = acpSessions[sid] {
        entry.mode = modeId
        acpSessions[sid] = entry
      }
      lock.unlock()
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: [:] as [String: Any])], summary: "acp:session/set_mode:\(modeId)")

    case "session/set_model":
      guard let sid = params["sessionId"] as? String,
            let modelId = params["modelId"] as? String else {
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Missing sessionId or modelId")], summary: "acp:set_model:invalid")
      }
      lock.lock()
      if var entry = acpSessions[sid] {
        entry.model = modelId
        acpSessions[sid] = entry
      }
      lock.unlock()
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: [:] as [String: Any])], summary: "acp:session/set_model:\(modelId)")

    case "session/cancel":
      if let sid = params["sessionId"] as? String {
        lock.lock()
        if var entry = acpSessions[sid] {
          entry.cancelled = true
          acpSessions[sid] = entry
        }
        lock.unlock()
      }
      if reqId == nil {
        return ProtocolHandleOutput(responses: [], summary: "acp:session/cancel")
      }
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: [:] as [String: Any])], summary: "acp:session/cancel")

    case "session/prompt":
      guard let sid = params["sessionId"] as? String, !sid.isEmpty else {
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Missing sessionId")], summary: "acp:prompt:invalid")
      }
      let igCheck = agulKernel.interruptCheck(paneId: "chat", plannerState: "executing")
      if !igCheck.allowed {
        return ProtocolHandleOutput(
          responses: [rpcError(id: reqId, code: -32001, message: "Dispatch blocked by interrupt guard (\(igCheck.state.lastReason))")],
          summary: "acp:session/prompt:halted"
        )
      }
      let blocks = (params["prompt"] as? [[String: Any]]) ?? []
      let promptText = blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
      let maskedPrompt = ADESecretMasker.mask(promptText)
      let replyText = runHarnessQuickPrompt(prompt: promptText)
      let maskedReply = ADESecretMasker.mask(replyText)
      let chunk = rpcNotification(method: "session/update", params: [
        "sessionId": sid,
        "update": [
          "sessionUpdate": "agent_message_chunk",
          "content": ["type": "text", "text": maskedReply],
        ],
      ])
      let finalResp = rpcResult(id: reqId, result: ["stopReason": "end_turn"])
      return ProtocolHandleOutput(
        responses: [chunk, finalResp],
        summary: "acp:session/prompt(\(maskedPrompt.prefix(24)))"
      )

    default:
      return ProtocolHandleOutput(
        responses: [rpcError(id: reqId, code: -32601, message: "Method not found: \(method)")],
        summary: "acp:unknown:\(method)"
      )
    }
  }

  // MARK: - MCP 2025-03-26

  /// What the agent inside the app may use. The other tools can run commands or drive the chat,
  /// which would let a read-only session get around its own limits.
  public static let agentTools: Set<String> = ["ade_vitals"]

  /// `only` limits the caller to these tools and hides the resources.
  public func handleMcpLine(_ rawLine: String, only: Set<String>? = nil) -> ProtocolHandleOutput {
    let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return ProtocolHandleOutput(responses: [], summary: "mcp:empty") }
    guard let data = trimmed.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let method = obj["method"] as? String else {
      return ProtocolHandleOutput(
        responses: [rpcError(id: nil, code: -32700, message: "Parse error")],
        summary: "mcp:parse_error"
      )
    }

    let reqId = obj["id"]
    let params = (obj["params"] as? [String: Any]) ?? [:]

    switch method {
    case "initialize":
      let clientVer = (params["protocolVersion"] as? String) ?? "2025-03-26"
      let chosenVer = (clientVer == "2024-11-05") ? "2024-11-05" : "2025-03-26"
      let guide = agulKernel.dxGuide()
      let result: [String: Any] = [
        "protocolVersion": chosenVer,
        "capabilities": [
          "tools": ["listChanged": false],
          "resources": ["listChanged": false],
        ],
        "serverInfo": [
          "name": "alien-harness-desktop",
          "version": "0.2.0",
        ],
        "instructions": guide.instructions,
      ]
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: result)], summary: "mcp:initialize:\(chosenVer)")

    case "notifications/initialized":
      return ProtocolHandleOutput(responses: [], summary: "mcp:initialized")

    case "ping":
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: [:] as [String: Any])], summary: "mcp:ping")

    case "tools/list":
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: ["tools": Self.mcpToolsSchema.filter { only?.contains($0["name"] as? String ?? "") ?? true }])], summary: "mcp:tools/list")

    case "tools/call":
      guard let toolName = params["name"] as? String, !toolName.isEmpty else {
        let rem = remediationPayload(code: "invalid_args", detail: "Missing tool name")
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Missing tool name", data: rem)], summary: "mcp:tools/call:invalid")
      }
      guard only?.contains(toolName) ?? true else {
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Unknown tool: \(toolName)")], summary: "mcp:tools/call:refused")
      }
      let args = (params["arguments"] as? [String: Any]) ?? [:]
      let (text, isErr) = invokeMcpTool(name: toolName, args: args)
      let result: [String: Any] = [
        "content": [["type": "text", "text": ADESecretMasker.mask(text)]],
        "isError": isErr,
      ]
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: result)], summary: "mcp:tools/call:\(toolName)")

    case "resources/list":
      let resources: [[String: Any]] = [
        ["uri": "ade://dx/guide", "name": "Agentic DX Onboarding Guide", "mimeType": "text/markdown"],
        ["uri": "ade://config/default", "name": "Default Model Config", "mimeType": "application/json"],
        ["uri": "ade://registry/providers", "name": "models.dev Provider Registry", "mimeType": "application/json"],
        ["uri": "ade://spec/desktop", "name": "AGUL Desktop Layout Spec", "mimeType": "application/json"],
      ]
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: ["resources": only == nil ? resources : []])], summary: "mcp:resources/list")

    case "resources/read":
      let uri = only == nil ? (params["uri"] as? String) ?? "" : ""
      let text: String
      var mimeType = "application/json"
      switch uri {
      case "ade://dx/guide":
        text = agulKernel.dxGuide().guide
        mimeType = "text/markdown"
      case "ade://config/default":
        text = jsonString([
          "provider": defaultProvider,
          "model": defaultModel,
          "apiBase": "https://api.deepseek.com",
          "acpPort": 7341,
          "mcpEndpoint": "http://127.0.0.1:7342/mcp",
        ])
      case "ade://registry/providers":
        let list = catalogProviders.map { p in
          ["id": p.id, "name": p.name, "dialect": p.dialect, "apiBase": p.apiBase, "envKey": p.envKey, "modelsCount": p.models.count] as [String: Any]
        }
        text = jsonString(["source": "https://models.dev/api.json", "providers": list])
      case "ade://spec/desktop":
        text = jsonString(["layout": "dsh-3col-appframe", "panes": 13, "keybindings": 6, "protocols": ["acp-v1", "mcp-2025-03-26"]])
      default:
        let rem = remediationPayload(code: "unknown_resource", detail: uri)
        return ProtocolHandleOutput(responses: [rpcError(id: reqId, code: -32602, message: "Unknown resource URI: \(uri)", data: rem)], summary: "mcp:resources/read:missing")
      }
      let result: [String: Any] = ["contents": [["uri": uri, "mimeType": mimeType, "text": text]]]
      return ProtocolHandleOutput(responses: [rpcResult(id: reqId, result: result)], summary: "mcp:resources/read:\(uri)")

    default:
      return ProtocolHandleOutput(
        responses: [rpcError(id: reqId, code: -32601, message: "Method not found: \(method)")],
        summary: "mcp:unknown:\(method)"
      )
    }
  }

  private func invokeMcpTool(name: String, args: [String: Any]) -> (String, Bool) {
    switch name {
    case "ade_get_started":
      let rawIntent = (args["intent"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "explore"
      let intent = rawIntent.isEmpty ? "explore" : rawIntent
      let rawFmt = (args["format"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "compact"
      let fmt = rawFmt.isEmpty ? "compact" : rawFmt
      guard fmt == "compact" || fmt == "json" else {
        return (remediationJson(code: "invalid_args", detail: "format must be compact or json"), true)
      }
      guard agulKernel.dxSecretFree(intent) else {
        return (remediationJson(code: "secret_rejected", detail: "intent contains secret pattern"), true)
      }
      let guide = agulKernel.dxGuide()
      let route = agulKernel.dxRoute(intent: intent)
      let cfg = runtimeConfigProvider()
      let harnessReady = FileManager.default.isExecutableFile(atPath: harnessPath)
      let kernelReady = agulKernel.isPureAlienActive
      if fmt == "json" {
        return (jsonString([
          "ok": true,
          "version": guide.version,
          "policyHash": guide.policyHash,
          "instructions": guide.instructions,
          "intent": route.intent,
          "tools": route.tools,
          "recommended_next_call": route.nextAction,
          "summary": route.summary,
          "readiness": [
            "pureAlienKernel": kernelReady,
            "harnessExecutable": harnessReady,
            "workspace": workspacePath,
            "provider": cfg.provider,
            "model": cfg.model,
            "policyHash": guide.policyHash,
            "mcpToolCount": Self.mcpToolsSchema.count,
            "supportedAdes": guide.ades,
          ] as [String: Any],
          "resources": ["ade://dx/guide", "ade://config/default", "ade://registry/providers", "ade://spec/desktop"],
        ]), false)
      }
      let text = [
        guide.instructions,
        "intent=\(route.intent) tools=\(route.tools.joined(separator: ","))",
        "next=\(route.nextAction) summary=\(route.summary)",
        "ready: kernel=\(kernelReady) harness=\(harnessReady) model=\(cfg.provider)/\(cfg.model) policyHash=\(guide.policyHash) tools=\(Self.mcpToolsSchema.count) guide=ade://dx/guide",
      ].joined(separator: "\n")
      return (text, false)
    case "ade_integration_kit":
      let ade = (args["ade"] as? String) ?? "all"
      let binPath = args["binPath"] as? String
      let ws = args["workspace"] as? String
      let res = exportAdeConfig(ade: ade, binPath: binPath, workspace: ws)
      return (res.text, !res.ok)
    case "alien_harness_state":
      return (queryHarnessState(), false)
    case "alien_harness_prompt":
      let p = (args["prompt"] as? String) ?? ""
      if p.isEmpty { return ("Missing required argument: prompt", true) }
      let igCheck = agulKernel.interruptCheck(paneId: "chat", plannerState: "executing")
      if !igCheck.allowed {
        return (jsonString([
          "ok": false,
          "blocked": true,
          "phase": igCheck.state.phase,
          "lastReason": igCheck.state.lastReason,
          "blockedCount": igCheck.state.blockedCount,
          "error": "Dispatch blocked by interrupt guard (\(igCheck.state.lastReason))",
        ]), true)
      }
      return (runHarnessQuickPrompt(prompt: p), false)
    case "ade_vitals":
      guard let vitalsProvider else { return ("Vitals need the running app.", true) }
      return (vitalsProvider((args["history"] as? Int) ?? 6), false)
    case "ade_list_providers":
      let list = catalogProviders.map { p in
        ["id": p.id, "name": p.name, "dialect": p.dialect, "apiBase": p.apiBase, "envKey": p.envKey, "models": p.models.map(\.id)] as [String: Any]
      }
      return (jsonString(["defaultProvider": defaultProvider, "defaultModel": defaultModel, "providers": list]), false)
    case "ade_query_sessions":
      let srcFilter = (args["source"] as? String)?.lowercased() ?? ""
      let q = (args["query"] as? String)?.lowercased() ?? ""
      let ws = (args["workspace"] as? String) ?? ""
      let st = (args["status"] as? String)?.lowercased() ?? "all"
      let pinOnly = (args["pinnedOnly"] as? Bool) ?? false
      let limit = max(1, min(100, (args["limit"] as? Int) ?? 20))
      let filtered = SessionScanner.sortByLastActive(
        sessionSnapshotProvider().filter { s in
          if !srcFilter.isEmpty && srcFilter != "all" && s.source.rawValue != srcFilter { return false }
          if st != "all" && s.status != st { return false }
          if pinOnly && !s.pinned { return false }
          if !ws.isEmpty && s.workspace != ws { return false }
          if !q.isEmpty && !s.title.lowercased().contains(q) && !s.workspace.lowercased().contains(q) { return false }
          return true
        }
      ).prefix(limit)
      let rows = filtered.map { s in
        ["id": s.id, "source": s.source.rawValue, "icon": s.source.sfSymbol, "title": s.title, "workspace": s.workspace, "status": s.status, "pinned": s.pinned, "lastActive": ISO8601DateFormatter().string(from: s.lastActive), "messageCount": s.messageCount] as [String: Any]
      }
      return (jsonString(["count": rows.count, "sessions": rows]), false)
    case "ade_validate_layout":
      let solved = agulKernel.solveLayout(
        width: (args["width"] as? Int) ?? 1280,
        leftWidth: (args["leftWidth"] as? Int) ?? 276,
        rightWidth: (args["rightWidth"] as? Int) ?? 316,
        showLeft: (args["showLeft"] as? Bool) ?? true,
        showRight: (args["showRight"] as? Bool) ?? true
      )
      return (jsonString(["valid": solved.valid, "leftWidth": solved.leftWidth, "centerWidth": solved.centerWidth, "rightWidth": solved.rightWidth]), false)
    case "ade_mask_secrets":
      let text = (args["text"] as? String) ?? ""
      return (agulKernel.maskSecrets(text), false)
    case "ade_read_session":
      let targetId = ((args["id"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let limit = max(1, min(200, (args["limit"] as? Int) ?? 40))
      let openInUi = (args["openInUi"] as? Bool) ?? false
      guard !targetId.isEmpty else {
        return (jsonString(["ok": false, "error": "Missing required argument: id"]), true)
      }
      let all = sessionSnapshotProvider()
      guard let sess = all.first(where: { $0.id == targetId || $0.uniqueKey == targetId || $0.id.hasPrefix(targetId) }) else {
        return (jsonString(["ok": false, "error": "Session not found: \(targetId)"]), true)
      }
      let loaded = SessionScanner.loadMessages(for: sess, maxMessages: limit)
      var opened = false
      if openInUi, let bridge = liveBridge {
        opened = bridge.openSessionInUi(sess, loaded)
      }
      let msgRows = loaded.map { m -> [String: Any] in
        var row: [String: Any] = ["role": m.role, "content": m.content]
        if !m.reasoning.isEmpty { row["reasoning"] = m.reasoning }
        if let ts = m.timestamp { row["timestamp"] = ISO8601DateFormatter().string(from: ts) }
        return row
      }
      return (jsonString([
        "ok": true,
        "openedInUi": opened,
        "session": [
          "id": sess.id,
          "uniqueKey": sess.uniqueKey,
          "source": sess.source.rawValue,
          "title": sess.title,
          "workspace": sess.workspace,
          "model": sess.model,
          "originPath": sess.originPath,
          "lastActive": ISO8601DateFormatter().string(from: sess.lastActive),
        ],
        "messageCount": msgRows.count,
        "messages": msgRows,
      ]), false)
    case "ade_switch_workspace":
      let newPath = ((args["path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let modeArg = (args["mode"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard !newPath.isEmpty else {
        return (jsonString(["ok": false, "error": "Missing required argument: path"]), true)
      }
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: newPath, isDirectory: &isDir), isDir.boolValue else {
        return (jsonString(["ok": false, "error": "Directory does not exist: \(newPath)"]), true)
      }
      let resolved = URL(fileURLWithPath: newPath).standardizedFileURL.path
      if let bridge = liveBridge {
        let r = bridge.switchWorkspace(resolved, (modeArg?.isEmpty == false) ? modeArg : nil)
        if r.ok {
          lock.lock()
          self._workspacePath = r.workspace
          lock.unlock()
        }
        return (jsonString([
          "ok": r.ok,
          "workspace": r.workspace,
          "mode": r.mode,
          "liveLlmEnabled": r.liveLlm,
          "message": r.message,
        ]), !r.ok)
      } else {
        lock.lock()
        self._workspacePath = resolved
        lock.unlock()
        return (jsonString([
          "ok": true,
          "workspace": resolved,
          "mode": modeArg ?? "plan",
          "message": "Headless router workspace updated",
        ]), false)
      }
    case "ade_send_chat":
      let prompt = ((args["prompt"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let waitForReply = (args["waitForReply"] as? Bool) ?? true
      let timeoutSec = max(1.0, min(120.0, (args["timeoutSeconds"] as? Double) ?? 30.0))
      guard !prompt.isEmpty else {
        return (jsonString(["ok": false, "error": "Missing required argument: prompt"]), true)
      }
      let igCheck = agulKernel.interruptCheck(paneId: "chat", plannerState: "executing")
      if !igCheck.allowed {
        return (jsonString([
          "ok": false,
          "blocked": true,
          "phase": igCheck.state.phase,
          "lastReason": igCheck.state.lastReason,
          "blockedCount": igCheck.state.blockedCount,
          "error": "Dispatch blocked by interrupt guard (\(igCheck.state.lastReason))",
        ]), true)
      }
      if let bridge = liveBridge {
        let r = bridge.sendLiveChat(prompt, waitForReply, timeoutSec)
        return (jsonString([
          "ok": r.ok,
          "reply": r.reply,
          "busy": r.busy,
          "liveLlmEnabled": r.liveLlm,
          "totalCostUsd": r.costUsd,
          "cacheHitPct": r.cacheHitPct,
          "workspace": workspacePath,
        ]), !r.ok)
      }
      return (runHarnessQuickPrompt(prompt: prompt), false)
    case "ade_get_chat":
      let limit = max(1, min(100, (args["limit"] as? Int) ?? 20))
      if let bridge = liveBridge {
        return (bridge.getLiveChat(limit), false)
      }
      let cfg = runtimeConfigProvider()
      return (jsonString([
        "workspace": workspacePath,
        "provider": cfg.provider,
        "model": cfg.model,
        "liveLlmEnabled": !cfg.apiKey.isEmpty,
        "busy": false,
        "messages": [] as [Any],
      ]), false)
    case "ade_grailguard_check":
      let kind = ((args["kind"] as? String) ?? "command").lowercased()
      let content = (args["content"] as? String) ?? ""
      let allowTerm = (args["allowTerminal"] as? Bool) ?? true
      let sbActive = (args["sandboxActive"] as? Bool) ?? true
      if kind == "text" {
        let v = agulKernel.ggScanText(text: content)
        return (jsonString(["decision": v.decision, "risk": v.risk, "ruleId": v.ruleId, "reason": v.reason]), v.decision == "deny")
      } else if kind == "skill" {
        let sid = (args["skillId"] as? String) ?? "unknown"
        let src = (args["sourceUrl"] as? String) ?? ""
        let v = agulKernel.ggVetSkill(skillId: sid, sourceUrl: src, body: content, autoInstall: true)
        return (jsonString(["decision": v.decision, "risk": v.risk, "ruleId": v.ruleId, "reason": v.reason]), v.decision == "deny")
      } else {
        if let g = governanceBridge, args["allowTerminal"] == nil && args["sandboxActive"] == nil {
          return (g.checkCommand(content), false)
        }
        let v = agulKernel.ggCheckCommand(command: content, allowTerminal: allowTerm, sandboxActive: sbActive)
        return (jsonString(["decision": v.decision, "risk": v.risk, "ruleId": v.ruleId, "reason": v.reason]), v.decision == "deny")
      }
    case "ade_skills_manage":
      let action = ((args["action"] as? String) ?? "list").lowercased()
      let query = (args["query"] as? String) ?? ""
      let skillId = (args["skillId"] as? String) ?? ""
      let sourceUrl = (args["sourceUrl"] as? String) ?? "builtin"
      let body = (args["body"] as? String) ?? ""
      if let g = governanceBridge {
        return (g.skillsManage(action, query, skillId, sourceUrl, body), false)
      }
      if action == "vet" || action == "install" {
        let v = agulKernel.ggVetSkill(skillId: skillId, sourceUrl: sourceUrl, body: body, autoInstall: true)
        return (jsonString(["ok": v.decision == "allow", "decision": v.decision, "risk": v.risk, "ruleId": v.ruleId, "reason": v.reason]), v.decision == "deny")
      }
      let names = RuntimeGovernanceStore.curatedCatalog.map { ["id": $0.id, "name": $0.name, "sourceUrl": $0.sourceUrl] }
      return (jsonString(["ok": true, "skills": names]), false)
    case "ade_sandbox_status":
      let ws = (args["workspace"] as? String) ?? workspacePath
      let writable = (args["writable"] as? Bool) ?? false
      if let g = governanceBridge {
        return (g.sandboxStatus(ws, writable), false)
      }
      let pl = agulKernel.ggPlanSandbox(backend: "alien-k8s", systemName: "ade-sandbox", workspace: ws, profile: "lean", writable: writable, netAllow: false)
      return (jsonString(["ok": pl.allowed, "backend": pl.backend, "argv": pl.argv, "reason": pl.reason]), !pl.allowed)
    case "ade_run_terminal":
      let cmd = ((args["command"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let ws = (args["workspace"] as? String) ?? workspacePath
      guard !cmd.isEmpty else {
        return (jsonString(["ok": false, "error": "Missing required argument: command"]), true)
      }
      let igCheck = agulKernel.interruptCheck(paneId: "terminal", plannerState: "executing")
      if !igCheck.allowed {
        return (jsonString([
          "ok": false,
          "blocked": true,
          "phase": igCheck.state.phase,
          "lastReason": igCheck.state.lastReason,
          "blockedCount": igCheck.state.blockedCount,
          "error": "Dispatch blocked by interrupt guard (\(igCheck.state.lastReason))",
        ]), true)
      }
      if let g = governanceBridge {
        return (g.runTerminal(cmd, ws), false)
      }
      let v = agulKernel.ggCheckCommand(command: cmd, allowTerminal: true, sandboxActive: true)
      return (jsonString(["ok": false, "decision": v.decision, "ruleId": v.ruleId, "reason": "Live governance bridge unavailable; check only: \(v.reason)"]), v.decision == "deny")
    case "ade_schedule_manage":
      let action = ((args["action"] as? String) ?? "list").lowercased()
      let sid = (args["id"] as? String) ?? ""
      let title = (args["title"] as? String) ?? ""
      let cron = (args["cron"] as? String) ?? "0 17 * * 5"
      let prompt = (args["prompt"] as? String) ?? ""
      let iv = (args["intervalSec"] as? Int) ?? 604800
      if let sb = scheduleBridge {
        return (sb.manage(action, sid, title, cron, prompt, iv), false)
      }
      if action == "validate" || action == "create" {
        let r = agulKernel.schedValidate(id: sid.isEmpty ? "s1" : sid, title: title, cron: cron, prompt: prompt, enabled: false, intervalSec: iv)
        return (jsonString(["ok": r.valid, "reason": r.reason]), !r.valid)
      }
      return (jsonString(["ok": true, "tasks": [] as [Any]]), false)
    case "ade_review_diff":
      if let rb = reviewBridge {
        return (rb.getDiff(), false)
      }
      let ds = agulKernel.diffStats(diffText: (args["diff"] as? String) ?? "")
      return (jsonString(["ok": true, "files": ds.files, "added": ds.added, "removed": ds.removed]), false)
    case "ade_get_trajectory":
      let limit = max(1, min(100, (args["limit"] as? Int) ?? 30))
      if let rb = reviewBridge {
        return (rb.getTrajectory(limit), false)
      }
      return (jsonString(["ok": true, "turns": 0, "events": [] as [Any]]), false)
    case "ade_interrupt_control":
      let action = ((args["action"] as? String) ?? "status").lowercased()
      let paneId = (args["paneId"] as? String) ?? "chat"
      let reason = (args["reason"] as? String) ?? "explicit-halt"
      let confirmedSafe = (args["confirmedSafe"] as? Bool) ?? false
      let plannerState = (args["plannerState"] as? String) ?? "idle"
      let nowMs = args["nowMs"] as? Int
      switch action {
      case "status":
        let st = agulKernel.interruptStatus()
        var out = st.toDictionary()
        out["ok"] = true
        return (jsonString(out), false)
      case "esc":
        let st = agulKernel.interruptEsc(paneId: paneId, nowMs: nowMs)
        var out = st.toDictionary()
        out["ok"] = true
        return (jsonString(out), false)
      case "halt":
        let st = agulKernel.interruptHalt(paneId: paneId, reason: reason)
        var out = st.toDictionary()
        out["ok"] = true
        return (jsonString(out), false)
      case "reset":
        let st = agulKernel.interruptReset(confirmedSafe: confirmedSafe)
        var out = st.toDictionary()
        out["ok"] = (st.phase == "armed")
        return (jsonString(out), st.phase != "armed")
      case "check":
        let chk = agulKernel.interruptCheck(paneId: paneId, plannerState: plannerState)
        var out = chk.state.toDictionary()
        out["ok"] = true
        out["allowed"] = chk.allowed
        out["allPanesBlocked"] = chk.allPanesBlocked
        out["paneId"] = paneId
        out["plannerState"] = plannerState
        return (jsonString(out), !chk.allowed)
      default:
        return (jsonString(["ok": false, "error": "Unknown action: \(action). Use status|esc|halt|reset|check"]), true)
      }
    case "ade_egress_audit":
      let audit = agulKernel.egressAudit()
      return (audit.rawJson, !audit.ok)
    case "ade_hunk_review":
      let action = ((args["action"] as? String) ?? "list").lowercased()
      let diff = (args["diff"] as? String) ?? ""
      guard !diff.isEmpty else {
        return (remediationJson(code: "invalid_args", detail: "Missing required argument: diff"), true)
      }
      switch action {
      case "list":
        let res = agulKernel.hunkList(diff: diff)
        return (jsonString([
          "ok": res.valid,
          "valid": res.valid,
          "error": res.error,
          "oldPath": res.oldPath,
          "newPath": res.newPath,
          "count": res.count,
          "hunks": res.hunks.map { $0.toDictionary() },
        ]), !res.valid)
      case "apply":
        if let rawLines = args["lines"], !(rawLines is [String]) {
          return (remediationJson(code: "invalid_args", detail: "lines must be an array of strings"), true)
        }
        if let rawSel = args["selected"], !(rawSel is [Int]) {
          return (remediationJson(code: "invalid_args", detail: "selected must be an array of integers"), true)
        }
        let lines = (args["lines"] as? [String]) ?? []
        let selected = (args["selected"] as? [Int]) ?? []
        let res = agulKernel.hunkApply(diff: diff, originalLines: lines, selectedIndices: selected)
        return (jsonString([
          "ok": res.applied,
          "applied": res.applied,
          "error": res.error,
          "appliedCount": res.appliedCount,
          "lines": res.lines,
        ]), !res.applied)
      default:
        return (remediationJson(code: "invalid_args", detail: "Unknown action: \(action). Use list|apply"), true)
      }
    case "ade_checkpoint":
      let action = ((args["action"] as? String) ?? "list").lowercased()
      let maxCount = (args["maxCount"] as? Int) ?? 32
      let maxBytes = (args["maxBytes"] as? Int) ?? 67_108_864
      switch action {
      case "create":
        lock.lock()
        let cur = shadowCheckpoints
        lock.unlock()
        let nextSeq = (cur.map(\.seq).max() ?? 0) + 1
        let cid = (args["id"] as? String) ?? "cp-\(nextSeq)"
        let pid = (args["parentId"] as? String) ?? (cur.last?.id ?? "")
        let ts = (args["timestamp"] as? Int) ?? Int(Date().timeIntervalSince1970)
        let label = (args["label"] as? String) ?? "checkpoint-\(nextSeq)"
        let files = (args["filesCount"] as? Int) ?? 0
        let est = (args["bytesEstimate"] as? Int) ?? 0
        let cand = AgulCheckpointRecord(id: cid, parentId: pid, seq: nextSeq, timestamp: ts, label: label, filesCount: files, bytesEstimate: est)
        let verdict = agulKernel.ckptCanAdd(store: cur, candidate: cand, maxCount: maxCount, maxBytes: maxBytes)
        if !verdict.allowed {
          return (jsonString(["ok": false, "rule": verdict.rule, "reason": verdict.reason]), true)
        }
        lock.lock()
        shadowCheckpoints.append(cand)
        let count = shadowCheckpoints.count
        let totalBytes = shadowCheckpoints.reduce(0) { $0 + $1.bytesEstimate }
        lock.unlock()
        return (jsonString([
          "ok": true,
          "rule": verdict.rule,
          "checkpoint": cand.toDictionary(),
          "count": count,
          "totalBytes": totalBytes,
        ]), false)
      case "list":
        lock.lock()
        let cur = shadowCheckpoints
        lock.unlock()
        let totalBytes = cur.reduce(0) { $0 + $1.bytesEstimate }
        return (jsonString([
          "ok": true,
          "count": cur.count,
          "totalBytes": totalBytes,
          "checkpoints": cur.map { $0.toDictionary() },
        ]), false)
      case "prune":
        let applyPrune = (args["apply"] as? Bool) ?? false
        lock.lock()
        let cur = shadowCheckpoints
        lock.unlock()
        let plan = agulKernel.ckptPrune(store: cur, maxCount: maxCount, maxBytes: maxBytes)
        if applyPrune && plan.valid {
          let dropSet = Set(plan.dropIds)
          lock.lock()
          shadowCheckpoints.removeAll { dropSet.contains($0.id) }
          lock.unlock()
        }
        return (jsonString([
          "ok": plan.valid,
          "valid": plan.valid,
          "keepIds": plan.keepIds,
          "dropIds": plan.dropIds,
          "keptBytes": plan.keptBytes,
          "droppedBytes": plan.droppedBytes,
          "applied": applyPrune && plan.valid,
        ]), !plan.valid)
      case "rollback_plan":
        let targetId = (args["targetId"] as? String) ?? ""
        lock.lock()
        let cur = shadowCheckpoints
        lock.unlock()
        let plan = agulKernel.ckptRollback(store: cur, targetId: targetId)
        return (jsonString([
          "ok": plan.valid,
          "valid": plan.valid,
          "rule": plan.rule,
          "targetId": plan.targetId,
          "restorePath": plan.restorePath,
          "droppedIds": plan.droppedIds,
          "reason": plan.reason,
        ]), !plan.valid)
      case "compare":
        let fromId = (args["fromId"] as? String) ?? ""
        let toId = (args["toId"] as? String) ?? ""
        lock.lock()
        let cur = shadowCheckpoints
        lock.unlock()
        let plan = agulKernel.ckptCompare(store: cur, fromId: fromId, toId: toId)
        return (jsonString([
          "ok": plan.valid,
          "valid": plan.valid,
          "rule": plan.rule,
          "fromId": plan.fromId,
          "toId": plan.toId,
          "seqDelta": plan.seqDelta,
          "filesDelta": plan.filesDelta,
          "bytesDelta": plan.bytesDelta,
          "reason": plan.reason,
        ]), !plan.valid)
      default:
        return (remediationJson(code: "invalid_args", detail: "Unknown action: \(action). Use create|list|prune|rollback_plan|compare"), true)
      }
    case "ade_decider_eval":
      let action = (args["action"] as? String) ?? ""
      let target = (args["target"] as? String) ?? ""
      let ambiguity = (args["ambiguity"] as? String) ?? "ambiguous"
      let rules = args["rules"] as? [[String: String]]
      if let phase = args["phase"] as? String {
        let exitCode = (args["exitCode"] as? Int) ?? 0
        let output = (args["output"] as? String) ?? ""
        let hv = agulKernel.deciderEvalHook(
          phase: phase,
          action: action,
          target: target,
          ambiguity: ambiguity,
          rules: rules,
          exitCode: exitCode,
          output: output
        )
        return (jsonString(hv.toDictionary()), !hv.ok || hv.decision == "deny")
      }
      let dv = agulKernel.deciderEvalRules(
        action: action,
        target: target,
        ambiguity: ambiguity,
        rules: rules
      )
      return (jsonString(dv.toDictionary()), !dv.ok || dv.decision == "deny")
    case "ade_resolve_rules":
      let path = ((args["path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      var parsedRules: [AgulRuleSpec] = []
      if let rawRules = args["rules"] as? [[String: Any]] {
        for r in rawRules {
          parsedRules.append(AgulRuleSpec(
            id: (r["id"] as? String) ?? "",
            source: (r["source"] as? String) ?? "builtin",
            scopeGlob: (r["scopeGlob"] as? String) ?? "",
            alwaysApply: (r["alwaysApply"] as? Bool) ?? false,
            dirDepth: (r["dirDepth"] as? Int) ?? 0,
            body: (r["body"] as? String) ?? ""
          ))
        }
      }
      let res = agulKernel.rulesResolve(path: path, rules: parsedRules)
      return (res.rawJson, !res.ok)
    case "ade_diag_repair":
      let tool = (args["tool"] as? String) ?? "auto"
      let rawText = (args["text"] as? String) ?? (args["output"] as? String) ?? ""
      let errorSig = (args["errorSig"] as? String) ?? ""
      if rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && errorSig.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let err: [String: Any] = [
          "ok": false,
          "code": "invalid_args",
          "cause": "ade_diag_repair requires non-empty text, output, or errorSig",
          "next_action": "Pass compiler output via 'text' (or 'output' alias) or a precomputed 'errorSig' and retry.",
          "retryable": false,
        ]
        return (jsonString(err), true)
      }
      let maxCount = max(0, min(200, (args["maxCount"] as? Int) ?? 50))
      let iter = max(0, (args["iter"] as? Int) ?? 0)
      let maxIters = max(0, min(20, (args["maxIters"] as? Int) ?? 3))
      let lastSig = (args["lastSig"] as? String) ?? ""
      let prevSig = (args["prevSig"] as? String) ?? ""
      let res = agulKernel.diagRepairStep(
        iter: iter,
        maxIters: maxIters,
        lastSig: lastSig,
        prevSig: prevSig,
        tool: tool,
        text: rawText,
        errorSig: errorSig,
        maxCount: maxCount
      )
      return (res.rawJson, !res.ok)
    default:
      if ADEDevTools.readOnlyTools.contains(name), let r = devTools.call(name: name, args: args, workspace: workspacePath) { return (r.text, r.isError) }
      return (remediationJson(code: "unknown_tool", detail: name), true)
    }
  }

  private func queryHarnessState() -> String {
    let cfg = runtimeConfigProvider()
    guard FileManager.default.isExecutableFile(atPath: harnessPath) else {
      return jsonString(["ok": false, "provider": cfg.provider, "model": cfg.model, "note": "harness binary unavailable"])
    }
    let req = "{\"id\":\"1\",\"type\":\"get_state\"}\n{\"id\":\"2\",\"type\":\"get_commands\"}\n"
    let (out, _) = runSubprocessPair(
      executable: harnessPath,
      args: ["--mode", "rpc", "--no-session", "--provider", cfg.provider, "--model", cfg.model, "--workspace", workspacePath],
      stdinText: req
    )
    return out.isEmpty ? jsonString(["ok": false, "error": "empty_rpc_response"]) : out
  }

  private func runHarnessQuickPrompt(prompt: String) -> String {
    let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "Empty prompt." }
    let cfg = runtimeConfigProvider()
    guard FileManager.default.isExecutableFile(atPath: harnessPath) else {
      return "Harness binary unavailable at \(harnessPath)."
    }

    var effectiveKey = cfg.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    if effectiveKey.isEmpty && !cfg.apiKeyEnv.isEmpty {
      effectiveKey = ProcessInfo.processInfo.environment[cfg.apiKeyEnv]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    let plan = agulKernel.planProtocolPrompt(
      prompt: trimmed,
      provider: cfg.provider,
      model: cfg.model,
      apiBase: cfg.apiBase,
      apiDialect: cfg.apiDialect,
      apiKeyEnv: cfg.apiKeyEnv,
      hasKey: !effectiveKey.isEmpty,
      workspace: workspacePath
    )

    switch plan.action {
    case "goal-usage":
      return "Usage: /goal <objective>"
    case "missing-key":
      return "Live LLM unavailable: missing \(cfg.apiKeyEnv) for \(cfg.provider)/\(cfg.model). Configure it in Alien Harness ADE (Providers & Models) or export \(cfg.apiKeyEnv). Local commands like /graph audit, /map, /fleet, /cost work without an API key."
    case "empty":
      return "Empty prompt."
    default:
      break
    }

    var envOverrides: [String: String] = [:]
    if plan.liveLlmEnabled && !cfg.apiKeyEnv.isEmpty && !effectiveKey.isEmpty {
      envOverrides[cfg.apiKeyEnv] = effectiveKey
    }

    let reqLine = jsonString(["id": "1", "type": "prompt", "message": plan.message]) + "\n"
    let (stdoutText, stderrText) = runSubprocessPair(
      executable: harnessPath,
      args: plan.args,
      stdinText: reqLine,
      envOverrides: envOverrides
    )

    var streamed = ""
    var fallbackText = ""
    for line in stdoutText.split(whereSeparator: \.isNewline) {
      let s = String(line)
      guard let data = s.data(using: .utf8),
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let t = obj["type"] as? String else { continue }
      if t == "message_update",
         let ame = obj["assistantMessageEvent"] as? [String: Any],
         (ame["type"] as? String) == "text_delta",
         let delta = ame["delta"] as? String {
        streamed.append(delta)
      } else if t == "turn_end",
                let msg = obj["message"] as? [String: Any],
                let content = msg["content"] as? [[String: Any]] {
        let joined = content.compactMap { ($0["type"] as? String) == "text" ? ($0["text"] as? String) : nil }.joined()
        if !joined.isEmpty { fallbackText = joined }
      }
    }
    let finalReply = !streamed.isEmpty ? streamed : fallbackText
    if !finalReply.isEmpty {
      return ADESecretMasker.mask(finalReply)
    }
    let safeErr = ADESecretMasker.mask(stderrText.trimmingCharacters(in: .whitespacesAndNewlines))
    if !safeErr.isEmpty {
      return "Harness error: \(safeErr)"
    }
    return "No response received from alien-harness (\(cfg.provider)/\(cfg.model))."
  }

  private func runSubprocessPair(
    executable: String,
    args: [String],
    stdinText: String,
    envOverrides: [String: String] = [:]
  ) -> (String, String) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: executable)
    proc.arguments = args
    if !envOverrides.isEmpty {
      var env = ProcessInfo.processInfo.environment
      for (k, v) in envOverrides { env[k] = v }
      proc.environment = env
    }
    let inPipe = Pipe()
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardInput = inPipe
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    do {
      try proc.run()
      if let d = stdinText.data(using: .utf8) {
        try inPipe.fileHandleForWriting.write(contentsOf: d)
        try inPipe.fileHandleForWriting.close()
      }
      let data = outPipe.fileHandleForReading.readDataToEndOfFile()
      let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
      proc.waitUntilExit()
      return (String(data: data, encoding: .utf8) ?? "", String(data: errData, encoding: .utf8) ?? "")
    } catch {
      return ("", error.localizedDescription)
    }
  }

  public static var mcpToolsSchema: [[String: Any]] {
    [
    [
      "name": "ade_get_started",
      "description": "Return compact SSOT instructions, intent-mapped minimal tool chain, readiness status, and recommended next call.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "intent": ["type": "string", "description": "Optional intent: explore, codegraph, complexity, edit-review, security, skills, sandbox, schedule, sessions, providers, trace, chat"],
          "format": ["type": "string", "enum": ["compact", "json"], "description": "Output format (default compact)"],
        ],
      ],
    ],
    [
      "name": "ade_integration_kit",
      "description": "Generate ready-to-paste zero-secret MCP/ACP config snippets and skill install command for one ADE (antigravity, claude-code, cursor, windsurf, zed, codex, gemini-cli) or all.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "ade": ["type": "string", "description": "Target ADE name or all (default all)"],
          "binPath": ["type": "string", "description": "Optional override path to AlienHarnessADE binary"],
          "workspace": ["type": "string", "description": "Optional workspace path"],
        ],
      ],
    ],
    [
      "name": "alien_harness_state",
      "description": "Query live alien-harness --mode rpc state and available slash commands.",
      "inputSchema": ["type": "object", "properties": [:] as [String: Any]],
    ],
    [
      "name": "alien_harness_prompt",
      "description": "Send a prompt to Alien Harness ADE using the active model configuration.",
      "inputSchema": [
        "type": "object",
        "properties": ["prompt": ["type": "string", "description": "Prompt text"]],
        "required": ["prompt"],
      ],
    ],
    [
      "name": "ade_list_providers",
      "description": "List models.dev-aligned LLM providers, endpoints, env keys, and active default (deepseek/deepseek-flash).",
      "inputSchema": ["type": "object", "properties": [:] as [String: Any]],
    ],
    [
      "name": "ade_query_sessions",
      "description": "Filter imported ADE/IDE sessions by source, query, workspace, status, or pinned flag (always sorted by lastActive desc).",
      "inputSchema": [
        "type": "object",
        "properties": [
          "source": ["type": "string"],
          "query": ["type": "string"],
          "workspace": ["type": "string"],
          "status": ["type": "string"],
          "pinnedOnly": ["type": "boolean"],
          "limit": ["type": "integer"],
        ],
      ],
    ],
    [
      "name": "ade_validate_layout",
      "description": "Validate and solve the DSH-style 3-column desktop AppFrame pane widths.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "width": ["type": "integer"],
          "leftWidth": ["type": "integer"],
          "rightWidth": ["type": "integer"],
        ],
      ],
    ],
    [
      "name": "ade_mask_secrets",
      "description": "Redact API keys and bearer tokens (sk-, ghp_, AIza, AKIA, Bearer ) from text.",
      "inputSchema": [
        "type": "object",
        "properties": ["text": ["type": "string"]],
        "required": ["text"],
      ],
    ],
    [
      "name": "ade_read_session",
      "description": "Read real chat transcript messages (user/assistant/reasoning, secret-masked) from an imported ADE/IDE session by id or uniqueKey; optionally opens it in the GUI chat pane.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "id": ["type": "string"],
          "limit": ["type": "integer"],
          "openInUi": ["type": "boolean"],
        ],
        "required": ["id"],
      ],
    ],
    [
      "name": "ade_switch_workspace",
      "description": "Switch the active workspace directory (and optional mode: plan/act/architect/review) in the live Alien Harness ADE window and reconnect alien-harness.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "path": ["type": "string"],
          "mode": ["type": "string"],
        ],
        "required": ["path"],
      ],
    ],
    [
      "name": "ade_send_chat",
      "description": "Send a prompt or /goal command directly into the live running Alien Harness ADE chat thread and optionally wait for the streamed reply.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "prompt": ["type": "string"],
          "waitForReply": ["type": "boolean"],
          "timeoutSeconds": ["type": "number"],
        ],
        "required": ["prompt"],
      ],
    ],
    [
      "name": "ade_get_chat",
      "description": "Inspect live Alien Harness ADE state (workspace, mode, model, liveLlmEnabled, busy, cost, cacheHitPct) and recent chat messages.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "limit": ["type": "integer"],
        ],
      ],
    ],
    [
      "name": "ade_grailguard_check",
      "description": "Run Pure-Alien GrailGuard fail-closed security check on a shell command, skill manifest, or arbitrary text.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "kind": ["type": "string", "description": "command | skill | text"],
          "content": ["type": "string"],
          "skillId": ["type": "string"],
          "sourceUrl": ["type": "string"],
          "allowTerminal": ["type": "boolean"],
          "sandboxActive": ["type": "boolean"],
        ],
        "required": ["content"],
      ],
    ],
    [
      "name": "ade_skills_manage",
      "description": "List, search, vet, or install curated/GitHub skills (including agent-reach) gated by GrailGuard.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "description": "list | search | install | vet"],
          "query": ["type": "string"],
          "skillId": ["type": "string"],
          "sourceUrl": ["type": "string"],
          "body": ["type": "string"],
        ],
      ],
    ],
    [
      "name": "ade_sandbox_status",
      "description": "Inspect alien-k8s VM sandbox status and validated sandbox mount plan via GrailGuard.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "workspace": ["type": "string"],
          "writable": ["type": "boolean"],
        ],
      ],
    ],
    [
      "name": "ade_run_terminal",
      "description": "Run a GrailGuard-checked terminal command inside alien-k8s VM (when running) or OS Seatbelt sandbox.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "command": ["type": "string"],
          "workspace": ["type": "string"],
        ],
        "required": ["command"],
      ],
    ],
    [
      "name": "ade_schedule_manage",
      "description": "List, validate, create, toggle, or delete recurring Automation tasks (prompts vetted by GrailGuard).",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "description": "list | validate | create | toggle | delete"],
          "id": ["type": "string"],
          "title": ["type": "string"],
          "cron": ["type": "string"],
          "prompt": ["type": "string"],
          "intervalSec": ["type": "integer"],
        ],
      ],
    ],
    [
      "name": "ade_review_diff",
      "description": "Return workspace unified git diff summary (+added/-removed/files) computed by Pure-Alien trajectory_review.",
      "inputSchema": [
        "type": "object",
        "properties": ["diff": ["type": "string"]],
      ],
    ],
    [
      "name": "ade_vitals",
      "description": "Read memory, swap, disk and idle local servers on this machine, with suggestions when something needs attention. Read-only.",
      "inputSchema": [
        "type": "object",
        "properties": ["history": ["type": "integer", "description": "Past records to return, one per 10 minutes (default 6, max 144)"]],
      ],
    ],
    [
      "name": "ade_get_trajectory",
      "description": "Return live 3-lane (Input / Model / Tools) execution trajectory events for developer inspection.",
      "inputSchema": [
        "type": "object",
        "properties": ["limit": ["type": "integer"]],
      ],
    ],
    [
      "name": "ade_interrupt_control",
      "description": "Inspect or control the Pure-Alien hard-stop interrupt latch across all 13 ADE panes (double-Esc <= 800 ms, halt, confirmed reset, dispatch check).",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "description": "status | esc | halt | reset | check"],
          "paneId": ["type": "string"],
          "reason": ["type": "string"],
          "confirmedSafe": ["type": "boolean"],
          "plannerState": ["type": "string"],
          "nowMs": ["type": "integer"],
        ],
        "required": ["action"],
      ],
    ],
    [
      "name": "ade_egress_audit",
      "description": "Return full capability + data-egress manifest, validation status, runtime paths, and --caps none zero-egress proof.",
      "inputSchema": [
        "type": "object",
        "properties": [:] as [String: Any],
      ],
    ],
    [
      "name": "ade_hunk_review",
      "description": "Parse a unified diff into validated hunks (list) or selectively apply chosen hunk indices against original lines (apply). Fails closed on invalid paths, malformed headers, out-of-range indices, or context mismatch.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "description": "list | apply"],
          "diff": ["type": "string", "description": "Unified diff text"],
          "lines": ["type": "array", "items": ["type": "string"], "description": "Original file lines (for apply)"],
          "selected": ["type": "array", "items": ["type": "integer"], "description": "Zero-based hunk indices to apply"],
        ],
        "required": ["action", "diff"],
      ],
    ],
    [
      "name": "ade_checkpoint",
      "description": "Manage shadow checkpoint metadata DAG with bounded count/byte pruning, verified rollback planning, and pair comparison.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "description": "create | list | prune | rollback_plan | compare"],
          "id": ["type": "string"],
          "parentId": ["type": "string"],
          "label": ["type": "string"],
          "filesCount": ["type": "integer"],
          "bytesEstimate": ["type": "integer"],
          "timestamp": ["type": "integer"],
          "maxCount": ["type": "integer"],
          "maxBytes": ["type": "integer"],
          "apply": ["type": "boolean"],
          "targetId": ["type": "string"],
          "fromId": ["type": "string"],
          "toId": ["type": "string"],
        ],
        "required": ["action"],
      ],
    ],
    [
      "name": "ade_decider_eval",
      "description": "Evaluate a proposed tool action through the Pure-Alien local safety/ambiguity decider, OpenCode-style last-match-wins rules, and optional PreToolUse/PostToolUse hook envelope.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "description": "Proposed action verb (read, write, delete, exec, net, credential, etc.)"],
          "target": ["type": "string", "description": "Target path, command, URL, or description"],
          "ambiguity": ["type": "string", "description": "explicit | ambiguous (defaults to ambiguous fail-closed)"],
          "phase": ["type": "string", "description": "Optional hook phase: PreToolUse | PostToolUse"],
          "rules": [
            "type": "array",
            "description": "Optional last-match-wins policy rules [{action, target, decision, ruleId}]",
            "items": ["type": "object"],
          ] as [String: Any],
          "exitCode": ["type": "integer", "description": "Tool exit code for PostToolUse (default 0)"],
          "output": ["type": "string", "description": "Tool output text scanned on PostToolUse"],
        ] as [String: Any],
        "required": ["action", "target"],
      ],
    ],
    [
      "name": "ade_resolve_rules",
      "description": "Resolve scoped instructions (Cursor .mdc, Codex nested AGENTS.md, Windsurf rule > memory) for a target path and return deterministic 64-bit FNV-1a policyHash.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "path": ["type": "string", "description": "Target relative path to match scoped globs against"],
          "rules": [
            "type": "array",
            "description": "Optional override rules array; omitted uses canonical default policy rules",
            "items": [
              "type": "object",
              "properties": [
                "id": ["type": "string"],
                "source": ["type": "string", "enum": ["windsurf-rule", "windsurf-memory", "cursor-mdc", "codex-agents", "builtin"]],
                "scopeGlob": ["type": "string"],
                "alwaysApply": ["type": "boolean"],
                "dirDepth": ["type": "integer"],
                "body": ["type": "string"],
              ],
            ],
          ],
        ],
      ],
    ],
    [
      "name": "ade_diag_repair",
      "description": "Parse swiftc/alien/tsc/go/rustc compiler diagnostics, deduplicate and rank error > warning > note, and step the bounded self-repair loop state machine (done, continue, halt-stuck, halt-oscillation, halt-max-iters).",
      "inputSchema": [
        "type": "object",
        "properties": [
          "tool": ["type": "string", "enum": ["auto", "swiftc", "alien", "tsc", "go", "rustc"]],
          "text": ["type": "string", "description": "Raw multi-line compiler output (alias: output)"],
          "output": ["type": "string", "description": "Alias for text: raw multi-line compiler output"],
          "errorSig": ["type": "string", "description": "Optional precomputed error signature when text/output is omitted"],
          "maxCount": ["type": "integer", "description": "Max returned diagnostics (default 50)"],
          "iter": ["type": "integer", "description": "Current repair iteration count"],
          "maxIters": ["type": "integer", "description": "Max allowed repair iterations (default 3)"],
          "lastSig": ["type": "string", "description": "Previous failure signature for stuck repeat detection"],
          "prevSig": ["type": "string", "description": "Signature two steps ago for A->B->A oscillation detection"],
        ],
      ],
    ],
    ] + ADEDevTools.readOnlySchema
  }

  // MARK: - Stdio Entrypoints

  public func runAcpStdio() {
    while let line = Swift.readLine(strippingNewline: true) {
      let out = handleAcpLine(line)
      for resp in out.responses {
        if let d = (resp + "\n").data(using: .utf8) {
          try? FileHandle.standardOutput.write(contentsOf: d)
        }
      }
    }
  }

  public func runMcpStdio() {
    while let line = Swift.readLine(strippingNewline: true) {
      let out = handleMcpLine(line)
      for resp in out.responses {
        if let d = (resp + "\n").data(using: .utf8) {
          try? FileHandle.standardOutput.write(contentsOf: d)
        }
      }
    }
  }
}

// MARK: - Live Parallel Loopback Servers (ACP TCP + MCP Streamable HTTP)

@MainActor
@Observable
public final class ProtocolServerManager {
  public var acpRunning: Bool = false
  public var mcpRunning: Bool = false
  public var acpPort: UInt16 = 7341
  public var mcpPort: UInt16 = 7342
  public var acpRequestCount: Int = 0
  public var mcpRequestCount: Int = 0
  public var eventLog: [String] = []
  public var lastError: String = ""

  private var acpListener: NWListener?
  private var mcpListener: NWListener?
  private let netQueue = DispatchQueue(label: "io.tuannx.alien-harness-desktop.protocols")
  public let router: DualProtocolRouter

  public init(router: DualProtocolRouter) {
    self.router = router
  }

  private func log(_ entry: String) {
    let safe = ADESecretMasker.mask(entry)
    eventLog.insert(safe, at: 0)
    if eventLog.count > 80 { eventLog.removeLast() }
  }

  nonisolated static let agentPath = "/mcp/agent"

  /// Address for the agent inside this app, or nil while our own server is not listening
  /// (the port could then belong to another copy of the app).
  public var agentMcpUrl: String? { mcpRunning ? "http://127.0.0.1:\(mcpPort)\(Self.agentPath)" : nil }

  public func startBoth() {
    startAcp()
    startMcp()
  }

  public func stopBoth() {
    stopAcp()
    stopMcp()
  }

  public func startAcp() {
    stopAcp()
    do {
      let params = NWParameters.tcp
      params.requiredLocalEndpoint = NWEndpoint.hostPort(
        host: NWEndpoint.Host("127.0.0.1"),
        port: NWEndpoint.Port(rawValue: acpPort) ?? .any
      )
      let listener = try NWListener(using: params)
      let r = self.router
      listener.newConnectionHandler = { [weak self] conn in
        conn.start(queue: .global(qos: .userInitiated))
        Self.serveAcpConnection(conn, router: r) { summary in
          Task { @MainActor in
            self?.acpRequestCount += 1
            self?.log("[ACP] \(summary)")
          }
        }
      }
      listener.stateUpdateHandler = { [weak self] state in
        Task { @MainActor in
          switch state {
          case .ready:
            if let p = listener.port?.rawValue { self?.acpPort = p }
            self?.acpRunning = true
            self?.log("[ACP] listening on 127.0.0.1:\(self?.acpPort ?? 7341)")
          case .failed(let err):
            self?.acpRunning = false
            self?.lastError = "ACP: \(err.localizedDescription)"
          case .cancelled:
            self?.acpRunning = false
          default:
            break
          }
        }
      }
      self.acpListener = listener
      listener.start(queue: netQueue)
    } catch {
      acpRunning = false
      lastError = "ACP start failed: \(error.localizedDescription)"
    }
  }

  public func stopAcp() {
    acpListener?.cancel()
    acpListener = nil
    acpRunning = false
  }

  public func startMcp() {
    stopMcp()
    do {
      let params = NWParameters.tcp
      params.requiredLocalEndpoint = NWEndpoint.hostPort(
        host: NWEndpoint.Host("127.0.0.1"),
        port: NWEndpoint.Port(rawValue: mcpPort) ?? .any
      )
      let listener = try NWListener(using: params)
      let r = self.router
      listener.newConnectionHandler = { [weak self] conn in
        conn.start(queue: .global(qos: .userInitiated))
        Self.serveMcpHttpConnection(conn, router: r) { summary in
          Task { @MainActor in
            self?.mcpRequestCount += 1
            self?.log("[MCP] \(summary)")
          }
        }
      }
      listener.stateUpdateHandler = { [weak self] state in
        Task { @MainActor in
          switch state {
          case .ready:
            if let p = listener.port?.rawValue { self?.mcpPort = p }
            self?.mcpRunning = true
            self?.log("[MCP] listening on http://127.0.0.1:\(self?.mcpPort ?? 7342)/mcp")
          case .failed(let err):
            self?.mcpRunning = false
            self?.lastError = "MCP: \(err.localizedDescription)"
          case .cancelled:
            self?.mcpRunning = false
          default:
            break
          }
        }
      }
      self.mcpListener = listener
      listener.start(queue: netQueue)
    } catch {
      mcpRunning = false
      lastError = "MCP start failed: \(error.localizedDescription)"
    }
  }

  public func stopMcp() {
    mcpListener?.cancel()
    mcpListener = nil
    mcpRunning = false
  }

  nonisolated private static func serveAcpConnection(
    _ conn: NWConnection,
    router: DualProtocolRouter,
    onEvent: @escaping @Sendable (String) -> Void
  ) {
    final class BufBox: @unchecked Sendable { var buf = "" }
    let box = BufBox()

    @Sendable func recvNext() {
      conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
        if let data = data, !data.isEmpty {
          box.buf.append(String(decoding: data, as: UTF8.self))
          while let nl = box.buf.firstIndex(of: "\n") {
            let line = String(box.buf[..<nl])
            box.buf = String(box.buf[box.buf.index(after: nl)...])
            let out = router.handleAcpLine(line)
            onEvent(out.summary)
            let payload = out.responses.joined(separator: "\n") + (out.responses.isEmpty ? "" : "\n")
            if let respData = payload.data(using: .utf8), !respData.isEmpty {
              conn.send(content: respData, completion: .contentProcessed { _ in })
            }
          }
        }
        if isComplete || error != nil {
          conn.cancel()
        } else {
          recvNext()
        }
      }
    }
    recvNext()
  }

  /// A web page can reach loopback too, directly or through a DNS name that points here. Browsers send
  /// Origin and Host truthfully, so refuse anything that is not local. Other clients send no Origin.
  nonisolated static func isLocalRequest(_ headerLines: [String]) -> Bool {
    for line in headerLines.dropFirst() {
      let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 2 else { continue }
      let url: String
      switch parts[0].lowercased() {
      case "origin": url = parts[1]
      case "host": url = "http://" + parts[1]
      default: continue
      }
      guard let host = URLComponents(string: url)?.host?.lowercased(),
            ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host) else { return false }
    }
    return true
  }

  nonisolated private static func serveMcpHttpConnection(
    _ conn: NWConnection,
    router: DualProtocolRouter,
    onEvent: @escaping @Sendable (String) -> Void
  ) {
    final class HttpBox: @unchecked Sendable { var buf = Data() }
    let box = HttpBox()

    @Sendable func respond(firstLine: String, body: String) {
      let httpResp: String
      if firstLine.hasPrefix("GET /health") {
        let b = "{\"ok\":true,\"protocol\":\"mcp\",\"version\":\"2025-03-26\"}"
        httpResp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(b.utf8.count)\r\nConnection: close\r\n\r\n\(b)"
        onEvent("GET /health")
      } else if firstLine.hasPrefix("POST ") {
        let agent = firstLine.hasPrefix("POST \(ProtocolServerManager.agentPath) ")
        let out = router.handleMcpLine(body, only: agent ? DualProtocolRouter.agentTools : nil)
        onEvent(out.summary)
        if let first = out.responses.first {
          httpResp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nMcp-Session-Id: ade-mcp-v1\r\nContent-Length: \(first.utf8.count)\r\nConnection: close\r\n\r\n\(first)"
        } else {
          httpResp = "HTTP/1.1 202 Accepted\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        }
      } else {
        let b = "{\"error\":\"Method Not Allowed\"}"
        httpResp = "HTTP/1.1 405 Method Not Allowed\r\nContent-Type: application/json\r\nContent-Length: \(b.utf8.count)\r\nConnection: close\r\n\r\n\(b)"
      }
      if let outData = httpResp.data(using: .utf8) {
        conn.send(content: outData, completion: .contentProcessed { _ in conn.cancel() })
      } else {
        conn.cancel()
      }
    }

    @Sendable func recvNext() {
      conn.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { data, _, isComplete, error in
        if let data = data, !data.isEmpty {
          box.buf.append(data)
        }
        let sep = Data("\r\n\r\n".utf8)
        if let range = box.buf.range(of: sep) {
          let headerStr = String(decoding: box.buf[..<range.lowerBound], as: UTF8.self)
          let headerLines = headerStr.components(separatedBy: "\r\n")
          let firstLine = headerLines.first ?? ""
          guard isLocalRequest(headerLines) else {
            onEvent("refused: not a local request")
            let resp = "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
            return
          }
          var contentLen = 0
          for line in headerLines {
            if line.lowercased().hasPrefix("content-length:") {
              let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
              contentLen = Int(val) ?? 0
            }
          }
          let bodyData = box.buf[range.upperBound...]
          if bodyData.count >= contentLen || isComplete {
            respond(firstLine: firstLine, body: String(decoding: bodyData, as: UTF8.self))
            return
          }
        }
        if isComplete || error != nil || box.buf.count > 1_048_576 {
          conn.cancel()
        } else {
          recvNext()
        }
      }
    }
    recvNext()
  }

  public func zedAcpConfigSnippet(binPath: String, workspace: String) -> String {
    """
    {
      "agent_servers": {
        "Alien Harness": {
          "type": "custom",
          "command": "\(binPath)",
          "args": ["--acp", "--workspace", "\(workspace)"]
        }
      }
    }
    """
  }

  public func mcpStdioConfigSnippet(binPath: String, workspace: String) -> String {
    """
    {
      "mcpServers": {
        "alien-harness": {
          "command": "\(binPath)",
          "args": ["--mcp", "--workspace", "\(workspace)"]
        }
      }
    }
    """
  }

  public func mcpHttpConfigSnippet() -> String {
    """
    {
      "mcpServers": {
        "alien-harness-http": {
          "type": "http",
          "url": "http://127.0.0.1:\(mcpPort)/mcp"
        }
      }
    }
    """
  }
}
