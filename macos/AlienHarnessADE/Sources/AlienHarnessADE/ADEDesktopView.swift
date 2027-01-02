import SwiftUI
import AppKit
import Observation
import AlienHarnessADECore

@MainActor
@Observable
public final class ADEViewModel {
  public var showSidebar = true
  public var showRightDock = false
  public var showPalette = false
  public var showModelsSheet = false
  public var showImportSheet = false
  public var showProtocolsSheet = false
  public var showTouchCanvas = false
  public var activeMainPanel = "conversation"
  public var pluginsTab = "skills"
  public var showSidebarSearch = false
  public var showFilterPopover = false
  public var showModePopover = false
  public var showModelPopover = false
  public var renameSessionKey: String? = nil
  public var renameDraftTitle: String = ""
  public var renameError: String = ""
  public var collapsedWorkspaces: Set<String> = []
  public var protocolSnippetTab = "Zed ACP"
  public var copiedNotice = ""
  public var leftSidebarWidth: CGFloat = 256
  public var rightDockWidth: CGFloat = 316
  public var rightTab = "Files"
  public var draftPrompt = ""
  public var paletteQuery = ""
  public var providerSearch = ""
  public var modelSearch = ""
  public var draftApiBase = ""
  public var draftDialect = "openai"
  public var draftApiKey = ""
  public var showReasoning = true
  public var expandedThinkingIds: Set<UUID> = []
  public var expandedToolIds: Set<String> = []
  public var copiedMessageId: UUID? = nil
  public var showSessionPopover = false
  public var touchStore = AlienHarnessADETouchStore()
  public var themeMode: ADEThemeMode {
    didSet {
      if !themeOverrideActive {
        themeMode.persist()
      }
    }
  }
  private let themeOverrideActive: Bool

  public init(themeOverride: ADEThemeMode? = nil) {
    self.themeOverrideActive = (themeOverride != nil)
    self.themeMode = themeOverride ?? ADEThemeMode.loadPersisted()
  }
}

public struct ADEDesktopView: View {
  @Bindable var client: HarnessRpcClient
  @Bindable var vm: ADEViewModel
  @Bindable var catalog: ModelCatalogStore
  @Bindable var sessionStore: SessionStore
  @Bindable var protocols: ProtocolServerManager
  @Bindable var governance: RuntimeGovernanceStore
  @Bindable var automation: AutomationStore
  let resources: ADEResourceGovernor
  let advisor: ADEVitalsAdvisor

  public init(
    client: HarnessRpcClient,
    vm: ADEViewModel,
    catalog: ModelCatalogStore,
    sessionStore: SessionStore,
    protocols: ProtocolServerManager,
    governance: RuntimeGovernanceStore,
    automation: AutomationStore,
    resources: ADEResourceGovernor,
    advisor: ADEVitalsAdvisor
  ) {
    self.client = client
    self.vm = vm
    self.catalog = catalog
    self.sessionStore = sessionStore
    self.protocols = protocols
    self.governance = governance
    self.automation = automation
    self.resources = resources
    self.advisor = advisor
  }

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @FocusState private var composerFocused: Bool

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }
  private var sidebarBg: Color { palette.sidebarSurface }
  private var canvasBg: Color { palette.canvasGround }
  private var composerBg: Color { palette.composerSurface }
  private var userBubbleBg: Color { palette.userBubbleSurface }
  private var hairlineColor: Color { palette.borderSubtle }

  public var body: some View {
    GeometryReader { geo in
      let totalW = geo.size.width
      let leftW: CGFloat = vm.showSidebar ? min(max(vm.leftSidebarWidth, 220), 340) : 0
      let rightW: CGFloat = vm.showRightDock ? min(max(vm.rightDockWidth, 260), 440) : 0
      let divCount: CGFloat = (vm.showSidebar ? 1 : 0) + (vm.showRightDock ? 1 : 0)
      let centerW = max(380, totalW - leftW - rightW - divCount * 5)

      HStack(spacing: 0) {
        if vm.showSidebar {
          leftSessionsSidebar
            .frame(width: leftW)
            .frame(maxHeight: .infinity)
            .background(sidebarBg)

          dragHandle(isLeft: true)
        }

        centerChatStage
          .frame(width: centerW)
          .frame(maxHeight: .infinity)
          .background(canvasBg)

        if vm.showRightDock {
          dragHandle(isLeft: false)

          rightDockSidebar
            .frame(width: rightW)
            .frame(maxHeight: .infinity)
            .background(sidebarBg)
        }
      }
      .frame(width: totalW, height: geo.size.height, alignment: .leading)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .ignoresSafeArea(.container, edges: .top)
    .preferredColorScheme(vm.themeMode.colorScheme)
    .background(ADEThemeWindowSync(themeMode: vm.themeMode, canvasNSColor: palette.canvasGroundRGB.nsColor))
    .sheet(isPresented: $vm.showPalette) { commandPaletteSheet }
    .sheet(isPresented: $vm.showModelsSheet) { modelsSettingsSheet }
    .sheet(isPresented: $vm.showImportSheet) { sessionImportSheet }
    .sheet(isPresented: $vm.showProtocolsSheet) { protocolsSheet }
    .sheet(isPresented: Binding(
      get: { vm.renameSessionKey != nil },
      set: { if !$0 { vm.renameSessionKey = nil; vm.renameError = "" } }
    )) {
      let trimmedTitle = vm.renameDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
      VStack(alignment: .leading, spacing: 12) {
        Text("Rename Session").font(.headline)
        VStack(alignment: .leading, spacing: 4) {
          Text("Session title")
            .font(.caption.weight(.medium))
            .foregroundStyle(palette.fgSecondary)
          TextField("Enter a descriptive title", text: $vm.renameDraftTitle)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Session title")
            .onChange(of: vm.renameDraftTitle) { _, _ in
              if !vm.renameError.isEmpty { vm.renameError = "" }
            }
          if !vm.renameError.isEmpty {
            Text(vm.renameError)
              .font(.caption2)
              .foregroundStyle(palette.statusDanger)
              .accessibilityLabel("Validation error: \(vm.renameError)")
          }
        }
        HStack {
          Spacer()
          Button("Cancel") {
            vm.renameSessionKey = nil
            vm.renameError = ""
          }
          Button("Save") {
            guard !trimmedTitle.isEmpty else {
              vm.renameError = "Title cannot be empty."
              return
            }
            if let k = vm.renameSessionKey {
              sessionStore.renameSession(uniqueKey: k, newTitle: trimmedTitle)
            }
            vm.renameSessionKey = nil
            vm.renameError = ""
          }
          .buttonStyle(.borderedProminent)
          .disabled(trimmedTitle.isEmpty)
        }
      }
      .padding(18)
      .frame(width: 340)
    }
    .sheet(item: Binding(
      get: { client.pendingApproval },
      set: { client.pendingApproval = $0 }
    )) { card in
      approvalSheet(card: card)
    }
    .background(hiddenShortcutButtons)
  }

  private func dragHandle(isLeft: Bool) -> some View {
    ZStack {
      canvasBg
      Rectangle()
        .fill(hairlineColor)
        .frame(width: 1)
    }
    .frame(width: 5)
    .contentShape(Rectangle())
    .gesture(
      DragGesture(minimumDistance: 1)
        .onChanged { value in
          if isLeft {
            vm.leftSidebarWidth = min(max(vm.leftSidebarWidth + value.translation.width, 220), 340)
          } else {
            vm.rightDockWidth = min(max(vm.rightDockWidth - value.translation.width, 260), 440)
          }
        }
    )
  }

  private var hiddenShortcutButtons: some View {
    Group {
      Button("") { startNewChat() }.keyboardShortcut("n", modifiers: .command)
      Button("") { vm.showPalette.toggle() }.keyboardShortcut("k", modifiers: .command)
      Button("") { vm.showSidebar.toggle() }.keyboardShortcut("b", modifiers: .command)
      Button("") { vm.showRightDock.toggle() }.keyboardShortcut("j", modifiers: .command)
      Button("") {
        vm.showRightDock = true
        vm.rightTab = "CodeGraph"
      }.keyboardShortcut("g", modifiers: [.command, .shift])
    }
    .hidden()
  }

  // MARK: - Helpers

  private func chooseWorkspaceFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.directoryURL = URL(fileURLWithPath: client.workspacePath)
    panel.prompt = "Open Workspace"
    if panel.runModal() == .OK, let url = panel.url {
      _ = client.switchWorkspace(url.path, apiKeyOverride: catalog.resolveApiKey(for: catalog.config.provider))
    }
  }

  private func openModelsSheet() {
    let pid = catalog.config.provider
    catalog.selectedProviderId = pid
    catalog.selectedModelId = catalog.config.model
    vm.draftApiBase = catalog.effectiveApiBase(for: pid)
    vm.draftDialect = catalog.config.apiDialect
    vm.draftApiKey = ""
    vm.showModelsSheet = true
  }

  private func startNewChat() {
    sessionStore.selectedSessionId = nil
    vm.activeMainPanel = "conversation"
    vm.showTouchCanvas = false
    client.replaceMessages([])
    vm.expandedThinkingIds.removeAll()
    vm.expandedToolIds.removeAll()
  }

  private func copySessionMarkdown() {
    var parts: [String] = ["# Alien Harness ADE Session", ""]
    let complete = client.forEachMessage { m in
      parts.append("## \(m.role.capitalized)")
      if !m.reasoning.isEmpty {
        parts.append("> Thinking: \(m.reasoning)")
      }
      parts.append(m.content)
      parts.append("")
    }
    guard complete else {
      client.lastError = "Could not read earlier messages from the transcript cache."
      return
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(parts.joined(separator: "\n"), forType: .string)
  }

  private func submitDraftPrompt() {
    let trimmed = vm.draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    if trimmed.hasPrefix("/goal ") || trimmed == "/goal" {
      vm.showRightDock = true
      vm.rightTab = "Goal"
    }
    client.sendPrompt(trimmed)
    vm.draftPrompt = ""
  }

  // MARK: - Left Column: Minimal DSH-Aligned Sidebar & Workspace Tree

  private var leftSessionsSidebar: some View {
    let activeWs = URL(fileURLWithPath: client.workspacePath).lastPathComponent
    let grouped = groupedSessionsByWorkspace(activeWorkspace: activeWs)

    return VStack(spacing: 0) {
      // Integrated macOS traffic-light chrome row
      HStack {
        Spacer().frame(width: 76)
        Spacer()
        Button {
          vm.showSidebar.toggle()
        } label: {
          Image(systemName: "sidebar.left")
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Toggle Sidebar (⌘B)")
      }
      .padding(.trailing, 10)
      .frame(height: 38)

      // Brand row
      HStack(spacing: 7) {
        Image(systemName: "cpu.fill")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(palette.accentHero)
        Text("Alien Harness")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(palette.fgPrimary)
        Text("ADE")
          .font(.system(size: 9.5, weight: .semibold))
          .foregroundStyle(palette.fgSecondary)
          .padding(.horizontal, 5)
          .padding(.vertical, 1.5)
          .overlay(
            RoundedRectangle(cornerRadius: 4)
              .stroke(palette.borderStrong, lineWidth: 1)
          )
        Spacer()
      }
      .padding(.horizontal, 14)
      .padding(.top, 2)
      .padding(.bottom, 12)

      // Full-width New Session button
      Button {
        startNewChat()
      } label: {
        HStack(spacing: 7) {
          Image(systemName: "plus.circle")
            .font(.system(size: 13))
            .foregroundStyle(palette.accentHero)
          Text("New Session")
            .font(.system(size: 13, weight: .medium))
          Spacer()
          Text("⌘N")
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(palette.fgMuted)
        }
        .foregroundStyle(palette.fgPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.surfaceHover)
        .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusMedium))
        .overlay(
          RoundedRectangle(cornerRadius: ADETypography.radiusMedium)
            .stroke(palette.borderSubtle, lineWidth: 1)
        )
      }
      .buttonStyle(ADEPressableButtonStyle())
      .accessibilityLabel("New Session")
      .accessibilityHint("Starts a fresh conversation")
      .padding(.horizontal, 12)
      .padding(.bottom, 10)

      // Primary nav entries (Plugins, Automation, Sync & Import)
      VStack(spacing: 2) {
        sidebarNavRow(
          icon: "puzzlepiece.extension",
          label: "Plugins",
          active: vm.activeMainPanel == "plugins",
          trailingText: nil,
          spinning: false
        ) {
          vm.activeMainPanel = (vm.activeMainPanel == "plugins" ? "conversation" : "plugins")
        }

        sidebarNavRow(
          icon: "clock",
          label: "Automation",
          active: vm.activeMainPanel == "automation",
          trailingText: automation.tasks.filter(\.enabled).isEmpty ? nil : "\(automation.tasks.filter(\.enabled).count)",
          spinning: false
        ) {
          vm.activeMainPanel = (vm.activeMainPanel == "automation" ? "conversation" : "automation")
        }

        sidebarNavRow(
          icon: "arrow.triangle.2.circlepath",
          label: "Sync & Import",
          active: false,
          trailingText: sessionStore.isSyncing
            ? "\(Int(sessionStore.syncProgress * 100))%"
            : (sessionStore.sessions.isEmpty ? nil : "\(sessionStore.sessions.count)"),
          spinning: sessionStore.isSyncing
        ) {
          vm.showImportSheet = true
        }
      }
      .padding(.horizontal, 8)
      .padding(.bottom, 12)

      // Workspace section header with 3 quiet icon actions
      HStack(spacing: 4) {
        Text("Workspace")
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(.secondary)
        Spacer()
        Button {
          withAnimation(ADEMotion.enter(reduceMotion: reduceMotion)) {
            vm.showSidebarSearch.toggle()
          }
        } label: {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 12))
            .foregroundStyle(vm.showSidebarSearch || !sessionStore.searchQuery.isEmpty ? palette.fgPrimary : palette.fgSecondary)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Search sessions")
        .help("Search sessions")

        Button {
          vm.showFilterPopover.toggle()
        } label: {
          ZStack(alignment: .topTrailing) {
            Image(systemName: "line.3.horizontal.decrease")
              .font(.system(size: 12))
              .foregroundStyle(sessionStore.hasActiveFilters ? palette.accentHero : palette.fgSecondary)
              .frame(width: 24, height: 24)
              .contentShape(Rectangle())
            if sessionStore.hasActiveFilters {
              Circle()
                .fill(palette.accentHero)
                .frame(width: 6, height: 6)
                .offset(x: -2, y: 2)
            }
          }
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Filter sessions")
        .accessibilityValue(sessionStore.hasActiveFilters ? "Active filters applied" : "No filters")
        .help("Filter sessions")
        .popover(isPresented: $vm.showFilterPopover, arrowEdge: .trailing) {
          sessionFilterPopover
        }

        Button {
          chooseWorkspaceFolder()
        } label: {
          Image(systemName: "folder.badge.plus")
            .font(.system(size: 12))
            .foregroundStyle(palette.fgSecondary)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Switch workspace folder")
        .help("Switch workspace folder")
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 6)

      if vm.showSidebarSearch {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
          TextField("Search sessions...", text: $sessionStore.searchQuery)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
          if !sessionStore.searchQuery.isEmpty {
            Button {
              sessionStore.searchQuery = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(palette.surfaceSubtle)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
      }

      // Workspace tree session list
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          ForEach(grouped, id: \.workspace) { group in
            let isCollapsed = vm.collapsedWorkspaces.contains(group.workspace)
            Button {
              if isCollapsed {
                vm.collapsedWorkspaces.remove(group.workspace)
              } else {
                vm.collapsedWorkspaces.insert(group.workspace)
              }
            } label: {
              HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "folder" : "folder.fill")
                  .font(.system(size: 11))
                  .foregroundStyle(group.isActive ? palette.accentHero : palette.fgSecondary)
                Text(group.workspace)
                  .font(.system(size: 12.5, weight: group.isActive ? .medium : .regular))
                  .foregroundStyle(group.isActive ? palette.fgPrimary : palette.fgSecondary)
                  .lineLimit(1)
                Spacer()
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                  .font(.system(size: 9))
                  .foregroundStyle(palette.fgMuted)
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 5)
              .contentShape(Rectangle())
            }
            .buttonStyle(ADEPressableButtonStyle())
            .accessibilityLabel("Workspace \(group.workspace)")
            .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")

            if !isCollapsed {
              if group.sessions.isEmpty {
                if grouped.count == 1 && sessionStore.sessions.isEmpty {
                  Text("No sessions yet")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 26)
                    .padding(.vertical, 4)
                }
              } else {
                ForEach(group.sessions, id: \.uniqueKey) { sess in
                  sessionRowView(sess)
                }
              }
            }
          }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
      }

      Rectangle()
        .fill(hairlineColor)
        .frame(height: 1)

      // Bottom pinned footer (Settings + Theme + Resource + ACP·MCP)
      HStack(spacing: 6) {
        Button {
          openModelsSheet()
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "gearshape")
              .font(.system(size: 12.5))
              .foregroundStyle(palette.fgSecondary)
            Text(catalog.currentProvider?.name ?? "Settings")
              .font(.system(size: 12.5))
              .foregroundStyle(palette.fgPrimary)
              .lineLimit(1)
            Circle()
              .fill(client.liveLlmEnabled ? palette.statusSuccess : palette.statusWarning)
              .frame(width: 6, height: 6)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Settings and API keys")
        .accessibilityValue(client.liveLlmEnabled ? "Live LLM ready" : "Local mode")
        .help("Models, Providers & API Keys")

        Spacer(minLength: 4)

        Button {
          withAnimation(ADEMotion.enter(reduceMotion: reduceMotion)) {
            vm.themeMode = vm.themeMode.next
          }
        } label: {
          Image(systemName: vm.themeMode.icon)
            .font(.system(size: 11.5))
            .foregroundStyle(palette.fgSecondary)
            .frame(width: 24, height: 22)
            .background(palette.surfaceSubtle)
            .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusSmall))
            .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Appearance theme")
        .accessibilityValue(vm.themeMode.label)
        .accessibilityHint("Cycles between System, Dark, and Light themes")
        .help("Theme: \(vm.themeMode.label) (click to switch)")

        ADEResourceChip(resources: resources, advisor: advisor)

        Button {
          vm.copiedNotice = ""
          vm.showProtocolsSheet = true
        } label: {
          HStack(spacing: 4) {
            Circle()
              .fill((protocols.acpRunning || protocols.mcpRunning) ? palette.statusSuccess : palette.fgMuted)
              .frame(width: 5, height: 5)
            Text("ACP·MCP")
              .font(.system(size: 10, weight: .medium, design: .monospaced))
              .foregroundStyle(palette.fgSecondary)
          }
          .padding(.horizontal, 6)
          .padding(.vertical, 3.5)
          .background(palette.surfaceSubtle)
          .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusSmall))
          .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("ACP and MCP protocol servers")
        .accessibilityValue((protocols.acpRunning || protocols.mcpRunning) ? "Running" : "Stopped")
        .help("ACP v1 & MCP 2025-03-26 Servers")
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 9)
    }
  }

  private func sidebarNavRow(
    icon: String,
    label: String,
    active: Bool,
    trailingText: String?,
    spinning: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: icon)
          .font(.system(size: 12.5))
          .foregroundStyle(active ? palette.accentHero : palette.fgSecondary)
          .frame(width: 16)
        Text(label)
          .font(.system(size: 13))
          .foregroundStyle(active ? palette.fgPrimary : palette.fgSecondary)
        Spacer()
        if spinning {
          ProgressView().controlSize(.mini)
        }
        if let txt = trailingText {
          Text(txt)
            .font(.system(size: 11, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(palette.fgMuted)
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 6)
      .background(active ? palette.surfaceActive : Color.clear)
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .contentShape(Rectangle())
    }
    .buttonStyle(ADEPressableButtonStyle())
    .accessibilityLabel(label)
    .accessibilityValue(active ? "Selected" : (trailingText ?? ""))
  }

  private func groupedSessionsByWorkspace(activeWorkspace: String) -> [(workspace: String, sessions: [ImportedSession], isActive: Bool)] {
    let items = sessionStore.filteredSessions
    var map: [String: [ImportedSession]] = [:]
    var latest: [String: Date] = [:]
    for sess in items {
      let ws = sess.workspace.isEmpty ? activeWorkspace : sess.workspace
      map[ws, default: []].append(sess)
      if let cur = latest[ws] {
        if sess.lastActive > cur { latest[ws] = sess.lastActive }
      } else {
        latest[ws] = sess.lastActive
      }
    }
    if map[activeWorkspace] == nil {
      map[activeWorkspace] = []
      latest[activeWorkspace] = .distantFuture
    }
    let orderedKeys = map.keys.sorted { a, b in
      if a == activeWorkspace { return true }
      if b == activeWorkspace { return false }
      let da = latest[a] ?? .distantPast
      let db = latest[b] ?? .distantPast
      if da != db { return da > db }
      return a < b
    }
    return orderedKeys.map { key in
      (workspace: key, sessions: map[key] ?? [], isActive: key == activeWorkspace)
    }
  }

  private var sessionFilterPopover: some View {
    let counts = sessionStore.countBySource
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Filter Sessions").font(.callout.weight(.semibold))
        Spacer()
        if sessionStore.hasActiveFilters {
          Button("Reset") { sessionStore.clearFilters() }
            .buttonStyle(.borderless)
            .font(.caption)
        }
      }

      Divider()

      Text("Source").font(.caption2).foregroundStyle(.secondary)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 5)], alignment: .leading, spacing: 5) {
        Button {
          sessionStore.selectedSource = nil
        } label: {
          Text("All \(sessionStore.sessions.count)")
            .font(.caption2.weight(.medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(sessionStore.selectedSource == nil ? palette.surfaceActive : palette.surfaceSubtle)
            .clipShape(Capsule())
        }
        .buttonStyle(ADEPressableButtonStyle())

        ForEach(SessionSourceKind.allCases) { src in
          let cnt = counts[src] ?? 0
          if cnt > 0 || sessionStore.selectedSource == src {
            Button {
              sessionStore.selectedSource = (sessionStore.selectedSource == src) ? nil : src
            } label: {
              HStack(spacing: 3) {
                Image(systemName: src.sfSymbol)
                  .font(.system(size: 9))
                  .foregroundStyle(src.accentColor)
                Text("\(src.shortBadge) \(cnt)")
                  .font(.caption2)
                  .monospacedDigit()
                  .lineLimit(1)
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 4)
              .background(sessionStore.selectedSource == src ? src.accentColor.opacity(0.24) : palette.surfaceSubtle)
              .clipShape(Capsule())
            }
            .buttonStyle(ADEPressableButtonStyle())
          }
        }
      }

      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Time").font(.caption2).foregroundStyle(.secondary)
          Picker("Time", selection: $sessionStore.timeRange) {
            ForEach(SessionTimeRange.allCases) { tr in
              Text(tr.rawValue).tag(tr)
            }
          }
          .labelsHidden()
          .controlSize(.small)
        }
        VStack(alignment: .leading, spacing: 3) {
          Text("Status").font(.caption2).foregroundStyle(.secondary)
          Picker("Status", selection: $sessionStore.selectedStatus) {
            Text("All").tag("all")
            Text("Active").tag("active")
            Text("Idle").tag("idle")
            Text("Archived").tag("archived")
          }
          .labelsHidden()
          .controlSize(.small)
        }
        Spacer()
        Toggle("Pinned", isOn: $sessionStore.pinnedOnly)
          .toggleStyle(.checkbox)
          .font(.caption)
          .padding(.top, 14)
      }

      VStack(alignment: .leading, spacing: 3) {
        Text("Archived").font(.caption2).foregroundStyle(.secondary)
        Picker("Archived", selection: $sessionStore.archiveFilter) {
          Text("Hide Archived").tag("hide")
          Text("All").tag("all")
          Text("Archived Only").tag("only")
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.small)
      }

      if !sessionStore.availableWorkspaces.isEmpty {
        VStack(alignment: .leading, spacing: 3) {
          Text("Workspace").font(.caption2).foregroundStyle(.secondary)
          Picker("Workspace", selection: $sessionStore.selectedWorkspace) {
            Text("All workspaces").tag("")
            ForEach(sessionStore.availableWorkspaces, id: \.self) { ws in
              Text(ws).tag(ws)
            }
          }
          .labelsHidden()
          .controlSize(.small)
        }
      }
    }
    .padding(14)
    .frame(width: 280)
  }

  private func sessionRowView(_ sess: ImportedSession) -> some View {
    let selected = (sessionStore.selectedSessionId == sess.uniqueKey)
    return HStack(spacing: 7) {
      Image(systemName: sess.source.sfSymbol)
        .font(.system(size: 11))
        .foregroundStyle(sess.source.accentColor.opacity(0.85))
        .frame(width: 14)
        .help(sess.source.displayName)

      Text(sess.title)
        .font(.system(size: 12.5))
        .foregroundStyle(sessionStore.isArchived(sess.uniqueKey) ? Color.secondary : (selected ? Color.primary : Color.primary.opacity(0.86)))
        .lineLimit(1)

      Spacer(minLength: 4)

      if sess.pinned {
        Image(systemName: "star.fill")
          .font(.system(size: 8.5))
          .foregroundStyle(Color.yellow.opacity(0.8))
      }

      Text(sess.relativeLastActive())
        .font(.system(size: 10.5))
        .monospacedDigit()
        .foregroundStyle(palette.fgMuted)
    }
    .padding(.leading, 22)
    .padding(.trailing, 8)
    .padding(.vertical, 6)
    .background(selected ? palette.surfaceActive : Color.clear)
    .clipShape(RoundedRectangle(cornerRadius: 8))
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(sess.source.displayName) session: \(sess.title)")
    .accessibilityValue(sess.relativeLastActive())
    .onTapGesture {
      vm.activeMainPanel = "conversation"
      vm.showTouchCanvas = false
      sessionStore.selectedSessionId = sess.uniqueKey
      let loaded = sessionStore.loadMessages(for: sess, maxMessages: 80)
      var nextMessages: [ADEChatMessage] = [
        ADEChatMessage(
          role: "system",
          content: "[\(sess.source.shortBadge)] \(sess.title) · \(loaded.count) messages · \(sess.relativeLastActive())"
        )
      ]
      if loaded.isEmpty {
        let fname = URL(fileURLWithPath: sess.originPath).lastPathComponent
        nextMessages.append(
          ADEChatMessage(
            role: "system",
            content: "No textual chat turns found in \(fname)."
          )
        )
      } else {
        for m in loaded {
          nextMessages.append(ADEChatMessage(role: m.role, content: m.content, reasoning: m.reasoning))
        }
      }
      client.replaceMessages(nextMessages)
    }
    .contextMenu {
      Button(sess.pinned ? "Unpin Session" : "Pin Session") {
        sessionStore.togglePin(uniqueKey: sess.uniqueKey)
      }
      Button("Rename...") {
        vm.renameDraftTitle = sess.title
        vm.renameSessionKey = sess.uniqueKey
      }
      Button("Fork Session") {
        if let f = sessionStore.forkSession(uniqueKey: sess.uniqueKey) {
          sessionStore.selectedSessionId = f.uniqueKey
        }
      }
      Button(sessionStore.isArchived(sess.uniqueKey) ? "Unarchive" : "Archive") {
        sessionStore.toggleArchive(uniqueKey: sess.uniqueKey)
      }
      Divider()
      Button("Switch Workspace...") {
        chooseWorkspaceFolder()
      }
    }
  }

  // MARK: - Center Column: Minimal DSH-Aligned Chat Stage & Composer

  private var centerChatStage: some View {
    let wsName = URL(fileURLWithPath: client.workspacePath).lastPathComponent
    let headerTitle: String = {
      if vm.activeMainPanel == "plugins" { return "Plugins & Extensions" }
      if vm.activeMainPanel == "automation" { return "Automation" }
      if let active = sessionStore.selectedSession { return active.title }
      return wsName
    }()

    return VStack(spacing: 0) {
      // Single Minimal Conversation Header (44px)
      HStack(spacing: 10) {
        if !vm.showSidebar {
          Spacer().frame(width: 76)
          Button {
            vm.showSidebar.toggle()
          } label: {
            Image(systemName: "sidebar.left")
              .font(.system(size: 13))
              .foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .help("Show Sidebar (⌘B)")

          Button {
            startNewChat()
          } label: {
            Image(systemName: "square.and.pencil")
              .font(.system(size: 13))
              .foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .help("New Session (⌘N)")
        }

        Text(headerTitle)
          .font(.system(size: 13.5, weight: .medium))
          .foregroundStyle(.primary)
          .lineLimit(1)

        Spacer()

        ADEResourceChip(resources: resources, advisor: advisor)

        Button {
          vm.showSessionPopover.toggle()
        } label: {
          Image(systemName: "info.circle")
            .font(.system(size: 13.5))
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Session Details & Actions")
        .popover(isPresented: $vm.showSessionPopover, arrowEdge: .bottom) {
          sessionInfoPopover
        }

        Button {
          vm.showRightDock.toggle()
        } label: {
          Image(systemName: "sidebar.right")
            .font(.system(size: 13.5))
            .foregroundStyle(vm.showRightDock ? Color.primary : Color.secondary)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Toggle Right Dock (⌘J)")
      }
      .padding(.horizontal, 16)
      .frame(height: 44)

      Rectangle()
        .fill(hairlineColor)
        .frame(height: 1)

      if !client.liveLlmEnabled && client.provider != "ollama" && vm.activeMainPanel != "plugins" {
        HStack(spacing: 8) {
          Image(systemName: "key.fill")
            .font(.system(size: 11))
            .foregroundStyle(Color.orange.opacity(0.9))
          Text("\(client.apiKeyEnv) missing — offline mode")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
          Spacer()
          Button("Add Key") {
            openModelsSheet()
          }
          .buttonStyle(.bordered)
          .controlSize(.mini)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.10))
        Rectangle()
          .fill(hairlineColor)
          .frame(height: 1)
      }

      if !client.lastError.isEmpty {
        HStack(spacing: 8) {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
            .font(.caption)
          Text(ADESecretMasker.mask(client.lastError))
            .font(.caption2)
            .lineLimit(2)
            .textSelection(.enabled)
          Spacer()
          Button {
            client.lastError = ""
          } label: {
            Image(systemName: "xmark")
              .font(.caption2)
          }
          .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.red.opacity(0.10))
        Rectangle()
          .fill(hairlineColor)
          .frame(height: 1)
      }

      if vm.activeMainPanel == "plugins" {
        pluginsMainPanel
      } else if vm.activeMainPanel == "automation" {
        automationMainPanel
      } else if vm.showTouchCanvas {
        AlienHarnessADETouchRootView(store: vm.touchStore)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        if client.isParked {
          Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if client.messages.isEmpty && client.actionCards.isEmpty {
          ADEEmptyChatHero(
            workspaceName: wsName,
            modelLabel: "\(catalog.currentProvider?.name ?? client.provider) · \(client.modelId)",
            agulPureAlien: client.agulKernel.isPureAlienActive,
            liveLlmReady: client.liveLlmEnabled,
            onSelectStarter: { prompt in
              vm.draftPrompt = prompt
              submitDraftPrompt()
            }
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollViewReader { proxy in
            ScrollView {
              VStack(alignment: .leading, spacing: 22) {
                if client.hiddenMessageCount > 0 {
                  Button("Load earlier messages (\(client.hiddenMessageCount))") {
                    let anchor = client.messages.first?.id
                    client.loadEarlierMessages()
                    // Keep the reader where they were instead of jumping to the top.
                    DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
                  }
                  .buttonStyle(.borderless)
                  .font(.system(size: 12))
                  .frame(maxWidth: .infinity, alignment: .center)
                }

                ForEach(Array(client.messages.enumerated()), id: \.element.id) { idx, msg in
                  chatMessageBubble(msg, index: idx)
                }

                ForEach(client.actionCards) { card in
                  actionCardView(card)
                }

                Color.clear
                  .frame(height: 4)
                  .id("chat-bottom")
              }
              .frame(maxWidth: ADETypography.proseMaxWidth, alignment: .leading)
              .padding(.horizontal, 28)
              .padding(.vertical, 24)
              .frame(maxWidth: .infinity, alignment: .center)
            }
            .onAppear { proxy.scrollTo("chat-bottom", anchor: .bottom) }
            .onChange(of: client.messages.last?.id) { _, _ in
              withAnimation(ADEMotion.enter(reduceMotion: reduceMotion)) {
                proxy.scrollTo("chat-bottom", anchor: .bottom)
              }
            }
            .onChange(of: client.messages.last?.content.count ?? 0) { _, _ in
              proxy.scrollTo("chat-bottom", anchor: .bottom)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }

        floatingComposer
          .frame(maxWidth: ADETypography.proseMaxWidth)
          .padding(.horizontal, 24)
          .padding(.bottom, 16)
          .frame(maxWidth: .infinity, alignment: .center)
      }
    }
  }

  private var automationMainPanel: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Automation")
              .font(.title3.weight(.semibold))
            Text("Recurring scheduled tasks validated by GrailGuard before execution.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Back to Chat") {
            vm.activeMainPanel = "conversation"
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.small)
        }

        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 8) {
            TextField("Task title (e.g. Daily repo audit)", text: $automation.draftTitle)
              .textFieldStyle(.roundedBorder)
              .controlSize(.small)
            TextField("0 17 * * 5", text: $automation.draftCron)
              .textFieldStyle(.roundedBorder)
              .controlSize(.small)
              .font(.system(.caption, design: .monospaced))
              .frame(width: 130)
          }
          HStack(spacing: 8) {
            TextField("Prompt to execute on schedule...", text: $automation.draftPrompt)
              .textFieldStyle(.roundedBorder)
              .controlSize(.small)
            Button("Add") {
              let r = automation.createTask(
                title: automation.draftTitle,
                cron: automation.draftCron,
                prompt: automation.draftPrompt,
                intervalSec: automation.draftIntervalSec,
                enabled: false
              )
              if r.ok {
                automation.draftTitle = ""
                automation.draftPrompt = ""
              }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          }
          if !automation.notice.isEmpty {
            Text(automation.notice)
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
        }
        .padding(14)
        .background(palette.elevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))

        VStack(spacing: 0) {
          ForEach(Array(automation.tasks.enumerated()), id: \.element.id) { idx, task in
            HStack(spacing: 12) {
              Image(systemName: "calendar.badge.clock")
                .font(.system(size: 14))
                .foregroundStyle(task.enabled ? Color.green.opacity(0.85) : Color.secondary)
                .frame(width: 22)
              VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                  Text(task.title).font(.system(size: 13.5, weight: .medium))
                  Text(task.cron)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(palette.surfaceSubtle)
                    .clipShape(Capsule())
                }
                Text(task.prompt)
                  .font(.caption2)
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
              Spacer()
              Button("Run") {
                automation.runNow(id: task.id)
                vm.activeMainPanel = "conversation"
              }
              .buttonStyle(.bordered)
              .controlSize(.mini)
              Toggle("", isOn: Binding(
                get: { task.enabled },
                set: { _ in _ = automation.toggleTask(id: task.id) }
              ))
              .labelsHidden()
              .controlSize(.mini)
              Button {
                _ = automation.deleteTask(id: task.id)
              } label: {
                Image(systemName: "trash").font(.caption2).foregroundStyle(.secondary)
              }
              .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            if idx < automation.tasks.count - 1 {
              Rectangle().fill(hairlineColor).frame(height: 1)
            }
          }
        }
        .background(palette.elevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))
      }
      .frame(maxWidth: 740, alignment: .leading)
      .padding(.horizontal, 28)
      .padding(.vertical, 24)
      .frame(maxWidth: .infinity, alignment: .center)
    }
  }

  private var pluginsMainPanel: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Plugins, Skills & GrailGuard")
              .font(.title3.weight(.semibold))
            Text("Safe skills (GrailGuard-vetted), terminal policy, and alien-k8s VM sandbox.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Back to Chat") {
            vm.activeMainPanel = "conversation"
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.small)
        }

        Picker("Plugins Tab", selection: $vm.pluginsTab) {
          Text("Skills (\(governance.installedSkills.count))").tag("skills")
          Text("GrailGuard & Sandbox").tag("sandbox")
          Text("Extensions").tag("extensions")
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(maxWidth: 400)

        if vm.pluginsTab == "skills" {
          skillsSectionView
        } else if vm.pluginsTab == "sandbox" {
          grailGuardSandboxSectionView
        } else {
          extensionsSectionView
        }
      }
      .frame(maxWidth: 740, alignment: .leading)
      .padding(.horizontal, 28)
      .padding(.vertical, 24)
      .frame(maxWidth: .infinity, alignment: .center)
    }
  }

  private func syncPolicyToHarness() {
    governance.savePolicy()
    client.applyPolicyAndReconnect(
      allowBash: governance.policy.allowTerminal,
      sandboxMode: governance.effectiveHarnessSandboxMode,
      sandboxNetAllow: governance.policy.sandboxNetAllow,
      skillsDir: governance.skillsDirectoryPath,
      allowWebFetch: governance.policy.allowWebFetch,
      apiKeyOverride: catalog.resolveApiKey(for: catalog.config.provider)
    )
  }

  private var skillsSectionView: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 20) {
          Toggle("Auto-search skills", isOn: $governance.policy.autoSearchSkills)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)
            .onChange(of: governance.policy.autoSearchSkills) { _, _ in governance.savePolicy() }

          Toggle("Auto-install safe skills (GrailGuard-vetted)", isOn: $governance.policy.autoInstallSafeSkills)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)
            .onChange(of: governance.policy.autoInstallSafeSkills) { _, _ in governance.savePolicy() }
          Spacer()
        }

        HStack(spacing: 8) {
          TextField("Search skills in catalog or GitHub (e.g. agent-reach)...", text: $governance.skillSearchQuery)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .onSubmit {
              Task { await governance.searchSkills(query: governance.skillSearchQuery, includeRemote: true) }
            }
          Button(governance.isSearchingSkills ? "Searching..." : "Search") {
            Task { await governance.searchSkills(query: governance.skillSearchQuery, includeRemote: true) }
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .disabled(governance.isSearchingSkills)
        }

        if !governance.skillNotice.isEmpty {
          Text(governance.skillNotice)
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      }
      .padding(14)
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))

      Text("Installed Skills")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)

      VStack(spacing: 0) {
        ForEach(Array(governance.installedSkills.enumerated()), id: \.element.id) { idx, sk in
          HStack(spacing: 10) {
            Image(systemName: "checkmark.shield")
              .font(.system(size: 13))
              .foregroundStyle(Color.green.opacity(0.85))
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: 6) {
                Text(sk.id).font(.system(size: 13, weight: .medium, design: .monospaced))
                Text(sk.verifiedRule)
                  .font(.system(size: 9.5, design: .monospaced))
                  .foregroundStyle(.secondary)
                  .padding(.horizontal, 5)
                  .padding(.vertical, 1)
                  .background(palette.surfaceSubtle)
                  .clipShape(Capsule())
              }
              Text(sk.description)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
            Button("Use") {
              vm.draftPrompt = "/skill:\(sk.id) "
              vm.activeMainPanel = "conversation"
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            Button {
              governance.removeSkill(id: sk.id)
            } label: {
              Image(systemName: "trash")
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 9)
          if idx < governance.installedSkills.count - 1 {
            Rectangle().fill(hairlineColor).frame(height: 1)
          }
        }
      }
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))

      if !governance.searchResults.isEmpty {
        Text("Catalog & Search Results")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
        VStack(spacing: 0) {
          ForEach(Array(governance.searchResults.enumerated()), id: \.element.id) { idx, item in
            let isInst = governance.installedSkills.contains { $0.id == item.id }
            HStack(spacing: 10) {
              Image(systemName: item.builtin ? "star.circle" : "globe")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 20)
              VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 13, weight: .medium))
                Text(item.description).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
              }
              Spacer()
              Button(isInst ? "Installed" : "Vet & Install") {
                _ = governance.installSkill(
                  id: item.id,
                  name: item.name,
                  description: item.description,
                  sourceUrl: item.sourceUrl,
                  body: item.body,
                  allowAskOverride: true
                )
              }
              .buttonStyle(.bordered)
              .controlSize(.mini)
              .disabled(isInst)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            if idx < governance.searchResults.count - 1 {
              Rectangle().fill(hairlineColor).frame(height: 1)
            }
          }
        }
        .background(palette.elevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))
      }
    }
  }

  private var grailGuardSandboxSectionView: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Label("GrailGuard Active", systemImage: "shield.checkered")
            .font(.callout.weight(.semibold))
            .foregroundStyle(governance.policy.grailGuardEnabled ? Color.green : Color.orange)
          Spacer()
          Text("Pure-Alien --caps none · fail-closed")
            .font(.system(.caption2, design: .monospaced))
            .foregroundStyle(.secondary)
        }
        Divider().opacity(0.3)
        HStack(spacing: 18) {
          Toggle("Allow Terminal", isOn: $governance.policy.allowTerminal)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)
            .onChange(of: governance.policy.allowTerminal) { _, _ in syncPolicyToHarness() }
          Toggle("Allow Web Fetch", isOn: $governance.policy.allowWebFetch)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)
            .onChange(of: governance.policy.allowWebFetch) { _, _ in syncPolicyToHarness() }
          Toggle("Sandbox Network", isOn: $governance.policy.sandboxNetAllow)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)
            .onChange(of: governance.policy.sandboxNetAllow) { _, _ in syncPolicyToHarness() }
        }
        HStack(spacing: 10) {
          Text("Sandbox Backend").font(.caption).foregroundStyle(.secondary)
          Picker("Backend", selection: $governance.policy.sandboxBackend) {
            Text("alien-k8s VM").tag("alien-k8s")
            Text("OS Seatbelt").tag("seatbelt")
            Text("Off").tag("off")
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 280)
          .onChange(of: governance.policy.sandboxBackend) { _, _ in syncPolicyToHarness() }
          Spacer()
        }
      }
      .padding(14)
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))

      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Label("alien-k8s Sandbox VM", systemImage: "shippingbox")
            .font(.callout.weight(.semibold))
          Spacer()
          Button("Refresh") {
            Task { await governance.probeAlienK8s() }
          }
          .buttonStyle(.bordered)
          .controlSize(.mini)
          .disabled(governance.alienK8sStatus.isBusy)
          Button("Boot VM") {
            Task {
              let r = await governance.bootAlienK8sSandbox(workspace: client.workspacePath, writable: false)
              client.terminalLines.append("[alien-k8s] \(r.message)")
            }
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.mini)
          .disabled(!governance.alienK8sStatus.installed || governance.alienK8sStatus.isBusy)
        }
        Text("system: \(governance.policy.alienK8sSystem) · profile: \(governance.policy.alienK8sProfile) · VZ: \(governance.alienK8sStatus.vzSupported ? "supported" : "unavailable") · running: \(governance.alienK8sStatus.runningSystems.count)")
          .font(.system(.caption2, design: .monospaced))
          .foregroundStyle(.secondary)
        Text(governance.alienK8sStatus.detail)
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
      .padding(14)
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))

      Text("Recent GrailGuard Audit")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)

      VStack(spacing: 0) {
        if governance.auditLog.isEmpty {
          Text("No GrailGuard events recorded yet.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          ForEach(Array(governance.auditLog.prefix(15).enumerated()), id: \.element.id) { idx, ev in
            HStack(spacing: 8) {
              Text(ev.decision.uppercased())
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(ev.decision == "deny" ? .red : (ev.decision == "ask" ? .orange : .green))
                .frame(width: 44, alignment: .leading)
              Text(ev.ruleId)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 140, alignment: .leading)
              Text(ev.target)
                .font(.system(.caption2, design: .monospaced))
                .lineLimit(1)
              Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            if idx < min(governance.auditLog.count, 15) - 1 {
              Rectangle().fill(hairlineColor).frame(height: 1)
            }
          }
        }
      }
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))
    }
  }

  private var extensionsSectionView: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Built-in ADE plugins and local protocol gateways.")
          .font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        Button("Open ACP / MCP Servers") {
          vm.copiedNotice = ""
          vm.showProtocolsSheet = true
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
      }
      VStack(spacing: 0) {
        ForEach(Array(client.plugins.enumerated()), id: \.element.id) { idx, plugin in
          HStack(spacing: 12) {
            Image(systemName: "puzzlepiece.extension")
              .font(.system(size: 14))
              .foregroundStyle(plugin.enabled ? palette.accentHero : palette.fgMuted)
              .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
              Text(plugin.title)
                .font(.system(size: 13.5, weight: .medium))
              Text("\(plugin.slot) · \(plugin.tier)\(plugin.core ? " · core" : "")")
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
              get: { plugin.enabled },
              set: { _ in client.togglePlugin(id: plugin.id) }
            ))
            .labelsHidden()
            .disabled(plugin.core && plugin.enabled)
            .controlSize(.small)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
          if idx < client.plugins.count - 1 {
            Rectangle().fill(hairlineColor).frame(height: 1)
          }
        }
      }
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))
    }
  }

  private var sessionInfoPopover: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Session Details", systemImage: "doc.text.magnifyingglass")
        .font(.callout.bold())
      Divider()
      Group {
        detailRow("Session", client.sessionId)
        detailRow("Workspace", URL(fileURLWithPath: client.workspacePath).lastPathComponent)
        detailRow("Mode", modeDisplayLabel(client.activeMode))
        detailRow("Model", "\(client.provider)/\(client.modelId)")
        detailRow("AGUL Kernel", client.agulKernel.isPureAlienActive ? "pure-alien" : "fallback")
        detailRow("GrailGuard", governance.policy.grailGuardEnabled ? "active" : "off")
        detailRow("Sandbox", governance.policy.sandboxBackend)
        detailRow("Skills", "\(governance.installedSkills.count) installed")
        detailRow("Messages", "\(client.totalMessageCount)")
        detailRow("Tokens", "in \(client.totalInputTokens) · out \(client.totalOutputTokens) · cache \(client.totalCacheReadTokens)")
        detailRow("Cache Hit", "\(client.cacheHitPct)%")
        detailRow("Cost", String(format: "$%.5f", client.totalCostUsd))
        detailRow("Sessions / Cmds", "\(sessionStore.sessions.count) / \(client.commands.count)")
      }
      Divider()
      Toggle("AlienTouch Canvas", isOn: $vm.showTouchCanvas)
        .toggleStyle(.switch)
        .controlSize(.mini)
        .font(.caption)
      Divider()
      HStack(spacing: 6) {
        Button {
          vm.showSessionPopover = false
          vm.showPalette = true
        } label: {
          Label("Palette", systemImage: "magnifyingglass")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)

        Button {
          copySessionMarkdown()
          vm.showSessionPopover = false
        } label: {
          Label("Copy MD", systemImage: "doc.on.doc")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)

        Spacer()

        Button("Clear") {
          startNewChat()
          vm.showSessionPopover = false
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
      }
    }
    .padding(14)
    .frame(width: 320)
  }

  private func detailRow(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label)
        .font(.caption2)
        .foregroundStyle(.secondary)
      Spacer()
      Text(value)
        .font(.system(.caption2, design: .monospaced))
        .lineLimit(1)
        .truncationMode(.middle)
    }
  }

  private func chatMessageBubble(_ msg: ADEChatMessage, index: Int) -> some View {
    let isUser = (msg.role == "user")
    let isSystem = (msg.role == "system")

    if isSystem {
      return AnyView(
        HStack(spacing: 6) {
          Image(systemName: "info.circle")
            .font(.caption2)
            .foregroundStyle(.secondary)
          Text(msg.content)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08))
        .clipShape(Capsule())
        .frame(maxWidth: .infinity, alignment: .center)
      )
    }

    if isUser {
      return AnyView(
        HStack {
          Spacer(minLength: 80)
          Text(msg.content)
            .font(.system(size: 14))
            .foregroundStyle(palette.fgPrimary)
            .lineSpacing(4)
            .textSelection(.enabled)
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .background(userBubbleBg)
            .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusLarge))
            .frame(maxWidth: 540, alignment: .trailing)
        }
      )
    }

    // DSH Editorial Assistant Turn (quiet prose, no repeated model header)
    let thinkExpanded = vm.expandedThinkingIds.contains(msg.id) || (msg.isStreaming && vm.showReasoning)
    let prevUserPrompt: String? = {
      for j in stride(from: index - 1, through: 0, by: -1) {
        if client.messages[j].role == "user" { return client.messages[j].content }
      }
      return client.promptBeforeWindow
    }()

    return AnyView(
      VStack(alignment: .leading, spacing: 10) {
        if !msg.reasoning.isEmpty && vm.showReasoning {
          ADEThinkingDisclosure(
            reasoning: msg.reasoning,
            isStreaming: msg.isStreaming,
            isExpanded: thinkExpanded,
            onToggle: {
              if vm.expandedThinkingIds.contains(msg.id) {
                vm.expandedThinkingIds.remove(msg.id)
              } else {
                vm.expandedThinkingIds.insert(msg.id)
              }
            }
          )
        }

        if !msg.toolCalls.isEmpty {
          ADEToolCallListView(
            toolCalls: msg.toolCalls,
            expandedIds: vm.expandedToolIds,
            onToggle: { tid in
              if vm.expandedToolIds.contains(tid) {
                vm.expandedToolIds.remove(tid)
              } else {
                vm.expandedToolIds.insert(tid)
              }
            }
          )
        }

        if !msg.content.isEmpty {
          ADEMarkdownView(text: msg.content)
        }

        if !msg.isStreaming && (!msg.content.isEmpty || !msg.toolCalls.isEmpty) {
          ADEAssistantActionStrip(
            msg: msg,
            isCopied: vm.copiedMessageId == msg.id,
            onCopy: {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(msg.content, forType: .string)
              vm.copiedMessageId = msg.id
              Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if vm.copiedMessageId == msg.id { vm.copiedMessageId = nil }
              }
            },
            onQuote: {
              let firstLine = msg.content.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
              let snippet = firstLine.count > 120 ? String(firstLine.prefix(120)) + "..." : firstLine
              vm.draftPrompt = "> \(snippet)\n\n"
            },
            onRetry: prevUserPrompt.map { p in
              {
                client.sendPrompt(p)
              }
            }
          )
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    )
  }

  private var triggerCandidates: [(label: String, detail: String, icon: String, insert: String)] {
    let trimmed = vm.draftPrompt
    if trimmed.hasPrefix("/") {
      let q = String(trimmed.dropFirst()).lowercased()
      let source = client.commands.isEmpty
        ? [
            ADECommandItem(name: "/graph", description: "Explore CodeGraph", source: "builtin"),
            ADECommandItem(name: "/plan", description: "Switch to read-only Plan mode", source: "builtin"),
            ADECommandItem(name: "/goal", description: "Start bounded goal loop", source: "builtin"),
            ADECommandItem(name: "/map", description: "Repository structure map", source: "builtin"),
            ADECommandItem(name: "/compact", description: "Compact session context", source: "builtin"),
            ADECommandItem(name: "/cost", description: "Token & cache ledger", source: "builtin"),
          ]
        : client.commands
      return source
        .filter { q.isEmpty || $0.name.lowercased().contains(q) }
        .prefix(6)
        .map { ($0.name, $0.description, "command", $0.name + " ") }
    }
    if let atIdx = trimmed.lastIndex(of: "@") {
      let q = String(trimmed[trimmed.index(after: atIdx)...]).lowercased()
      return client.workspaceFiles
        .filter { q.isEmpty || $0.lowercased().contains(q) }
        .prefix(6)
        .map { ("@\($0)", "workspace file", "doc.text", String(trimmed[..<atIdx]) + "@\($0) ") }
    }
    return []
  }

  private func modeDisplayLabel(_ mode: String) -> String {
    switch mode {
    case "plan": return "Read Only"
    case "act": return "Workspace Write"
    case "architect": return "Architect"
    case "review": return "Review"
    default: return mode.capitalized
    }
  }

  private var floatingComposer: some View {
    let canSend = !vm.draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return VStack(spacing: 6) {
      let cands = triggerCandidates
      if !cands.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(Array(cands.enumerated()), id: \.offset) { _, cand in
            Button {
              vm.draftPrompt = cand.insert
            } label: {
              HStack(spacing: 8) {
                Image(systemName: cand.icon)
                  .font(.caption2)
                  .foregroundStyle(.secondary)
                  .frame(width: 14)
                Text(cand.label)
                  .font(.system(.caption, design: .monospaced).bold())
                Text(cand.detail)
                  .font(.caption2)
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
                Spacer()
              }
              .padding(.horizontal, 10)
              .padding(.vertical, 5)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
        .padding(6)
        .background(composerBg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(hairlineColor, lineWidth: 1))
        .shadow(color: palette.shadowColor, radius: 8, y: 2)
      }

      VStack(spacing: 12) {
        TextField("Describe what you want to build, / commands, or @ files", text: $vm.draftPrompt, axis: .vertical)
          .textFieldStyle(.plain)
          .foregroundStyle(palette.fgPrimary)
          .lineLimit(1...6)
          .font(.system(size: 13.5))
          .focused($composerFocused)
          .accessibilityLabel("Prompt composer")
          .accessibilityHint("Type a prompt, slash command, or @ file reference")
          .onSubmit {
            submitDraftPrompt()
          }

        HStack(spacing: 8) {
          // Left 1: '+' actions menu
          Menu {
            Button("Switch Workspace Folder...") { chooseWorkspaceFolder() }
            Button("Sync & Import Sessions...") { vm.showImportSheet = true }
            Button("Command Palette (⌘K)") { vm.showPalette = true }
            Divider()
            Button("Clear Chat") { startNewChat() }
          } label: {
            Image(systemName: "plus")
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(palette.fgSecondary)
              .frame(width: 28, height: 28)
              .background(palette.surfaceHover)
              .clipShape(Circle())
          }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .fixedSize()
          .accessibilityLabel("Composer actions")
          .help("Workspace & Session Actions")

          // Left 2: Permission / mode picker
          Button {
            vm.showModePopover.toggle()
          } label: {
            HStack(spacing: 5) {
              Image(systemName: "shield")
                .font(.system(size: 11.5))
              Text(modeDisplayLabel(client.activeMode))
                .font(.system(size: 12))
              Image(systemName: "chevron.down")
                .font(.system(size: 9))
                .foregroundStyle(palette.fgMuted)
            }
            .foregroundStyle(palette.fgSecondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
          }
          .buttonStyle(ADEPressableButtonStyle())
          .accessibilityLabel("Agent mode")
          .accessibilityValue(modeDisplayLabel(client.activeMode))
          .help("Permission & agent mode")
          .popover(isPresented: $vm.showModePopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 2) {
              ForEach([
                ("plan", "Read Only", "Inspect & plan without edits"),
                ("act", "Workspace Write", "Edit files & run commands"),
                ("architect", "Architect", "Design & scoped implementation"),
                ("review", "Review", "Read-only code review"),
              ], id: \.0) { value, label, desc in
                Button {
                  client.activeMode = value
                  client.applyModeChange(value, apiKeyOverride: catalog.resolveApiKey(for: catalog.config.provider))
                  vm.showModePopover = false
                } label: {
                  HStack(spacing: 8) {
                    Image(systemName: client.activeMode == value ? "checkmark" : "")
                      .font(.system(size: 10, weight: .semibold))
                      .foregroundStyle(palette.accentHero)
                      .frame(width: 12)
                    VStack(alignment: .leading, spacing: 1) {
                      Text(label).font(.system(size: 12.5, weight: .medium))
                      Text(desc).font(.system(size: 10.5)).foregroundStyle(palette.fgSecondary)
                    }
                    Spacer()
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 6)
                  .background(client.activeMode == value ? palette.surfaceActive : Color.clear)
                  .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusSmall))
                  .contentShape(Rectangle())
                }
                .buttonStyle(ADEPressableButtonStyle())
              }
            }
            .padding(8)
            .frame(width: 228)
          }

          if client.activeMode == "plan" {
            Button {
              client.activeMode = "act"
              client.applyModeChange("act", apiKeyOverride: catalog.resolveApiKey(for: catalog.config.provider))
            } label: {
              HStack(spacing: 4) {
                Text("Plan")
                  .font(.system(size: 11, weight: .medium))
                Image(systemName: "xmark")
                  .font(.system(size: 8.5, weight: .semibold))
              }
              .foregroundStyle(palette.accentHero)
              .padding(.horizontal, 8)
              .padding(.vertical, 3.5)
              .background(palette.accentSoftBg)
              .clipShape(Capsule())
            }
            .buttonStyle(ADEPressableButtonStyle())
            .accessibilityLabel("Active Plan mode chip")
            .accessibilityHint("Click to switch back to Workspace Write")
            .help("Plan mode active — click to switch to Workspace Write")
          }

          Spacer()

          // Right 1: Model + Thinking selector
          Button {
            vm.showModelPopover.toggle()
          } label: {
            HStack(spacing: 5) {
              Text("\(catalog.config.model) \(vm.showReasoning ? "Think" : "Fast")")
                .font(.system(size: 12))
                .foregroundStyle(palette.fgSecondary)
              Image(systemName: "chevron.down")
                .font(.system(size: 9))
                .foregroundStyle(palette.fgMuted)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
          }
          .buttonStyle(ADEPressableButtonStyle())
          .accessibilityLabel("Model and reasoning selector")
          .accessibilityValue("\(catalog.config.model), \(vm.showReasoning ? "Thinking enabled" : "Fast mode")")
          .help("Model & reasoning mode")
          .popover(isPresented: $vm.showModelPopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 8) {
              Toggle("Thinking Mode", isOn: $vm.showReasoning)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12.5))
              Divider()
              Button {
                vm.showModelPopover = false
                openModelsSheet()
              } label: {
                HStack(spacing: 6) {
                  Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5))
                  Text("Models & API Keys...")
                    .font(.system(size: 12.5))
                  Spacer()
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(ADEPressableButtonStyle())
            }
            .padding(12)
            .frame(width: 210)
          }

          // Right 2: Circular send / stop button
          if client.busy {
            Button {
              client.sendCommand(type: "abort")
            } label: {
              ZStack {
                Circle()
                  .fill(palette.statusDanger)
                  .frame(width: 30, height: 30)
                Image(systemName: "stop.fill")
                  .font(.system(size: 11, weight: .semibold))
                  .foregroundStyle(palette.onAccentSolid)
              }
            }
            .buttonStyle(ADEPressableButtonStyle())
            .accessibilityLabel("Stop generating")
            .help("Stop generating")
          } else {
            Button {
              submitDraftPrompt()
            } label: {
              ZStack {
                Circle()
                  .fill(canSend ? palette.accentSolidBg : palette.surfaceActive)
                  .frame(width: 30, height: 30)
                Image(systemName: "arrow.up")
                  .font(.system(size: 13, weight: .semibold))
                  .foregroundStyle(canSend ? palette.onAccentSolid : palette.fgMuted)
              }
            }
            .buttonStyle(ADEPressableButtonStyle())
            .disabled(!canSend)
            .accessibilityLabel("Send message")
            .accessibilityHint(canSend ? "Sends your prompt" : "Enter a message to enable sending")
            .help("Send message")
          }
        }
      }
      .padding(14)
      .background(composerBg)
      .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusLarge))
      .overlay(
        RoundedRectangle(cornerRadius: ADETypography.radiusLarge)
          .stroke(composerFocused ? palette.focusRing : hairlineColor, lineWidth: composerFocused ? 2 : 1)
      )
      .shadow(color: palette.shadowColor, radius: 6, y: 2)
    }
  }

  private func actionCardView(_ card: ADEActionCard) -> some View {
    let isHighRisk = (card.risk == "high" || card.risk == "critical")
    let riskTint = isHighRisk ? palette.statusDanger : palette.statusInfo
    let statusIcon: String = {
      switch card.status {
      case "approved": return "checkmark.circle.fill"
      case "denied": return "xmark.circle.fill"
      default: return "clock.fill"
      }
    }()
    let statusTint: Color = {
      switch card.status {
      case "approved": return palette.statusSuccess
      case "denied": return palette.statusDanger
      default: return palette.statusWarning
      }
    }()
    return VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(card.tool.uppercased(), systemImage: "bolt.shield.fill")
          .font(.caption2.bold())
          .foregroundStyle(palette.fgPrimary)
        ADEStatusPill(
          icon: isHighRisk ? "exclamationmark.triangle.fill" : "shield.fill",
          label: card.risk.capitalized,
          tint: riskTint
        )
        Spacer()
        ADEStatusPill(
          icon: statusIcon,
          label: card.status.uppercased(),
          tint: statusTint
        )
      }
      Text(card.title)
        .font(.callout)
        .foregroundStyle(palette.fgPrimary)
      if card.status == "pending" {
        HStack {
          Button("Approve") { client.decideCard(id: card.id, approve: true) }
            .buttonStyle(.borderedProminent).controlSize(.small)
            .accessibilityLabel("Approve \(card.tool) action: \(card.title)")
          Button("Deny") { client.decideCard(id: card.id, approve: false) }
            .buttonStyle(.bordered).controlSize(.small)
            .accessibilityLabel("Deny \(card.tool) action: \(card.title)")
        }
      }
    }
    .padding(12)
    .background(palette.elevatedSurface)
    .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusMedium))
    .overlay(RoundedRectangle(cornerRadius: ADETypography.radiusMedium).stroke(palette.borderStrong, lineWidth: 1))
  }

  // MARK: - Right Column: DSH-Style Right Dock Sidebar

  private var rightDockSidebar: some View {
    let tabs = [
      ("Files", "Files", "folder"),
      ("Review", "Diff", "square.split.2x1"),
      ("Trace", "Trace", "waveform.path.ecg"),
      ("Terminal", "Term", "terminal"),
      ("CodeGraph", "Graph", "point.3.connected.trianglepath.dotted"),
      ("Goal", "Goal", "flag.checkered"),
      ("Team", "Team", "person.3"),
    ]
    return VStack(spacing: 0) {
      HStack(spacing: 2) {
        ForEach(tabs, id: \.0) { id, label, icon in
          Button {
            vm.rightTab = id
          } label: {
            VStack(spacing: 2) {
              Image(systemName: icon).font(.system(size: 11))
              Text(label).font(.system(size: 9.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(vm.rightTab == id ? palette.surfaceActive : Color.clear)
            .foregroundStyle(vm.rightTab == id ? palette.fgPrimary : palette.fgSecondary)
            .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusSmall))
            .contentShape(Rectangle())
          }
          .buttonStyle(ADEPressableButtonStyle())
          .accessibilityLabel("\(id) tab")
          .accessibilityValue(vm.rightTab == id ? "Selected" : "")
          .help(id)
        }
      }
      .padding(.horizontal, 6)
      .frame(height: 44)
      Rectangle().fill(hairlineColor).frame(height: 1)
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          switch vm.rightTab {
          case "Files":
            ForEach(client.workspaceFiles, id: \.self) { file in
              HStack(spacing: 6) {
                Image(systemName: "doc.text").font(.caption2).foregroundStyle(.secondary)
                Text(file).font(.system(.caption, design: .monospaced)).lineLimit(1)
                Spacer()
              }
            }
          case "Terminal":
            HStack(spacing: 6) {
              TextField("Run command in sandbox...", text: $governance.terminalCommandDraft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.mini)
                .font(.system(.caption2, design: .monospaced))
                .onSubmit {
                  let cmd = governance.terminalCommandDraft
                  guard !cmd.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                  governance.terminalCommandDraft = ""
                  client.terminalLines.append("$ \(cmd)")
                  Task {
                    let r = await governance.executeGuardedCommand(cmd, workspace: client.workspacePath)
                    client.terminalLines.append("[\(r.backend) · \(r.verdict.ruleId)]")
                    client.terminalLines.append(r.output)
                  }
                }
              Button("Run") {
                let cmd = governance.terminalCommandDraft
                guard !cmd.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                governance.terminalCommandDraft = ""
                client.terminalLines.append("$ \(cmd)")
                Task {
                  let r = await governance.executeGuardedCommand(cmd, workspace: client.workspacePath)
                  client.terminalLines.append("[\(r.backend) · \(r.verdict.ruleId)]")
                  client.terminalLines.append(r.output)
                }
              }
              .buttonStyle(.bordered)
              .controlSize(.mini)
              .disabled(governance.isRunningCommand)
            }
            .padding(.bottom, 4)
            ForEach(Array(client.terminalLines.enumerated()), id: \.offset) { _, line in
              Text(line)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !client.toolLog.isEmpty {
              Divider()
              Text("Tool Activity").font(.caption.bold())
              ForEach(Array(client.toolLog.enumerated()), id: \.offset) { _, entry in
                Text(entry).font(.system(.caption2, design: .monospaced))
              }
            }
          case "CodeGraph":
            Text("CodeGraph Explorer (/graph)").font(.caption.bold())
            Text("Backed by Pure-Alien db.graph in alien-harness.").font(.caption2).foregroundStyle(.secondary)
            Text("Symbols | Callers | Blast Radius | Audit").font(.system(.caption2, design: .monospaced))
            Button("Run /graph audit") {
              client.sendPrompt("/graph audit")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          case "Goal":
            Text("Goal: \(client.goal.goalId)").font(.caption.bold())
            if !client.goal.objective.isEmpty {
              Text(client.goal.objective)
                .font(.caption2)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
            }
            ProgressView(value: client.goal.percent, total: 100)
            Text("Round \(client.goal.round)/\(client.goal.maxRounds) · Checks \(client.goal.checksPassed)/\(client.goal.checksRequired)")
              .font(.caption2)
            Text("Status: \(client.goal.status) · Spent: \(String(format: "$%.4f", Double(client.goal.spentMicroUsd) / 1_000_000.0))")
              .font(.caption2)
              .foregroundStyle(.secondary)
          case "Review":
            HStack {
              Text("Review · \(client.reviewFilesCount) files")
                .font(.caption.weight(.semibold))
              Spacer()
              Text("+\(client.reviewAddedLines)")
                .font(.system(.caption2, design: .monospaced).bold())
                .foregroundStyle(.green)
              Text("−\(client.reviewRemovedLines)")
                .font(.system(.caption2, design: .monospaced).bold())
                .foregroundStyle(.red)
              Button("Refresh") {
                client.refreshWorkspaceDiff()
              }
              .buttonStyle(.bordered)
              .controlSize(.mini)
            }
            if client.reviewDiffText.isEmpty {
              Text("No uncommitted git changes in workspace.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            } else {
              VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(client.reviewDiffText.split(separator: "\n", omittingEmptySubsequences: false).prefix(180).enumerated()), id: \.offset) { _, line in
                  let s = String(line)
                  Text(s)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(
                      s.hasPrefix("+") && !s.hasPrefix("+++") ? palette.statusSuccess
                      : (s.hasPrefix("-") && !s.hasPrefix("---") ? palette.statusDanger
                      : (s.hasPrefix("diff --git") || s.hasPrefix("@@") ? palette.accentHero : palette.fgSecondary))
                    )
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }
          case "Trace":
            let q = client.traceSearch.lowercased()
            let events = client.traceEvents.filter { q.isEmpty || $0.label.lowercased().contains(q) || $0.detail.lowercased().contains(q) }
            HStack(spacing: 8) {
              Text("Turns: \(client.turnCount)").font(.system(.caption2, design: .monospaced))
              Text("Calls: \(events.count)").font(.system(.caption2, design: .monospaced))
              Spacer()
            }
            .foregroundStyle(.secondary)
            TextField("Filter trace events...", text: $client.traceSearch)
              .textFieldStyle(.roundedBorder)
              .controlSize(.mini)
            ForEach(["Input", "Model", "Tools"], id: \.self) { laneName in
              let laneItems = events.filter { $0.lane == laneName }
              if !laneItems.isEmpty {
                Text(laneName.uppercased())
                  .font(.system(size: 9.5, weight: .bold))
                  .foregroundStyle(.tertiary)
                  .padding(.top, 4)
                ForEach(laneItems.suffix(20)) { ev in
                  HStack(alignment: .top, spacing: 6) {
                    Text(ev.badge)
                      .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                      .padding(.horizontal, 4)
                      .padding(.vertical, 1)
                      .background(ev.lane == "Tools" ? palette.statusWarning.opacity(0.20) : (ev.lane == "Model" ? palette.statusInfo.opacity(0.20) : palette.surfaceActive))
                      .clipShape(RoundedRectangle(cornerRadius: 3))
                    VStack(alignment: .leading, spacing: 1) {
                      Text("T\(ev.turnIndex) · \(ev.label)").font(.system(size: 10.5, weight: .medium, design: .monospaced))
                      if !ev.detail.isEmpty {
                        Text(ev.detail).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                      }
                    }
                    Spacer()
                  }
                }
              }
            }
          case "Team":
            ForEach(client.lanes) { lane in
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(lane.role).font(.caption.bold())
                  Text(lane.model).font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(lane.state)
                  .font(.caption2)
                  .padding(.horizontal, 6)
                  .padding(.vertical, 2)
                  .background(Color.secondary.opacity(0.14))
                  .clipShape(Capsule())
              }
            }
          case "Plugins":
            ForEach(client.plugins) { plugin in
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(plugin.title).font(.caption.bold())
                  Text("\(plugin.slot) · \(plugin.tier)\(plugin.core ? " · core" : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                  get: { plugin.enabled },
                  set: { _ in client.togglePlugin(id: plugin.id) }
                ))
                .labelsHidden()
                .disabled(plugin.core && plugin.enabled)
                .controlSize(.mini)
              }
            }
          default:
            EmptyView()
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
      }
    }
  }

  // MARK: - Modal Sheets

  private var commandPaletteSheet: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Command Palette").font(.headline)
      TextField("Type a command...", text: $vm.paletteQuery)
        .textFieldStyle(.roundedBorder)
      List(client.commands.filter {
        vm.paletteQuery.isEmpty
          || $0.name.localizedCaseInsensitiveContains(vm.paletteQuery)
          || $0.description.localizedCaseInsensitiveContains(vm.paletteQuery)
      }) { cmd in
        Button {
          client.sendPrompt(cmd.name)
          vm.showPalette = false
        } label: {
          VStack(alignment: .leading) {
            Text(cmd.name).font(.system(.body, design: .monospaced))
            Text(cmd.description).font(.caption).foregroundStyle(.secondary)
          }
        }
        .buttonStyle(.plain)
      }
      HStack {
        Spacer()
        Button("Close") { vm.showPalette = false }
      }
    }
    .padding(16)
    .frame(width: 480, height: 360)
  }

  private var modelsSettingsSheet: some View {
    let filteredProviders = catalog.providers.filter {
      vm.providerSearch.isEmpty
        || $0.name.localizedCaseInsensitiveContains(vm.providerSearch)
        || $0.id.localizedCaseInsensitiveContains(vm.providerSearch)
    }
    let activeProv = catalog.provider(for: catalog.selectedProviderId) ?? catalog.providers.first
    let filteredModels = (activeProv?.models ?? []).filter {
      vm.modelSearch.isEmpty
        || $0.id.localizedCaseInsensitiveContains(vm.modelSearch)
        || $0.name.localizedCaseInsensitiveContains(vm.modelSearch)
    }
    let envKey = activeProv?.envKey ?? "OPENAI_API_KEY"
    let envSet = catalog.isEnvKeyConfigured(envKey)

    return VStack(spacing: 0) {
      HStack {
        Label("Providers & Models (models.dev)", systemImage: "server.rack")
          .font(.headline)
        Spacer()
        Text(catalog.syncStatus)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
        Button {
          Task { await catalog.syncFromModelsDev() }
        } label: {
          Label(catalog.isSyncing ? "Syncing..." : "Sync models.dev", systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(catalog.isSyncing)
        .buttonStyle(.bordered)
      }
      .padding(14)
      Divider()

      HStack(spacing: 0) {
        VStack(spacing: 8) {
          TextField("Filter providers...", text: $vm.providerSearch)
            .textFieldStyle(.roundedBorder)
            .padding([.horizontal, .top], 10)
          List(filteredProviders, selection: Binding(
            get: { catalog.selectedProviderId },
            set: { newId in
              guard let pid = newId, let p = catalog.provider(for: pid) else { return }
              catalog.selectedProviderId = pid
              catalog.selectedModelId = p.models.first?.id ?? ""
              vm.draftApiBase = catalog.effectiveApiBase(for: pid)
              vm.draftDialect = p.dialect
              vm.draftApiKey = ""
            }
          )) { prov in
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(prov.name).font(.callout.bold())
                Text("\(prov.models.count) models · \(prov.dialect)")
                  .font(.caption2)
                  .foregroundStyle(.secondary)
              }
              Spacer()
              if prov.id == catalog.config.provider {
                Image(systemName: "checkmark.circle.fill")
                  .foregroundStyle(.green)
                  .font(.caption)
              }
            }
            .tag(prov.id)
          }
        }
        .frame(width: 220)

        Divider()

        VStack(alignment: .leading, spacing: 12) {
          if let prov = activeProv {
            HStack {
              Text(prov.name).font(.title3.bold())
              Spacer()
              Text(envSet ? "\(envKey): configured" : "\(envKey): missing")
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(envSet ? Color.green.opacity(0.18) : Color.orange.opacity(0.18))
                .clipShape(Capsule())
            }

            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 4) {
                Text("API Base URL").font(.caption).foregroundStyle(.secondary)
                TextField(prov.apiBase, text: $vm.draftApiBase)
                  .textFieldStyle(.roundedBorder)
              }
              VStack(alignment: .leading, spacing: 4) {
                Text("Dialect").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $vm.draftDialect) {
                  Text("openai").tag("openai")
                  Text("anthropic").tag("anthropic")
                  Text("google").tag("google")
                  Text("openai-responses").tag("openai-responses")
                }
                .labelsHidden()
                .frame(width: 150)
              }
            }

            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text("API Key (\(envKey), saved locally at ~/.config/alien-harness-desktop/secrets.json, chmod 0600)")
                  .font(.caption)
                  .foregroundStyle(.secondary)
                Spacer()
                if catalog.hasSavedOverride(for: envKey) {
                  Button("Clear Saved Key") {
                    catalog.clearSavedApiKey(envVar: envKey)
                    let eff = catalog.resolveApiKey(for: catalog.config.provider)
                    if catalog.config.provider == prov.id {
                      client.switchModel(
                        provider: catalog.config.provider,
                        model: catalog.config.model,
                        apiBase: catalog.config.apiBase,
                        apiDialect: catalog.config.apiDialect,
                        apiKeyEnv: catalog.config.apiKeyEnv,
                        apiKeyOverride: eff.isEmpty ? nil : eff
                      )
                    }
                  }
                  .buttonStyle(.borderless)
                  .font(.caption2)
                  .foregroundStyle(.red)
                }
              }
              SecureField(envSet ? "Configured (enter new key to replace)..." : "Enter \(envKey)...", text: $vm.draftApiKey)
                .textFieldStyle(.roundedBorder)
              let pendingKeyLen = vm.draftApiKey.trimmingCharacters(in: .whitespacesAndNewlines).count
              if pendingKeyLen > 0 {
                Text("Ready to save (\(pendingKeyLen) chars) to ~/.config/alien-harness-desktop/secrets.json (0600)")
                  .font(.caption2)
                  .foregroundStyle(.green)
              }
            }

            TextField("Filter models...", text: $vm.modelSearch)
              .textFieldStyle(.roundedBorder)

            List(filteredModels) { m in
              Button {
                catalog.selectedModelId = m.id
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: catalog.selectedModelId == m.id ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(catalog.selectedModelId == m.id ? palette.accentHero : palette.fgSecondary)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(m.id).font(.system(.callout, design: .monospaced).bold())
                    HStack(spacing: 6) {
                      Text(m.contextBadge).font(.caption2).foregroundStyle(.secondary)
                      Text(m.priceBadge).font(.caption2).foregroundStyle(.secondary)
                      if m.reasoning { Text("Reasoning").font(.caption2).padding(.horizontal, 4).background(Color.blue.opacity(0.14)).clipShape(Capsule()) }
                      if m.toolCall { Text("Tools").font(.caption2).padding(.horizontal, 4).background(Color.purple.opacity(0.14)).clipShape(Capsule()) }
                      if m.vision { Text("Vision").font(.caption2).padding(.horizontal, 4).background(Color.green.opacity(0.14)).clipShape(Capsule()) }
                    }
                  }
                  Spacer()
                }
              }
              .buttonStyle(.plain)
            }
          }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }

      Divider()
      HStack(spacing: 12) {
        Text("Appearance")
          .font(.caption.weight(.medium))
          .foregroundStyle(palette.fgSecondary)
        Picker("Appearance", selection: $vm.themeMode) {
          ForEach(ADEThemeMode.allCases) { mode in
            Text(mode.label).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 210)
        .accessibilityLabel("Appearance theme mode")
        Spacer()
        Text("Default config: ~/.config/alien-harness-desktop/config.json")
          .font(.caption2)
          .foregroundStyle(palette.fgMuted)
        Button("Cancel") { vm.showModelsSheet = false }
        Button("Save & Apply") {
          let pid = catalog.selectedProviderId
          let mid = catalog.selectedModelId.isEmpty ? (activeProv?.models.first?.id ?? "deepseek-flash") : catalog.selectedModelId
          let base = vm.draftApiBase
          let dialect = vm.draftDialect
          let keyOv = vm.draftApiKey
          catalog.applySelection(providerId: pid, modelId: mid, customBase: base, dialect: dialect, apiKeyOverride: keyOv)
          let effectiveKey = catalog.resolveApiKey(for: catalog.config.provider)
          client.switchModel(
            provider: catalog.config.provider,
            model: catalog.config.model,
            apiBase: catalog.config.apiBase,
            apiDialect: catalog.config.apiDialect,
            apiKeyEnv: catalog.config.apiKeyEnv,
            apiKeyOverride: effectiveKey.isEmpty ? nil : effectiveKey
          )
          if client.liveLlmEnabled {
            client.terminalLines.append("[config] saved provider=\(catalog.config.provider)/\(catalog.config.model) live-llm=enabled")
          }
          vm.draftApiKey = ""
          vm.showModelsSheet = false
        }
        .buttonStyle(.borderedProminent)
      }
      .padding(12)
    }
    .frame(width: 780, height: 540)
  }

  private var sessionImportSheet: some View {
    VStack(spacing: 0) {
      HStack {
        Label("ADE & IDE Session Import / Sync", systemImage: "arrow.triangle.2.circlepath.circle.fill")
          .font(.headline)
        Spacer()
        Text("\(sessionStore.sessions.count) sessions synced")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .padding(14)
      Divider()

      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(sessionStore.isSyncing ? "Syncing \(sessionStore.currentSyncSource)..." : "Ready · sorted by Last Active ↓")
            .font(.caption.bold())
          Spacer()
          Text("\(Int(sessionStore.syncProgress * 100))%")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        ProgressView(value: sessionStore.syncProgress)
      }
      .padding(14)

      Divider()

      List(sessionStore.sourceProgress) { sp in
        HStack(spacing: 10) {
          ZStack {
            RoundedRectangle(cornerRadius: 6)
              .fill(sp.source.accentColor.opacity(0.18))
              .frame(width: 28, height: 28)
            Image(systemName: sp.source.sfSymbol)
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(sp.source.accentColor)
          }
          VStack(alignment: .leading, spacing: 2) {
            Text(sp.source.displayName).font(.callout.bold())
            Text(sp.sourcePath)
              .font(.system(.caption2, design: .monospaced))
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          Spacer()
          switch sp.state {
          case .pending:
            Text("Pending").font(.caption2).foregroundStyle(.secondary)
          case .scanning:
            HStack(spacing: 4) {
              ProgressView().controlSize(.mini)
              Text("Scanning").font(.caption2)
            }
          case .imported:
            Text("Imported \(sp.importedCount) · \(sp.elapsedMs)ms")
              .font(.caption2.bold())
              .padding(.horizontal, 8)
              .padding(.vertical, 3)
              .background(Color.green.opacity(0.18))
              .clipShape(Capsule())
          case .empty:
            Text("0 found").font(.caption2).foregroundStyle(.secondary)
          case .error:
            Text("Error").font(.caption2).foregroundStyle(.red)
          }
        }
        .padding(.vertical, 2)
      }

      Divider()
      HStack {
        Text("Read-only scan · secrets automatically masked")
          .font(.caption2)
          .foregroundStyle(.secondary)
        Spacer()
        Button("Done") { vm.showImportSheet = false }
        Button("Sync All Sources") {
          Task { await sessionStore.syncAllSources() }
        }
        .buttonStyle(.borderedProminent)
        .disabled(sessionStore.isSyncing)
      }
      .padding(12)
    }
    .frame(width: 680, height: 500)
  }

  private var protocolsSheet: some View {
    let exePath = Bundle.main.executablePath ?? CommandLine.arguments.first ?? "AlienHarnessADE"
    let ws = client.workspacePath
    let snippet: String = {
      switch vm.protocolSnippetTab {
      case "MCP Stdio":
        return protocols.mcpStdioConfigSnippet(binPath: exePath, workspace: ws)
      case "MCP HTTP":
        return protocols.mcpHttpConfigSnippet()
      default:
        return protocols.zedAcpConfigSnippet(binPath: exePath, workspace: ws)
      }
    }()

    return VStack(spacing: 0) {
      HStack {
        Label("ACP v1 & MCP 2025-03-26 Servers", systemImage: "network")
          .font(.headline)
        Spacer()
        Text("Loopback-only (127.0.0.1)")
          .font(.caption)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(Color.green.opacity(0.16))
          .clipShape(Capsule())
      }
      .padding(14)
      Divider()

      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Circle().fill(protocols.acpRunning ? Color.green : Color.gray).frame(width: 8, height: 8)
            Text("ACP v1 Server").font(.callout.bold())
            Spacer()
            Button(protocols.acpRunning ? "Stop" : "Start") {
              if protocols.acpRunning { protocols.stopAcp() } else { protocols.startAcp() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          }
          Text("TCP: 127.0.0.1:\(protocols.acpPort)").font(.system(.caption, design: .monospaced))
          Text("Stdio: --acp --workspace <dir>").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
          Text("Spec: agentclientprotocol.com (v1) · \(protocols.acpRequestCount) reqs")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))

        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Circle().fill(protocols.mcpRunning ? Color.green : Color.gray).frame(width: 8, height: 8)
            Text("MCP 2025-03-26 Server").font(.callout.bold())
            Spacer()
            Button(protocols.mcpRunning ? "Stop" : "Start") {
              if protocols.mcpRunning { protocols.stopMcp() } else { protocols.startMcp() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          }
          Text("HTTP: http://127.0.0.1:\(protocols.mcpPort)/mcp").font(.system(.caption, design: .monospaced))
          Text("Stdio: --mcp --workspace <dir>").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
          Text("\(DualProtocolRouter.mcpToolsSchema.count) tools · 3 resources · \(protocols.mcpRequestCount) reqs")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
      }
      .padding(14)

      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Picker("Client Config", selection: $vm.protocolSnippetTab) {
            Text("Zed ACP").tag("Zed ACP")
            Text("MCP Stdio").tag("MCP Stdio")
            Text("MCP HTTP").tag("MCP HTTP")
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 280)
          Spacer()
          if !vm.copiedNotice.isEmpty {
            Text(vm.copiedNotice).font(.caption2).foregroundStyle(.green)
          }
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(snippet, forType: .string)
            vm.copiedNotice = "Copied!"
          } label: {
            Label("Copy Config", systemImage: "doc.on.doc")
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }

        ScrollView {
          Text(snippet)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
        .frame(height: 150)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))

        Text("Live Activity (secrets redacted)").font(.caption.bold())
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 3) {
            if protocols.eventLog.isEmpty {
              Text("Waiting for ACP or MCP client connections...").font(.caption2).foregroundStyle(.secondary)
            } else {
              ForEach(Array(protocols.eventLog.enumerated()), id: \.offset) { _, entry in
                Text(entry).font(.system(.caption2, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading)
              }
            }
          }
          .padding(8)
        }
        .frame(height: 110)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
      }
      .padding(.horizontal, 14)

      Divider()
      HStack {
        Text("Default model: \(catalog.config.provider)/\(catalog.config.model)")
          .font(.caption2)
          .foregroundStyle(.secondary)
        Spacer()
        Button("Done") { vm.showProtocolsSheet = false }
          .buttonStyle(.borderedProminent)
      }
      .padding(12)
    }
    .frame(width: 720, height: 520)
  }

  private func approvalSheet(card: ADEActionCard) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Approval Required (\(card.risk.uppercased()))", systemImage: "exclamationmark.shield.fill")
        .font(.headline)
        .foregroundStyle(.red)
      Text("Tool: \(card.tool)").font(.system(.body, design: .monospaced))
      Text(card.title)
      HStack {
        Spacer()
        Button("Deny") { client.decideCard(id: card.id, approve: false) }
        Button("Approve") { client.decideCard(id: card.id, approve: true) }
          .buttonStyle(.borderedProminent)
      }
    }
    .padding(20)
    .frame(width: 420)
  }
}
