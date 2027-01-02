import Foundation

public enum ADEResourceMode: String, Codable, CaseIterable, Identifiable, Sendable {
  case auto, saveMemory, saveDisk, custom
  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .auto: return "Auto"
    case .saveMemory: return "Save RAM"
    case .saveDisk: return "Save disk"
    case .custom: return "Custom"
    }
  }
}

/// User choice, stored in ~/.config/alien-harness-desktop/resources.json.
public struct ADEResourceConfig: Codable, Equatable, Sendable {
  public var mode: ADEResourceMode = .auto
  public var customMemoryMB: Int = 140
  public var customDiskMB: Int = 200

  public static let memoryRange = 96...512
  public static let diskRange = 0...2048

  public init() {}

  static func load(from url: URL) -> ADEResourceConfig {
    guard let data = try? Data(contentsOf: url),
          let cfg = try? JSONDecoder().decode(ADEResourceConfig.self, from: data) else { return ADEResourceConfig() }
    return cfg
  }

  func save(to url: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(self).write(to: url, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}

/// What the config means on this machine right now.
public struct ADEResourceLimits: Equatable, Sendable {
  public var memoryMB: Int
  public var diskMB: Int
  /// Compressed history kept in RAM before it goes to disk. Unused when `diskMB` is 0.
  public var warmBytes: Int
  /// Message views on screen: trim to `hotKeep` when `hotLimit` is passed.
  public var hotLimit: Int
  public var hotKeep: Int
  public var hiddenDelay: TimeInterval
  public var reason: String

  private static let mb = 1_048_576
  /// Measured with --bench-memory: an empty window plus the cost of each rendered message.
  private static let baseMB = 60.0
  private static let messageMB = 1.3

  public static func resolve(_ cfg: ADEResourceConfig, physicalBytes: UInt64, freeDiskBytes: Int64) -> ADEResourceLimits {
    let smallMemory = physicalBytes <= 8 * 1_073_741_824
    let freeMB = Int(max(0, freeDiskBytes) / Int64(mb))
    // Same idea as Chromium's caches: a small share of what is free, with a ceiling.
    let share = freeMB / 100

    var memory: Int
    var disk: Int
    var warm = 4 * mb
    var delay: TimeInterval = 30
    var floorMB = 5 * 1024
    var reason: String
    switch cfg.mode {
    case .auto:
      memory = smallMemory ? 110 : 140
      disk = min(400, share)
      warm = 2 * mb
      delay = 20
      reason = "Recent chat in RAM, older chat on disk when idle."
    case .saveMemory:
      memory = 96
      disk = min(1024, share * 2)
      warm = 0
      delay = 10
      floorMB = 2 * 1024
      reason = "Older chat goes to disk right away."
    case .saveDisk:
      memory = smallMemory ? 128 : 160
      disk = 0
      warm = 4 * mb
      reason = "Nothing is written to disk. Older chat is compressed in RAM."
    case .custom:
      memory = min(max(cfg.customMemoryMB, ADEResourceConfig.memoryRange.lowerBound), ADEResourceConfig.memoryRange.upperBound)
      disk = min(max(cfg.customDiskMB, ADEResourceConfig.diskRange.lowerBound), ADEResourceConfig.diskRange.upperBound)
      floorMB = 1024
      reason = disk == 0 ? "Disk is off. Older chat is compressed in RAM." : "Your limits."
    }
    if disk > 0 && freeMB < floorMB {
      disk = 0
      reason = "Disk is almost full, so older chat stays compressed in RAM."
    }
    let hot = min(48, max(12, Int((Double(memory) - baseMB) / messageMB)))
    return ADEResourceLimits(
      memoryMB: memory, diskMB: disk, warmBytes: warm,
      hotLimit: hot, hotKeep: max(8, hot / 2), hiddenDelay: delay, reason: reason)
  }
}
