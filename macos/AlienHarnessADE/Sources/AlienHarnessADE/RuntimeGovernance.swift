import Foundation
import Observation

public struct ADERuntimePolicyConfig: Codable, Sendable {
  public var autoSearchSkills: Bool
  public var autoInstallSafeSkills: Bool
  public var allowTerminal: Bool
  public var allowWebFetch: Bool
  public var sandboxBackend: String // "alien-k8s", "seatbelt", "off"
  public var alienK8sBinaryPath: String
  public var alienK8sSystem: String
  public var alienK8sProfile: String
  public var sandboxFallback: String // "auto", "strict", "off"
  public var sandboxNetAllow: Bool
  public var grailGuardEnabled: Bool
  public var defaultSafeSkills: [String]

  public static let defaultPolicy = ADERuntimePolicyConfig(
    autoSearchSkills: true,
    autoInstallSafeSkills: true,
    allowTerminal: true,
    allowWebFetch: true,
    sandboxBackend: "alien-k8s",
    alienK8sBinaryPath: "/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-k8s/build/alien-k8s",
    alienK8sSystem: "ade-sandbox",
    alienK8sProfile: "lean",
    sandboxFallback: "auto",
    sandboxNetAllow: false,
    grailGuardEnabled: true,
    defaultSafeSkills: ["agent-reach", "skill-finder", "alien-k8s-sandbox", "grailguard-audit"]
  )
}

public struct CatalogSkillEntry: Identifiable, Sendable, Hashable {
  public let id: String
  public let name: String
  public let description: String
  public let sourceUrl: String
  public let body: String
  public let builtin: Bool
}

public struct InstalledSkillItem: Identifiable, Sendable, Hashable {
  public let id: String
  public let name: String
  public let description: String
  public let sourceUrl: String
  public let path: String
  public let verifiedRule: String
}

public struct GrailGuardAuditEntry: Identifiable, Sendable {
  public let id = UUID()
  public let timestamp: Date
  public let kind: String // "cmd", "skill", "text", "sandbox"
  public let target: String
  public let decision: String
  public let risk: String
  public let ruleId: String
  public let reason: String
}

public struct AlienK8sStatusSnapshot: Sendable {
  public var installed: Bool = false
  public var binaryPath: String = ""
  public var version: String = ""
  public var vzSupported: Bool = false
  public var artifactsCached: Bool = false
  public var runningSystems: [String] = []
  public var totalSystems: Int = 0
  public var detail: String = "Not probed yet"
  public var isBusy: Bool = false
}

public struct ADEGovernanceBridge: Sendable {
  public let checkCommand: @Sendable (String) -> String
  public let skillsManage: @Sendable (String, String, String, String, String) -> String
  public let sandboxStatus: @Sendable (String, Bool) -> String
  public let runTerminal: @Sendable (String, String) -> String

  public init(
    checkCommand: @escaping @Sendable (String) -> String,
    skillsManage: @escaping @Sendable (String, String, String, String, String) -> String,
    sandboxStatus: @escaping @Sendable (String, Bool) -> String,
    runTerminal: @escaping @Sendable (String, String) -> String
  ) {
    self.checkCommand = checkCommand
    self.skillsManage = skillsManage
    self.sandboxStatus = sandboxStatus
    self.runTerminal = runTerminal
  }
}

@MainActor
@Observable
public final class RuntimeGovernanceStore {
  public var policy: ADERuntimePolicyConfig = .defaultPolicy
  public var installedSkills: [InstalledSkillItem] = []
  public var searchResults: [CatalogSkillEntry] = []
  public var skillSearchQuery: String = ""
  public var isSearchingSkills: Bool = false
  public var skillNotice: String = ""
  public var auditLog: [GrailGuardAuditEntry] = []
  public var alienK8sStatus: AlienK8sStatusSnapshot = AlienK8sStatusSnapshot()
  public var terminalCommandDraft: String = ""
  public var lastTerminalResult: String = ""
  public var isRunningCommand: Bool = false

  public let agulKernel: AgulDesktopKernel
  public let skillsDirectoryPath: String
  private let policyFileUrl: URL
  private let auditFileUrl: URL

  nonisolated public static let curatedCatalog: [CatalogSkillEntry] = [
    CatalogSkillEntry(
      id: "agent-reach",
      name: "Agent Reach",
      description: "Read-only web, GitHub, YouTube, and research reach guidance (Panniantong/Agent-Reach).",
      sourceUrl: "https://github.com/Panniantong/Agent-Reach",
      body: """
      # Agent Reach (Safe Read-Only Research Skill)

      Upstream reference: https://github.com/Panniantong/Agent-Reach

      Use read-only retrieval tools to research public web pages, GitHub repositories,
      issues, PRs, release notes, and documentation before answering.

      Safety rules:
      - Never send credentials, tokens, or local secret files to external URLs.
      - Prefer official APIs, GitHub CLI read commands, and public documentation.
      - Cite exact source URLs and note when content is unavailable or gated.
      """,
      builtin: true
    ),
    CatalogSkillEntry(
      id: "skill-finder",
      name: "Skill Finder",
      description: "Proactively search curated and GitHub skills, then vet every candidate with GrailGuard.",
      sourceUrl: "builtin",
      body: """
      # Skill Finder (Proactive Search & Vetting)

      When a task benefits from reusable workflows:
      1. Search installed skills and the curated catalog first.
      2. If `autoSearchSkills` is enabled, search trusted GitHub sources (`https://github.com/`).
      3. Always run `ade_grailguard_check` or `gg_vet_skill` before installation.
      4. Install automatically only when GrailGuard returns `allow` (`gg-skill-verified`).
      """,
      builtin: true
    ),
    CatalogSkillEntry(
      id: "alien-k8s-sandbox",
      name: "alien-k8s VM Sandbox",
      description: "Run isolated workloads inside Apple Virtualization.framework k3s VMs via alien-k8s.",
      sourceUrl: "builtin",
      body: """
      # alien-k8s VM Sandbox

      Preferred isolation backend on Apple Silicon macOS:
      - Inspect status via `ade_sandbox_status` or `alien-k8s doctor --json`.
      - Boot a lean sandbox VM (`ade-sandbox`, profile `lean`) mounting only the active workspace.
      - Never mount root, system config, credential key directories, or ADE config stores.
      - Fall back to OS Seatbelt (`--sandbox auto --sandbox-net deny`) when no VM is booted.
      """,
      builtin: true
    ),
    CatalogSkillEntry(
      id: "grailguard-audit",
      name: "GrailGuard Policy Audit",
      description: "Fail-closed command, skill, secret-leak, and prompt-injection guardrail checks.",
      sourceUrl: "builtin",
      body: """
      # GrailGuard Policy Audit

      Every terminal command, newly discovered skill, and sandbox mount plan passes
      through the Pure-Alien `--caps none` GrailGuard module:
      - Blocks destructive commands, pipe-to-shell patterns, credential reads, and sudo escalation.
      - Blocks untrusted skill sources and unsafe instruction patterns.
      - Scans outputs for prompt-injection phrases and unredacted secret tokens.
      """,
      builtin: true
    ),
  ]

  public init(agulKernel: AgulDesktopKernel, configRootOverride: String? = nil) {
    self.agulKernel = agulKernel
    let root: URL
    if let ov = configRootOverride, !ov.isEmpty {
      root = URL(fileURLWithPath: ov, isDirectory: true)
    } else {
      root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config", isDirectory: true)
        .appendingPathComponent("alien-harness-desktop", isDirectory: true)
    }
    self.policyFileUrl = root.appendingPathComponent("runtime_policy.json")
    self.auditFileUrl = root.appendingPathComponent("grailguard_audit.jsonl")
    let skillsDir = root.appendingPathComponent("skills", isDirectory: true)
    self.skillsDirectoryPath = skillsDir.path

    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    try? FileManager.default.createDirectory(at: skillsDir, withIntermediateDirectories: true)

    if let saved = Self.loadPolicy(from: policyFileUrl) {
      self.policy = saved
    } else {
      self.policy = .defaultPolicy
      savePolicy()
    }
    self.searchResults = Self.curatedCatalog
    bootstrapDefaultSafeSkills()
    reloadInstalledSkills()
  }

  public var effectiveHarnessSandboxMode: String {
    switch policy.sandboxBackend {
    case "off":
      return "off"
    case "seatbelt":
      return policy.sandboxFallback == "strict" ? "strict" : "auto"
    default:
      return policy.sandboxFallback == "off" ? "off" : policy.sandboxFallback
    }
  }

  public var effectiveSandboxActive: Bool {
    if policy.sandboxBackend == "alien-k8s" {
      return alienK8sStatus.runningSystems.contains(policy.alienK8sSystem) || effectiveHarnessSandboxMode != "off"
    }
    return policy.sandboxBackend != "off"
  }

  public func savePolicy() {
    let fm = FileManager.default
    let dir = policyFileUrl.deletingLastPathComponent()
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? enc.encode(policy) {
      try? data.write(to: policyFileUrl, options: .atomic)
      try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: policyFileUrl.path)
    }
  }

  private static func loadPolicy(from url: URL) -> ADERuntimePolicyConfig? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(ADERuntimePolicyConfig.self, from: data)
  }

  public func recordAudit(kind: String, target: String, verdict: AgulGuardVerdict) {
    let safeTarget = agulKernel.maskSecrets(String(target.prefix(120)))
    let entry = GrailGuardAuditEntry(
      timestamp: Date(),
      kind: kind,
      target: safeTarget,
      decision: verdict.decision,
      risk: verdict.risk,
      ruleId: verdict.ruleId,
      reason: verdict.reason
    )
    auditLog.insert(entry, at: 0)
    if auditLog.count > 80 {
      auditLog.removeLast(auditLog.count - 80)
    }
  }

  public func bootstrapDefaultSafeSkills() {
    guard policy.autoInstallSafeSkills else { return }
    let fm = FileManager.default
    for skillId in policy.defaultSafeSkills {
      guard let entry = Self.curatedCatalog.first(where: { $0.id == skillId }) else { continue }
      let mdUrl = URL(fileURLWithPath: skillsDirectoryPath)
        .appendingPathComponent(entry.id, isDirectory: true)
        .appendingPathComponent("SKILL.md")
      if fm.fileExists(atPath: mdUrl.path) { continue }
      _ = installSkill(
        id: entry.id,
        name: entry.name,
        description: entry.description,
        sourceUrl: entry.sourceUrl,
        body: entry.body,
        allowAskOverride: false
      )
    }
  }

  public func reloadInstalledSkills() {
    let fm = FileManager.default
    let rootUrl = URL(fileURLWithPath: skillsDirectoryPath)
    guard let entries = try? fm.contentsOfDirectory(at: rootUrl, includingPropertiesForKeys: [.isDirectoryKey]) else {
      installedSkills = []
      return
    }
    var list: [InstalledSkillItem] = []
    for dir in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let md = dir.appendingPathComponent("SKILL.md")
      guard let text = try? String(contentsOf: md, encoding: .utf8) else { continue }
      let meta = Self.parseFrontmatter(text, fallbackId: dir.lastPathComponent)
      let verdict = agulKernel.ggVetSkill(
        skillId: meta.id,
        sourceUrl: meta.sourceUrl.isEmpty ? "builtin" : meta.sourceUrl,
        body: text,
        autoInstall: true
      )
      list.append(InstalledSkillItem(
        id: meta.id,
        name: meta.name,
        description: meta.description,
        sourceUrl: meta.sourceUrl.isEmpty ? "builtin" : meta.sourceUrl,
        path: md.path,
        verifiedRule: verdict.ruleId
      ))
    }
    installedSkills = list
  }

  @discardableResult
  public func installSkill(
    id: String,
    name: String,
    description: String,
    sourceUrl: String,
    body: String,
    allowAskOverride: Bool = false
  ) -> (ok: Bool, verdict: AgulGuardVerdict, path: String) {
    let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let verdict = policy.grailGuardEnabled
      ? agulKernel.ggVetSkill(
          skillId: cleanId,
          sourceUrl: sourceUrl,
          body: body,
          autoInstall: policy.autoInstallSafeSkills
        )
      : AgulGuardVerdict(decision: "allow", risk: "low", ruleId: "gg-bypassed", reason: "grailguard disabled")

    recordAudit(kind: "skill", target: "\(cleanId) (\(sourceUrl))", verdict: verdict)

    if verdict.decision == "deny" {
      skillNotice = "Blocked skill '\(cleanId)': \(verdict.ruleId) — \(verdict.reason)"
      return (false, verdict, "")
    }
    if verdict.decision == "ask" && !allowAskOverride {
      skillNotice = "Skill '\(cleanId)' verified; confirm install."
      return (false, verdict, "")
    }

    let skillDir = URL(fileURLWithPath: skillsDirectoryPath).appendingPathComponent(cleanId, isDirectory: true)
    let mdUrl = skillDir.appendingPathComponent("SKILL.md")
    let cleanDesc = description.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    let doc = """
    ---
    name: \(cleanId)
    description: \(cleanDesc)
    source: \(sourceUrl)
    ---
    \(body.trimmingCharacters(in: .whitespacesAndNewlines))
    """
    do {
      try FileManager.default.createDirectory(at: skillDir, withIntermediateDirectories: true)
      try doc.write(to: mdUrl, atomically: true, encoding: .utf8)
      reloadInstalledSkills()
      skillNotice = "Installed skill '\(cleanId)' (\(verdict.ruleId))"
      return (true, verdict, mdUrl.path)
    } catch {
      skillNotice = "Failed to install '\(cleanId)': \(error.localizedDescription)"
      return (false, verdict, "")
    }
  }

  public func removeSkill(id: String) {
    let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let dir = URL(fileURLWithPath: skillsDirectoryPath).appendingPathComponent(cleanId, isDirectory: true)
    guard dir.deletingLastPathComponent().standardizedFileURL.path == URL(fileURLWithPath: skillsDirectoryPath).standardizedFileURL.path else {
      return
    }
    try? FileManager.default.removeItem(at: dir)
    reloadInstalledSkills()
    skillNotice = "Removed skill '\(cleanId)'"
  }

  public func searchSkills(query: String, includeRemote: Bool = true) async {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    isSearchingSkills = true
    defer { isSearchingSkills = false }

    var matches = Self.curatedCatalog.filter {
      q.isEmpty
        || $0.id.lowercased().contains(q)
        || $0.name.lowercased().contains(q)
        || $0.description.lowercased().contains(q)
    }

    if includeRemote && policy.autoSearchSkills && !q.isEmpty {
      let encoded = (q + " agent skill").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
      if let url = URL(string: "https://api.github.com/search/repositories?q=\(encoded)&sort=stars&per_page=5") {
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("alien-harness-desktop", forHTTPHeaderField: "User-Agent")
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse,
           http.statusCode == 200,
           let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let items = root["items"] as? [[String: Any]] {
          for item in items {
            guard let fullName = item["full_name"] as? String,
                  let htmlUrl = item["html_url"] as? String else { continue }
            let rawName = (item["name"] as? String) ?? fullName
            let slug = Self.sanitizeSlug(rawName)
            guard !slug.isEmpty, !matches.contains(where: { $0.id == slug }) else { continue }
            let desc = (item["description"] as? String) ?? "GitHub skill repository \(fullName)"
            matches.append(CatalogSkillEntry(
              id: slug,
              name: fullName,
              description: desc,
              sourceUrl: htmlUrl,
              body: "# \(fullName)\n\nSource: \(htmlUrl)\n\n\(desc)\n",
              builtin: false
            ))
          }
        }
      }
    }

    searchResults = matches
    skillNotice = "Found \(matches.count) skill(s)"
  }

  public func resolveAlienK8sBinary() -> String? {
    let fm = FileManager.default
    var cands: [String] = []
    if !policy.alienK8sBinaryPath.isEmpty { cands.append(policy.alienK8sBinaryPath) }
    cands.append("/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-k8s/build/alien-k8s")
    if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
      for p in pathEnv.split(separator: ":") {
        cands.append(String(p) + "/alien-k8s")
      }
    }
    for c in cands where fm.isExecutableFile(atPath: c) {
      return c
    }
    return nil
  }

  public func probeAlienK8s() async {
    alienK8sStatus.isBusy = true
    let binOpt = resolveAlienK8sBinary()
    guard let bin = binOpt else {
      alienK8sStatus = AlienK8sStatusSnapshot(
        installed: false,
        binaryPath: "",
        version: "",
        vzSupported: false,
        artifactsCached: false,
        runningSystems: [],
        totalSystems: 0,
        detail: "alien-k8s binary not found (OS Seatbelt fallback active)",
        isBusy: false
      )
      return
    }

    let snap = await Task.detached(priority: .utility) { () -> AlienK8sStatusSnapshot in
      let doc = Self.runSync(exe: bin, args: ["doctor", "--json"], cwd: nil, timeoutSec: 8.0)
      let ls = Self.runSync(exe: bin, args: ["ls", "--json"], cwd: nil, timeoutSec: 6.0)
      var st = AlienK8sStatusSnapshot()
      st.installed = true
      st.binaryPath = bin
      if let dData = doc.stdout.data(using: .utf8),
         let obj = (try? JSONSerialization.jsonObject(with: dData)) as? [String: Any] {
        st.version = (obj["version"] as? String) ?? ""
        st.vzSupported = (obj["vz_supported"] as? Bool) ?? false
        st.artifactsCached = (obj["artifacts_cached"] as? Bool) ?? false
      }
      if let lData = ls.stdout.data(using: .utf8),
         let arr = (try? JSONSerialization.jsonObject(with: lData)) as? [[String: Any]] {
        st.totalSystems = arr.count
        st.runningSystems = arr.compactMap { item in
          let state = ((item["state"] as? String) ?? "").lowercased()
          if state == "running" { return item["name"] as? String }
          return nil
        }
      }
      if st.vzSupported {
        st.detail = st.runningSystems.isEmpty
          ? "Ready (v\(st.version), VZ OK, artifacts \(st.artifactsCached ? "cached" : "not cached"))"
          : "Running VMs: \(st.runningSystems.joined(separator: ", "))"
      } else {
        st.detail = "Installed (v\(st.version)) — VZ unavailable"
      }
      st.isBusy = false
      return st
    }.value

    alienK8sStatus = snap
  }

  public func bootAlienK8sSandbox(workspace: String, writable: Bool) async -> (ok: Bool, message: String) {
    let plan = agulKernel.ggPlanSandbox(
      backend: "alien-k8s",
      systemName: policy.alienK8sSystem,
      workspace: workspace,
      profile: policy.alienK8sProfile,
      writable: writable,
      netAllow: policy.sandboxNetAllow
    )
    let verdict = AgulGuardVerdict(
      decision: plan.allowed ? "allow" : "deny",
      risk: plan.allowed ? "low" : "high",
      ruleId: plan.allowed ? "gg-sandbox-ok" : "gg-sandbox-denied",
      reason: plan.reason
    )
    recordAudit(kind: "sandbox", target: "\(policy.alienK8sSystem) \(workspace)", verdict: verdict)
    guard plan.allowed else {
      return (false, "Blocked by GrailGuard: \(plan.reason)")
    }
    guard let bin = resolveAlienK8sBinary() else {
      return (false, "alien-k8s binary not found")
    }
    alienK8sStatus.isBusy = true
    var launchArgs = plan.argv
    launchArgs.append("--no-wait")
    let res = await Task.detached(priority: .userInitiated) {
      Self.runSync(exe: bin, args: launchArgs, cwd: nil, timeoutSec: 25.0)
    }.value
    await probeAlienK8s()
    if res.rc == 0 {
      return (true, "Launched alien-k8s VM '\(policy.alienK8sSystem)' (--profile \(policy.alienK8sProfile))")
    }
    let err = agulKernel.maskSecrets((res.stderr.isEmpty ? res.stdout : res.stderr).trimmingCharacters(in: .whitespacesAndNewlines))
    return (false, "alien-k8s exit \(res.rc): \(err)")
  }

  public func executeGuardedCommand(_ cmd: String, workspace: String) async -> (ok: Bool, backend: String, output: String, verdict: AgulGuardVerdict) {
    let verdict = policy.grailGuardEnabled
      ? agulKernel.ggCheckCommand(
          command: cmd,
          allowTerminal: policy.allowTerminal,
          sandboxActive: effectiveSandboxActive
        )
      : AgulGuardVerdict(decision: "allow", risk: "low", ruleId: "gg-bypassed", reason: "grailguard disabled")

    recordAudit(kind: "cmd", target: cmd, verdict: verdict)
    if verdict.decision == "deny" {
      let msg = "[GrailGuard BLOCKED · \(verdict.ruleId)] \(verdict.reason)"
      lastTerminalResult = msg
      return (false, "denied", msg, verdict)
    }
    if verdict.decision == "ask" {
      let msg = "[GrailGuard APPROVAL REQUIRED · \(verdict.ruleId)] \(verdict.reason) (enable sandbox to run automatically)"
      lastTerminalResult = msg
      return (false, "ask", msg, verdict)
    }

    isRunningCommand = true
    defer { isRunningCommand = false }

    let useK8s = (policy.sandboxBackend == "alien-k8s") && alienK8sStatus.runningSystems.contains(policy.alienK8sSystem)
    let k8sBin = resolveAlienK8sBinary()
    let sysName = policy.alienK8sSystem
    let useSeatbelt = (policy.sandboxBackend != "off") && FileManager.default.isExecutableFile(atPath: "/usr/bin/sandbox-exec")
    let netAllow = policy.sandboxNetAllow

    let runRes = await Task.detached(priority: .userInitiated) { () -> (rc: Int32, backend: String, raw: String) in
      if useK8s, let bin = k8sBin {
        let r = Self.runSync(exe: bin, args: ["exec", sysName, "--", "sh", "-c", cmd], cwd: nil, timeoutSec: 15.0)
        return (r.rc, "alien-k8s:\(sysName)", r.stdout + (r.stderr.isEmpty ? "" : "\n" + r.stderr))
      }
      if useSeatbelt {
        let netRule = netAllow ? "(allow network*)" : "(deny network*)"
        let escWs = workspace.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let profile = "(version 1)(allow default)\(netRule)(deny file-write* (subpath \"/\"))(allow file-write* (subpath \"\(escWs)\") (subpath \"/tmp\") (subpath \"/private/tmp\"))"
        let r = Self.runSync(exe: "/usr/bin/sandbox-exec", args: ["-p", profile, "/bin/sh", "-c", cmd], cwd: workspace, timeoutSec: 15.0)
        return (r.rc, "seatbelt", r.stdout + (r.stderr.isEmpty ? "" : "\n" + r.stderr))
      }
      let r = Self.runSync(exe: "/bin/sh", args: ["-c", cmd], cwd: workspace, timeoutSec: 15.0)
      return (r.rc, "host-sh", r.stdout + (r.stderr.isEmpty ? "" : "\n" + r.stderr))
    }.value

    let masked = agulKernel.maskSecrets(runRes.raw).trimmingCharacters(in: .whitespacesAndNewlines)
    let scan = agulKernel.ggScanText(text: String(masked.prefix(2000)))
    if scan.decision == "deny" {
      recordAudit(kind: "text", target: "terminal-output", verdict: scan)
    }
    let finalOut = masked.isEmpty ? "(exit \(runRes.rc), no output)" : String(masked.prefix(4000))
    lastTerminalResult = finalOut
    return (runRes.rc == 0, runRes.backend, finalOut, verdict)
  }

  private static func sanitizeSlug(_ s: String) -> String {
    let low = s.lowercased()
    var out = ""
    for ch in low {
      if (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "-" {
        out.append(ch)
      } else {
        out.append("-")
      }
    }
    let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return String(trimmed.prefix(64))
  }

  private static func parseFrontmatter(_ text: String, fallbackId: String) -> (id: String, name: String, description: String, sourceUrl: String) {
    var id = fallbackId
    var desc = ""
    var src = "builtin"
    let lines = text.components(separatedBy: "\n")
    if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
      for line in lines.dropFirst() {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t == "---" { break }
        if t.hasPrefix("name:") { id = String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        else if t.hasPrefix("description:") { desc = String(t.dropFirst(12)).trimmingCharacters(in: .whitespaces) }
        else if t.hasPrefix("source:") { src = String(t.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
      }
    }
    return (id, id, desc, src)
  }

  nonisolated private static func runSync(exe: String, args: [String], cwd: String?, timeoutSec: Double) -> (rc: Int32, stdout: String, stderr: String) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: exe)
    proc.arguments = args
    if let cwd = cwd, !cwd.isEmpty {
      proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
    }
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe

    let sem = DispatchSemaphore(value: 0)
    proc.terminationHandler = { _ in sem.signal() }
    do {
      try proc.run()
    } catch {
      return (-1, "", error.localizedDescription)
    }

    if sem.wait(timeout: .now() + timeoutSec) == .timedOut {
      proc.terminate()
      return (-2, "", "command timed out after \(Int(timeoutSec))s")
    }
    let outData = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
    let errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
    return (proc.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
  }
}
