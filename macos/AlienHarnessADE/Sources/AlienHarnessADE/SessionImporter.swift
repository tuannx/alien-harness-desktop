import Foundation
import Observation
import SwiftUI

public enum SessionSourceKind: String, CaseIterable, Identifiable, Codable, Sendable {
  case alienHarness = "alien-harness"
  case claudeCode = "claude-code"
  case antigravity = "antigravity"
  case dsh = "dsh"
  case codex = "codex"
  case cursor = "cursor"
  case vscode = "vscode"
  case opencode = "opencode"
  case zed = "zed"
  case pi = "pi"

  public var id: String { rawValue }

  public var displayName: String {
    switch self {
    case .alienHarness: return "Alien Harness"
    case .claudeCode: return "Claude Code"
    case .antigravity: return "Antigravity"
    case .dsh: return "DSH"
    case .codex: return "Codex"
    case .cursor: return "Cursor"
    case .vscode: return "VS Code"
    case .opencode: return "OpenCode"
    case .zed: return "Zed"
    case .pi: return "Pi"
    }
  }

  public var shortBadge: String {
    switch self {
    case .alienHarness: return "Alien"
    case .claudeCode: return "Claude"
    case .antigravity: return "AGY"
    case .dsh: return "DSH"
    case .codex: return "Codex"
    case .cursor: return "Cursor"
    case .vscode: return "VSCode"
    case .opencode: return "OpenCode"
    case .zed: return "Zed"
    case .pi: return "Pi"
    }
  }

  public var sfSymbol: String {
    switch self {
    case .alienHarness: return "cpu.fill"
    case .claudeCode: return "sparkles"
    case .antigravity: return "atom"
    case .dsh: return "waveform.path.ecg"
    case .codex: return "terminal.fill"
    case .cursor: return "cursorarrow.rays"
    case .vscode: return "chevron.left.forwardslash.chevron.right"
    case .opencode: return "cube.transparent.fill"
    case .zed: return "bolt.fill"
    case .pi: return "circle.hexagongrid.fill"
    }
  }

  public var accentColor: Color {
    switch self {
    case .alienHarness: return Color(red: 0.10, green: 0.72, blue: 0.56)
    case .claudeCode: return Color(red: 0.85, green: 0.47, blue: 0.28)
    case .antigravity: return Color(red: 0.26, green: 0.52, blue: 0.96)
    case .dsh: return Color(red: 0.36, green: 0.42, blue: 0.98)
    case .codex: return Color(red: 0.16, green: 0.70, blue: 0.48)
    case .cursor: return Color(red: 0.58, green: 0.36, blue: 0.94)
    case .vscode: return Color(red: 0.00, green: 0.48, blue: 0.80)
    case .opencode: return Color(red: 0.90, green: 0.62, blue: 0.16)
    case .zed: return Color(red: 0.18, green: 0.68, blue: 0.86)
    case .pi: return Color(red: 0.86, green: 0.32, blue: 0.56)
    }
  }

  public func defaultPath(home: String) -> String {
    switch self {
    case .alienHarness: return "\(home)/.alien-harness"
    case .claudeCode: return "\(home)/.claude/projects"
    case .antigravity: return "\(home)/.gemini/antigravity/brain"
    case .dsh: return "\(home)/.dsh"
    case .codex: return "\(home)/.codex/sessions"
    case .cursor: return "\(home)/.cursor/chats"
    case .vscode: return "\(home)/Library/Application Support/Code/User/workspaceStorage"
    case .opencode: return "\(home)/.local/share/opencode"
    case .zed: return "\(home)/Library/Application Support/Zed/threads"
    case .pi: return "\(home)/.pi/agent/sessions"
    }
  }
}

public struct ImportedChatMessage: Identifiable, Codable, Sendable, Hashable {
  public let id: UUID
  public let role: String
  public let content: String
  public let reasoning: String
  public let timestamp: Date?

  public init(role: String, content: String, reasoning: String = "", timestamp: Date? = nil) {
    self.id = UUID()
    self.role = role
    self.content = content
    self.reasoning = reasoning
    self.timestamp = timestamp
  }
}

public struct ImportedSession: Identifiable, Codable, Sendable, Hashable {
  public let id: String
  public let title: String
  public let source: SessionSourceKind
  public let workspace: String
  public let model: String
  public let status: String
  public var pinned: Bool
  public let lastActive: Date
  public let messageCount: Int
  public let originPath: String
  public let preview: String

  public var uniqueKey: String { "\(source.rawValue)::\(id)" }

  public func relativeLastActive(now: Date = Date()) -> String {
    let sec = max(0, Int(now.timeIntervalSince(lastActive)))
    if sec < 60 { return "just now" }
    if sec < 3600 { return "\(sec / 60)m ago" }
    if sec < 86400 { return "\(sec / 3600)h ago" }
    return "\(sec / 86400)d ago"
  }
}

public enum SourceSyncState: String, Sendable {
  case pending
  case scanning
  case imported
  case empty
  case error
}

public struct SourceSyncProgress: Identifiable, Sendable {
  public var id: String { source.rawValue }
  public let source: SessionSourceKind
  public var state: SourceSyncState = .pending
  public var foundCount: Int = 0
  public var importedCount: Int = 0
  public var elapsedMs: Int = 0
  public var sourcePath: String = ""
  public var errorMessage: String = ""
}

public enum SessionTimeRange: String, CaseIterable, Identifiable, Sendable {
  case all = "All"
  case lastHour = "1h"
  case last24h = "24h"
  case last7d = "7d"
  case last30d = "30d"

  public var id: String { rawValue }

  public func cutoffDate(now: Date = Date()) -> Date? {
    switch self {
    case .all: return nil
    case .lastHour: return now.addingTimeInterval(-3600)
    case .last24h: return now.addingTimeInterval(-86400)
    case .last7d: return now.addingTimeInterval(-7 * 86400)
    case .last30d: return now.addingTimeInterval(-30 * 86400)
    }
  }
}

public enum SessionScanner {
  private static let maxBytes = 65_536
  private static let maxPerSource = 60

  public static func scan(source: SessionSourceKind, fixtureRoot: String? = nil) -> (sessions: [ImportedSession], path: String, elapsedMs: Int) {
    let start = Date()
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let basePath: String
    if let fx = fixtureRoot {
      basePath = URL(fileURLWithPath: fx).appendingPathComponent(source.rawValue).path
    } else {
      basePath = source.defaultPath(home: home)
    }

    let fm = FileManager.default
    guard fm.fileExists(atPath: basePath) else {
      return ([], basePath, Int(Date().timeIntervalSince(start) * 1000.0))
    }

    let sessions: [ImportedSession]
    switch source {
    case .claudeCode:
      sessions = scanClaudeCode(root: basePath)
    case .antigravity:
      sessions = scanAntigravity(root: basePath)
    case .dsh:
      sessions = scanDsh(root: basePath, isFixture: fixtureRoot != nil)
    case .vscode:
      sessions = scanWorkspaceStorage(source: .vscode, root: basePath)
    case .cursor:
      let alt = fixtureRoot == nil ? "\(home)/Library/Application Support/Cursor/User/workspaceStorage" : basePath
      var found = scanGenericTree(source: .cursor, root: basePath, extensions: ["jsonl", "json"])
      if alt != basePath && fm.fileExists(atPath: alt) {
        found.append(contentsOf: scanWorkspaceStorage(source: .cursor, root: alt))
      }
      sessions = found
    default:
      sessions = scanGenericTree(source: source, root: basePath, extensions: ["jsonl", "json"])
    }

    let sorted = sortByLastActive(sessions)
    let capped = Array(sorted.prefix(maxPerSource))
    return (capped, basePath, Int(Date().timeIntervalSince(start) * 1000.0))
  }

  public static func sortByLastActive(_ items: [ImportedSession]) -> [ImportedSession] {
    items.sorted { a, b in
      if a.lastActive != b.lastActive {
        return a.lastActive > b.lastActive
      }
      if a.pinned != b.pinned {
        return a.pinned && !b.pinned
      }
      if a.messageCount != b.messageCount {
        return a.messageCount > b.messageCount
      }
      return a.id < b.id
    }
  }

  private static func readBoundedString(url: URL, limit: Int = maxBytes) -> String {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
    defer { try? handle.close() }
    let data = (try? handle.read(upToCount: limit)) ?? Data()
    return String(decoding: data, as: UTF8.self)
  }

  private static func readTailBoundedString(url: URL, limit: Int = 1_048_576) -> (text: String, truncatedHead: Bool) {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return ("", false) }
    defer { try? handle.close() }
    let size = fileSize(url)
    if size > limit {
      let offset = UInt64(max(0, size - limit))
      try? handle.seek(toOffset: offset)
      let data = (try? handle.read(upToCount: limit)) ?? Data()
      return (String(decoding: data, as: UTF8.self), true)
    }
    let data = (try? handle.read(upToCount: limit)) ?? Data()
    return (String(decoding: data, as: UTF8.self), false)
  }

  private static func stripXmlWrapper(_ raw: String, tag: String) -> String {
    let open = "<\(tag)>"
    let close = "</\(tag)>"
    if let r1 = raw.range(of: open), let r2 = raw.range(of: close), r1.upperBound <= r2.lowerBound {
      return String(raw[r1.upperBound..<r2.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return raw
  }

  private static func cleanUserText(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.contains("<USER_REQUEST>") && s.contains("</USER_REQUEST>") {
      s = stripXmlWrapper(s, tag: "USER_REQUEST")
    }
    // Strip leading system-generated metadata lines if wrapping real prompt
    if s.hasPrefix("<ADDITIONAL_METADATA>") {
      if let r = s.range(of: "</ADDITIONAL_METADATA>") {
        s = String(s[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
      }
    }
    return s
  }

  private static func titleFromText(_ raw: String, fallback: String) -> String {
    let cleaned = cleanUserText(raw)
    for line in cleaned.split(whereSeparator: \.isNewline) {
      let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if t.isEmpty || t.hasPrefix("<CONTEXT_SUMMARY>") || t.hasPrefix("</") { continue }
      let clipped = t.count > 72 ? String(t.prefix(72)) + "..." : t
      return ADESecretMasker.mask(clipped)
    }
    return fallback
  }

  private static func extractTextFromContent(_ raw: Any?) -> (text: String, reasoning: String) {
    if let s = raw as? String {
      return (s, "")
    }
    if let arr = raw as? [[String: Any]] {
      var texts: [String] = []
      var thinks: [String] = []
      for item in arr {
        let kind = (item["type"] as? String)?.lowercased() ?? ""
        if kind == "thinking", let tk = item["thinking"] as? String, !tk.isEmpty {
          thinks.append(tk)
        } else if kind == "text", let tx = item["text"] as? String, !tx.isEmpty {
          texts.append(tx)
        } else if kind.isEmpty, let tx = item["text"] as? String, !tx.isEmpty {
          texts.append(tx)
        }
      }
      return (texts.joined(separator: "\n"), thinks.joined(separator: "\n"))
    }
    return ("", "")
  }

  private static func capText(_ s: String, limit: Int = 8000) -> String {
    if s.count <= limit { return s }
    return String(s.prefix(limit)) + "\n... [truncated]"
  }

  private static func parseMessageObject(_ obj: [String: Any], source: SessionSourceKind) -> ImportedChatMessage? {
    let tsRaw = (obj["timestamp"] as? String) ?? (obj["created_at"] as? String)
    let ts = parseIsoDate(tsRaw)

    // 1. Antigravity transcript.jsonl format (source: USER | MODEL | SYSTEM)
    if let srcTag = obj["source"] as? String {
      let up = srcTag.uppercased()
      if up == "USER" {
        let rawContent = (obj["content"] as? String) ?? ""
        let text = cleanUserText(rawContent)
        guard !text.isEmpty else { return nil }
        return ImportedChatMessage(role: "user", content: ADESecretMasker.mask(capText(text)), timestamp: ts)
      }
      if up == "MODEL" {
        let stepType = (obj["type"] as? String)?.uppercased() ?? ""
        let content = ((obj["content"] as? String) ?? (obj["response"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let thinking = ((obj["thinking"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Skip noisy pure tool-output GENERIC steps (raw command telemetry, not chat turns)
        if content.isEmpty && thinking.isEmpty { return nil }
        if stepType == "GENERIC" {
          if thinking.isEmpty && (content.hasPrefix("Created At:") || content.hasPrefix("Command exited with code ") || content.count < 8) {
            return nil
          }
        }
        return ImportedChatMessage(
          role: "assistant",
          content: ADESecretMasker.mask(capText(content)),
          reasoning: ADESecretMasker.mask(capText(thinking, limit: 4000)),
          timestamp: ts
        )
      }
      return nil
    }

    // 2. Claude Code *.jsonl format (type: user|assistant, message: {role, content})
    if let topType = (obj["type"] as? String)?.lowercased(),
       (topType == "user" || topType == "assistant"),
       let msg = obj["message"] as? [String: Any] {
      let role = ((msg["role"] as? String)?.lowercased() == "user") ? "user" : "assistant"
      let extracted = extractTextFromContent(msg["content"])
      let extraThink = ((msg["thinking"] as? String) ?? (msg["reasoning_content"] as? String) ?? "")
      let text = (role == "user" ? cleanUserText(extracted.text) : extracted.text).trimmingCharacters(in: .whitespacesAndNewlines)
      let think = (extracted.reasoning.isEmpty ? extraThink : extracted.reasoning).trimmingCharacters(in: .whitespacesAndNewlines)
      if text.isEmpty && think.isEmpty { return nil }
      return ImportedChatMessage(
        role: role,
        content: ADESecretMasker.mask(capText(text)),
        reasoning: ADESecretMasker.mask(capText(think, limit: 4000)),
        timestamp: ts
      )
    }

    // 3. Generic JSONL / Alien Harness / Codex / Cursor / Pi / DSH ({role, content, reasoning})
    let msgDict = (obj["message"] as? [String: Any]) ?? obj
    if let roleRaw = (msgDict["role"] as? String)?.lowercased(),
       ["user", "assistant", "system"].contains(roleRaw) {
      let extracted = extractTextFromContent(msgDict["content"])
      let extraThink = ((msgDict["reasoning"] as? String)
        ?? (msgDict["reasoning_content"] as? String)
        ?? (msgDict["thinking"] as? String) ?? "")
      let text = (roleRaw == "user" ? cleanUserText(extracted.text) : extracted.text).trimmingCharacters(in: .whitespacesAndNewlines)
      let think = (extracted.reasoning.isEmpty ? extraThink : extracted.reasoning).trimmingCharacters(in: .whitespacesAndNewlines)
      if text.isEmpty && think.isEmpty { return nil }
      return ImportedChatMessage(
        role: roleRaw,
        content: ADESecretMasker.mask(capText(text)),
        reasoning: ADESecretMasker.mask(capText(think, limit: 4000)),
        timestamp: ts
      )
    }

    return nil
  }

  /// Load real chat transcript messages (user/assistant/reasoning) for an imported session.
  /// Reads tail-biased up to 1 MiB so even multi-megabyte transcripts load in < 10 ms.
  public static func loadMessages(for session: ImportedSession, maxMessages: Int = 80) -> [ImportedChatMessage] {
    let cap = max(1, min(300, maxMessages))
    var targetUrl = URL(fileURLWithPath: session.originPath)
    // Always prefer transcript.jsonl for Antigravity if originPath happened to point at session.json
    if session.source == .antigravity && targetUrl.lastPathComponent == "session.json" {
      let transcript = targetUrl.deletingLastPathComponent().appendingPathComponent(".system_generated/logs/transcript.jsonl")
      if FileManager.default.fileExists(atPath: transcript.path) {
        targetUrl = transcript
      }
    }
    guard FileManager.default.fileExists(atPath: targetUrl.path) else { return [] }

    let (raw, truncatedHead) = readTailBoundedString(url: targetUrl, limit: 1_048_576)
    guard !raw.isEmpty else { return [] }

    var out: [ImportedChatMessage] = []
    if targetUrl.pathExtension.lowercased() == "json" {
      if let data = raw.data(using: .utf8),
         let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
        if let msgs = obj["messages"] as? [[String: Any]] {
          for m in msgs {
            if let parsed = parseMessageObject(m, source: session.source) {
              out.append(parsed)
            }
          }
        } else if let reqs = obj["requests"] as? [[String: Any]] {
          // VS Code chatSessions/*.json format
          for r in reqs {
            if let mObj = r["message"] as? [String: Any],
               let tx = (mObj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !tx.isEmpty {
              out.append(ImportedChatMessage(role: "user", content: ADESecretMasker.mask(capText(tx))))
            }
            if let respArr = r["response"] as? [[String: Any]] {
              let joined = respArr.compactMap { $0["value"] as? String }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
              if !joined.isEmpty {
                out.append(ImportedChatMessage(role: "assistant", content: ADESecretMasker.mask(capText(joined))))
              }
            }
          }
        } else if let parsed = parseMessageObject(obj, source: session.source) {
          out.append(parsed)
        }
      }
    } else {
      let lines = raw.split(separator: "\n", omittingEmptySubsequences: true)
      let startIdx = truncatedHead && lines.count > 1 ? 1 : 0
      for slice in lines[startIdx...] {
        guard let data = slice.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let parsed = parseMessageObject(obj, source: session.source) else { continue }
        out.append(parsed)
      }
    }

    if out.count > cap {
      return Array(out.suffix(cap))
    }
    return out
  }

  private static func fileMtime(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
  }

  private static func fileSize(_ url: URL) -> Int {
    (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
  }

  private static func parseIsoDate(_ raw: String?) -> Date? {
    guard let raw = raw, !raw.isEmpty else { return nil }
    let f1 = ISO8601DateFormatter()
    f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f1.date(from: raw) { return d }
    let f2 = ISO8601DateFormatter()
    return f2.date(from: raw)
  }

  private static func decodeWorkspaceName(_ folderName: String) -> String {
    let parts = folderName.split(separator: "-").map(String.init)
    if parts.count >= 2 {
      return parts.suffix(2).joined(separator: "-")
    }
    return folderName
  }

  private static func inferStatus(lastActive: Date, explicit: String? = nil) -> String {
    if let e = explicit, ["active", "idle", "archived"].contains(e.lowercased()) {
      return e.lowercased()
    }
    let age = Date().timeIntervalSince(lastActive)
    if age < 6 * 3600 { return "active" }
    if age < 7 * 86400 { return "idle" }
    return "archived"
  }

  private static func extractJsonMetadata(from text: String, fallbackTitle: String, fallbackWorkspace: String) -> (title: String, workspace: String, model: String, status: String?, pinned: Bool, lastActive: Date?, msgCount: Int, preview: String) {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
    var title = fallbackTitle
    var workspace = fallbackWorkspace
    var model = "imported"
    var status: String? = nil
    var pinned = false
    var lastActive: Date? = nil
    var preview = ""

    for line in lines.prefix(40) {
      guard let data = line.data(using: .utf8),
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
      if let t = obj["title"] as? String, !t.isEmpty { title = t }
      if let t = obj["customTitle"] as? String, !t.isEmpty { title = t }
      if let ws = obj["workspace"] as? String, !ws.isEmpty { workspace = ws }
      else if let cwd = obj["cwd"] as? String, !cwd.isEmpty {
        workspace = URL(fileURLWithPath: cwd).lastPathComponent
      }
      if let m = obj["model"] as? String, !m.isEmpty, model == "imported" { model = m }
      if let st = obj["status"] as? String, !st.isEmpty { status = st }
      if let p = obj["pinned"] as? Bool { pinned = p }
      if let ts = obj["lastActive"] as? String, let d = parseIsoDate(ts) { lastActive = d }
      else if let ts = obj["timestamp"] as? String, let d = parseIsoDate(ts) { lastActive = d }
      else if let ts = obj["created_at"] as? String, let d = parseIsoDate(ts) { lastActive = d }

      // Derive real title & preview from first human user message if no explicit title was found
      if title == fallbackTitle || preview.isEmpty {
        if let parsed = parseMessageObject(obj, source: .alienHarness) {
          if parsed.role == "user" && !parsed.content.isEmpty {
            if title == fallbackTitle {
              title = titleFromText(parsed.content, fallback: fallbackTitle)
            }
            if preview.isEmpty {
              preview = String(parsed.content.prefix(120))
            }
          } else if preview.isEmpty && !parsed.content.isEmpty {
            preview = String(parsed.content.prefix(120))
          }
        }
      }
      if let c = obj["content"] as? String, !c.isEmpty, preview.isEmpty {
        preview = String(cleanUserText(c).prefix(120))
      }
      if let msgs = obj["messages"] as? [[String: Any]] {
        if title == fallbackTitle {
          for m in msgs {
            if let pm = parseMessageObject(m, source: .alienHarness), pm.role == "user", !pm.content.isEmpty {
              title = titleFromText(pm.content, fallback: fallbackTitle)
              if preview.isEmpty { preview = String(pm.content.prefix(120)) }
              break
            }
          }
        }
        return (
          ADESecretMasker.mask(title),
          workspace,
          model,
          status,
          pinned,
          lastActive,
          msgs.count,
          ADESecretMasker.mask(preview)
        )
      }
    }

    return (
      ADESecretMasker.mask(title),
      workspace,
      model,
      status,
      pinned,
      lastActive,
      max(1, lines.count),
      ADESecretMasker.mask(preview)
    )
  }

  private static func scanClaudeCode(root: String) -> [ImportedSession] {
    let fm = FileManager.default
    let rootUrl = URL(fileURLWithPath: root)
    guard let projDirs = try? fm.contentsOfDirectory(at: rootUrl, includingPropertiesForKeys: [.isDirectoryKey]) else {
      return []
    }
    var out: [ImportedSession] = []
    for proj in projDirs {
      guard (try? proj.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
      let wsLabel = decodeWorkspaceName(proj.lastPathComponent)
      guard let entries = try? fm.contentsOfDirectory(at: proj, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else {
        continue
      }
      for entry in entries where entry.pathExtension == "jsonl" {
        let sid = entry.deletingPathExtension().lastPathComponent
        var title = "Claude session \(sid.prefix(8))"
        let siblingTitle = proj.appendingPathComponent(sid).appendingPathComponent("custom-title.json")
        if fm.fileExists(atPath: siblingTitle.path),
           let data = try? Data(contentsOf: siblingTitle),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let ct = (obj["customTitle"] as? String) ?? (obj["title"] as? String),
           !ct.isEmpty {
          title = ct
        }
        let head = readBoundedString(url: entry, limit: 65_536)
        let meta = extractJsonMetadata(from: head, fallbackTitle: title, fallbackWorkspace: wsLabel)
        let mtime = fileMtime(entry)
        let fsize = fileSize(entry)
        let effDate = meta.lastActive ?? mtime
        let approxMsgs = fsize > 16_384 ? max(meta.msgCount, fsize / 2048) : meta.msgCount
        out.append(ImportedSession(
          id: sid,
          title: meta.title,
          source: .claudeCode,
          workspace: meta.workspace,
          model: meta.model,
          status: inferStatus(lastActive: effDate, explicit: meta.status),
          pinned: meta.pinned,
          lastActive: effDate,
          messageCount: approxMsgs,
          originPath: entry.path,
          preview: meta.preview
        ))
      }
    }
    return out
  }

  private static func scanAntigravity(root: String) -> [ImportedSession] {
    let fm = FileManager.default
    let rootUrl = URL(fileURLWithPath: root)
    guard let dirs = try? fm.contentsOfDirectory(at: rootUrl, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey]) else {
      return []
    }
    let sortedDirs = dirs
      .filter { !$0.lastPathComponent.hasPrefix(".") }
      .sorted { fileMtime($0) > fileMtime($1) }
      .prefix(maxPerSource)

    var out: [ImportedSession] = []
    for dir in sortedDirs {
      let sid = dir.lastPathComponent
      let transcript = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
      let metaFile = dir.appendingPathComponent("session.json")
      let hasTranscript = fm.fileExists(atPath: transcript.path)
      let hasMeta = fm.fileExists(atPath: metaFile.path)
      guard hasTranscript || hasMeta else { continue }

      let target = hasTranscript ? transcript : metaFile
      let head = readBoundedString(url: target, limit: 65_536)
      let meta = extractJsonMetadata(from: head, fallbackTitle: "Antigravity \(sid.prefix(8))", fallbackWorkspace: "antigravity")
      var finalTitle = meta.title
      var finalWs = meta.workspace
      var finalStatus = meta.status
      var finalPinned = meta.pinned
      var finalDate = meta.lastActive
      if hasMeta && hasTranscript {
        let sHead = readBoundedString(url: metaFile, limit: 4096)
        let sMeta = extractJsonMetadata(from: sHead, fallbackTitle: finalTitle, fallbackWorkspace: finalWs)
        if finalTitle.hasPrefix("Antigravity ") && !sMeta.title.hasPrefix("Antigravity ") { finalTitle = sMeta.title }
        if finalWs == "antigravity" && sMeta.workspace != "antigravity" { finalWs = sMeta.workspace }
        if let st = sMeta.status { finalStatus = st }
        if sMeta.pinned { finalPinned = true }
        if finalDate == nil { finalDate = sMeta.lastActive }
      }
      if finalTitle.hasPrefix("Antigravity ") && hasTranscript {
        let tmpSess = ImportedSession(
          id: sid, title: finalTitle, source: .antigravity, workspace: finalWs,
          model: meta.model, status: "active", pinned: false, lastActive: Date(),
          messageCount: 1, originPath: target.path, preview: ""
        )
        let sample = loadMessages(for: tmpSess, maxMessages: 12)
        if let u = sample.first(where: { $0.role == "user" && !$0.content.isEmpty }) {
          finalTitle = titleFromText(u.content, fallback: finalTitle)
        } else if let a = sample.first(where: { $0.role == "assistant" && !$0.content.isEmpty }) {
          finalTitle = titleFromText(a.content, fallback: finalTitle)
        }
      }
      let mtime = max(fileMtime(dir), fileMtime(target))
      let effDate = finalDate ?? mtime
      let approxMsgs = hasTranscript ? max(meta.msgCount, fileSize(transcript) / 1600) : meta.msgCount
      out.append(ImportedSession(
        id: sid,
        title: finalTitle,
        source: .antigravity,
        workspace: finalWs,
        model: meta.model,
        status: inferStatus(lastActive: effDate, explicit: finalStatus),
        pinned: finalPinned,
        lastActive: effDate,
        messageCount: approxMsgs,
        originPath: target.path,
        preview: meta.preview
      ))
    }
    return out
  }

  private static func scanDsh(root: String, isFixture: Bool) -> [ImportedSession] {
    let fm = FileManager.default
    if isFixture {
      return scanGenericTree(source: .dsh, root: root, extensions: ["jsonl", "json"])
    }
    let subdirs = ["sessions", "chats", "storages"]
    var out: [ImportedSession] = []
    let skippedNames: Set<String> = ["package.json", "cordis.yml", "cordis.patch.yml", "pnpm-workspace.yaml", "tsconfig.json"]
    for sub in subdirs {
      let path = URL(fileURLWithPath: root).appendingPathComponent(sub).path
      guard fm.fileExists(atPath: path) else { continue }
      let found = scanGenericTree(source: .dsh, root: path, extensions: ["jsonl", "json"])
      for item in found {
        let name = URL(fileURLWithPath: item.originPath).lastPathComponent.lowercased()
        if skippedNames.contains(name) { continue }
        // Only keep real session files that carry chat turns or explicit preview/title
        if !loadMessages(for: item, maxMessages: 2).isEmpty || !item.preview.isEmpty {
          out.append(item)
        }
      }
    }
    return out
  }

  private static func scanWorkspaceStorage(source: SessionSourceKind, root: String) -> [ImportedSession] {
    let fm = FileManager.default
    let rootUrl = URL(fileURLWithPath: root)
    guard let dirs = try? fm.contentsOfDirectory(at: rootUrl, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey]) else {
      return []
    }
    var out: [ImportedSession] = []
    for dir in dirs.prefix(maxPerSource) {
      let wsFile = dir.appendingPathComponent("workspace.json")
      let chatDir = dir.appendingPathComponent("chatSessions")
      var wsName = dir.lastPathComponent
      if fm.fileExists(atPath: wsFile.path),
         let data = try? Data(contentsOf: wsFile),
         let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
         let folder = obj["folder"] as? String {
        wsName = URL(string: folder)?.lastPathComponent ?? folder
      }
      if fm.fileExists(atPath: chatDir.path),
         let chats = try? fm.contentsOfDirectory(at: chatDir, includingPropertiesForKeys: [.contentModificationDateKey]) {
        for c in chats where c.pathExtension == "json" || c.pathExtension == "jsonl" {
          let head = readBoundedString(url: c, limit: 8192)
          let meta = extractJsonMetadata(from: head, fallbackTitle: "\(source.displayName) \(wsName)", fallbackWorkspace: wsName)
          let effDate = meta.lastActive ?? fileMtime(c)
          out.append(ImportedSession(
            id: c.deletingPathExtension().lastPathComponent,
            title: meta.title,
            source: source,
            workspace: meta.workspace,
            model: meta.model,
            status: inferStatus(lastActive: effDate, explicit: meta.status),
            pinned: meta.pinned,
            lastActive: effDate,
            messageCount: meta.msgCount,
            originPath: c.path,
            preview: meta.preview
          ))
        }
      } else if fm.fileExists(atPath: wsFile.path) {
        let effDate = fileMtime(wsFile)
        out.append(ImportedSession(
          id: dir.lastPathComponent,
          title: "\(source.displayName): \(wsName)",
          source: source,
          workspace: wsName,
          model: "workspace",
          status: inferStatus(lastActive: effDate),
          pinned: false,
          lastActive: effDate,
          messageCount: 1,
          originPath: wsFile.path,
          preview: ""
        ))
      }
    }
    return out
  }

  private static func scanGenericTree(source: SessionSourceKind, root: String, extensions: Set<String>) -> [ImportedSession] {
    let fm = FileManager.default
    let rootUrl = URL(fileURLWithPath: root)
    guard let en = fm.enumerator(at: rootUrl, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
      return []
    }
    var files: [URL] = []
    for case let url as URL in en {
      if files.count >= 200 { break }
      if extensions.contains(url.pathExtension.lowercased()),
         (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
        files.append(url)
      }
    }
    let sortedFiles = files.sorted { fileMtime($0) > fileMtime($1) }.prefix(maxPerSource)
    var out: [ImportedSession] = []
    for file in sortedFiles {
      let sid = file.deletingPathExtension().lastPathComponent
      let head = readBoundedString(url: file, limit: 8192)
      let meta = extractJsonMetadata(
        from: head,
        fallbackTitle: "\(source.shortBadge) \(sid)",
        fallbackWorkspace: source.rawValue
      )
      let effDate = meta.lastActive ?? fileMtime(file)
      out.append(ImportedSession(
        id: sid,
        title: meta.title,
        source: source,
        workspace: meta.workspace,
        model: meta.model,
        status: inferStatus(lastActive: effDate, explicit: meta.status),
        pinned: meta.pinned,
        lastActive: effDate,
        messageCount: meta.msgCount,
        originPath: file.path,
        preview: meta.preview
      ))
    }
    return out
  }
}

public struct SessionPrefs: Codable, Sendable {
  public var customTitles: [String: String] = [:]
  public var archivedKeys: [String] = []
  public var pinnedKeys: [String] = []
  public var forkedSessions: [ImportedSession] = []

  public init() {}
}

@MainActor
@Observable
public final class SessionStore {
  public var sessions: [ImportedSession] = []
  public var sourceProgress: [SourceSyncProgress] = []
  public var isSyncing: Bool = false
  public var syncProgress: Double = 0.0
  public var currentSyncSource: String = ""
  public var lastSyncedAt: Date? = nil
  public var selectedSessionId: String? = nil

  // Multi-criteria filter state (ALWAYS sorted by lastActive descending).
  public var selectedSource: SessionSourceKind? = nil
  public var searchQuery: String = ""
  public var timeRange: SessionTimeRange = .all
  public var selectedWorkspace: String = ""
  public var selectedStatus: String = "all"
  public var archiveFilter: String = "hide" // "hide", "all", "only"
  public var pinnedOnly: Bool = false
  public var prefs: SessionPrefs = SessionPrefs()
  private let prefsUrl: URL

  public init() {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    self.sourceProgress = SessionSourceKind.allCases.map { src in
      SourceSyncProgress(source: src, sourcePath: src.defaultPath(home: home))
    }
    let dir = URL(fileURLWithPath: home).appendingPathComponent(".config/alien-harness-desktop", isDirectory: true)
    self.prefsUrl = dir.appendingPathComponent("session_prefs.json")
    if let data = try? Data(contentsOf: prefsUrl),
       let decoded = try? JSONDecoder().decode(SessionPrefs.self, from: data) {
      self.prefs = decoded
    }
  }

  public func savePrefs() {
    let dir = prefsUrl.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? enc.encode(prefs) {
      try? data.write(to: prefsUrl, options: .atomic)
      try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: prefsUrl.path)
    }
  }

  public func isArchived(_ uniqueKey: String) -> Bool {
    prefs.archivedKeys.contains(uniqueKey)
  }

  public func renameSession(uniqueKey: String, newTitle: String) {
    let clean = ADESecretMasker.mask(newTitle.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !clean.isEmpty else { return }
    prefs.customTitles[uniqueKey] = clean
    if let idx = sessions.firstIndex(where: { $0.uniqueKey == uniqueKey }) {
      let s = sessions[idx]
      sessions[idx] = ImportedSession(
        id: s.id, title: clean, source: s.source, workspace: s.workspace,
        model: s.model, status: s.status, pinned: s.pinned, lastActive: s.lastActive,
        messageCount: s.messageCount, originPath: s.originPath, preview: s.preview
      )
    }
    if let fIdx = prefs.forkedSessions.firstIndex(where: { $0.uniqueKey == uniqueKey }) {
      let f = prefs.forkedSessions[fIdx]
      prefs.forkedSessions[fIdx] = ImportedSession(
        id: f.id, title: clean, source: f.source, workspace: f.workspace,
        model: f.model, status: f.status, pinned: f.pinned, lastActive: f.lastActive,
        messageCount: f.messageCount, originPath: f.originPath, preview: f.preview
      )
    }
    savePrefs()
  }

  public func toggleArchive(uniqueKey: String) {
    if let i = prefs.archivedKeys.firstIndex(of: uniqueKey) {
      prefs.archivedKeys.remove(at: i)
    } else {
      prefs.archivedKeys.append(uniqueKey)
    }
    savePrefs()
  }

  @discardableResult
  public func forkSession(uniqueKey: String) -> ImportedSession? {
    guard let src = sessions.first(where: { $0.uniqueKey == uniqueKey }) else { return nil }
    let forkId = "fork-\(UUID().uuidString.prefix(6).lowercased())"
    let forkTitle = "\(src.title) (Fork)"
    let forked = ImportedSession(
      id: forkId, title: forkTitle, source: src.source, workspace: src.workspace,
      model: src.model, status: "active", pinned: false, lastActive: Date(),
      messageCount: src.messageCount, originPath: src.originPath, preview: src.preview
    )
    prefs.forkedSessions.insert(forked, at: 0)
    sessions.insert(forked, at: 0)
    sessions = SessionScanner.sortByLastActive(sessions)
    savePrefs()
    return forked
  }

  public var hasActiveFilters: Bool {
    selectedSource != nil
      || !searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
      || timeRange != .all
      || !selectedWorkspace.isEmpty
      || selectedStatus != "all"
      || archiveFilter != "hide"
      || pinnedOnly
  }

  public var availableWorkspaces: [String] {
    Array(Set(sessions.map(\.workspace))).filter { !$0.isEmpty }.sorted()
  }

  public var countBySource: [SessionSourceKind: Int] {
    var counts: [SessionSourceKind: Int] = [:]
    for s in sessions {
      counts[s.source, default: 0] += 1
    }
    return counts
  }

  public var selectedSession: ImportedSession? {
    guard let id = selectedSessionId else { return nil }
    return sessions.first { $0.uniqueKey == id }
  }

  public var filteredSessions: [ImportedSession] {
    let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let cutoff = timeRange.cutoffDate()
    let matches = sessions.filter { s in
      let arch = isArchived(s.uniqueKey)
      if archiveFilter == "hide" && arch { return false }
      if archiveFilter == "only" && !arch { return false }
      if let src = selectedSource, s.source != src { return false }
      if selectedStatus != "all", s.status != selectedStatus { return false }
      if pinnedOnly, !s.pinned { return false }
      if !selectedWorkspace.isEmpty, s.workspace != selectedWorkspace { return false }
      if let cut = cutoff, s.lastActive < cut { return false }
      if !q.isEmpty {
        let hit = s.title.lowercased().contains(q)
          || s.workspace.lowercased().contains(q)
          || s.model.lowercased().contains(q)
          || s.id.lowercased().contains(q)
          || s.source.displayName.lowercased().contains(q)
        if !hit { return false }
      }
      return true
    }
    return SessionScanner.sortByLastActive(matches)
  }

  public func clearFilters() {
    selectedSource = nil
    searchQuery = ""
    timeRange = .all
    selectedWorkspace = ""
    selectedStatus = "all"
    archiveFilter = "hide"
    pinnedOnly = false
  }

  public func togglePin(uniqueKey: String) {
    guard let idx = sessions.firstIndex(where: { $0.uniqueKey == uniqueKey }) else { return }
    sessions[idx].pinned.toggle()
    if sessions[idx].pinned {
      if !prefs.pinnedKeys.contains(uniqueKey) { prefs.pinnedKeys.append(uniqueKey) }
    } else {
      prefs.pinnedKeys.removeAll { $0 == uniqueKey }
    }
    savePrefs()
    sessions = SessionScanner.sortByLastActive(sessions)
  }

  public func loadMessages(for session: ImportedSession, maxMessages: Int = 80) -> [ImportedChatMessage] {
    SessionScanner.loadMessages(for: session, maxMessages: maxMessages)
  }

  public func syncAllSources(fixtureRoot: String? = nil) async {
    guard !isSyncing else { return }
    isSyncing = true
    syncProgress = 0.0
    defer {
      isSyncing = false
      currentSyncSource = ""
      lastSyncedAt = Date()
    }

    let sources = SessionSourceKind.allCases
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    self.sourceProgress = sources.map {
      SourceSyncProgress(source: $0, state: .pending, sourcePath: $0.defaultPath(home: home))
    }

    var merged: [String: ImportedSession] = [:]
    for (idx, src) in sources.enumerated() {
      currentSyncSource = src.displayName
      sourceProgress[idx].state = .scanning
      await Task.yield()

      let scanResult = SessionScanner.scan(source: src, fixtureRoot: fixtureRoot)
      var imported = 0
      for rawItem in scanResult.sessions {
        let key = rawItem.uniqueKey
        let overrideTitle = (fixtureRoot == nil) ? prefs.customTitles[key] : nil
        let isPin = (fixtureRoot == nil) ? (rawItem.pinned || prefs.pinnedKeys.contains(key)) : rawItem.pinned
        let item = (overrideTitle != nil || isPin != rawItem.pinned)
          ? ImportedSession(
              id: rawItem.id, title: overrideTitle ?? rawItem.title, source: rawItem.source,
              workspace: rawItem.workspace, model: rawItem.model, status: rawItem.status,
              pinned: isPin, lastActive: rawItem.lastActive, messageCount: rawItem.messageCount,
              originPath: rawItem.originPath, preview: rawItem.preview
            )
          : rawItem
        if let existing = merged[item.uniqueKey] {
          if item.lastActive >= existing.lastActive {
            merged[item.uniqueKey] = item
            imported += 1
          }
        } else {
          merged[item.uniqueKey] = item
          imported += 1
        }
      }
      if fixtureRoot == nil {
        for f in prefs.forkedSessions where merged[f.uniqueKey] == nil {
          merged[f.uniqueKey] = f
        }
      }

      sourceProgress[idx].sourcePath = scanResult.path
      sourceProgress[idx].foundCount = scanResult.sessions.count
      sourceProgress[idx].importedCount = imported
      sourceProgress[idx].elapsedMs = scanResult.elapsedMs
      sourceProgress[idx].state = scanResult.sessions.isEmpty ? .empty : .imported
      syncProgress = Double(idx + 1) / Double(sources.count)
      sessions = SessionScanner.sortByLastActive(Array(merged.values))
    }
  }
}
