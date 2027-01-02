import Darwin
import Foundation

/// Holds finished chat messages that are not on screen, as compressed pages. New pages stay in RAM;
/// the oldest move to disk when the RAM share is used up. Messages are never dropped: a page that
/// may not or cannot be written stays in RAM.
/// The file belongs to this process run (0600) and is removed on reset, exit, or next launch.
final class TranscriptStore {
  private enum Place {
    case memory(Data)
    case disk(offset: UInt64, length: Int)
  }

  private struct Page {
    let first: Int
    let count: Int
    var place: Place
  }

  static let pageSize = 30

  private let directory: URL
  private let fileUrl: URL
  private var handle: FileHandle?
  private var pages: [Page] = []
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()

  private(set) var count = 0
  private(set) var memoryBytes = 0
  private(set) var diskBytes = 0
  /// Total written since launch, to make disk wear visible.
  private(set) var writtenBytes = 0
  private(set) var warmLimit = 0
  private(set) var diskLimit = 0

  static var defaultDirectory: URL {
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return caches.appendingPathComponent("io.tuannx.alien-harness-desktop/transcripts", isDirectory: true)
  }

  init(directory: URL = TranscriptStore.defaultDirectory) {
    self.directory = directory
    self.fileUrl = directory.appendingPathComponent("\(getpid())-\(UUID().uuidString).pages")
  }

  deinit { discard() }

  func setLimits(warm: Int, disk: Int) {
    warmLimit = warm
    diskLimit = disk
    if disk < diskBytes { pullFromDisk() }
    spill(downTo: warm)
  }

  /// Stores all messages or none. On failure the caller must keep them.
  func append(_ messages: ArraySlice<ADEChatMessage>) -> Bool {
    var added: [Page] = []
    var i = messages.startIndex
    var next = count
    while i < messages.endIndex {
      let end = min(messages.endIndex, i + Self.pageSize)
      let packed: Data? = autoreleasepool {
        guard let raw = try? encoder.encode(Array(messages[i..<end])) else { return nil }
        return try? (raw as NSData).compressed(using: .lzfse) as Data
      }
      guard let packed else { return false }
      added.append(Page(first: next, count: end - i, place: .memory(packed)))
      memoryBytes += packed.count
      next += end - i
      i = end
    }
    pages.append(contentsOf: added)
    count = next
    // Spill to half the limit, so writes are few and large.
    if memoryBytes > warmLimit { spill(downTo: warmLimit / 2) }
    return true
  }

  /// Returns nil if any message in the range cannot be read back.
  func read(_ range: Range<Int>) -> [ADEChatMessage]? {
    let r = range.clamped(to: 0..<count)
    var out: [ADEChatMessage] = []
    out.reserveCapacity(r.count)
    for p in pages where p.first < r.upperBound && p.first + p.count > r.lowerBound {
      let all: [ADEChatMessage]? = autoreleasepool {
        guard let packed = data(of: p),
              let raw = try? (packed as NSData).decompressed(using: .lzfse) as Data,
              let decoded = try? decoder.decode([ADEChatMessage].self, from: raw),
              decoded.count == p.count else { return nil }
        return decoded
      }
      guard let all else { return nil }
      out.append(contentsOf: all[max(0, r.lowerBound - p.first)..<min(p.count, r.upperBound - p.first)])
    }
    return out
  }

  /// Moves everything the disk limit allows out of RAM (window hidden, or memory is short).
  func flush() { spill(downTo: 0) }

  func reset() {
    pages.removeAll()
    count = 0
    memoryBytes = 0
    diskBytes = 0
    closeFile()
  }

  func discard() { reset() }

  private func data(of page: Page) -> Data? {
    switch page.place {
    case .memory(let d): return d
    case .disk(let offset, let length):
      guard let h = handle, (try? h.seek(toOffset: offset)) != nil,
            let d = try? h.read(upToCount: length), d.count == length else { return nil }
      return d
    }
  }

  /// Oldest pages first, in one write.
  private func spill(downTo target: Int) {
    guard diskLimit > 0, memoryBytes > target else { return }
    var blob = Data()
    var moved: [(index: Int, place: Place)] = []
    var left = memoryBytes
    var plannedBytes = 0
    for (i, p) in pages.enumerated() {
      guard case .memory(let d) = p.place else { continue }
      if left <= target || diskBytes + plannedBytes + d.count > diskLimit { break }
      moved.append((i, .disk(offset: UInt64(diskBytes + plannedBytes), length: d.count)))
      plannedBytes += d.count
      left -= d.count
    }
    guard !moved.isEmpty, let h = openHandle() else { return }
    blob.reserveCapacity(plannedBytes)
    for m in moved {
      if case .memory(let d) = pages[m.index].place { blob.append(d) }
    }
    do {
      try h.seek(toOffset: UInt64(diskBytes))
      try h.write(contentsOf: blob)
    } catch {
      try? h.truncate(atOffset: UInt64(diskBytes))
      return
    }
    for m in moved { pages[m.index].place = m.place }
    diskBytes += blob.count
    writtenBytes += blob.count
    memoryBytes = left
  }

  /// Limit lowered or disk turned off: bring pages back, then delete the file.
  private func pullFromDisk() {
    var back = pages
    for i in back.indices {
      guard case .disk = back[i].place else { continue }
      guard let d = data(of: back[i]) else { return }
      back[i].place = .memory(d)
    }
    pages = back
    memoryBytes += diskBytes
    diskBytes = 0
    closeFile()
  }

  private func openHandle() -> FileHandle? {
    if let h = handle { return h }
    let fm = FileManager.default
    try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard fm.createFile(atPath: fileUrl.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return nil }
    handle = try? FileHandle(forUpdating: fileUrl)
    return handle
  }

  private func closeFile() {
    guard let h = handle else { return }
    try? h.close()
    handle = nil
    try? FileManager.default.removeItem(at: fileUrl)
  }

  /// Removes files left by runs that crashed (their pid is gone).
  static func removeStale(directory: URL = TranscriptStore.defaultDirectory) {
    let fm = FileManager.default
    guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
    for f in files where f.pathExtension == "pages" {
      guard let pid = f.lastPathComponent.split(separator: "-").first.flatMap({ pid_t($0) }) else { continue }
      if kill(pid, 0) != 0 && errno == ESRCH { try? fm.removeItem(at: f) }
    }
  }
}
