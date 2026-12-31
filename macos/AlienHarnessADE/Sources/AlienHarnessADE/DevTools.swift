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
  /// End of the current call. The harness gives up on a tool after 120 seconds.
  private var deadline = Date.distantFuture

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
    deadline = Date().addingTimeInterval(100)
    graph.deadline = deadline
    do {
      // Foundation aborts the whole app on a NUL in a process argument.
      guard !Self.hasNul(args) else { throw Failure(message: "Arguments must not contain NUL characters") }
      let root = try self.repoRoot(try Self.arg(args, "path"), workspace: workspace)
      return (Self.json(try run(root)), false)
    } catch let f as Failure {
      return (Self.json(["ok": false, "error": f.message]), true)
    } catch {
      return (Self.json(["ok": false, "error": error.localizedDescription]), true)
    }
  }

  // MARK: - Code graph

  private func codegraph(_ args: [String: Any], root: String) throws -> [String: Any] {
    let action = try Self.arg(args, "action") ?? "explore"
    let query = (try Self.arg(args, "query") ?? "").trimmingCharacters(in: .whitespaces)
    let handle = try ingest(root)
    var out: [String: Any] = ["ok": true, "repo": root]
    switch action {
    case "hotspots":
      let limit = max(1, min(50, try Self.arg(args, "limit") ?? 10))
      let r = try execute("graph_hotspots", ["handle": handle, "limit": limit])
      out["hotspots"] = ((r["hotspots"] as? [[String: Any]]) ?? []).map {
        Self.pick($0, ["name", "path", "line", "fan_in", "cyclomatic", "cognitive", "max_loop_depth", "loc", "in_scc", "score"])
      }
    case "explore":
      guard !query.isEmpty else { throw Failure(message: "Missing required argument: query") }
      let r = try execute("graph_explore", ["handle": handle, "query": query])
      let shown = (r["matches"] as? [[String: Any]]) ?? []
      let total = max(shown.count, (r["total_candidates"] as? Int) ?? 0)
      out["matches"] = shown
      out["matches_total"] = total
      out["truncated"] = total > shown.count || shown.contains { Self.neighborsCut($0, ["callers", "callees"]) }
    case "callers":
      guard !query.isEmpty else { throw Failure(message: "Missing required argument: query") }
      let r = try execute("graph_explore", [
        "handle": handle, "query": query, "max_matches": 25, "max_neighbors": 50, "budget_bytes": 65536,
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
      // Definitions that did not fit are listed by place, so none goes missing without a word.
      let named = try execute("graph_lookup", ["handle": handle, "name": query, "exact": true])
      let detailed = Set(exact.compactMap { $0["id"] as? Int })
      let others = ((named["nodes"] as? [[String: Any]]) ?? []).filter {
        ($0["name"] as? String) == query && !detailed.contains(($0["id"] as? Int) ?? -1)
      }
      let cutLookup = (named["truncated"] as? Bool) ?? false
      out["definitions_total"] = max(exact.count + others.count, (named["matches"] as? Int) ?? 0)
      if !others.isEmpty {
        out["definitions_without_callers_shown"] = others.map { "\(($0["path"] as? String) ?? "?"):\(($0["line"] as? Int) ?? 0)" }
      }
      out["truncated"] = !others.isEmpty || cutLookup || exact.contains { Self.neighborsCut($0, ["callers"]) }
    default:
      throw Failure(message: "Unknown action '\(action)'. Use explore, callers, or hotspots.")
    }
    return out
  }

  /// True when a match has more neighbors of the given kinds than its lists show.
  private static func neighborsCut(_ m: [String: Any], _ kinds: [String]) -> Bool {
    kinds.contains { ((m["\($0)_total"] as? Int) ?? 0) > ((m[$0] as? [Any])?.count ?? 0) }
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

  private struct Metrics { let branches: Int; let loops: Int; let lines: Int }

  /// Compares the working tree with a commit. Fails only when a function is over a limit and got worse.
  /// Test code, and small steps in functions that were already over a limit, are warnings.
  /// Only changed files are copied out and measured, so submodules, nested checkouts and ignored
  /// files never count as new code.
  private func complexity(_ args: [String: Any], root: String) throws -> [String: Any] {
    let base: String = try Self.arg(args, "base") ?? "HEAD"
    guard kernel.devGate("dev_mem_plan", [:]) != nil else {
      throw Failure(message: "The Alien kernel is unavailable, so nothing was judged.")
    }
    let commit = try git(["rev-parse", "--verify", "--quiet", "--end-of-options", "\(base)^{commit}"], root)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let tmp = try Self.tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let changed = try copyChanged(commit: commit, root: root, to: tmp)

    let old = try measure(tmp + "/base", files: changed.before, names: changed.names)
    let new = try measure(tmp + "/head", files: changed.after, names: changed.names)

    // A function that left its old place may only have moved, so its old numbers still count.
    // Numbers from test code do not count for product code, where the limits are strict.
    func movedKey(_ key: String) -> String {
      (Self.isTest(key.components(separatedBy: "::")[0]) ? "test:" : "") + Self.shortName(key)
    }
    var moved: [String: [Metrics]] = [:]
    for (key, list) in old.functions where new.functions[key] == nil {
      moved[movedKey(key), default: []] += list
    }
    var checked = 0
    var hiddenLengths = 0
    var failures: [[String: Any]] = [], warnings: [[String: Any]] = []
    for (key, list) in new.functions.sorted(by: { $0.key < $1.key }) {
      let file = key.components(separatedBy: "::")[0]
      // Overloads share a name: compare the busiest with the busiest, and so on.
      func busiestFirst(_ m: [Metrics]) -> [Metrics] { m.sorted { ($0.branches, $0.lines) > ($1.branches, $1.lines) } }
      var olds = busiestFirst(old.functions[key] ?? [])
      if olds.isEmpty, let candidates = moved[movedKey(key)] {
        // Each old function explains one new one.
        olds = Array(busiestFirst(candidates).prefix(list.count))
        moved[movedKey(key)] = Array(busiestFirst(candidates).dropFirst(list.count))
      }
      for (i, f) in busiestFirst(list).enumerated() {
        // In a long file, the old length of a simple function can be unknown; do not call it new.
        let unseen = Metrics(branches: 0, loops: 0, lines: old.longFiles.contains(file) ? f.lines : 0)
        let o = i < olds.count ? olds[i] : unseen
        if i >= olds.count, unseen.lines > 150 { hiddenLengths += 1 }
        guard let v = kernel.devGate("dev_complexity_verdict", [
          "cyc0": o.branches, "cyc1": f.branches, "loop0": o.loops, "loop1": f.loops, "loc0": o.lines, "loc1": f.lines,
          "test": Self.isTest(file) ? 1 : 0,
        ]) else { throw Failure(message: "The Alien kernel is unavailable, so nothing was judged.") }
        checked += 1
        if (v["pass"] as? Bool) != true {
          let item: [String: Any] = ["function": key, "rule": v["rule"] ?? "", "reason": v["reason"] ?? ""]
          if (v["advisory"] as? Bool) == true { warnings.append(item) } else { failures.append(item) }
        }
      }
    }
    // The graph skips files that are not UTF-8 without a word. A file that had functions before is not "without functions".
    func hadFunctions(_ f: String) -> Bool { old.filesMeasured.contains(f) || old.filesPartial.contains(f) }
    let missed = changed.after.filter { !new.filesMeasured.contains($0) }
    let notJudged = missed.filter { new.filesPartial.contains($0) || changed.notText.contains($0) || hadFunctions($0) }
    let unread = Array(Set(missed).subtracting(notJudged)).sorted()
    let lengthUnknown = new.lengthUnknown + hiddenLengths
    var out: [String: Any] = [
      "ok": true,
      "pass": failures.isEmpty,
      "complete": notJudged.isEmpty && lengthUnknown == 0,
      "base": String(commit.prefix(12)),
      "functions_checked": checked,
      "failures_total": failures.count,
      "failures": Array(failures.prefix(20)),
    ]
    if !warnings.isEmpty {
      out["warnings_total"] = warnings.count
      out["warnings"] = Array(warnings.prefix(10))
    }
    if !notJudged.isEmpty {
      out["files_not_judged_total"] = notJudged.count
      out["files_not_judged"] = Array(notJudged.prefix(20))
    }
    if lengthUnknown > 0 { out["functions_length_unknown"] = lengthUnknown }
    if changed.thirdParty > 0 { out["third_party_files_skipped"] = changed.thirdParty }
    if !unread.isEmpty { out["note"] = Self.unreadNote(unread) }
    return out
  }

  /// One line for files the graph cannot read, such as Swift, or that have no functions.
  private static func unreadNote(_ files: [String]) -> String {
    let counts = Dictionary(grouping: files) { ($0 as NSString).pathExtension.lowercased() }.mapValues(\.count)
    let parts = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { "\($0.value) .\($0.key)" }
    let names = files.prefix(10).joined(separator: ", ") + (files.count > 10 ? " and \(files.count - 10) more" : "")
    return "Not measured, review them yourself: \(parts.joined(separator: ", ")): \(names) (language not supported, or no named functions found)"
  }

  /// Test code by folder or file name.
  static func isTest(_ path: String) -> Bool {
    let parts = path.lowercased().split(separator: "/").map(String.init)
    if parts.dropLast().contains(where: { ["test", "tests", "__tests__"].contains($0) }) { return true }
    let stem = ((parts.last ?? "") as NSString).deletingPathExtension
    return stem.hasPrefix("test_") || ["_test", "_tests", ".test", ".spec"].contains { stem.hasSuffix($0) }
  }

  private static func shortName(_ key: String) -> String {
    key.components(separatedBy: "::").last ?? key
  }

  /// Reads every function in `files`. A file counts as measured only when each function found has real numbers.
  private func measure(_ tree: String, files: [String], names: [String: String]) throws
    -> (functions: [String: [Metrics]], filesMeasured: Set<String>, filesPartial: Set<String>, longFiles: Set<String>, lengthUnknown: Int)
  {
    guard !files.isEmpty else { return ([:], [], [], [], 0) }
    let handle = try execute("graph_ingest", ["path": tree, "lang": "auto"])["handle"] as? String ?? ""
    var functions: [String: [Metrics]] = [:]
    var measured = Set<String>(), partial = Set<String>()
    var longFiles = Set<String>()
    var lengthUnknown = 0
    for file in files {
      guard let name = names[file] else { continue }
      func query(_ filter: [String: Any]) throws -> (found: [[String: Any]], missing: Int) {
        let r = try execute("graph_hotspots", ["handle": handle, "path_prefix": name, "limit": 100].merging(filter) { $1 })
        let found = (r["hotspots"] as? [[String: Any]]) ?? []
        return (found, max(0, ((r["total_matched"] as? Int) ?? found.count) - found.count))
      }
      // One reply holds 100 functions. In a longer file, ask again for those over a limit, so only the
      // line count of simple functions can stay unknown.
      var (found, missing) = try query(["min_cyclomatic": 0])
      var overLimitMissing = 0
      if missing > 0 {
        lengthUnknown += missing
        longFiles.insert(file)
        for filter in [["min_cyclomatic": 16], ["min_cyclomatic": 0, "min_loop_depth": 3]] {
          let more = try query(filter)
          found += more.found
          overLimitMissing += more.missing
        }
      }
      var seen = Set<Int>()
      var real = 0, empty = 0
      for f in found where (f["path"] as? String) == name {
        guard let node = f["node"] as? Int, seen.insert(node).inserted else { continue }
        let m = Metrics(branches: (f["cyclomatic"] as? Int) ?? 0, loops: (f["max_loop_depth"] as? Int) ?? 0, lines: (f["loc"] as? Int) ?? 0)
        // Some languages list a function without measuring it.
        if m.branches == 0 { empty += 1; continue }
        real += 1
        let stem = (name as NSString).deletingPathExtension
        let own = ((f["fqn"] as? String) ?? (f["name"] as? String) ?? "?").components(separatedBy: "::").filter { $0 != name && $0 != stem }
        functions[([file] + own).joined(separator: "::"), default: []].append(m)
      }
      if real > 0, empty == 0, overLimitMissing == 0 { measured.insert(file) } else if real + empty > 0 { partial.insert(file) }
    }
    return (functions, measured, partial, longFiles, lengthUnknown)
  }

  private static let codeExtensions: Set<String> = [
    "aln", "als", "rs", "ts", "tsx", "mts", "cts", "js", "jsx", "mjs", "cjs", "kt", "kts", "java", "py", "go", "c", "h", "cc", "cpp", "cxx",
    "hpp", "hh", "cu", "php", "swift", "m", "mm", "metal", "cs", "rb", "sh", "bash", "zsh", "zig", "lua", "scala", "hs", "ml",
    "ex", "exs", "erl", "dart", "r", "jl", "pl", "vue", "svelte",
  ]

  /// Copies changed code files into `to`/base and `to`/head. Reads raw blobs and raw files:
  /// `git diff` and `git archive` would apply filters and attributes, which a repository can use to run commands.
  /// Copies get generated names: a path stored in git may contain `..` and point anywhere.
  private func copyChanged(commit: String, root: String, to tmp: String) throws
    -> (before: [String], after: [String], names: [String: String], notText: Set<String>, thirdParty: Int)
  {
    let fm = FileManager.default
    func isCode(_ p: String) -> Bool { Self.codeExtensions.contains((p as NSString).pathExtension.lowercased()) }
    var third = Set<String>()
    var blobs: [(path: String, oid: String)] = []
    for row in try git(["ls-tree", "-r", "-z", commit], root).split(separator: "\0") {
      let parts = row.split(separator: "\t", maxSplits: 1)
      let meta = parts[0].split(separator: " ")
      guard parts.count == 2, meta.count == 3, meta[0].hasPrefix("100"), isCode(String(parts[1])) else { continue }
      blobs.append((String(parts[1]), String(meta[2])))
    }
    let listed = try git(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], root)
    // A tracked folder may have been replaced by a link that leads outside the repository.
    var plainFolders: [String: Bool] = [:]
    func isPlain(_ folder: String) -> Bool {
      if folder.isEmpty { return true }
      if let known = plainFolders[folder] { return known }
      let v = Self.real(root + "/" + folder).lowercased() == (root + "/" + folder).lowercased()
      plainFolders[folder] = v
      return v
    }
    let head = Set(listed.split(separator: "\0").map(String.init).filter(isCode)).filter {
      var st = stat()
      return lstat(root + "/" + $0, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG && isPlain(($0 as NSString).deletingLastPathComponent)
    }
    let ids = tmp + "/ids"
    try blobs.map { $0.oid + "\n" }.joined().write(toFile: ids, atomically: false, encoding: .utf8)
    let raw = try gitData(["cat-file", "--batch"], root, input: ids)

    var names: [String: String] = [:]
    for tree in ["base", "head"] { try fm.createDirectory(atPath: "\(tmp)/\(tree)", withIntermediateDirectories: false) }
    func put(_ data: Data, _ tree: String, _ path: String) throws {
      let name = names[path] ?? String(format: "f%07d.", names.count) + (path as NSString).pathExtension.lowercased()
      names[path] = name
      try data.write(to: URL(fileURLWithPath: "\(tmp)/\(tree)/\(name)"))
    }
    var before: [String] = [], after: [String] = [], same = Set<String>(), notText = Set<String>()
    var at = raw.startIndex
    for (path, oid) in blobs {
      guard let nl = raw[at...].firstIndex(of: 10) else { throw Failure(message: "git returned incomplete data") }
      let header = String(decoding: raw[at..<nl], as: UTF8.self).split(separator: " ")
      guard header.count == 3, header[0] == oid, let size = Int(header[2]), raw.endIndex - nl > size + 1 else {
        throw Failure(message: "Could not read \(path) from \(commit.prefix(12))")
      }
      let blob = raw[(nl + 1)..<(nl + 1 + size)]
      at = nl + 2 + size
      let now = head.contains(path) ? try Data(contentsOf: URL(fileURLWithPath: root + "/" + path)) : nil
      if now == blob { same.insert(path); continue }
      if Self.isThirdParty(path) { third.insert(path); continue }
      try put(blob, "base", path)
      before.append(path)
    }
    for path in head.subtracting(same).sorted() {
      if Self.isThirdParty(path) { third.insert(path); continue }
      let data = try Data(contentsOf: URL(fileURLWithPath: root + "/" + path))
      if String(data: data, encoding: .utf8) == nil { notText.insert(path) }
      try put(data, "head", path)
      after.append(path)
    }
    return (before, after, names, notText, third.count)
  }

  // MARK: - Memory

  private struct MemRun { let peak: Int; let rc: Int32; let timedOut: Bool; let output: String }

  /// Runs one program under a hard memory cap, inside a sandbox, and judges its peak footprint.
  private func memCheck(_ args: [String: Any], root: String) throws -> [String: Any] {
    guard let command: [String] = try Self.arg(args, "command"), let given = command.first else {
      throw Failure(message: "command must be a list: the program, then its arguments")
    }
    let givenSizes: [Int]? = try Self.arg(args, "sizes")
    let sizes = givenSizes ?? []
    let growth: String = try Self.arg(args, "growth") ?? "flat"
    let placeholder = command.dropFirst().contains { $0.contains("{n}") }
    guard sizes.isEmpty ? !placeholder && givenSizes == nil : sizes.count == 3 && placeholder else {
      throw Failure(message: "To check growth, give exactly three sizes and use {n} in the arguments")
    }
    guard ["flat", "linear"].contains(growth) else { throw Failure(message: "growth must be flat or linear") }
    let (program, realProgram) = try Self.resolveProgram(given, root: root)
    let requested: Int = try Self.arg(args, "limit_mb") ?? 0
    let budgetName: String? = try Self.arg(args, "budget")
    let budget = try budgetName.map { try committedBudget($0, root) } ?? 0
    guard let plan = kernel.devGate("dev_mem_plan", [
      "requested": requested, "budget": budget, "program": (realProgram as NSString).lastPathComponent.lowercased(),
    ]), let limitMB = plan["limit"] as? Int else {
      throw Failure(message: "The Alien kernel is unavailable, so nothing was run.")
    }
    guard (plan["single"] as? Bool) == true else {
      throw Failure(message: "'\(given)' starts other programs, and those are blocked here. Build first, then pass the built program directly.")
    }
    guard limitMB > 0, limitMB <= 1_048_576 else {
      throw Failure(message: "Give limit_mb, or a budget listed in the committed \(Self.budgetFile)")
    }
    let guardVerdict = kernel.ggCheckCommand(command: command.joined(separator: " "), allowTerminal: true, sandboxActive: true)
    guard guardVerdict.decision == "allow" else {
      throw Failure(message: "Blocked by GrailGuard (\(guardVerdict.ruleId)): \(guardVerdict.reason)")
    }
    let end = min(deadline, Date().addingTimeInterval(Double(max(1, min(90, try Self.arg(args, "timeout_s") ?? 60)))))
    let limit = limitMB * 1_048_576
    let repeats = sizes.isEmpty ? max(1, min(5, try Self.arg(args, "runs") ?? 3)) : 1
    let inputs: [Int?] = sizes.isEmpty ? Array(repeating: nil, count: repeats) : sizes.map { $0 }

    func untracked() throws -> Set<Substring> {
      Set(try git(["ls-files", "-z", "--others", "--exclude-standard"], root).split(separator: "\0"))
    }
    let filesBefore = try untracked()
    var runs: [[String: Any]] = []
    var peaks: [Int] = []
    var firstFailure: [String: Any]?
    var tail = ""
    for n in inputs {
      let argv = n.map { v in command.map { $0.replacingOccurrences(of: "{n}", with: String(v)) } } ?? Array(command)
      let r = try runCapped([program] + argv.dropFirst(), realProgram: realProgram, limitMB: limitMB, root: root, timeout: max(1, end.timeIntervalSinceNow))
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
      "runs": runs, "scope": "one process; starting or becoming another program is blocked",
    ]
    if firstFailure == nil, sizes.count == 3 {
      guard let v = kernel.devGate("dev_growth_verdict", [
        "n0": sizes[0], "n1": sizes[1], "n2": sizes[2], "p0": peaks[0], "p1": peaks[1], "p2": peaks[2],
        "allowed": growth,
      ]) else { throw Failure(message: "The Alien kernel is unavailable, so nothing was judged.") }
      out["growth"] = v["growth"]
      if (v["pass"] as? Bool) != true { firstFailure = Self.pick(v, ["rule", "reason"]) }
    }
    out["pass"] = firstFailure == nil
    if let f = firstFailure { out["failure"] = f }
    if !tail.isEmpty { out["output_tail"] = tail }
    if (firstFailure?["rule"] as? String) == "mem-command-failed" {
      out["hint"] = "This may come from the check, not the program: it blocks network (also localhost), child processes, and writes outside the repository and TMPDIR. If the program needs one of these, measure a part that does not."
    }
    if let after = try? untracked() {
      let left = after.subtracting(filesBefore).sorted()
      if !left.isEmpty {
        out["new_files_total"] = left.count
        out["new_files"] = left.prefix(20).map(String.init)
      }
    } else {
      out["new_files_unknown"] = true
    }
    return out
  }

  /// Every step replaces itself with the next, so the timer, the sandbox, the cap and the measurement
  /// all apply to one process. The program may not become another one: that would drop the cap.
  /// The usage report is outside the sandbox, and the program does not inherit the open file. The timer belongs to the OS and still ends the program if this app dies.
  private func runCapped(_ argv: [String], realProgram: String, limitMB: Int, root: String, timeout: Double) throws -> MemRun {
    let tmp = try Self.tempDir(), private_ = try Self.tempDir()
    defer { for d in [tmp, private_] { try? FileManager.default.removeItem(atPath: d) } }
    let report = private_ + "/usage.txt"
    let home = NSHomeDirectory()
    let hidden = [
      ".ssh", ".aws", ".gnupg", ".config", ".netrc", ".docker", ".kube", ".npmrc", ".git-credentials", ".claude", ".claude.json",
      ".zsh_history", ".bash_history", ".zsh_sessions", "Library/Keychains", "Library/Application Support", "Library/Cookies",
    ].map { "(subpath \(Self.sbpl("\(home)/\($0)")))" }
    let profile = "(version 1)(allow default)(deny network*)(deny process-fork)"
      + "(deny process-exec*)(allow process-exec* (literal \"/usr/sbin/taskpolicy\") (literal \(Self.sbpl(realProgram))) (literal \(Self.sbpl(argv[0]))))"
      + "(deny user-preference-write)(deny file-write*)"
      + "(allow file-write* (subpath \(Self.sbpl(root))) (subpath \(Self.sbpl(tmp))) (subpath \"/dev\"))"
      + "(deny file-write* (subpath \(Self.sbpl(root + "/.git"))) (literal \(Self.sbpl(root + "/" + Self.budgetFile))))"
      + "(deny file-read* \(hidden.joined(separator: " ")))"
    let r = DevProcess.run(
      "/usr/bin/time",
      ["-l", "-o", report, "/usr/bin/perl", "-e", "use POSIX (); POSIX::close($_) for 3..1023; alarm shift; exec @ARGV or exit 127", String(Int(timeout.rounded(.up)) + 2),
       "/usr/bin/sandbox-exec", "-p", profile, "/usr/sbin/taskpolicy", "-m", String(limitMB)] + argv,
      cwd: root, timeout: timeout,
      env: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home, "TMPDIR": tmp, "LANG": "en_US.UTF-8"]
    )
    let usage = (try? String(contentsOfFile: report, encoding: .utf8)) ?? ""
    let line = usage.split(separator: "\n").last { $0.contains("peak memory footprint") }
    let peak = line.flatMap { Int($0.split(separator: " ").first ?? "") } ?? 0
    return MemRun(peak: peak, rc: r.rc, timedOut: r.timedOut, output: String(decoding: r.stdout.suffix(4096), as: UTF8.self) + r.stderr)
  }

  /// Finds the real program file. It must be a compiled binary: a script would run in an interpreter
  /// that this check did not look at, and a leading dash would be read as an option of the cap tool.
  private static func resolveProgram(_ given: String, root: String) throws -> (launch: String, real: String) {
    guard !given.isEmpty, !given.hasPrefix("-"), !given.contains("{n}") else {
      throw Failure(message: "'\(given)' is not a program name")
    }
    let options = given.contains("/")
      ? [given.hasPrefix("/") ? given : root + "/" + given]
      : ["/usr/bin", "/bin", "/usr/sbin", "/sbin"].map { $0 + "/" + given }
    guard let found = options.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
      throw Failure(message: "No such program: \(given). Give a path inside the repository, for example build/app.")
    }
    let path = real(found)
    let magic = FileHandle(forReadingAtPath: path).flatMap { try? $0.read(upToCount: 4) } ?? Data()
    let machO: [[UInt8]] = [[0xCF, 0xFA, 0xED, 0xFE], [0xCE, 0xFA, 0xED, 0xFE], [0xCA, 0xFE, 0xBA, 0xBE], [0xCA, 0xFE, 0xBA, 0xBF]]
    guard machO.contains(Array(magic)) else {
      throw Failure(message: "'\(given)' is a script, not a compiled program. Pass its interpreter as the program and the script as an argument.")
    }
    // Launch by the given path: some programs, such as Python in a virtual environment, look at it.
    return (found, path)
  }

  /// Reads the budget from the last commit, so editing the file does not raise the limit.
  private func committedBudget(_ name: String, _ root: String) throws -> Int {
    let text = try git(["cat-file", "blob", "HEAD:./\(Self.budgetFile)"], root)
    let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    guard let entry = obj?[name] as? [String: Any], let mb = entry["limit_mb"] as? Int, mb > 0 else {
      throw Failure(message: "No budget named '\(name)' in the committed \(Self.budgetFile)")
    }
    return mb
  }

  // MARK: - Shared

  /// Resolves `path`, a folder or a file, to its git repository and refuses anything outside the workspace.
  private func repoRoot(_ path: String?, workspace: String) throws -> String {
    let ws = Self.real(workspace)
    var target = Self.real(path.map { $0.hasPrefix("/") ? $0 : ws + "/" + $0 } ?? ws)
    guard target == ws || target.hasPrefix(ws + "/") else {
      throw Failure(message: "path is outside the workspace \(ws)")
    }
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: target, isDirectory: &isDir) else {
      throw Failure(message: "No such file or folder: \(target). path is optional; leave it out to use the workspace.")
    }
    // Agents often pass the file they just edited.
    if !isDir.boolValue { target = (target as NSString).deletingLastPathComponent }
    if let top = try? git(["rev-parse", "--show-toplevel"], target) {
      let r = Self.real(top.trimmingCharacters(in: .whitespacesAndNewlines))
      // When the top is above the workspace, the workspace is the widest part we may use.
      return r == ws || r.hasPrefix(ws + "/") ? r : ws
    }
    let kids = ((try? FileManager.default.contentsOfDirectory(atPath: target)) ?? []).sorted()
      .filter { FileManager.default.fileExists(atPath: "\(target)/\($0)/.git") }
    throw Failure(message: "\(target) is not a git repository. Set path to one"
      + (kids.isEmpty ? "." : ": \(kids.prefix(100).joined(separator: ", "))" + (kids.count > 100 ? " and \(kids.count - 100) more" : "")))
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

  /// Runs git so that nothing in the repository's own configuration can start a program.
  private func gitData(_ args: [String], _ root: String, input: String? = nil) throws -> Data {
    let safe = [
      "-c", "safe.bareRepository=explicit", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "protocol.allow=never",
    ]
    var env = ["GIT_OPTIONAL_LOCKS": "0", "GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"]
    env["HOME"] = NSHomeDirectory()
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    let r = DevProcess.run(
      "/usr/bin/git", safe + ["-C", root] + args, cwd: root, timeout: max(1, deadline.timeIntervalSinceNow), env: env,
      input: input, maxOutput: 1 << 30
    )
    guard r.rc == 0, !r.timedOut else {
      throw Failure(message: "git \(args.first ?? "") failed: \(r.timedOut ? "out of time" : String(r.stderr.prefix(300)))")
    }
    return r.stdout
  }

  private func git(_ args: [String], _ root: String) throws -> String {
    String(decoding: try gitData(args, root), as: UTF8.self)
  }

  /// Reads an optional argument. A value of the wrong type is an error, never "not given".
  private static func arg<T>(_ args: [String: Any], _ key: String) throws -> T? {
    guard let raw = args[key], !(raw is NSNull) else { return nil }
    guard let v = raw as? T else { throw Failure(message: "\(key) has the wrong type") }
    return v
  }

  private static func hasNul(_ v: Any) -> Bool {
    if let s = v as? String { return s.utf8.contains(0) }
    if let a = v as? [Any] { return a.contains(where: hasNul) }
    if let d = v as? [String: Any] { return d.contains { $0.key.utf8.contains(0) || hasNul($0.value) } }
    return false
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

  /// Harness flags that give the in-app agent these tools, plus the environment they need.
  /// The memory check runs project code, so it is offered only when the session may already write and run commands.
  static func harnessAttachment(plan: [String], workspace: String) -> (args: [String], env: [String: String]) {
    guard let exe = Bundle.main.executablePath, !exe.contains(where: \.isWhitespace), RuliteClient.binary() != nil else {
      return ([], [:])
    }
    let full = plan.contains("--allow-write") && plan.contains("--allow-bash")
    return (
      ["--mcp-stdio", "ade-dev=\(exe) --mcp-dev" + (full ? "" : " --read-only"), "--mcp-env", workspaceEnv, "--mcp-timeout-ms", "120000"],
      [workspaceEnv: workspace]
    )
  }

  /// `--mcp-dev`: these tools over stdio. `--read-only` leaves out the one that runs code.
  public func runStdio(workspace: String, readOnly: Bool) {
    let allowed = readOnly ? Self.readOnlySchema : Self.schema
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

  /// For the app's own MCP server, which any local process can reach: nothing here runs project code.
  public static var readOnlySchema: [[String: Any]] {
    schema.filter { readOnlyTools.contains(($0["name"] as? String) ?? "") }
  }

  public static var schema: [[String: Any]] { [
    [
      "name": "ade_codegraph",
      "description": "Find code by structure instead of text search. explore: a symbol, its callers and callees. callers: the callers of an exact symbol name, before you change it; when truncated is true, find the rest with text search. hotspots: the most complex, most used functions. Always reads current files. No Swift or Objective-C.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "action": ["type": "string", "enum": ["explore", "callers", "hotspots"]],
          "query": ["type": "string", "description": "Symbol or path (explore, callers)"],
          "path": ["type": "string", "description": "A repository inside the workspace, or a file in one; the whole repository is used (default: the workspace)"],
          "limit": ["type": "integer", "description": "hotspots: how many (default 10)"],
        ],
        "required": ["action"],
      ],
    ],
    [
      "name": "ade_complexity",
      "description": "Run after editing. Compares changed files with a commit and fails if a function went over 15 branches, loop depth 2 or 150 lines and got worse. Older debt passes. warnings do not fail: test code, and steps of up to 2 branches or 10 lines in a function already over a limit. Steps add up, so compare with the start of your branch before you finish. pass covers only what was measured: review what note and files_not_judged name yourself (Swift, Objective-C and others are not measured). Anonymous functions, such as callbacks, are never measured.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "base": ["type": "string", "description": "Commit to compare with (default HEAD)"],
          "path": ["type": "string", "description": "A repository inside the workspace, or a file in one; the whole repository is used (default: the workspace)"],
        ],
      ],
    ],
    [
      "name": "ade_mem_check",
      "description": "Run a compiled program under a hard memory cap and report its peak footprint. No network, and it cannot start or become another program, so not for shells, scripts, build tools or launchers such as /usr/bin/python3. Give sizes with {n} in command to check that memory does not grow with input. The program runs in the real repository; new_files lists new untracked files, not ignored ones and not changes to tracked files.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "command": ["type": "array", "items": ["type": "string"], "description": "Program, then arguments"],
          "limit_mb": ["type": "integer", "description": "Cap in MiB. Cannot exceed the budget when one is named"],
          "budget": ["type": "string", "description": "Entry in the committed ade-budgets.json"],
          "runs": ["type": "integer", "description": "Repeats, 1 to 5 (default 3)"],
          "sizes": ["type": "array", "items": ["type": "integer"], "description": "Three rising values for {n}"],
          "growth": ["type": "string", "enum": ["flat", "linear"], "description": "Allowed growth (default flat)"],
          "timeout_s": ["type": "integer", "description": "For the whole call (default 60, max 90)"],
          "path": ["type": "string", "description": "A repository inside the workspace, or a file in one; the whole repository is used (default: the workspace)"],
        ],
        "required": ["command"],
      ],
    ],
  ] }
}

/// Runs a child process with a time limit. Output goes to files, so a chatty child cannot block.
enum DevProcess {
  static func run(
    _ exe: String, _ args: [String], cwd: String, timeout: Double, env: [String: String]? = nil,
    input: String? = nil, maxOutput: Int = 64 << 20
  ) -> (rc: Int32, stdout: Data, stderr: String, timedOut: Bool) {
    func fail(_ m: String) -> (rc: Int32, stdout: Data, stderr: String, timedOut: Bool) { (-1, Data(), m, false) }
    guard !([exe, cwd] + args).contains(where: { $0.utf8.contains(0) }) else { return fail("NUL in argument") }
    let logs = (0..<2).map { _ in NSTemporaryDirectory() + "ade-dev-out-" + UUID().uuidString }
    defer { for l in logs { try? FileManager.default.removeItem(atPath: l) } }
    let handles = logs.compactMap { l -> FileHandle? in
      FileManager.default.createFile(atPath: l, contents: nil, attributes: [.posixPermissions: 0o600])
      return FileHandle(forWritingAtPath: l)
    }
    guard handles.count == 2 else { return fail("cannot create output file") }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    if let env { p.environment = env }
    p.standardInput = input.flatMap { FileHandle(forReadingAtPath: $0) } ?? FileHandle.nullDevice
    p.standardOutput = handles[0]
    p.standardError = handles[1]
    let done = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in done.signal() }
    do { try p.run() } catch { return fail(error.localizedDescription) }
    let end = Date().addingTimeInterval(timeout)
    var timedOut = false, tooMuch = false
    while done.wait(timeout: .now() + 0.1) == .timedOut {
      timedOut = Date() >= end
      tooMuch = handles.contains { h in
        var st = stat()
        return fstat(h.fileDescriptor, &st) == 0 && Int(st.st_size) > maxOutput
      }
      guard timedOut || tooMuch else { continue }
      // The measured program can leave the group, so stop it by id too. It cannot have children.
      var kids = [pid_t](repeating: 0, count: 64)
      let n = proc_listchildpids(p.processIdentifier, &kids, Int32(kids.count * MemoryLayout<pid_t>.size))
      for k in kids.prefix(max(0, min(kids.count, Int(n)))) where k > 0 { kill(k, SIGKILL) }
      // Foundation gives each child its own process group; stop the whole group.
      if getpgid(p.processIdentifier) == p.processIdentifier { kill(-p.processIdentifier, SIGKILL) } else { p.terminate() }
      done.wait()
      break
    }
    for h in handles { try? h.close() }
    let data = logs.map { (try? Data(contentsOf: URL(fileURLWithPath: $0), options: .mappedIfSafe)) ?? Data() }
    let note = tooMuch ? "stopped: too much output\n" : ""
    return (tooMuch ? -1 : p.terminationStatus, data[0], note + String(decoding: data[1].suffix(65_536), as: UTF8.self), timedOut)
  }
}

extension Pipe {
  /// Makes a write to a dead child fail with an error. By default it would kill this process with SIGPIPE.
  func ignoreSigpipe() {
    _ = fcntl(fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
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
  var deadline = Date.distantFuture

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
      return .failure(CallError(message: "The code graph server stopped or took too long."))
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
    i.ignoreSigpipe()
    let env = ProcessInfo.processInfo.environment
    p.environment = env.filter { ["HOME", "PATH", "TMPDIR", "LANG"].contains($0.key) || $0.key.hasPrefix("RULITE_") }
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
    let end = min(deadline, Date().addingTimeInterval(60))
    while true {
      while let nl = buffer.firstIndex(of: 10) {
        let row = Data(buffer[..<nl])
        buffer = Data(buffer[(nl + 1)...])
        if let obj = (try? JSONSerialization.jsonObject(with: row)) as? [String: Any], (obj["id"] as? Int) == nextId { return obj }
      }
      var pfd = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
      let left = Int32(end.timeIntervalSinceNow * 1000)
      guard left > 0, poll(&pfd, 1, left) > 0 else { return nil }
      let chunk = output.availableData
      if chunk.isEmpty { return nil }
      buffer.append(chunk)
    }
  }
}
