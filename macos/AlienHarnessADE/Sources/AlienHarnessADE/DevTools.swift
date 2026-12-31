import Foundation

/// Developer tools for coding agents: code graph, complexity check, and memory check.
/// This file measures; pass/fail rules live in src/plugins/dev_gate.aln.
/// Served by the ADE's MCP server and by `--mcp-dev` (these three tools only).
public final class ADEDevTools: @unchecked Sendable {
  public typealias Reply = (text: String, isError: Bool)

  /// Tools that never run project code. Safe for a read-only session.
  public static let readOnlyTools: Set<String> = ["ade_codegraph", "ade_complexity"]
  static let budgetFile = "ade-budgets.json"

  private struct Failure: Error { let message: String }

  private let kernel: AgulDesktopKernel
  private let graph = RuliteClient()
  private let lock = NSLock()

  public init(kernel: AgulDesktopKernel) {
    self.kernel = kernel
  }

  /// Returns nil when `name` is not one of these tools.
  public func call(name: String, args: [String: Any], workspace: String) -> Reply? {
    let run: (String) throws -> [String: Any]
    switch name {
    case "ade_codegraph": run = { try self.codegraph(args, root: $0) }
    case "ade_complexity": run = { try self.complexity(args, root: $0) }
    case "ade_mem_check": run = { try self.memCheck(args, root: $0) }
    default: return nil
    }
    lock.lock()
    defer { lock.unlock() }
    graph.recycle()
    do {
      let root = try Self.repoRoot(args["path"] as? String, workspace: workspace)
      return (Self.json(try run(root)), false)
    } catch let f as Failure {
      return (Self.json(["ok": false, "error": f.message]), true)
    } catch {
      return (Self.json(["ok": false, "error": error.localizedDescription]), true)
    }
  }

  // MARK: - Code graph

  private func codegraph(_ args: [String: Any], root: String) throws -> [String: Any] {
    let action = (args["action"] as? String) ?? "explore"
    let query = ((args["query"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
    let handle = try ingest(root)
    var out: [String: Any] = ["ok": true, "repo": root]
    switch action {
    case "hotspots":
      let limit = max(1, min(50, (args["limit"] as? Int) ?? 10))
      let r = try execute("graph_hotspots", ["handle": handle, "limit": limit])
      out["hotspots"] = ((r["hotspots"] as? [[String: Any]]) ?? []).map {
        Self.pick($0, ["name", "path", "line", "fan_in", "cyclomatic", "cognitive", "max_loop_depth", "loc", "in_scc", "score"])
      }
    case "explore":
      guard !query.isEmpty else { throw Failure(message: "Missing required argument: query") }
      let r = try execute("graph_explore", ["handle": handle, "query": query])
      out["matches"] = r["matches"] ?? []
      out["truncated"] = r["budget_truncated"] ?? false
    case "callers":
      guard !query.isEmpty else { throw Failure(message: "Missing required argument: query") }
      let r = try execute("graph_explore", [
        "handle": handle, "query": query, "max_matches": 10, "max_neighbors": 50, "budget_bytes": 32768,
      ])
      // The graph falls back to similar names; an impact answer about another function is worse than none.
      let all = (r["matches"] as? [[String: Any]]) ?? []
      let exact = all.filter { ($0["name"] as? String) == query }
      guard !exact.isEmpty else {
        let near = all.prefix(5).compactMap { $0["name"] as? String }
        throw Failure(message: "No symbol is named exactly '\(query)'. Similar: \(near.joined(separator: ", "))")
      }
      out["matches"] = exact.map { m -> [String: Any] in
        var item = Self.pick(m, ["name", "path", "line", "callers_total"])
        item["callers"] = ((m["callers"] as? [[String: Any]]) ?? []).map { Self.pick($0, ["name", "path", "line", "edge"]) }
        return item
      }
      out["truncated"] = r["budget_truncated"] ?? false
    default:
      throw Failure(message: "Unknown action '\(action)'. Use explore, callers, or hotspots.")
    }
    return out
  }

  /// Always reads the files as they are now, so an answer never describes code from before an edit.
  private func ingest(_ root: String) throws -> String {
    let r = try execute("graph_ingest", ["path": root, "lang": "auto"])
    let kinds = (r["nodes_by_kind"] as? [[String: Any]]) ?? []
    let functions = kinds.first { ($0["kind"] as? String) == "function" }?["count"] as? Int ?? 0
    guard functions > 0, let handle = r["handle"] as? String else {
      throw Failure(message: "The code graph found no functions in \(root). Swift and Objective-C are not supported; use text search there.")
    }
    return handle
  }

  private func execute(_ op: String, _ arguments: [String: Any]) throws -> [String: Any] {
    switch graph.execute(op: op, arguments: arguments) {
    case .success(let r): return r
    case .failure(let e): throw Failure(message: e.message)
    }
  }

  // MARK: - Complexity

  /// Compares the working tree with a commit. Fails only when a function is over a limit and got worse.
  private func complexity(_ args: [String: Any], root: String) throws -> [String: Any] {
    let base = (args["base"] as? String) ?? "HEAD"
    let commit = try Self.git(["rev-parse", "--verify", "--quiet", "--end-of-options", "\(base)^{commit}"], root)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let tmp = try Self.tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let tar = tmp + "/base.tar", tree = tmp + "/base"
    _ = try Self.git(["archive", "--format=tar", "-o", tar, commit], root)
    try FileManager.default.createDirectory(atPath: tree, withIntermediateDirectories: false)
    let untar = DevProcess.run("/usr/bin/tar", ["-xf", tar, "-C", tree], cwd: tmp, timeout: 60)
    guard untar.rc == 0 else { throw Failure(message: "Could not unpack \(base): \(untar.output.prefix(200))") }

    let head = try ingest(root)
    let old = try ingest(tree)
    let delta = try execute("arcade_delta", ["base": old, "head": head])

    var checked = 0
    var failures: [[String: Any]] = []
    var vendored = 0
    func judge(_ name: String, _ before: (Int, Int, Int), _ after: (Int, Int, Int)) throws {
      if Self.isThirdParty(name) {
        vendored += 1
        return
      }
      guard let v = kernel.devGate("dev_complexity_verdict", [
        "cyc0": before.0, "cyc1": after.0, "loop0": before.1, "loop1": after.1, "loc0": before.2, "loc1": after.2,
      ]) else { throw Failure(message: "The Alien kernel is unavailable, so nothing was judged.") }
      checked += 1
      if (v["pass"] as? Bool) != true {
        failures.append(["function": name, "rule": v["rule"] ?? "", "reason": v["reason"] ?? ""])
      }
    }
    let movers = (delta["complexity_movers"] as? [[String: Any]]) ?? []
    for m in movers {
      func pair(_ k: String) -> (Int, Int) {
        let p = m[k] as? [String: Any]
        return ((p?["base"] as? Int) ?? 0, (p?["head"] as? Int) ?? 0)
      }
      let c = pair("cyclomatic"), l = pair("max_loop_depth"), n = pair("loc")
      try judge((m["node"] as? String) ?? "?", (c.0, l.0, n.0), (c.1, l.1, n.1))
    }
    let nodes = delta["nodes"] as? [String: Any]
    let added = Set((nodes?["added"] as? [String]) ?? [])
    // One reply holds 100 functions. In a longer file, ask again for those over a limit, so only the
    // line count of simple functions can stay unknown.
    var unchecked = 0, linesUnknown = 0
    for file in Set(added.compactMap { $0.components(separatedBy: "::").first }).sorted() {
      func query(_ filter: [String: Any]) throws -> (found: [[String: Any]], missing: Int) {
        let r = try execute("graph_hotspots", ["handle": head, "path_prefix": file, "limit": 100].merging(filter) { $1 })
        let found = (r["hotspots"] as? [[String: Any]]) ?? []
        return (found, max(0, ((r["total_matched"] as? Int) ?? found.count) - found.count))
      }
      var (found, missing) = try query([:])
      if missing > 0, !Self.isThirdParty(file) {
        linesUnknown += missing
        for filter in [["min_cyclomatic": 16], ["min_loop_depth": 3]] {
          let more = try query(filter)
          found += more.found
          unchecked += more.missing
        }
      }
      var judged = Set<String>()
      for f in found where (f["path"] as? String) == file {
        let id = "\(file)::\((f["name"] as? String) ?? "")"
        guard added.contains(id), judged.insert("\(id):\(f["line"] ?? "")").inserted else { continue }
        try judge(id, (0, 0, 0), ((f["cyclomatic"] as? Int) ?? 0, (f["max_loop_depth"] as? Int) ?? 0, (f["loc"] as? Int) ?? 0))
      }
    }
    let moversTotal = (delta["complexity_movers_total"] as? Int) ?? movers.count
    unchecked += moversTotal - movers.count
    let changed = (try Self.git(["diff", "--name-only", commit], root)
      + Self.git(["ls-files", "--others", "--exclude-standard"], root)).split(separator: "\n")
    let unread = changed.filter { $0.hasSuffix(".swift") || $0.hasSuffix(".m") || $0.hasSuffix(".mm") || $0.hasSuffix(".metal") }
    return [
      "ok": true,
      "pass": failures.isEmpty && unchecked == 0,
      "base": String(commit.prefix(12)),
      "functions_checked": checked,
      "functions_not_checked": unchecked,
      "simple_functions_length_unknown": linesUnknown,
      "third_party_functions_skipped": vendored,
      "failures_total": failures.count,
      "failures": Array(failures.prefix(20)),
      "unsupported_changed_files": unread.map(String.init),
    ]
  }

  // MARK: - Memory

  private struct MemRun { let peak: Int; let rc: Int32; let timedOut: Bool; let output: String }

  /// Runs one program under a hard memory cap, inside a sandbox, and judges its peak footprint.
  private func memCheck(_ args: [String: Any], root: String) throws -> [String: Any] {
    guard let command = args["command"] as? [String], let program = command.first else {
      throw Failure(message: "command must be a list: the program, then its arguments")
    }
    let sizes = (args["sizes"] as? [Int]) ?? []
    guard sizes.isEmpty || (sizes.count == 3 && command.contains { $0.contains("{n}") }) else {
      throw Failure(message: "sizes needs exactly three values and a {n} placeholder in command")
    }
    let requested = (args["limit_mb"] as? Int) ?? 0
    let budgetName = args["budget"] as? String
    let budget = try budgetName.map { try Self.committedBudget($0, root) } ?? 0
    guard let plan = kernel.devGate("dev_mem_plan", [
      "requested": requested, "budget": budget, "program": (program as NSString).lastPathComponent,
    ]), let limitMB = plan["limit"] as? Int else {
      throw Failure(message: "The Alien kernel is unavailable, so nothing was run.")
    }
    guard (plan["single"] as? Bool) == true else {
      throw Failure(message: "'\(program)' starts other programs, and the memory cap covers one process only. Build first, then pass the built program directly.")
    }
    guard limitMB > 0, limitMB <= 1_048_576 else {
      throw Failure(message: "Give limit_mb, or a budget listed in the committed \(Self.budgetFile)")
    }
    let guardVerdict = kernel.ggCheckCommand(command: command.joined(separator: " "), allowTerminal: true, sandboxActive: true)
    guard guardVerdict.decision == "allow" else {
      throw Failure(message: "Blocked by GrailGuard (\(guardVerdict.ruleId)): \(guardVerdict.reason)")
    }
    // One limit for the whole call, below the time the harness waits for a tool.
    let deadline = Date().addingTimeInterval(Double(max(1, min(100, (args["timeout_s"] as? Int) ?? 60))))
    let limit = limitMB * 1_048_576
    let repeats = sizes.isEmpty ? max(1, min(5, (args["runs"] as? Int) ?? 3)) : 1
    let inputs: [Int?] = sizes.isEmpty ? Array(repeating: nil, count: repeats) : sizes.map { $0 }

    var runs: [[String: Any]] = []
    var peaks: [Int] = []
    var firstFailure: [String: Any]?
    var tail = ""
    for n in inputs {
      let argv = n.map { v in command.map { $0.replacingOccurrences(of: "{n}", with: String(v)) } } ?? command
      let r = try runCapped(argv, limitMB: limitMB, root: root, timeout: max(0.1, deadline.timeIntervalSinceNow))
      peaks.append(r.peak)
      var item: [String: Any] = ["peak_bytes": r.peak, "exit_code": Int(r.rc)]
      if let n { item["n"] = n }
      if r.timedOut { item["timed_out"] = true }
      runs.append(item)
      guard let v = kernel.devGate("dev_mem_verdict", ["peak": r.peak, "limit": limit, "rc": r.timedOut ? 124 : Int(r.rc)]) else {
        throw Failure(message: "The Alien kernel is unavailable, so nothing was judged.")
      }
      if (v["pass"] as? Bool) != true {
        firstFailure = Self.pick(v, ["rule", "reason"])
        tail = String(r.output.suffix(1500))
        break
      }
    }
    var out: [String: Any] = [
      "ok": true, "limit_mb": limitMB, "limit_source": budget > 0 && limitMB == budget ? "committed budget" : "request",
      "runs": runs, "scope": "the program's own process; child processes are not capped or counted",
    ]
    if firstFailure == nil, sizes.count == 3 {
      guard let v = kernel.devGate("dev_growth_verdict", [
        "n0": sizes[0], "n1": sizes[1], "n2": sizes[2], "p0": peaks[0], "p1": peaks[1], "p2": peaks[2],
        "allowed": (args["growth"] as? String) ?? "flat",
      ]) else { throw Failure(message: "The Alien kernel is unavailable, so nothing was judged.") }
      out["growth"] = v["growth"]
      if (v["pass"] as? Bool) != true { firstFailure = Self.pick(v, ["rule", "reason"]) }
    }
    out["pass"] = firstFailure == nil
    if let f = firstFailure { out["failure"] = f }
    if !tail.isEmpty { out["output_tail"] = tail }
    return out
  }

  /// `time -l` wraps `taskpolicy -m`, which replaces itself with the program, so both see the same process.
  private func runCapped(_ argv: [String], limitMB: Int, root: String, timeout: Double) throws -> MemRun {
    let tmp = try Self.tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let report = tmp + "/usage.txt"
    let home = NSHomeDirectory()
    let hidden = [".ssh", ".aws", ".gnupg", ".config", ".netrc", "Library/Keychains"].map { "(subpath \(Self.sbpl("\(home)/\($0)")))" }
    let profile = "(version 1)(allow default)(deny network*)(deny file-write*)"
      + "(allow file-write* (subpath \(Self.sbpl(root))) (subpath \(Self.sbpl(tmp))) (subpath \"/dev\"))"
      + "(deny file-write* (subpath \(Self.sbpl(root + "/.git"))) (literal \(Self.sbpl(root + "/" + Self.budgetFile))))"
      + "(deny file-read* \(hidden.joined(separator: " ")))"
    let r = DevProcess.run(
      "/usr/bin/sandbox-exec",
      ["-p", profile, "/usr/bin/time", "-l", "-o", report, "/usr/sbin/taskpolicy", "-m", String(limitMB)] + argv,
      cwd: root, timeout: timeout,
      env: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home, "TMPDIR": tmp, "LANG": "en_US.UTF-8"]
    )
    let usage = (try? String(contentsOfFile: report, encoding: .utf8)) ?? ""
    let line = usage.split(separator: "\n").first { $0.contains("peak memory footprint") }
    let peak = line.flatMap { Int($0.split(separator: " ").first ?? "") } ?? 0
    return MemRun(peak: peak, rc: r.rc, timedOut: r.timedOut, output: r.output)
  }

  /// Reads the budget from the last commit, so editing the file does not raise the limit.
  private static func committedBudget(_ name: String, _ root: String) throws -> Int {
    let text = try git(["show", "HEAD:\(budgetFile)"], root)
    let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    guard let entry = obj?[name] as? [String: Any], let mb = entry["limit_mb"] as? Int, mb > 0 else {
      throw Failure(message: "No budget named '\(name)' in the committed \(budgetFile)")
    }
    return mb
  }

  // MARK: - Shared

  /// Resolves `path` to its git repository and refuses anything outside the workspace.
  private static func repoRoot(_ path: String?, workspace: String) throws -> String {
    let ws = real(workspace)
    let target = real(path.map { $0.hasPrefix("/") ? $0 : ws + "/" + $0 } ?? ws)
    guard target == ws || target.hasPrefix(ws + "/") else {
      throw Failure(message: "path is outside the workspace \(ws)")
    }
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: target, isDirectory: &isDir), isDir.boolValue else {
      throw Failure(message: "No such folder: \(target)")
    }
    if let top = try? git(["rev-parse", "--show-toplevel"], target) {
      let r = real(top.trimmingCharacters(in: .whitespacesAndNewlines))
      return r == ws || r.hasPrefix(ws + "/") ? r : target
    }
    let kids = ((try? FileManager.default.contentsOfDirectory(atPath: target)) ?? []).sorted()
      .filter { FileManager.default.fileExists(atPath: "\(target)/\($0)/.git") }
    throw Failure(message: "\(target) is not a git repository. Set path to one"
      + (kids.isEmpty ? "." : ": \(kids.prefix(20).joined(separator: ", "))"))
  }

  /// `name` is a path, or path::function.
  private static func isThirdParty(_ name: String) -> Bool {
    name.split(separator: "/").dropLast().contains { ["third_party", "vendor", "node_modules"].contains($0) }
  }

  private static func real(_ p: String) -> String {
    guard let c = realpath(p, nil) else { return (p as NSString).standardizingPath }
    defer { free(c) }
    return String(cString: c)
  }

  private static func git(_ args: [String], _ root: String) throws -> String {
    let r = DevProcess.run("/usr/bin/git", ["-C", root] + args, cwd: root, timeout: 60)
    guard r.rc == 0 else { throw Failure(message: "git \(args.first ?? "") failed: \(r.output.prefix(300))") }
    return r.output
  }

  private static func tempDir() throws -> String {
    let p = NSTemporaryDirectory() + "ade-dev-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    return real(p)
  }

  private static func sbpl(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  private static func pick(_ d: [String: Any], _ keys: [String]) -> [String: Any] {
    d.filter { keys.contains($0.key) }
  }

  static func json(_ obj: Any) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
    return String(decoding: d, as: UTF8.self)
  }

  // MARK: - The agent inside the app

  static let workspaceEnv = "ADE_DEV_WORKSPACE"
  static let accessEnv = "ADE_DEV_ACCESS"

  /// Harness flags that give the in-app agent these tools, plus the environment they need.
  /// The memory check runs project code, so it is offered only when the session may already write and run commands.
  static func harnessAttachment(plan: [String], workspace: String) -> (args: [String], env: [String: String]) {
    guard let exe = Bundle.main.executablePath, !exe.contains(where: \.isWhitespace), RuliteClient.binary() != nil else {
      return ([], [:])
    }
    let full = plan.contains("--allow-write") && plan.contains("--allow-bash")
    return (
      ["--mcp-stdio", "ade-dev=\(exe) --mcp-dev", "--mcp-env", workspaceEnv, "--mcp-env", accessEnv,
       "--mcp-timeout-ms", "120000"],
      [workspaceEnv: workspace, accessEnv: full ? "full" : "read"]
    )
  }

  /// `--mcp-dev`: these tools over stdio. ADE_DEV_ACCESS=read leaves out the one that runs code.
  public func runStdio(workspace: String, readOnly: Bool) {
    let allowed = Self.schema.filter { !readOnly || Self.readOnlyTools.contains(($0["name"] as? String) ?? "") }
    let names = Set(allowed.compactMap { $0["name"] as? String })
    while let line = Swift.readLine(strippingNewline: true) {
      guard let req = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
            let method = req["method"] as? String, let id = req["id"] else { continue }
      let params = (req["params"] as? [String: Any]) ?? [:]
      var body: [String: Any] = ["jsonrpc": "2.0", "id": id]
      switch method {
      case "initialize":
        let asked = (params["protocolVersion"] as? String) ?? ""
        body["result"] = [
          "protocolVersion": asked == "2024-11-05" ? asked : "2025-03-26",
          "capabilities": ["tools": ["listChanged": false]],
          "serverInfo": ["name": "alien-harness-ade-dev", "version": "0.1.0"],
        ] as [String: Any]
      case "ping": body["result"] = [String: Any]()
      case "tools/list": body["result"] = ["tools": allowed]
      case "tools/call":
        let name = (params["name"] as? String) ?? ""
        if names.contains(name), let r = call(name: name, args: (params["arguments"] as? [String: Any]) ?? [:], workspace: workspace) {
          body["result"] = ["content": [["type": "text", "text": ADESecretMasker.mask(r.text)]], "isError": r.isError] as [String: Any]
        } else {
          body["error"] = ["code": -32602, "message": "Unknown tool: \(name)"] as [String: Any]
        }
      default: body["error"] = ["code": -32601, "message": "Method not found: \(method)"] as [String: Any]
      }
      try? FileHandle.standardOutput.write(contentsOf: Data((Self.json(body) + "\n").utf8))
    }
  }

  public static var schema: [[String: Any]] { [
    [
      "name": "ade_codegraph",
      "description": "Find code by structure instead of text search. explore: a symbol, its callers and callees. callers: every caller of an exact symbol name, before you change it. hotspots: the most complex, most used functions. Always reads current files. No Swift or Objective-C.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "enum": ["explore", "callers", "hotspots"]],
          "query": ["type": "string", "description": "Symbol or path (explore, callers)"],
          "path": ["type": "string", "description": "Repository folder inside the workspace (default: the workspace)"],
          "limit": ["type": "integer", "description": "hotspots: how many (default 10)"],
        ],
        "required": ["action"],
      ],
    ],
    [
      "name": "ade_complexity",
      "description": "Run after editing. Compares the working tree with a commit and fails if a function went over 15 branches, loop depth 2 or 150 lines and got worse. Older debt passes; third_party, vendor and node_modules are skipped.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "base": ["type": "string", "description": "Commit to compare with (default HEAD)"],
          "path": ["type": "string", "description": "Repository folder inside the workspace"],
        ],
      ],
    ],
    [
      "name": "ade_mem_check",
      "description": "Run a built program under a hard memory cap, without network, and report peak footprint. Give sizes with {n} in command to check that memory does not grow with input. Not for shells or build tools.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "command": ["type": "array", "items": ["type": "string"], "description": "Program, then arguments"],
          "limit_mb": ["type": "integer", "description": "Cap in MiB. Cannot exceed the budget when one is named"],
          "budget": ["type": "string", "description": "Entry in the committed ade-budgets.json"],
          "runs": ["type": "integer", "description": "Repeats, 1 to 5 (default 3)"],
          "sizes": ["type": "array", "items": ["type": "integer"], "description": "Three rising values for {n}"],
          "growth": ["type": "string", "enum": ["flat", "linear"], "description": "Allowed growth (default flat)"],
          "timeout_s": ["type": "integer", "description": "For the whole call (default 60, max 100)"],
          "path": ["type": "string", "description": "Repository folder inside the workspace"],
        ],
        "required": ["command"],
      ],
    ],
  ] }
}

/// Runs a child process with a time limit. Output goes to a file, so a chatty child cannot block.
enum DevProcess {
  static func run(_ exe: String, _ args: [String], cwd: String, timeout: Double, env: [String: String]? = nil)
    -> (rc: Int32, output: String, timedOut: Bool)
  {
    let log = NSTemporaryDirectory() + "ade-dev-out-" + UUID().uuidString
    FileManager.default.createFile(atPath: log, contents: nil, attributes: [.posixPermissions: 0o600])
    defer { try? FileManager.default.removeItem(atPath: log) }
    guard let h = FileHandle(forWritingAtPath: log) else { return (-1, "cannot create output file", false) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    if let env { p.environment = env }
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = h
    p.standardError = h
    let done = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in done.signal() }
    do { try p.run() } catch { return (-1, error.localizedDescription, false) }
    var timedOut = false
    if done.wait(timeout: .now() + timeout) == .timedOut {
      timedOut = true
      // Foundation gives each child its own process group; stop the whole group.
      if getpgid(p.processIdentifier) == p.processIdentifier { kill(-p.processIdentifier, SIGKILL) } else { p.terminate() }
      done.wait()
    }
    try? h.close()
    let data = (try? Data(contentsOf: URL(fileURLWithPath: log), options: .mappedIfSafe)) ?? Data()
    return (p.terminationStatus, String(decoding: data.suffix(4_194_304), as: UTF8.self), timedOut)
  }
}

/// One long-lived `rulite-mcp` child. Handles are never reused across calls, so the child is
/// replaced now and then to give their memory back.
final class RuliteClient {
  struct CallError: Error { let message: String }

  private var process: Process?
  private var input: FileHandle?
  private var output: FileHandle?
  private var buffer = Data()
  private var nextId = 0
  private var ingests = 0

  deinit { stop() }

  static func binary() -> String? {
    let env = ProcessInfo.processInfo.environment
    let dirs = (env["PATH"] ?? "").split(separator: ":").map(String.init)
    let options = [env["ADE_RULITE_BIN"], NSHomeDirectory() + "/.local/bin/rulite-mcp"].compactMap { $0 } + dirs.map { $0 + "/rulite-mcp" }
    return options.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// Call between tool calls, never inside one: it drops every handle.
  func recycle() {
    if ingests >= 16 { stop() }
  }

  func execute(op: String, arguments: [String: Any]) -> Result<[String: Any], CallError> {
    if op == "graph_ingest" { ingests += 1 }
    if process?.isRunning != true, let e = start() { return .failure(e) }
    guard let r = request("tools/call", ["name": "rulite.execute", "arguments": ["op": op, "arguments": arguments]]) else {
      stop()
      return .failure(CallError(message: "The code graph server stopped or took over 60 seconds."))
    }
    guard let result = r["result"] as? [String: Any],
          let content = (result["content"] as? [[String: Any]])?.first,
          let text = content["text"] as? String else { return .failure(CallError(message: "Unexpected code graph reply")) }
    if (result["isError"] as? Bool) == true { return .failure(CallError(message: text)) }
    guard let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
      return .failure(CallError(message: "Unexpected code graph reply"))
    }
    return .success(obj)
  }

  private func start() -> CallError? {
    stop()
    guard let bin = Self.binary() else {
      return CallError(message: "rulite-mcp was not found. Install it in ~/.local/bin or set ADE_RULITE_BIN.")
    }
    let p = Process()
    let i = Pipe(), o = Pipe()
    p.executableURL = URL(fileURLWithPath: bin)
    p.standardInput = i
    p.standardOutput = o
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return CallError(message: "Could not start rulite-mcp: \(error.localizedDescription)") }
    process = p
    input = i.fileHandleForWriting
    output = o.fileHandleForReading
    guard request("initialize", [
      "protocolVersion": "2025-03-26", "capabilities": [String: Any](),
      "clientInfo": ["name": "alien-harness-desktop", "version": "1"],
    ]) != nil else {
      stop()
      return CallError(message: "rulite-mcp did not answer")
    }
    try? input?.write(contentsOf: Data("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n".utf8))
    return nil
  }

  private func stop() {
    try? input?.close()
    if let p = process, p.isRunning { p.terminate() }
    process = nil
    input = nil
    output = nil
    buffer.removeAll()
    ingests = 0
  }

  private func request(_ method: String, _ params: [String: Any]) -> [String: Any]? {
    nextId += 1
    guard let input, let output,
          var line = try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": nextId, "method": method, "params": params])
    else { return nil }
    line.append(10)
    guard (try? input.write(contentsOf: line)) != nil else { return nil }
    let deadline = Date().addingTimeInterval(60)
    while true {
      while let nl = buffer.firstIndex(of: 10) {
        let row = Data(buffer[..<nl])
        buffer = Data(buffer[(nl + 1)...])
        if let obj = (try? JSONSerialization.jsonObject(with: row)) as? [String: Any], (obj["id"] as? Int) == nextId { return obj }
      }
      var pfd = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
      let left = Int32(deadline.timeIntervalSinceNow * 1000)
      guard left > 0, poll(&pfd, 1, left) > 0 else { return nil }
      let chunk = output.availableData
      if chunk.isEmpty { return nil }
      buffer.append(chunk)
    }
  }
}
