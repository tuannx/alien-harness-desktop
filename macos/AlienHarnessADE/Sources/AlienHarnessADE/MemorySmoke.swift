import Foundation

/// `--smoke-memory`: checks that moving the transcript to disk never loses or reorders messages.
@MainActor
enum ADEMemorySmoke {
  static func run(workspace: String) -> Int32 {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("ade-mem-smoke-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: root) }
    var checks: [String: Bool] = [:]
    let kernel = AgulDesktopKernel(workspacePath: workspace)
    defer { kernel.shutdown() }

    let dir = root.appendingPathComponent("spool")
    func limits(warm: Int, diskMB: Int) -> ADEResourceLimits {
      ADEResourceLimits(memoryMB: 140, diskMB: diskMB, warmBytes: warm, hotLimit: 60, hotKeep: 30, hiddenDelay: 30, reason: "")
    }
    let client = HarnessRpcClient(workspacePath: workspace, agulKernel: kernel, transcriptDirectory: dir)
    client.applyLimits(limits(warm: 0, diskMB: 100))
    let expected = (0..<200).map { i in
      i % 2 == 0
        ? ADEChatMessage(role: "user", content: "hỏi \(i)")
        : ADEChatMessage(
            role: "assistant", content: "đáp \(i)\nline two", reasoning: "r\(i)",
            toolCalls: [ADEToolCallStep(id: "t\(i)", name: "read", status: "ok", output: "out \(i)")])
    }
    let ids = expected.map(\.id)
    func allIds() -> [UUID] { read(client) }

    func read(_ c: HarnessRpcClient) -> [UUID] {
      var out: [UUID] = []
      return c.forEachMessage { out.append($0.id) } ? out : []
    }

    client.replaceMessages(expected)
    checks["windowed"] = client.messages.count == 30 && client.totalMessageCount == 200
    checks["orderKept"] = allIds() == ids

    client.loadEarlierMessages()
    let paged = client.messages.first
    checks["pagedIn"] = client.messages.map(\.id) == Array(ids.suffix(60)) && paged?.content == "hỏi 140"
    checks["fieldsKept"] = client.messages[1].toolCalls.first?.output == "out 141" && client.messages[1].reasoning == "r141"
      && client.messages[1].timestamp == expected[141].timestamp

    client.trimToRecent()
    client.park()
    checks["parked"] = client.messages.count == 2 && client.totalMessageCount == 200
    checks["suffixFromDisk"] = client.suffixMessages(50).map(\.id) == Array(ids.suffix(50))
    client.unpark()
    checks["unparked"] = client.messages.map(\.id) == Array(ids.suffix(30)) && allIds() == ids

    // Streaming into a hidden window must keep the live message intact.
    client.park()
    for t in 0..<20 {
      client.handleLine("{\"type\":\"message_start\",\"message\":{\"role\":\"assistant\"}}")
      for part in ["a", "b", "c"] {
        client.handleLine("{\"type\":\"message_update\",\"assistantMessageEvent\":{\"type\":\"text_delta\",\"delta\":\"\(part)\(t)\"}}")
      }
    }
    var tail: [String] = []
    let readable = client.forEachMessage { tail.append($0.content) }
    checks["streamWhileParked"] = readable && client.messages.count <= 10
      && Array(tail.suffix(20)) == (0..<20).map { "a\($0)b\($0)c\($0)" } && client.totalMessageCount == 220
    checks["retryPromptKept"] = client.promptBeforeWindow == "hỏi 198"

    let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    let mode = files.first.flatMap { try? fm.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int }
    checks["privateFile"] = files.count == 1 && mode == 0o600
    client.discardTranscriptCache()
    checks["fileRemoved"] = (try? fm.contentsOfDirectory(atPath: dir.path))?.isEmpty == true

    // The spool directory cannot be created: everything must stay in memory.
    let blocker = root.appendingPathComponent("not-a-directory")
    try? Data().write(to: blocker)
    let noDisk = HarnessRpcClient(workspacePath: workspace, agulKernel: kernel, transcriptDirectory: blocker)
    noDisk.applyLimits(limits(warm: 0, diskMB: 100))
    noDisk.replaceMessages(expected)
    noDisk.park()
    checks["diskFailureKeepsMessages"] = read(noDisk) == ids && noDisk.transcriptUsage.disk == 0 && noDisk.transcriptUsage.memory > 0

    // Save disk: no file at all. Then switch modes with a chat open, both ways.
    let dir2 = root.appendingPathComponent("modes")
    let modes = HarnessRpcClient(workspacePath: workspace, agulKernel: kernel, transcriptDirectory: dir2)
    modes.applyLimits(limits(warm: 4 << 20, diskMB: 0))
    modes.replaceMessages(expected)
    modes.park()
    modes.flushTranscript()
    checks["saveDiskWritesNothing"] = !fm.fileExists(atPath: dir2.path) && modes.transcriptUsage.written == 0 && read(modes) == ids
    modes.applyLimits(limits(warm: 4 << 20, diskMB: 100))
    let beforeIdle = modes.transcriptUsage
    modes.flushTranscript()
    let afterIdle = modes.transcriptUsage
    checks["idleMovesRamToDisk"] = beforeIdle.disk == 0 && afterIdle.memory == 0 && afterIdle.disk == beforeIdle.memory && read(modes) == ids
    modes.applyLimits(limits(warm: 4 << 20, diskMB: 0))
    checks["diskToRam"] = modes.transcriptUsage.disk == 0 && modes.transcriptUsage.memory == afterIdle.disk
      && (try? fm.contentsOfDirectory(atPath: dir2.path))?.isEmpty == true && read(modes) == ids

    // Disk limit reached: stop writing, keep the rest in RAM.
    let full = TranscriptStore(directory: root.appendingPathComponent("full"))
    full.setLimits(warm: 0, disk: 3_000)
    let stored = full.append(expected[...])
    checks["diskLimitHolds"] = stored && full.diskBytes > 0 && full.diskBytes <= 3_000 && full.memoryBytes > 0
      && full.read(0..<200)?.map(\.id) == ids
    full.discard()

    // Policy: what each mode means on different machines.
    let gb: UInt64 = 1 << 30
    func policy(_ m: ADEResourceMode, ram: UInt64, freeGB: Int64, _ edit: (inout ADEResourceConfig) -> Void = { _ in }) -> ADEResourceLimits {
      var c = ADEResourceConfig()
      c.mode = m
      edit(&c)
      return .resolve(c, physicalBytes: ram * gb, freeDiskBytes: freeGB << 30)
    }
    let auto = policy(.auto, ram: 48, freeGB: 600)
    checks["policyAuto"] = auto.diskMB == 400 && policy(.auto, ram: 8, freeGB: 600).memoryMB < auto.memoryMB
      && policy(.auto, ram: 48, freeGB: 20).diskMB == 204
    checks["policyLowDisk"] = policy(.auto, ram: 48, freeGB: 4).diskMB == 0 && policy(.custom, ram: 48, freeGB: 0).diskMB == 0
    checks["policySaveMemory"] = policy(.saveMemory, ram: 48, freeGB: 600).hotLimit < auto.hotLimit
    checks["policySaveDisk"] = policy(.saveDisk, ram: 8, freeGB: 600).diskMB == 0
    let wild = policy(.custom, ram: 48, freeGB: 600) { $0.customMemoryMB = -5; $0.customDiskMB = 999_999 }
    checks["policyClampsCustom"] = wild.memoryMB == 96 && wild.diskMB == 2048

    // The choice survives a restart; a damaged file falls back to Auto.
    let cfgUrl = root.appendingPathComponent("cfg/resources.json")
    let governor = ADEResourceGovernor(client: modes, configUrl: cfgUrl)
    governor.update { $0.mode = .custom; $0.customDiskMB = 64 }
    checks["configSaved"] = ADEResourceConfig.load(from: cfgUrl) == governor.config && governor.limits.diskMB == 64 && governor.memoryMB > 0
    try? Data("{".utf8).write(to: cfgUrl)
    checks["configDamaged"] = ADEResourceConfig.load(from: cfgUrl) == ADEResourceConfig()

    // Files of dead runs are removed, files of live runs and unrelated files are not.
    let stale = dir.appendingPathComponent("999999-x.pages")
    let live = dir.appendingPathComponent("\(getpid())-x.pages")
    let other = dir.appendingPathComponent("notes.txt")
    for f in [stale, live, other] { try? Data().write(to: f) }
    TranscriptStore.removeStale(directory: dir)
    checks["staleCleanup"] = !fm.fileExists(atPath: stale.path) && fm.fileExists(atPath: live.path) && fm.fileExists(atPath: other.path)

    for i in 0..<2_000 { client.terminalLines.append("line \(i)") }
    checks["logsCapped"] = client.terminalLines.count <= 600 && client.terminalLines.last == "line 1999"

    let ok = checks.values.allSatisfy { $0 }
    if let d = try? JSONSerialization.data(withJSONObject: ["ok": ok, "checks": checks] as [String: Any], options: [.sortedKeys]) {
      print(String(decoding: d, as: UTF8.self))
    }
    return ok ? 0 : 1
  }
}
