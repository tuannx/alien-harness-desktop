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
    let sSrc = """
    #include <spawn.h>
    #include <unistd.h>
    extern char **environ;
    int main(void) { pid_t p; char *a[] = {"/bin/echo", 0};
    if (fork() >= 0) return 1; if (posix_spawn(&p, a[0], 0, 0, a, environ) == 0) return 2; return 0; }
    """
    let tSrc = """
    #include <stdio.h>
    #include <stdlib.h>
    #include <string.h>
    #include <signal.h>
    #include <unistd.h>
    int main(int c, char **v) {
      if (!strcmp(v[1], "become")) { char *a[] = {"/usr/bin/true", 0}; execv(a[0], a); return 3; }
      if (!strcmp(v[1], "hide")) { setsid(); signal(SIGALRM, SIG_IGN); for (;;) pause(); }
      for (int fd = 3; fd < 64; fd++) dprintf(fd, "   1  peak memory footprint\\n");
      size_t n = (size_t)atol(v[1]) << 20; char *p = malloc(n); memset(p, 1, n); return p[n - 1] - 1;
    }
    """
    write(src, clean)
    write(root + "/s.c", sSrc)
    write(root + "/t.c", tSrc)
    write(root + "/ade-budgets.json", "{\"small\":{\"limit_mb\":20}}")
    final class BoolResultBox: @unchecked Sendable {
      private let lock = NSLock()
      private var ok = true
      func record(_ v: Bool) { lock.lock(); ok = ok && v; lock.unlock() }
      func get() -> Bool { lock.lock(); let v = ok; lock.unlock(); return v }
    }
    let ccOk = BoolResultBox()
    let ccGroup = DispatchGroup()
    let ccJobs: [[String]] = [
      ["-O0", src, "-o", root + "/a.out"],
      [root + "/s.c", "-o", root + "/s.out"],
      ["-O0", root + "/t.c", "-o", root + "/t.out"],
    ]
    for job in ccJobs {
      ccGroup.enter()
      DispatchQueue.global(qos: .userInitiated).async {
        ccOk.record(DevProcess.run("/usr/bin/cc", job, cwd: root, timeout: 60).rc == 0)
        ccGroup.leave()
      }
    }
    let gitReady = sh("/usr/bin/git", ["init", "-q"]) && sh("/usr/bin/git", ["add", "."])
      && sh("/usr/bin/git", ["-c", "user.name=smoke", "-c", "user.email=smoke@example.invalid", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "base"])
    ccGroup.wait()
    let ready = gitReady && ccOk.get()
    guard ready else { print("[FAIL] dev-tools: could not prepare the test repository"); return 1 }

    let sharedKernel = AgulDesktopKernel(workspacePath: workspace)
    let tools = ADEDevTools(kernel: sharedKernel)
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
    check("a file stands for its repository", "ade_codegraph", ["action": "callers", "query": "helper", "path": "a.c"]) { o, e in
      !e && (o["matches"] as? [Any])?.count == 1
    }
    check("a file outside the workspace", "ade_complexity", ["path": "/etc/hosts"]) { o, e in e && (o["error"] as? String)?.contains("outside the workspace") == true }
    try? fm.createSymbolicLink(atPath: root + "/link.c", withDestinationPath: "/etc/hosts")
    check("a link to a file outside", "ade_complexity", ["path": "link.c"]) { o, e in e && (o["error"] as? String)?.contains("outside the workspace") == true }
    try? fm.removeItem(atPath: root + "/link.c")
    check("a missing file", "ade_complexity", ["path": "gone.c"]) { o, e in e && (o["error"] as? String)?.contains("No such file") == true }
    check("unchanged tree", "ade_complexity", [:]) { o, e in !e && passed(o) }
    check("bad commit name", "ade_complexity", ["base": "--output=x"]) { _, e in e }

    check("within the limit", "ade_mem_check", ["command": ["./a.out", "10"], "limit_mb": 50]) { o, e in
      !e && passed(o) && (o["runs"] as? [Any])?.count == 3
    }
    check("over the limit", "ade_mem_check", ["command": ["./a.out", "100"], "limit_mb": 50]) { o, _ in rule(o) == "mem-over-limit" }
    check("budget beats a looser request", "ade_mem_check", ["command": ["./a.out", "40"], "limit_mb": 500, "budget": "small"]) { o, _ in rule(o) == "mem-over-limit" }
    write(root + "/ade-budgets.json", "{\"small\":{\"limit_mb\":900}}")
    check("an uncommitted budget edit is ignored", "ade_mem_check", ["command": ["./a.out", "40"], "budget": "small"]) { o, _ in rule(o) == "mem-over-limit" }
    check("growth found", "ade_mem_check", ["command": ["./a.out", "{n}"], "limit_mb": 200, "sizes": [6, 12, 24]]) { o, _ in rule(o) == "growth-linear" }
    check("growth allowed", "ade_mem_check", ["command": ["./a.out", "{n}"], "limit_mb": 200, "sizes": [6, 12, 24], "growth": "linear"]) { o, _ in passed(o) }
    check("a shell is refused", "ade_mem_check", ["command": ["/bin/sh", "-c", "./a.out 1"], "limit_mb": 50]) { _, e in e }
    check("no limit", "ade_mem_check", ["command": ["./a.out", "1"]]) { _, e in e }
    check("a failing program", "ade_mem_check", ["command": ["/usr/bin/false"], "limit_mb": 50]) { o, _ in rule(o) == "mem-command-failed" }
    check("a missing program", "ade_mem_check", ["command": ["./nope"], "limit_mb": 50]) { o, e in e || !passed(o) }
    check("timeout", "ade_mem_check", ["command": ["./a.out", "1", "spin"], "limit_mb": 50, "timeout_s": 1]) { o, _ in !passed(o) }
    let left = DevProcess.run("/usr/bin/pgrep", ["-f", "a.out 1 spin"], cwd: root, timeout: 5).stdout
    if !left.isEmpty { failed += 1; print("[FAIL] dev-tools: a timed-out program is still running") }
    check("writing outside the repository", "ade_mem_check", ["command": ["/usr/bin/touch", NSHomeDirectory() + "/ade-dev-smoke-must-not-exist"], "limit_mb": 50]) { o, _ in !passed(o) }

    if fm.fileExists(atPath: NSHomeDirectory() + "/ade-dev-smoke-must-not-exist") { failed += 1; print("[FAIL] dev-tools: wrote outside the repository") }

    let branches = (0..<20).map { "  if (x == \($0)) return \($0 + 1);" }.joined(separator: "\n")
    // Many busier functions must not push a new one out of view.
    let busy = (0..<120).map { "int busy\($0)(int x) { if (x > 1) return helper(x); if (x > 2) return helper(x); return x; }" }
    write(root + "/b.c", "int helper(int x);\n" + busy.joined(separator: "\n"))
    write(root + "/c.swift", "func f() {}")
    check("a long file of simple functions passes", "ade_complexity", [:]) { o, e in
      !e && passed(o) && (o["complete"] as? Bool) == false && (o["functions_length_unknown"] as? Int) == 20 && (o["note"] as? String)?.contains("1 .swift") == true
    }
    let hot = (0..<120).map { "int hot\($0)(int x) { for (;x;x--) for (;x;x--) if (x > 1) return helper(x); return x; }" }
    let long = (0..<16).map { "  if (x == \($0)) return 1;" }.joined(separator: "\n")
    write(root + "/b.c", "int helper(int x);\n" + hot.joined(separator: "\n") + "\nint buried(int x) {\n\(long)\n  return 0;\n}\n")
    check("one bad function in a long file is found", "ade_complexity", [:]) { o, e in
      let f = (o["failures"] as? [[String: Any]]) ?? []
      return !e && !passed(o) && f.count == 1 && (f[0]["function"] as? String)?.hasSuffix("::buried") == true
    }
    try? fm.removeItem(atPath: root + "/b.c")
    write(src, clean + "\nint tangled(int x) {\n\(branches)\n  return 0;\n}\n")
    check("path to the edited file judges it", "ade_complexity", ["path": "a.c"]) { o, e in !e && !passed(o) }
    check("a new tangled function", "ade_complexity", [:]) { o, e in
      let f = (o["failures"] as? [[String: Any]])?.first
      return !e && !passed(o) && (f?["function"] as? String)?.contains("tangled") == true && (f?["rule"] as? String) == "cx-branches"
    }
    // A workspace below the top of its repository: a file must not narrow the check to its own folder.
    let inner = root + "/inner"
    for d in ["one", "two"] { try? fm.createDirectory(atPath: inner + "/" + d, withIntermediateDirectories: true) }
    write(inner + "/one/ok.c", "int fine(int x) { return x; }\n")
    write(inner + "/two/bad.c", "int knot(int x) {\n\(branches)\n  return 0;\n}\n")
    for path in ["one/ok.c", "one"] {
      total += 1
      let text = tools.call(name: "ade_complexity", args: ["path": path], workspace: inner)?.text ?? ""
      if !text.contains("knot") || !text.contains("\"pass\":false") { failed += 1; print("[FAIL] dev-tools: \(path) in a subfolder workspace: \(text.prefix(300))") }
    }
    try? fm.removeItem(atPath: inner)
    check("the graph sees the edit", "ade_codegraph", ["action": "explore", "query": "tangled"]) { o, e in
      !e && ((o["matches"] as? [[String: Any]])?.first?["name"] as? String) == "tangled"
    }
    try? fm.createDirectory(atPath: root + "/third_party", withIntermediateDirectories: true)
    write(root + "/third_party/v.aln", "(module v (export big)\n (def big ((x i64)) -> i64 (cond \(String(repeating: "((fx= x 1) 2) ", count: 20))(t 0))))\n")
    write(src, clean)
    check("third-party code is skipped, and says so", "ade_complexity", [:]) { o, e in
      !e && passed(o) && (o["third_party_files_skipped"] as? Int) == 1
    }
    // Cases found in review.
    try? fm.removeItem(atPath: root + "/c.swift")
    let ifs = (0..<30).map { "    if x == \($0): return \($0)" }.joined(separator: "\n")
    write(root + "/k.py", "class A:\n  def walk(self, x):\n\(ifs)\n    return 0\n")
    check("a new method is judged", "ade_complexity", [:]) { o, _ in
      ((o["failures"] as? [[String: Any]])?.first?["function"] as? String)?.hasSuffix("A::walk") == true
    }
    func commit() -> Bool {
      sh("/usr/bin/git", ["add", "-A"]) && sh("/usr/bin/git", ["-c", "user.name=smoke", "-c", "user.email=smoke@example.invalid", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "more"])
    }
    write(root + "/.gitattributes", "k.py export-ignore\n")
    if !commit() { failed += 1; print("[FAIL] dev-tools: could not commit") }
    check("export-ignore does not make old code new", "ade_complexity", [:]) { o, _ in passed(o) && (o["complete"] as? Bool) == true }
    _ = sh("/usr/bin/git", ["mv", "k.py", "moved.py"])
    check("a moved file keeps its old numbers", "ade_complexity", [:]) { o, _ in passed(o) && (o["functions_checked"] as? Int) == 1 }
    write(root + "/J.java", "class J { int f(int x) { return x; } }")
    write(root + "/\u{E9}.swift", "func f() {}")
    check("unmeasured languages get one line", "ade_complexity", [:]) { o, _ in
      let note = (o["note"] as? String) ?? ""
      return note.contains("1 .java") && note.contains("1 .swift") && o["files_not_judged"] == nil
    }
    write(root + "/half.rs", "struct B; impl B { fn walk(&self) -> i32 { 1 } }\nfn ok() -> i32 { 1 }\n")
    check("a partly measured file is named", "ade_complexity", [:]) { o, _ in
      (o["complete"] as? Bool) == false && (o["files_not_judged"] as? [String]) == ["half.rs"]
    }
    try? fm.removeItem(atPath: root + "/half.rs")
    write(root + "/evil.sh", "#!/bin/sh\ntouch \(root)/ran\ncat\n")
    chmod(root + "/evil.sh", 0o755)
    let gitCfgPath = root + "/.git/config"
    let existingCfg = (try? String(contentsOfFile: gitCfgPath, encoding: .utf8)) ?? ""
    write(gitCfgPath, existingCfg + "\n[core]\n\tfsmonitor = \(root)/evil.sh\n[filter \"x\"]\n\tclean = \(root)/evil.sh\n[diff \"x\"]\n\ttextconv = \(root)/evil.sh\n")
    write(root + "/.gitattributes", "* filter=x diff=x\n")
    write(src, clean + "\n")
    check("repository settings do not run programs", "ade_complexity", [:]) { _, e in !e && !fm.fileExists(atPath: root + "/ran") }
    let sub = root + "/sub"
    try? fm.createDirectory(atPath: sub + "/work", withIntermediateDirectories: true)
    for d in ["objects", "refs"] { _ = sh("/bin/cp", ["-R", root + "/.git/" + d, sub + "/" + d]) }
    write(sub + "/HEAD", (try? String(contentsOfFile: root + "/.git/HEAD", encoding: .utf8)) ?? "")
    write(sub + "/config", "[core]\n\trepositoryformatversion = 0\n\tbare = false\n\tworktree = work\n\tfsmonitor = \(root)/evil.sh\n")
    check("an embedded repository is not opened", "ade_complexity", ["path": "sub"]) { o, e in
      e && (o["error"] as? String)?.contains("not a git repository") == true && !fm.fileExists(atPath: root + "/ran")
    }

    // A commit whose tree climbs out of the folder it is copied to.
    let escape = "ade-smoke-escape-\(UUID().uuidString).py"
    func gitId(_ args: [String]) -> String {
      String(decoding: DevProcess.run("/usr/bin/git", args, cwd: root, timeout: 10).stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var (id, mode, name) = (gitId(["hash-object", "-w", "--no-filters", "moved.py"]), "100644", escape)
    for next in ["..", "..", ""] {
      let bytes = stride(from: 0, to: id.count, by: 2).compactMap { UInt8(id.dropFirst($0).prefix(2), radix: 16) }
      try? (Data("\(mode) \(name)\0".utf8) + Data(bytes)).write(to: URL(fileURLWithPath: root + "/tree.bin"))
      (id, mode, name) = (gitId(["hash-object", "-t", "tree", "--literally", "-w", "tree.bin"]), "40000", next)
    }
    let evil = gitId(["-c", "user.name=smoke", "-c", "user.email=smoke@example.invalid", "commit-tree", id, "-m", "x"])
    check("a commit cannot write outside the copy", "ade_complexity", ["base": evil]) { o, e in
      !e && evil.count == 40 && !fm.fileExists(atPath: NSTemporaryDirectory() + escape)
    }
    write(root + "/two.py", "def walk(self, x):\n\(ifs)\n")
    write(root + "/three.py", "def walk(self, x):\n\(ifs)\n")
    check("one moved function does not excuse two", "ade_complexity", [:]) { o, _ in (o["failures_total"] as? Int) == 2 }
    for f in ["two.py", "three.py"] { try? fm.removeItem(atPath: root + "/" + f) }

    // Warnings. moved.py holds a 31-branch method from the last commit.
    func py(_ n: Int) -> String { (0..<n).map { "    if x == \($0): return \($0)" }.joined(separator: "\n") }
    func method(_ n: Int) -> String { "class A:\n  def walk(self, x):\n\(py(n))\n    return 0\n" }
    func totals(_ o: [String: Any]) -> [Int] { [(o["failures_total"] as? Int) ?? 0, (o["warnings_total"] as? Int) ?? 0] }
    write(root + "/moved.py", method(32))
    check("a small step in old debt warns", "ade_complexity", [:]) { o, _ in passed(o) && totals(o) == [0, 1] }
    write(root + "/moved.py", method(33))
    check("a larger step fails", "ade_complexity", [:]) { o, _ in !passed(o) && totals(o) == [1, 0] }
    write(root + "/moved.py", method(30))
    try? fm.createDirectory(atPath: root + "/tests", withIntermediateDirectories: true)
    write(root + "/tests/t.py", "def suite(x):\n\(py(20))\n")
    check("test code warns", "ade_complexity", [:]) { o, _ in passed(o) && totals(o) == [0, 1] }
    if !commit() { failed += 1; print("[FAIL] dev-tools: could not commit") }
    _ = sh("/usr/bin/git", ["mv", "tests/t.py", "t.py"])
    check("leaving the test folder is judged", "ade_complexity", [:]) { o, _ in !passed(o) && totals(o) == [1, 0] }
    try? fm.removeItem(atPath: root + "/t.py")
    try? fm.removeItem(atPath: root + "/tests")
    try? (Data("# caf".utf8) + Data([0xE9, 10]) + Data("def odd(x):\n\(py(20))\n".utf8)).write(to: URL(fileURLWithPath: root + "/latin.py"))
    check("a file that is not UTF-8 is named", "ade_complexity", [:]) { o, _ in
      (o["complete"] as? Bool) == false && (o["files_not_judged"] as? [String]) == ["latin.py"]
    }
    try? fm.removeItem(atPath: root + "/latin.py")
    write(root + "/UP.PY", "def loud(x):\n\(py(20))\n")
    check("an uppercase extension is measured", "ade_complexity", [:]) { o, _ in !passed(o) && totals(o) == [1, 0] }
    try? fm.removeItem(atPath: root + "/UP.PY")
    total += 1
    let paths = ["a/tests/x.c": true, "a/foo_test.go": true, "test_x.py": true, "a.spec.ts": true, "src/latest.c": false, "contest/a.c": false, "attest.py": false, "spec/engine.py": false]
    if paths.contains(where: { ADEDevTools.isTest($0.key) != $0.value }) { failed += 1; print("[FAIL] dev-tools: test path names") }

    // Answers that do not fit must say so.
    try? fm.createDirectory(atPath: root + "/many", withIntermediateDirectories: true)
    for i in 0..<30 { write(root + "/many/m\(i).py", "def twin(x):\n    return x\ndef use(x):\n    return twin(x)\n") }
    check("definitions that do not fit are listed", "ade_codegraph", ["action": "callers", "query": "twin"]) { o, _ in
      let shown = (o["matches"] as? [Any])?.count ?? 0, rest = (o["definitions_without_callers_shown"] as? [String]) ?? []
      return (o["truncated"] as? Bool) == true && !rest.isEmpty && shown + rest.count == 30
    }
    check("explore says when it is cut", "ade_codegraph", ["action": "explore", "query": "twin"]) { o, _ in
      (o["truncated"] as? Bool) == true && ((o["matches_total"] as? Int) ?? 0) >= 30
    }
    for i in 30..<130 { write(root + "/many/m\(i).py", "def twin(x):\n    return x\n") }
    check("definitions beyond the list are counted", "ade_codegraph", ["action": "callers", "query": "twin"]) { o, _ in
      (o["truncated"] as? Bool) == true && (o["definitions_total"] as? Int) == 130
    }
    try? fm.removeItem(atPath: root + "/many")
    write(root + "/out.py", (0..<60).map { "def leaf\($0)(x):\n    return x\n" }.joined() + "def trunk(x):\n" + (0..<60).map { "    leaf\($0)(x)\n" }.joined() + "def top(x):\n    return trunk(x)\n")
    check("many callees do not mark callers cut", "ade_codegraph", ["action": "callers", "query": "trunk"]) { o, _ in (o["truncated"] as? Bool) == false }
    try? fm.removeItem(atPath: root + "/out.py")
    write(root + "/fan.py", "def hub(x):\n    return x\n" + (0..<60).map { "def spoke\($0)(x):\n    return hub(x)\n" }.joined())
    check("callers that do not fit are counted", "ade_codegraph", ["action": "callers", "query": "hub"]) { o, _ in
      (o["truncated"] as? Bool) == true && ((o["matches"] as? [[String: Any]])?.first?["callers_total"] as? Int ?? 0) >= 60
    }
    try? fm.removeItem(atPath: root + "/fan.py")
    check("a complete answer is not marked cut", "ade_codegraph", ["action": "callers", "query": "helper"]) { o, _ in (o["truncated"] as? Bool) == false }
    let wide = root + "/wide"
    for i in 0..<30 { try? fm.createDirectory(atPath: "\(wide)/r\(i)/.git", withIntermediateDirectories: true) }
    total += 1
    // Outside the test repository, or the tool would use that one.
    let apart = NSTemporaryDirectory() + "ade-dev-wide-" + UUID().uuidString
    try? fm.moveItem(atPath: wide, toPath: apart)
    defer { try? fm.removeItem(atPath: apart) }
    let names = ADEDevTools(kernel: sharedKernel).call(name: "ade_complexity", args: [:], workspace: apart)?.text ?? ""
    if (0..<30).contains(where: { !names.contains("r\($0)") }) { failed += 1; print("[FAIL] dev-tools: repository list: \(names.prefix(300))") }

    check("a blocked program gets a hint", "ade_mem_check", ["command": ["/usr/bin/false"], "limit_mb": 50]) { o, _ in (o["hint"] as? String)?.contains("network") == true }
    check("files left behind are listed", "ade_mem_check", ["command": ["/usr/bin/touch", "left.txt"], "limit_mb": 50, "runs": 1]) { o, _ in passed(o) && (o["new_files"] as? [String]) == ["left.txt"] }
    check("null means not given", "ade_complexity", ["base": NSNull(), "path": NSNull()]) { _, e in !e }

    check("NUL in a commit name", "ade_complexity", ["base": "HEAD\0x"]) { _, e in e }
    check("NUL in a command", "ade_mem_check", ["command": ["./a.out", "1\0x"], "limit_mb": 50]) { _, e in e }
    check("sizes of the wrong type", "ade_mem_check", ["command": ["./a.out", "{n}"], "limit_mb": 50, "sizes": ["1", "2", "4"]]) { o, e in e && (o["error"] as? String)?.contains("wrong type") == true }
    check("{n} without sizes", "ade_mem_check", ["command": ["./a.out", "{n}"], "limit_mb": 50]) { _, e in e }
    check("an option instead of a program", "ade_mem_check", ["command": ["-m", "9999", "./a.out", "1"], "limit_mb": 50]) { o, e in e && (o["error"] as? String)?.contains("not a program name") == true }
    check("a script", "ade_mem_check", ["command": ["./evil.sh"], "limit_mb": 50]) { _, e in e }
    check("another shell", "ade_mem_check", ["command": ["/bin/csh", "-c", "true"], "limit_mb": 50]) { _, e in e }
    check("child processes are blocked", "ade_mem_check", ["command": ["./s.out"], "limit_mb": 50, "runs": 1]) { o, _ in passed(o) }

    check("a program cannot forge its peak", "ade_mem_check", ["command": ["./t.out", "{n}"], "limit_mb": 100, "sizes": [5, 20, 60]]) { o, _ in rule(o) == "growth-linear" }
    check("a program cannot become another", "ade_mem_check", ["command": ["./t.out", "become"], "limit_mb": 50, "runs": 1]) { o, e in
      // It returns 3 only when the switch was refused.
      !e && ((o["runs"] as? [[String: Any]])?.first?["exit_code"] as? Int) == 3
    }
    check("a program that hides is still stopped", "ade_mem_check", ["command": ["./t.out", "hide"], "limit_mb": 50, "timeout_s": 1]) { o, _ in !passed(o) }
    total += 1
    if !DevProcess.run("/usr/bin/pgrep", ["-f", "t.out hide"], cwd: root, timeout: 5).stdout.isEmpty { failed += 1; print("[FAIL] dev-tools: a hidden program is still running") }

    let local = ["POST /mcp HTTP/1.1", "Host: 127.0.0.1:7342"]
    let requests: [([String], Bool)] = [
      (local, true), (local + ["Origin: http://localhost:3000"], true), (local + ["Origin: https://example.com"], false),
      (local + ["Origin: null"], false), (["POST /mcp HTTP/1.1", "Host: rebind.example:7342"], false),
      (local + ["Origin: http://127.0.0.1.example.com"], false),
    ]
    total += 1
    if requests.contains(where: { ProtocolServerManager.isLocalRequest($0.0) != $0.1 }) { failed += 1; print("[FAIL] dev-tools: local request check") }
    let router = DualProtocolRouter(harnessPath: "/usr/bin/false", workspacePath: root, agulKernel: sharedKernel)
    let over = router.handleMcpLine("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"ade_mem_check\",\"arguments\":{\"command\":[\"./a.out\",\"1\"],\"limit_mb\":50}}}")
    total += 1
    if over.responses.first?.contains("unknown_tool") != true || over.responses.first?.contains("tool not found: ade_mem_check") != true { failed += 1; print("[FAIL] dev-tools: the app server runs programs") }

    // A code graph server that answers once and then stops reading must not take this process down.
    write(root + "/fake.sh", "#!/bin/sh\nread l\necho '{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{}}'\nexec 0<&-\n")
    chmod(root + "/fake.sh", 0o755)
    setenv("ADE_RULITE_BIN", root + "/fake.sh", 1)
    let broken = ADEDevTools(kernel: sharedKernel).call(name: "ade_codegraph", args: ["action": "hotspots"], workspace: root)
    unsetenv("ADE_RULITE_BIN")
    total += 1
    if broken?.isError != true { failed += 1; print("[FAIL] dev-tools: broken code graph server") }
    print(failed == 0 ? "[PASS] dev-tools: \(total) checks" : "[FAIL] dev-tools: \(failed) of \(total) failed")
    return failed == 0 ? 0 : 1
  }
}
