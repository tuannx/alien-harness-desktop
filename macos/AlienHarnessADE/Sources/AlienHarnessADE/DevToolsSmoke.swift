import Foundation

/// `--smoke-dev-tools`: checks the developer tools against a small throwaway repository.
enum DevToolsSmoke {
  private static let clean = """
  #include <stdlib.h>
  #include <string.h>
  #include <stdio.h>
  int helper(int x) { return x + 1; }
  int helper_two(int x) { return x + 2; }
  int main(int c, char **v) {
    size_t n = (size_t)atol(v[1]) << 20;
    char *p = malloc(n);
    memset(p, helper(1), n);
    printf("%d\\n", p[n - 1]);
    if (c > 2) for (;;) {}
    return 0;
  }
  """

  static func run(workspace: String) -> Int32 {
    let fm = FileManager.default
    let root = NSTemporaryDirectory() + "ade-dev-smoke-" + UUID().uuidString
    defer { try? fm.removeItem(atPath: root) }
    let src = root + "/a.c"
    func write(_ path: String, _ text: String) { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
    func sh(_ exe: String, _ args: [String]) -> Bool { DevProcess.run(exe, args, cwd: root, timeout: 60).rc == 0 }
    try? fm.createDirectory(atPath: root, withIntermediateDirectories: true)
    write(src, clean)
    write(root + "/ade-budgets.json", "{\"small\":{\"limit_mb\":20}}")
    let ready = sh("/usr/bin/git", ["init", "-q"]) && sh("/usr/bin/git", ["add", "."])
      && sh("/usr/bin/git", ["-c", "user.name=smoke", "-c", "user.email=smoke@example.invalid", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "base"])
      && sh("/usr/bin/cc", ["-O0", src, "-o", root + "/a.out"])
    guard ready else { print("[FAIL] dev-tools: could not prepare the test repository"); return 1 }

    let tools = ADEDevTools(kernel: AgulDesktopKernel(workspacePath: workspace))
    var failed = 0, total = 2
    func check(_ label: String, _ tool: String, _ args: [String: Any], _ test: ([String: Any], Bool) -> Bool) {
      total += 1
      let r = tools.call(name: tool, args: args, workspace: root) ?? ("{}", true)
      let obj = ((try? JSONSerialization.jsonObject(with: Data(r.text.utf8))) as? [String: Any]) ?? [:]
      if test(obj, r.isError) { return }
      failed += 1
      print("[FAIL] dev-tools: \(label): \(r.text.prefix(600))")
    }
    func rule(_ o: [String: Any]) -> String { ((o["failure"] as? [String: Any])?["rule"] as? String) ?? "" }
    func passed(_ o: [String: Any]) -> Bool { (o["pass"] as? Bool) == true }

    check("callers of an exact name", "ade_codegraph", ["action": "callers", "query": "helper"]) { o, e in
      let m = (o["matches"] as? [[String: Any]]) ?? []
      let callers = (m.first?["callers"] as? [[String: Any]]) ?? []
      return !e && m.count == 1 && callers.contains { ($0["name"] as? String) == "main" }
    }
    check("a similar name is refused", "ade_codegraph", ["action": "callers", "query": "helpe"]) { _, e in e }
    check("path outside the workspace", "ade_codegraph", ["action": "hotspots", "path": "/usr"]) { _, e in e }
    check("unchanged tree", "ade_complexity", [:]) { o, e in !e && passed(o) }
    check("bad commit name", "ade_complexity", ["base": "--output=x"]) { _, e in e }

    check("within the limit", "ade_mem_check", ["command": ["./a.out", "10"], "limit_mb": 50]) { o, e in
      !e && passed(o) && (o["runs"] as? [Any])?.count == 3
    }
    check("over the limit", "ade_mem_check", ["command": ["./a.out", "100"], "limit_mb": 50]) { o, _ in rule(o) == "mem-over-limit" }
    check("budget beats a looser request", "ade_mem_check", ["command": ["./a.out", "40"], "limit_mb": 500, "budget": "small"]) { o, _ in rule(o) == "mem-over-limit" }
    write(root + "/ade-budgets.json", "{\"small\":{\"limit_mb\":900}}")
    check("an uncommitted budget edit is ignored", "ade_mem_check", ["command": ["./a.out", "40"], "budget": "small"]) { o, _ in rule(o) == "mem-over-limit" }
    check("growth found", "ade_mem_check", ["command": ["./a.out", "{n}"], "limit_mb": 200, "sizes": [10, 20, 40]]) { o, _ in rule(o) == "growth-linear" }
    check("growth allowed", "ade_mem_check", ["command": ["./a.out", "{n}"], "limit_mb": 200, "sizes": [10, 20, 40], "growth": "linear"]) { o, _ in passed(o) }
    check("a shell is refused", "ade_mem_check", ["command": ["/bin/sh", "-c", "./a.out 1"], "limit_mb": 50]) { _, e in e }
    check("no limit", "ade_mem_check", ["command": ["./a.out", "1"]]) { _, e in e }
    check("a failing program", "ade_mem_check", ["command": ["/usr/bin/false"], "limit_mb": 50]) { o, _ in rule(o) == "mem-command-failed" }
    check("a missing program", "ade_mem_check", ["command": ["./nope"], "limit_mb": 50]) { o, e in e || !passed(o) }
    check("timeout", "ade_mem_check", ["command": ["./a.out", "1", "spin"], "limit_mb": 50, "timeout_s": 1]) { o, _ in !passed(o) }
    let left = DevProcess.run("/usr/bin/pgrep", ["-f", "a.out 1 spin"], cwd: root, timeout: 5).output
    if !left.isEmpty { failed += 1; print("[FAIL] dev-tools: a timed-out program is still running") }
    check("writing outside the repository", "ade_mem_check", ["command": ["/usr/bin/touch", NSHomeDirectory() + "/ade-dev-smoke-must-not-exist"], "limit_mb": 50]) { o, _ in !passed(o) }

    if fm.fileExists(atPath: NSHomeDirectory() + "/ade-dev-smoke-must-not-exist") { failed += 1; print("[FAIL] dev-tools: wrote outside the repository") }

    let branches = (0..<20).map { "  if (x == \($0)) return \($0 + 1);" }.joined(separator: "\n")
    // Many busier functions must not push a new one out of view.
    let busy = (0..<120).map { "int busy\($0)(int x) { if (x > 1) return helper(x); if (x > 2) return helper(x); return x; }" }
    write(root + "/b.c", "int helper(int x);\n" + busy.joined(separator: "\n"))
    write(root + "/c.swift", "func f() {}")
    check("a long file of simple functions passes", "ade_complexity", [:]) { o, e in
      !e && passed(o) && (o["simple_functions_length_unknown"] as? Int) == 20 && (o["unsupported_changed_files"] as? [String]) == ["c.swift"]
    }
    let hot = (0..<120).map { "int hot\($0)(int x) { for (;x;x--) for (;x;x--) if (x > 1) return helper(x); return x; }" }
    let long = (0..<16).map { "  if (x == \($0)) return 1;" }.joined(separator: "\n")
    write(root + "/b.c", "int helper(int x);\n" + hot.joined(separator: "\n") + "\nint buried(int x) {\n\(long)\n  return 0;\n}\n")
    check("one bad function in a long file is found", "ade_complexity", [:]) { o, e in
      let f = (o["failures"] as? [[String: Any]]) ?? []
      return !e && !passed(o) && f.count == 1 && (f[0]["function"] as? String) == "b.c::buried"
    }
    try? fm.removeItem(atPath: root + "/b.c")
    write(src, clean + "\nint tangled(int x) {\n\(branches)\n  return 0;\n}\n")
    check("a new tangled function", "ade_complexity", [:]) { o, e in
      let f = (o["failures"] as? [[String: Any]])?.first
      return !e && !passed(o) && (f?["function"] as? String)?.contains("tangled") == true && (f?["rule"] as? String) == "cx-branches"
    }
    check("the graph sees the edit", "ade_codegraph", ["action": "explore", "query": "tangled"]) { o, e in
      !e && ((o["matches"] as? [[String: Any]])?.first?["name"] as? String) == "tangled"
    }
    try? fm.createDirectory(atPath: root + "/third_party", withIntermediateDirectories: true)
    write(root + "/third_party/v.aln", "(module v (export big)\n (def big ((x i64)) -> i64 (cond \(String(repeating: "((fx= x 1) 2) ", count: 20))(t 0))))\n")
    write(src, clean)
    check("third-party code is skipped, and says so", "ade_complexity", [:]) { o, e in
      !e && passed(o) && ((o["third_party_functions_skipped"] as? Int) ?? 0) > 0
    }
    print(failed == 0 ? "[PASS] dev-tools: \(total) checks" : "[FAIL] dev-tools: \(failed) of \(total) failed")
    return failed == 0 ? 0 : 1
  }
}
