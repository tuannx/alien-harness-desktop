import AppKit
import SwiftUI

private func levelColor(_ level: ADEResourceGovernor.Level, palette: ADEPalette) -> Color {
  switch level {
  case .ok: return palette.fgMuted
  case .near: return palette.statusWarning
  case .over: return palette.statusDanger
  }
}

private func sizeText(_ bytes: Int) -> String {
  if bytes < 1_048_576 { return "\(bytes / 1024) KB" }
  return String(format: "%.1f MB", Double(bytes) / 1_048_576)
}

/// Two small bars in the sidebar footer: RAM and disk. Gray until a limit is close.
struct ADEResourceChip: View {
  let resources: ADEResourceGovernor
  let advisor: ADEVitalsAdvisor
  @State private var showPopover = false
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  var body: some View {
    Button { showPopover.toggle() } label: {
      HStack(alignment: .bottom, spacing: 3) {
        bar(Double(resources.memoryMB) / Double(max(1, resources.limits.memoryMB)), resources.memoryLevel)
        bar(diskFraction, resources.diskLevel)
        if advisor.suggestions.contains(where: \.isWarning) {
          Circle().fill(palette.statusWarning).frame(width: 5, height: 5).padding(.bottom, 3)
        }
      }
      .padding(.horizontal, 7)
      .padding(.vertical, 5)
      .background(palette.surfaceSubtle)
      .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusSmall))
      .contentShape(Rectangle())
    }
    .buttonStyle(ADEPressableButtonStyle())
    .help(summary)
    .accessibilityLabel("Resource use")
    .accessibilityHint("Shows memory, disk usage, and vitals suggestions")
    .accessibilityValue(summary)
    .popover(isPresented: $showPopover, arrowEdge: .top) { ADEResourcePopover(resources: resources, advisor: advisor) }
  }

  private var diskFraction: Double {
    resources.limits.diskMB == 0 ? 0 : Double(resources.diskBytes) / (Double(resources.limits.diskMB) * 1_048_576)
  }

  private var summary: String {
    let disk = resources.limits.diskMB == 0 ? "off" : "\(sizeText(resources.diskBytes)) of \(resources.limits.diskMB) MB"
    let n = advisor.suggestions.count
    let tips = n == 0 ? "" : " · \(n) suggestion\(n == 1 ? "" : "s")"
    return "RAM \(resources.memoryMB) of \(resources.limits.memoryMB) MB · Disk \(disk)\(tips)"
  }

  private func bar(_ fraction: Double, _ level: ADEResourceGovernor.Level) -> some View {
    ZStack(alignment: .bottom) {
      Capsule().fill(palette.meterTrack)
      Capsule().fill(levelColor(level, palette: palette)).frame(height: max(2, 11 * min(1, fraction)))
    }
    .frame(width: 3, height: 11)
  }
}

struct ADEResourcePopover: View {
  let resources: ADEResourceGovernor
  let advisor: ADEVitalsAdvisor
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Memory & Disk").font(.callout.bold())

      meter("RAM", value: "\(resources.memoryMB) of \(resources.limits.memoryMB) MB",
            used: Double(resources.memoryMB), limit: Double(resources.limits.memoryMB), level: resources.memoryLevel)
      if resources.limits.diskMB == 0 {
        meter("Disk", value: "Off", used: 0, limit: 1, level: .ok)
      } else {
        meter("Disk", value: "\(sizeText(resources.diskBytes)) of \(resources.limits.diskMB) MB",
              used: Double(resources.diskBytes), limit: Double(resources.limits.diskMB) * 1_048_576, level: resources.diskLevel)
      }

      Picker("Mode", selection: Binding(
        get: { resources.config.mode },
        set: { m in resources.update { $0.mode = m } }
      )) {
        ForEach(ADEResourceMode.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()

      if resources.config.mode == .custom {
        limitSlider("RAM limit", unit: "\(resources.config.customMemoryMB) MB",
                    value: \.customMemoryMB, range: ADEResourceConfig.memoryRange, step: 16)
        limitSlider("Disk limit", unit: resources.config.customDiskMB == 0 ? "Off" : "\(resources.config.customDiskMB) MB",
                    value: \.customDiskMB, range: ADEResourceConfig.diskRange, step: 64)
      }

      Text(resources.limits.reason)
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Text("Older chat in RAM: \(sizeText(resources.compressedBytes)) · Written to disk since launch: \(sizeText(resources.writtenBytes)) · Free disk: \(resources.freeDiskGB) GB")
        .font(.caption2)
        .monospacedDigit()
        .foregroundStyle(palette.fgMuted)
        .fixedSize(horizontal: false, vertical: true)
      if !resources.saveError.isEmpty {
        Text(resources.saveError).font(.caption2).foregroundStyle(palette.statusDanger)
      }

      if !advisor.suggestions.isEmpty || !advisor.actionError.isEmpty {
        Divider()
        Text("Suggestions").font(.caption.bold())
        ForEach(advisor.suggestions) { ADESuggestionRow(suggestion: $0, advisor: advisor) }
        if !advisor.actionError.isEmpty {
          Text(advisor.actionError).font(.caption2).foregroundStyle(palette.statusDanger)
        }
      }
    }
    .padding(14)
    .frame(width: 320)
    .onAppear { resources.sample() }
  }

  private func meter(_ label: String, value: String, used: Double, limit: Double, level: ADEResourceGovernor.Level) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(label).font(.caption)
        Spacer()
        Text(value).font(.system(.caption, design: .monospaced)).monospacedDigit().foregroundStyle(palette.fgSecondary)
      }
      ProgressView(value: min(used, limit), total: max(limit, 1))
        .progressViewStyle(.linear)
        .tint(level == .ok ? palette.accentHero : levelColor(level, palette: palette))
    }
  }

  private func limitSlider(
    _ label: String, unit: String, value: WritableKeyPath<ADEResourceConfig, Int>, range: ClosedRange<Int>, step: Int
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(label).font(.caption)
        Spacer()
        Text(unit).font(.system(.caption, design: .monospaced)).monospacedDigit().foregroundStyle(palette.fgSecondary)
      }
      Slider(value: Binding(
        get: { Double(resources.config[keyPath: value]) },
        set: { v in
          // Round here: a `step:` slider would draw a tick mark for every step.
          let n = Int((v / Double(step)).rounded()) * step
          resources.update { $0[keyPath: value] = min(range.upperBound, max(range.lowerBound, n)) }
        }
      ), in: Double(range.lowerBound)...Double(range.upperBound))
      .controlSize(.small)
      .accessibilityLabel(label)
    }
  }
}

private struct ADESuggestionRow: View {
  let suggestion: ADESuggestion
  let advisor: ADEVitalsAdvisor
  @State private var confirming: ADELocalServer?

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: suggestion.isWarning ? "exclamationmark.circle" : "lightbulb")
        .font(.caption)
        .foregroundStyle(suggestion.isWarning ? Color.orange : Color.secondary)
      VStack(alignment: .leading, spacing: 4) {
        Text(suggestion.subject).font(.caption.bold())
        Text(suggestion.evidence).font(.caption).foregroundStyle(.secondary)
        action
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      Button { advisor.dismiss(suggestion) } label: { Image(systemName: "xmark").font(.caption2) }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Hide for a day")
        .accessibilityLabel("Hide this suggestion for a day")
    }
    .confirmationDialog(
      "Quit \(confirming?.label ?? "")?",
      isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
      presenting: confirming
    ) { server in
      Button("Quit", role: .destructive) { advisor.quit(server) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("Anything using this server will stop working until you start it again.")
    }
  }

  @ViewBuilder private var action: some View {
    switch suggestion.action {
    case .quitServer:
      Button("Quit…") { confirming = advisor.server(for: suggestion) }.controlSize(.small)
    case .saveMemory:
      if advisor.canSaveMemory {
        Button("Switch to Save RAM") { advisor.saveMemory() }.controlSize(.small)
      } else {
        hint("Quit and reopen the app to start fresh.")
      }
    case .closeApps:
      Button("Open Activity Monitor") {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
      }
      .controlSize(.small)
    case .freeDisk:
      hint("Older chat stays in RAM until there is more space.")
    case .keepSession:
      hint("Staying in one chat with one model lets the provider reuse the cache.")
    }
  }

  private func hint(_ text: String) -> some View {
    Text(text).font(.caption2).foregroundStyle(.tertiary)
  }
}
