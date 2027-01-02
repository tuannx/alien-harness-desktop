import Darwin
import Foundation
import Observation

/// A process of this user that holds at least 1 GB and serves others, over a TCP port or, like
/// many MCP servers, over a pipe (`port` is 0).
struct ADELocalServer: Equatable, Sendable {
  var pid: pid_t
  /// Start time, so a reused pid is never taken for the same process.
  var startedAt: UInt64
  var name: String
  var port: Int
  var memoryMB: Int
  var idleMinutes: Int

  var label: String { port > 0 ? "\(name) (port \(port))" : "\(name) (pid \(pid))" }
}

/// Finds large local servers and how long each has done almost nothing.
struct ADEServerScanner {
  private struct Seen {
    var startedAt: UInt64
    var cpuNs: UInt64
    var at: TimeInterval
    var activeAt: TimeInterval
  }

  private var seen: [pid_t: Seen] = [:]
  private let minBytes: UInt64
  /// Above this share of one core the process is doing work.
  static let busyShare = 0.01

  init(minBytes: UInt64 = 1_073_741_824) { self.minBytes = minBytes }

  /// `now` is seconds on any steady clock.
  mutating func scan(now: TimeInterval) -> [ADELocalServer] {
    var out: [ADELocalServer] = []
    var next: [pid_t: Seen] = [:]
    for pid in Self.allPids() where pid > 1 && pid != getpid() {
      guard let use = Self.usage(pid), use.bytes >= minBytes, let path = Self.path(pid), Self.isServerPath(path),
            let port = Self.servedPort(pid) else { continue }
      var s = Seen(startedAt: use.startedAt, cpuNs: use.cpuNs, at: now, activeAt: now)
      if let old = seen[pid], old.startedAt == use.startedAt {
        s.activeAt = Self.lastActive(oldCpuNs: old.cpuNs, oldAt: old.at, oldActiveAt: old.activeAt, cpuNs: use.cpuNs, now: now)
      }
      next[pid] = s
      out.append(ADELocalServer(
        pid: pid, startedAt: use.startedAt, name: (path as NSString).lastPathComponent, port: port,
        memoryMB: Int(use.bytes / 1_048_576), idleMinutes: Int((now - s.activeAt) / 60)))
    }
    seen = next
    return out.sorted { $0.memoryMB > $1.memoryMB }
  }

  static func lastActive(oldCpuNs: UInt64, oldAt: TimeInterval, oldActiveAt: TimeInterval, cpuNs: UInt64, now: TimeInterval) -> TimeInterval {
    let used = Double(cpuNs >= oldCpuNs ? cpuNs - oldCpuNs : 0) / 1_000_000_000
    return used > max(1, now - oldAt) * busyShare ? now : oldActiveAt
  }

  /// Desktop apps are the user's own windows, not servers. Ollama ships its server inside an app.
  static func isServerPath(_ path: String) -> Bool {
    if path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/") { return false }
    return !path.contains(".app/Contents/") || (path as NSString).lastPathComponent.contains("llama")
  }

  static func startTime(_ pid: pid_t) -> UInt64? { usage(pid)?.startedAt }

  private static func allPids() -> [pid_t] {
    var pids = [pid_t](repeating: 0, count: Int(max(0, proc_listallpids(nil, 0))) + 64)
    let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return Array(pids.prefix(max(0, min(Int(n), pids.count))))
  }

  private static let timebase: (numer: UInt64, denom: UInt64) = {
    var t = mach_timebase_info_data_t()
    mach_timebase_info(&t)
    return (UInt64(max(1, t.numer)), UInt64(max(1, t.denom)))
  }()

  /// Fails for processes of other users, which is wanted.
  private static func usage(_ pid: pid_t) -> (bytes: UInt64, cpuNs: UInt64, startedAt: UInt64)? {
    var info = rusage_info_v4()
    let rc = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    guard rc == 0 else { return nil }
    let ticks = info.ri_user_time &+ info.ri_system_time
    return (info.ri_phys_footprint, ticks / timebase.denom &* timebase.numer, info.ri_proc_start_abstime)
  }

  private static func path(_ pid: pid_t) -> String? {
    var buf = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
    return String(cString: buf)
  }

  /// The TCP port it listens on, 0 if it is fed through a pipe or local socket, nil if neither
  /// (for example a program someone runs in a terminal).
  private static func servedPort(_ pid: pid_t) -> Int? {
    var piped = false
    let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard size > 0 else { return nil }
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride + 16)
    let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
    guard got > 0 else { return nil }
    for fd in fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride) {
      if fd.proc_fd == 0 && fd.proc_fdtype == UInt32(PROX_FDTYPE_PIPE) { piped = true }
      guard fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { continue }
      var si = socket_fdinfo()
      let len = Int32(MemoryLayout<socket_fdinfo>.size)
      guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &si, len) == len else { continue }
      if fd.proc_fd == 0 && si.psi.soi_kind == Int32(SOCKINFO_UN) { piped = true }
      guard si.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
      let tcp = si.psi.soi_proto.pri_tcp
      guard tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
      return Int(UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport).byteSwapped)
    }
    return piped ? 0 : nil
  }
}

public struct ADESuggestion: Equatable, Identifiable, Sendable {
  public enum Action: String, Sendable {
    case saveMemory = "save-memory"
    case quitServer = "quit-server"
    case closeApps = "close-apps"
    case freeDisk = "free-disk"
    case keepSession = "keep-session"
  }

  public let id: String
  public let isWarning: Bool
  public let subject: String
  public let evidence: String
  public let action: Action
  public let metric: Int
}

/// One line of vitals history. Numbers only: no chat text, paths or process names.
struct ADEVitalsRecord: Codable, Equatable, Sendable {
  var t: Int
  var appMB: Int
  var swapMB: Int
  var freeDiskGB: Int
  var suggestions: Int
}

/// Measures once a minute and asks the Alien `vitals_advisor` library what is worth telling the user.
/// It never acts by itself.
@MainActor
@Observable
public final class ADEVitalsAdvisor {
  public private(set) var suggestions: [ADESuggestion] = []
  public private(set) var actionError = ""

  @ObservationIgnored private let client: HarnessRpcClient
  @ObservationIgnored private let resources: ADEResourceGovernor
  @ObservationIgnored private let directory: URL
  @ObservationIgnored private var scanner = ADEServerScanner()
  @ObservationIgnored private(set) var servers: [ADELocalServer] = []
  @ObservationIgnored private var recentAppMB: [Int] = []
  @ObservationIgnored private(set) var history: [ADEVitalsRecord] = []
  @ObservationIgnored private var dismissed: [String: Dismissal] = [:]
  @ObservationIgnored private var loop: Task<Void, Never>?
  @ObservationIgnored private var swapMB = 0

  private struct Dismissal: Codable {
    var at: Int
    var metric: Int
  }

  private static let recordEvery = 600
  /// One week at one record every 10 minutes, about 70 KB.
  private static let historyLimit = 1008

  public init(client: HarnessRpcClient, resources: ADEResourceGovernor, directory: URL? = nil) {
    self.client = client
    self.resources = resources
    self.directory = directory ?? ADEResourceGovernor.defaultConfigUrl.deletingLastPathComponent()
    if let d = try? Data(contentsOf: dismissedUrl), let v = try? JSONDecoder().decode([String: Dismissal].self, from: d) {
      dismissed = v
    }
    if let text = try? String(contentsOf: historyUrl, encoding: .utf8) {
      let dec = JSONDecoder()
      history = text.split(separator: "\n").suffix(Self.historyLimit).compactMap { try? dec.decode(ADEVitalsRecord.self, from: Data($0.utf8)) }
    }
  }

  var historyUrl: URL { directory.appendingPathComponent("vitals_history.jsonl") }
  private var dismissedUrl: URL { directory.appendingPathComponent("vitals_dismissed.json") }

  func start() {
    loop?.cancel()
    loop = Task { [weak self] in
      while !Task.isCancelled {
        self?.check()
        try? await Task.sleep(for: .seconds(60))
      }
    }
  }

  func stop() { loop?.cancel() }

  /// For the smoke test's picture only.
  func preview(_ list: [ADESuggestion]) { suggestions = list }

  func check() {
    resources.sample()
    // Our own helpers run the chat, so never offer to quit them.
    servers = scanner.scan(now: ProcessInfo.processInfo.systemUptime).filter { !Self.isOwnChild($0.pid) }
    swapMB = Self.swapUsedMB()
    recentAppMB = recentAppMB.suffix(29) + [resources.memoryMB]
    refresh()
    record(now: Int(Date().timeIntervalSince1970))
  }

  /// Asks the library again without measuring.
  private func refresh() {
    let next = client.agulKernel.adviseVitals(payload(now: Int(Date().timeIntervalSince1970)))
    if next != suggestions { suggestions = next }
  }

  private func payload(now: Int) -> [String: Any] {
    var p: [String: Any] = [
      "appMb": resources.memoryMB, "limitMb": resources.limits.memoryMB,
      "ramMb": Int(ProcessInfo.processInfo.physicalMemory / 1_048_576), "swapMb": swapMB,
      "freeDiskGb": resources.freeDiskGB, "turns": client.turnCount,
      "inputTokens": client.totalInputTokens + client.totalCacheReadTokens, "cachePct": client.cacheHitPct,
      "historyCount": recentAppMB.count, "serverCount": servers.count, "nowSec": now,
    ]
    for (i, v) in recentAppMB.enumerated() { p["h\(i)"] = v }
    for (i, s) in servers.enumerated() {
      p["s\(i).name"] = s.label
      p["s\(i).pid"] = Int(s.pid)
      p["s\(i).mb"] = s.memoryMB
      p["s\(i).idleMin"] = s.idleMinutes
    }
    for (id, d) in dismissed {
      p["dAt.\(id)"] = d.at
      p["dMetric.\(id)"] = d.metric
    }
    return p
  }

  /// Hides a suggestion for a day, or until it gets clearly worse.
  public func dismiss(_ s: ADESuggestion) {
    let now = Int(Date().timeIntervalSince1970)
    dismissed = dismissed.filter { now - $0.value.at < 86_400 }
    dismissed[s.id] = Dismissal(at: now, metric: s.metric)
    if let d = try? JSONEncoder().encode(dismissed) { try? write(d, to: dismissedUrl) }
    refresh()
  }

  public var canSaveMemory: Bool { resources.config.mode != .saveMemory }

  public func saveMemory() {
    resources.update { $0.mode = .saveMemory }
    refresh()
  }

  func server(for s: ADESuggestion) -> ADELocalServer? {
    servers.first { s.id == "idle-server-\($0.pid)" }
  }

  /// Asks the server to exit. Called only from the confirmed button.
  func quit(_ server: ADELocalServer) {
    guard ADEServerScanner.startTime(server.pid) == server.startedAt else {
      actionError = ""
      check()
      return
    }
    actionError = kill(server.pid, SIGTERM) == 0 ? "" : "Could not quit \(server.label): \(String(cString: strerror(errno)))"
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      self?.check()
    }
  }

  /// "Save disk" promises that nothing is written, so history then stays in RAM.
  func record(now: Int) {
    if let last = history.last, now - last.t < Self.recordEvery { return }
    let r = ADEVitalsRecord(
      t: now, appMB: resources.memoryMB, swapMB: swapMB, freeDiskGB: resources.freeDiskGB, suggestions: suggestions.count)
    history.append(r)
    let full = history.count > Self.historyLimit
    if full { history.removeFirst(history.count - Self.historyLimit * 9 / 10) }
    guard resources.limits.diskMB > 0 else { return }
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    let rows = full || !FileManager.default.fileExists(atPath: historyUrl.path) ? history : [r]
    var data = Data()
    for row in rows {
      guard let d = try? enc.encode(row) else { continue }
      data.append(d)
      data.append(10)
    }
    if rows.count == 1, let h = try? FileHandle(forWritingTo: historyUrl) {
      defer { try? h.close() }
      _ = try? h.seekToEnd()
      try? h.write(contentsOf: data)
    } else {
      try? write(data, to: historyUrl)
    }
  }

  private func write(_ data: Data, to url: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  /// Reply of the `ade_vitals` MCP tool.
  func report(historyCount: Int) -> String {
    let obj: [String: Any] = [
      "app": ["memoryMB": resources.memoryMB, "memoryLimitMB": resources.limits.memoryMB,
              "historyDiskMB": resources.diskBytes / 1_048_576, "mode": resources.config.mode.rawValue],
      "machine": ["ramMB": Int(ProcessInfo.processInfo.physicalMemory / 1_048_576), "swapMB": swapMB, "freeDiskGB": resources.freeDiskGB],
      "servers": servers.map { ["name": $0.name, "port": $0.port, "pid": Int($0.pid), "memoryMB": $0.memoryMB, "idleMinutes": $0.idleMinutes] as [String: Any] },
      "suggestions": suggestions.map {
        ["id": $0.id, "severity": $0.isWarning ? "warn" : "info", "subject": $0.subject, "evidence": $0.evidence, "action": $0.action.rawValue] as [String: Any]
      },
      "history": history.suffix(max(0, min(144, historyCount))).map {
        ["t": $0.t, "appMB": $0.appMB, "swapMB": $0.swapMB, "freeDiskGB": $0.freeDiskGB, "suggestions": $0.suggestions]
      },
      "note": "Read-only. Tell the user about a suggestion; do not stop a process or change a setting without their approval.",
    ]
    guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
    return String(decoding: d, as: UTF8.self)
  }

  private static func isOwnChild(_ pid: pid_t) -> Bool {
    var info = proc_bsdinfo()
    let len = Int32(MemoryLayout<proc_bsdinfo>.size)
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, len) == len && info.pbi_ppid == UInt32(getpid())
  }

  private static func swapUsedMB() -> Int {
    var x = xsw_usage()
    var size = MemoryLayout<xsw_usage>.size
    return sysctlbyname("vm.swapusage", &x, &size, nil, 0) == 0 ? Int(x.xsu_used / 1_048_576) : 0
  }
}

extension AgulDesktopKernel {
  /// Empty when the kernel is missing: no advice is better than made-up advice.
  func adviseVitals(_ fields: [String: Any]) -> [ADESuggestion] {
    var req = fields
    req["op"] = "vitals_advise"
    guard let rows = call(req)?["suggestions"] as? [[String: Any]] else { return [] }
    return rows.compactMap { r in
      guard let id = r["id"] as? String, let subject = r["subject"] as? String, let evidence = r["evidence"] as? String,
            let metric = r["metric"] as? Int, let action = (r["action"] as? String).flatMap(ADESuggestion.Action.init(rawValue:))
      else { return nil }
      return ADESuggestion(id: id, isWarning: r["severity"] as? String == "warn", subject: subject, evidence: evidence, action: action, metric: metric)
    }
  }
}
