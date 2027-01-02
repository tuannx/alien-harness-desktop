import AppKit
import Darwin
import Foundation
import Observation

/// Watches RAM and disk together, turns the user's mode into limits for this machine, and moves
/// chat history between the two when the user is away or a resource runs short.
@MainActor
@Observable
public final class ADEResourceGovernor {
  public enum Level: Sendable { case ok, near, over }

  public private(set) var config: ADEResourceConfig
  public private(set) var limits: ADEResourceLimits
  public private(set) var memoryMB: Int = 0
  public private(set) var diskBytes: Int = 0
  public private(set) var compressedBytes: Int = 0
  public private(set) var writtenBytes: Int = 0
  public private(set) var freeDiskGB: Int = 0
  public private(set) var saveError: String = ""

  @ObservationIgnored private let client: HarnessRpcClient
  @ObservationIgnored private let configUrl: URL
  @ObservationIgnored private weak var window: NSWindow?
  @ObservationIgnored private var pending: Task<Void, Never>?
  @ObservationIgnored private var sampler: Task<Void, Never>?
  @ObservationIgnored private var pressure: DispatchSourceMemoryPressure?
  @ObservationIgnored private var observers: [NSObjectProtocol] = []
  @ObservationIgnored private var hiddenDelayOverride: TimeInterval?
  @ObservationIgnored private var modeIsOverridden = false
  private static let inactiveDelay: TimeInterval = 120

  public static var defaultConfigUrl: URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/alien-harness-desktop/resources.json")
  }

  /// `modeOverride` (from --resource-mode) applies to this run only and is not saved.
  public init(client: HarnessRpcClient, configUrl: URL = ADEResourceGovernor.defaultConfigUrl, modeOverride: ADEResourceMode? = nil) {
    URLCache.shared.memoryCapacity = 0
    URLCache.shared.diskCapacity = 0
    self.client = client
    self.configUrl = configUrl
    var cfg = ADEResourceConfig.load(from: configUrl)
    if let m = modeOverride {
      cfg.mode = m
      modeIsOverridden = true
    }
    self.config = cfg
    let free = Self.freeDiskBytes()
    self.limits = .resolve(cfg, physicalBytes: ProcessInfo.processInfo.physicalMemory, freeDiskBytes: free)
    client.applyLimits(limits)
    sample()
  }

  func start(window: NSWindow, hiddenDelay: TimeInterval? = nil) {
    self.window = window
    hiddenDelayOverride = hiddenDelay
    TranscriptStore.removeStale()
    observe(NSWindow.didChangeOcclusionStateNotification, object: window)
    observe(NSWindow.didBecomeKeyNotification, object: window)
    observe(NSApplication.didBecomeActiveNotification, object: nil)
    observe(NSApplication.didResignActiveNotification, object: nil)

    let src = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    src.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.release() }
    }
    src.resume()
    pressure = src

    sampler = Task { [weak self] in
      while !Task.isCancelled {
        // Nobody sees the numbers while the window is hidden, so check less often.
        try? await Task.sleep(for: .seconds(self?.isVisible == true ? 10 : 60))
        guard !Task.isCancelled, let self else { return }
        self.sample()
        // Never trim under someone who is reading; new messages already keep the view in bounds.
        if self.memoryLevel == .over && !NSApplication.shared.isActive { self.release() }
      }
    }
  }

  func stop() {
    pending?.cancel()
    sampler?.cancel()
    pressure?.cancel()
    pressure = nil
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
  }

  public func update(_ change: (inout ADEResourceConfig) -> Void) {
    var next = config
    change(&next)
    guard next != config else { return }
    config = next
    do {
      if !modeIsOverridden { try next.save(to: configUrl) }
      saveError = ""
    } catch {
      saveError = "Could not save: \(error.localizedDescription)"
    }
    sample()
  }

  public var memoryLevel: Level { Self.level(Double(memoryMB), of: Double(limits.memoryMB)) }
  public var diskLevel: Level {
    limits.diskMB == 0 ? .ok : Self.level(Double(diskBytes), of: Double(limits.diskMB) * 1_048_576)
  }

  private static func level(_ used: Double, of limit: Double) -> Level {
    guard limit > 0 else { return .ok }
    let r = used / limit
    return r > 1 ? .over : (r >= 0.85 ? .near : .ok)
  }

  /// Assigns only what changed, so an idle app does not redraw.
  public func sample() {
    let free = Self.freeDiskBytes()
    let next = ADEResourceLimits.resolve(config, physicalBytes: ProcessInfo.processInfo.physicalMemory, freeDiskBytes: free)
    if next != limits {
      limits = next
      client.applyLimits(next)
    }
    let use = client.transcriptUsage
    set(\.memoryMB, Int((Double(ADEMemoryVitals.footprintWithHelpers()) / 1_048_576).rounded()))
    set(\.diskBytes, use.disk)
    set(\.compressedBytes, use.memory)
    set(\.writtenBytes, use.written)
    set(\.freeDiskGB, Int(free / 1_073_741_824))
  }

  private func set(_ path: ReferenceWritableKeyPath<ADEResourceGovernor, Int>, _ value: Int) {
    if self[keyPath: path] != value { self[keyPath: path] = value }
  }

  /// Space macOS is willing to give to data that can be recreated or thrown away.
  private static func freeDiskBytes() -> Int64 {
    let url = FileManager.default.homeDirectoryForCurrentUser
    let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForOpportunisticUsageKey, .volumeAvailableCapacityKey])
    if let n = v?.volumeAvailableCapacityForOpportunisticUsage, n > 0 { return n }
    return Int64(v?.volumeAvailableCapacity ?? 0)
  }

  /// The key window of the active app counts as visible even if the occlusion update is late, so
  /// the user never returns to an empty chat.
  private var isVisible: Bool {
    guard let w = window else { return false }
    return w.occlusionState.contains(.visible) || (w.isKeyWindow && NSApplication.shared.isActive)
  }

  private func observe(_ name: Notification.Name, object: Any?) {
    observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.activityChanged() }
    })
  }

  private func activityChanged() {
    pending?.cancel()
    pending = nil
    if isVisible {
      client.unpark()
      sample()
    }
    if isVisible && NSApplication.shared.isActive { return }
    let delay = isVisible ? Self.inactiveDelay : (hiddenDelayOverride ?? limits.hiddenDelay)
    pending = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled else { return }
      self?.release()
    }
  }

  private func release() {
    URLCache.shared.removeAllCachedResponses()
    MDParseCache.shared.clear()
    if isVisible {
      client.trimToRecent()
    } else {
      client.park()
      // A hidden window does not redraw by itself, so the old message views would stay alive.
      window?.contentView?.layoutSubtreeIfNeeded()
    }
    client.flushTranscript()
    Task { [weak self] in
      // Let SwiftUI drop the views first, then hand the freed pages back to macOS.
      try? await Task.sleep(for: .milliseconds(500))
      _ = malloc_zone_pressure_relief(nil, 0)
      self?.sample()
    }
  }
}
