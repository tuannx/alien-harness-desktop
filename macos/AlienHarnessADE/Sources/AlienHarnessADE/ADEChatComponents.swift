import SwiftUI
import AppKit

// MARK: - Clean-Room DSH Markdown Block Renderer

// MARK: - Bounded Markdown & Inline AttributedString Parse Cache

@MainActor
public final class MDParseCache {
  public static let shared = MDParseCache()
  public static let maxBlockEntries = 48
  public static let maxInlineEntries = 192

  private var blockMap: [String: [MDBlock]] = [:]
  private var blockOrder: [String] = []
  private var inlineMap: [String: AttributedString] = [:]
  private var inlineOrder: [String] = []
  private let inlineOpts = AttributedString.MarkdownParsingOptions(
    interpretedSyntax: .inlineOnlyPreservingWhitespace,
    failurePolicy: .returnPartiallyParsedIfPossible
  )

  private init() {}

  public var counts: (blocks: Int, inline: Int) {
    (blockMap.count, inlineMap.count)
  }

  fileprivate func blocks(for source: String) -> [MDBlock] {
    if let hit = blockMap[source] { return hit }
    let parsed = MDParser.parse(source)
    if blockOrder.count >= Self.maxBlockEntries {
      let oldest = blockOrder.removeFirst()
      blockMap.removeValue(forKey: oldest)
    }
    blockOrder.append(source)
    blockMap[source] = parsed
    return parsed
  }

  public func inlineAttributed(for raw: String) -> AttributedString? {
    if let hit = inlineMap[raw] { return hit }
    guard let parsed = try? AttributedString(markdown: raw, options: inlineOpts) else {
      return nil
    }
    if inlineOrder.count >= Self.maxInlineEntries {
      let oldest = inlineOrder.removeFirst()
      inlineMap.removeValue(forKey: oldest)
    }
    inlineOrder.append(raw)
    inlineMap[raw] = parsed
    return parsed
  }

  public func warmBlocks(for source: String) {
    _ = blocks(for: source)
  }

  public func clear() {
    blockMap.removeAll(keepingCapacity: false)
    blockOrder.removeAll(keepingCapacity: false)
    inlineMap.removeAll(keepingCapacity: false)
    inlineOrder.removeAll(keepingCapacity: false)
  }
}

private enum MDBlock: Identifiable, Equatable {
  case heading(level: Int, text: String, id: Int)
  case codeBlock(lang: String, code: String, id: Int)
  case table(headers: [String], rows: [[String]], id: Int)
  case blockquote(text: String, id: Int)
  case bulletItem(marker: String, text: String, id: Int)
  case paragraph(text: String, id: Int)
  case divider(id: Int)

  var id: Int {
    switch self {
    case .heading(_, _, let i),
         .codeBlock(_, _, let i),
         .table(_, _, let i),
         .blockquote(_, let i),
         .bulletItem(_, _, let i),
         .paragraph(_, let i),
         .divider(let i):
      return i
    }
  }
}

private enum MDParser {
  static func parse(_ source: String) -> [MDBlock] {
    let lines = source.components(separatedBy: "\n")
    var blocks: [MDBlock] = []
    var i = 0
    var nextId = 0

    func takeId() -> Int {
      let cur = nextId
      nextId += 1
      return cur
    }

    while i < lines.count {
      let line = lines[i]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      if trimmed.isEmpty {
        i += 1
        continue
      }

      // Fenced code block
      if trimmed.hasPrefix("```") {
        let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        var codeLines: [String] = []
        i += 1
        while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
          codeLines.append(lines[i])
          i += 1
        }
        if i < lines.count { i += 1 }
        blocks.append(.codeBlock(lang: lang, code: codeLines.joined(separator: "\n"), id: takeId()))
        continue
      }

      // Horizontal rule
      if trimmed == "---" || trimmed == "***" || trimmed == "___" {
        blocks.append(.divider(id: takeId()))
        i += 1
        continue
      }

      // Markdown table
      if trimmed.hasPrefix("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
        let headers = splitTableRow(line)
        i += 2
        var rows: [[String]] = []
        while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
          rows.append(splitTableRow(lines[i]))
          i += 1
        }
        blocks.append(.table(headers: headers, rows: rows, id: takeId()))
        continue
      }

      // Headings (# / ## / ###)
      if let h = parseHeading(trimmed) {
        blocks.append(.heading(level: h.level, text: h.text, id: takeId()))
        i += 1
        continue
      }

      // Blockquote
      if trimmed.hasPrefix("> ") || trimmed == ">" {
        var qLines: [String] = []
        while i < lines.count {
          let qt = lines[i].trimmingCharacters(in: .whitespaces)
          if qt.hasPrefix("> ") {
            qLines.append(String(qt.dropFirst(2)))
          } else if qt == ">" {
            qLines.append("")
          } else {
            break
          }
          i += 1
        }
        blocks.append(.blockquote(text: qLines.joined(separator: "\n"), id: takeId()))
        continue
      }

      // Bullet list item
      if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
        blocks.append(.bulletItem(marker: "•", text: String(trimmed.dropFirst(2)), id: takeId()))
        i += 1
        continue
      }

      // Numbered list item
      if let nl = parseNumberedItem(trimmed) {
        blocks.append(.bulletItem(marker: nl.marker, text: nl.text, id: takeId()))
        i += 1
        continue
      }

      // Paragraph accumulation
      var pLines: [String] = []
      while i < lines.count {
        let pt = lines[i].trimmingCharacters(in: .whitespaces)
        if pt.isEmpty
          || pt.hasPrefix("```")
          || pt.hasPrefix("#")
          || pt.hasPrefix("> ")
          || pt.hasPrefix("- ")
          || pt.hasPrefix("* ")
          || pt == "---"
          || (pt.hasPrefix("|") && i + 1 < lines.count && isTableSeparator(lines[i + 1]))
          || parseNumberedItem(pt) != nil {
          break
        }
        pLines.append(lines[i])
        i += 1
      }
      if !pLines.isEmpty {
        blocks.append(.paragraph(text: pLines.joined(separator: "\n"), id: takeId()))
      } else {
        i += 1
      }
    }
    return blocks
  }

  private static func parseHeading(_ s: String) -> (level: Int, text: String)? {
    var level = 0
    for ch in s {
      if ch == "#" { level += 1 } else { break }
    }
    guard level >= 1 && level <= 6 else { return nil }
    let rest = s.dropFirst(level)
    guard rest.first == " " else { return nil }
    return (level, rest.trimmingCharacters(in: .whitespaces))
  }

  private static func parseNumberedItem(_ s: String) -> (marker: String, text: String)? {
    var digits = ""
    var idx = s.startIndex
    while idx < s.endIndex && s[idx].isNumber {
      digits.append(s[idx])
      idx = s.index(after: idx)
    }
    guard !digits.isEmpty, idx < s.endIndex, s[idx] == "." else { return nil }
    let afterDot = s.index(after: idx)
    guard afterDot < s.endIndex, s[afterDot] == " " else { return nil }
    return ("\(digits).", String(s[s.index(after: afterDot)...]))
  }

  private static func isTableSeparator(_ line: String) -> Bool {
    let t = line.trimmingCharacters(in: .whitespaces)
    guard t.contains("|") && t.contains("-") else { return false }
    for ch in t where ch != "|" && ch != "-" && ch != ":" && ch != " " && ch != "\t" {
      return false
    }
    return true
  }

  private static func splitTableRow(_ line: String) -> [String] {
    var t = line.trimmingCharacters(in: .whitespaces)
    if t.hasPrefix("|") { t.removeFirst() }
    if t.hasSuffix("|") { t.removeLast() }
    return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
  }
}

public struct ADEMarkdownView: View, Equatable {
  let text: String
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  public init(text: String) {
    self.text = text
  }

  public nonisolated static func == (lhs: ADEMarkdownView, rhs: ADEMarkdownView) -> Bool {
    lhs.text == rhs.text
  }

  public var body: some View {
    let blocks = MDParseCache.shared.blocks(for: text)
    VStack(alignment: .leading, spacing: 10) {
      ForEach(blocks) { block in
        switch block {
        case .heading(let level, let title, _):
          inlineText(title)
            .font(level == 1 ? .title2.bold() : (level == 2 ? .title3.bold() : .headline))
            .foregroundStyle(palette.fgPrimary)
            .padding(.top, level <= 2 ? 6 : 3)
            .textSelection(.enabled)

        case .codeBlock(let lang, let code, _):
          ADECodeBlockCard(lang: lang, code: code)

        case .table(let headers, let rows, _):
          ADETableView(headers: headers, rows: rows)

        case .blockquote(let q, _):
          HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
              .fill(palette.accentHero.opacity(0.85))
              .frame(width: 3)
            inlineText(q)
              .font(.callout)
              .lineSpacing(ADETypography.bodyLineSpacing - 1)
              .foregroundStyle(palette.fgSecondary)
              .textSelection(.enabled)
          }
          .padding(.vertical, 2)

        case .bulletItem(let marker, let body, _):
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(marker)
              .font(.system(.callout, design: marker == "•" ? .default : .monospaced).bold())
              .monospacedDigit()
              .foregroundStyle(palette.fgMuted)
              .frame(minWidth: 14, alignment: .trailing)
            inlineText(body)
              .font(.body)
              .foregroundStyle(palette.fgPrimary)
              .lineSpacing(ADETypography.bodyLineSpacing)
              .textSelection(.enabled)
          }

        case .paragraph(let p, _):
          inlineText(p)
            .font(.body)
            .foregroundStyle(palette.fgPrimary)
            .lineSpacing(ADETypography.bodyLineSpacing)
            .textSelection(.enabled)

        case .divider:
          Divider().overlay(palette.borderSubtle).padding(.vertical, 4)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func inlineText(_ raw: String) -> Text {
    if let attr = MDParseCache.shared.inlineAttributed(for: raw) {
      return Text(attr)
    }
    return Text(raw)
  }
}

private struct ADECodeBlockCard: View {
  let lang: String
  let code: String
  @Bindable private var copyState = CopyFlagBox.shared
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  var body: some View {
    let key = "\(lang):\(code.hashValue)"
    let isCopied = (copyState.lastCopiedKey == key)
    VStack(spacing: 0) {
      HStack {
        Text(lang.isEmpty ? "code" : lang)
          .font(.system(.caption2, design: .monospaced).bold())
          .foregroundStyle(palette.fgMuted)
        Spacer()
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(code, forType: .string)
          copyState.markCopied(key)
        } label: {
          HStack(spacing: 4) {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
            Text(isCopied ? "Copied" : "Copy")
          }
          .font(.caption2)
          .foregroundStyle(isCopied ? palette.statusSuccess : palette.fgSecondary)
          .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel(isCopied ? "Code copied" : "Copy code block")
        .accessibilityHint("Copies this code snippet to the clipboard")
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(palette.codeHeaderSurface)

      Rectangle().fill(palette.borderSubtle).frame(height: 1)

      ScrollView(.horizontal, showsIndicators: true) {
        Text(code)
          .font(.system(size: 12.5, design: .monospaced))
          .foregroundStyle(palette.fgPrimary)
          .lineSpacing(4)
          .textSelection(.enabled)
          .padding(12)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .background(palette.codeSurface)
    .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusMedium))
    .overlay(
      RoundedRectangle(cornerRadius: ADETypography.radiusMedium)
        .stroke(palette.borderSubtle, lineWidth: 1)
    )
  }
}

@MainActor
@Observable
final class CopyFlagBox {
  static let shared = CopyFlagBox()
  var lastCopiedKey: String = ""

  func markCopied(_ key: String) {
    lastCopiedKey = key
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 1_500_000_000)
      if self.lastCopiedKey == key {
        self.lastCopiedKey = ""
      }
    }
  }
}

private struct ADETableView: View {
  let headers: [String]
  let rows: [[String]]
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
        GridRow {
          ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
            Text(h)
              .font(.caption.bold())
              .foregroundStyle(palette.fgPrimary)
              .padding(.horizontal, 12)
              .padding(.vertical, 7)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .background(palette.codeHeaderSurface)

        ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
          GridRow {
            Rectangle()
              .fill(palette.borderSubtle)
              .frame(height: 1)
              .gridCellColumns(max(1, headers.count))
          }
          GridRow {
            ForEach(Array(headers.indices), id: \.self) { cIdx in
              let cell = cIdx < row.count ? row[cIdx] : ""
              Group {
                if let attr = MDParseCache.shared.inlineAttributed(for: cell) {
                  Text(attr)
                } else {
                  Text(cell)
                }
              }
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(palette.fgPrimary)
              .textSelection(.enabled)
              .padding(.horizontal, 12)
              .padding(.vertical, 7)
              .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          .background(rIdx % 2 == 1 ? palette.surfaceSubtle : Color.clear)
        }
      }
      .background(palette.codeSurface)
      .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusMedium))
      .overlay(
        RoundedRectangle(cornerRadius: ADETypography.radiusMedium)
          .stroke(palette.borderSubtle, lineWidth: 1)
      )
    }
  }
}

// MARK: - Collapsible Thinking Disclosure

public struct ADEThinkingDisclosure: View {
  let reasoning: String
  let isStreaming: Bool
  let isExpanded: Bool
  let onToggle: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  public init(reasoning: String, isStreaming: Bool, isExpanded: Bool, onToggle: @escaping () -> Void) {
    self.reasoning = reasoning
    self.isStreaming = isStreaming
    self.isExpanded = isExpanded
    self.onToggle = onToggle
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Button {
        withAnimation(ADEMotion.enter(reduceMotion: reduceMotion)) {
          onToggle()
        }
      } label: {
        HStack(spacing: 5) {
          if isStreaming {
            ProgressView().controlSize(.mini)
            Text("Thinking...")
              .font(.system(size: 12.5))
              .foregroundStyle(palette.fgSecondary)
          } else {
            Text("Thought for a while")
              .font(.system(size: 12.5))
              .foregroundStyle(palette.fgSecondary)
          }
          Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(palette.fgMuted)
          Spacer()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(ADEPressableButtonStyle())
      .accessibilityLabel(isStreaming ? "Thinking in progress" : "Reasoning disclosure")
      .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
      .accessibilityHint("Toggles the assistant reasoning summary")

      if isExpanded {
        HStack(alignment: .top, spacing: 10) {
          RoundedRectangle(cornerRadius: 1)
            .fill(palette.borderStrong)
            .frame(width: 2)
          Text(reasoning)
            .font(.system(size: 12.5))
            .foregroundStyle(palette.fgSecondary)
            .lineSpacing(4)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 4)
        .padding(.vertical, 2)
      }

      Rectangle()
        .fill(palette.borderSubtle)
        .frame(height: 1)
    }
  }
}

// MARK: - Inline Tool Call Tree

public struct ADEToolCallListView: View {
  let toolCalls: [ADEToolCallStep]
  let expandedIds: Set<String>
  let onToggle: (String) -> Void
  @State private var groupExpanded = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  public init(toolCalls: [ADEToolCallStep], expandedIds: Set<String>, onToggle: @escaping (String) -> Void) {
    self.toolCalls = toolCalls
    self.expandedIds = expandedIds
    self.onToggle = onToggle
  }

  private var shouldFoldByDefault: Bool {
    toolCalls.count >= 2 && !toolCalls.contains(where: { $0.status == "running" })
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      if shouldFoldByDefault {
        Button {
          withAnimation(ADEMotion.enter(reduceMotion: reduceMotion)) {
            groupExpanded.toggle()
          }
        } label: {
          HStack(spacing: 5) {
            Text("Worked · \(toolCalls.count) steps")
              .font(.system(size: 12))
              .monospacedDigit()
              .foregroundStyle(palette.fgSecondary)
            Image(systemName: groupExpanded ? "chevron.down" : "chevron.right")
              .font(.system(size: 9.5, weight: .medium))
              .foregroundStyle(palette.fgMuted)
            Spacer()
          }
          .padding(.vertical, 2)
          .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Tool steps group")
        .accessibilityValue("\(toolCalls.count) steps, \(groupExpanded ? "expanded" : "collapsed")")
      }

      if !shouldFoldByDefault || groupExpanded {
        ForEach(toolCalls) { step in
          let expanded = expandedIds.contains(step.id)
          VStack(alignment: .leading, spacing: 4) {
            Button {
              if !step.output.isEmpty {
                withAnimation(ADEMotion.enter(reduceMotion: reduceMotion)) {
                  onToggle(step.id)
                }
              }
            } label: {
              HStack(spacing: 7) {
                Group {
                  if step.status == "running" {
                    ProgressView().controlSize(.mini)
                  } else if step.status == "error" {
                    Image(systemName: "xmark.circle").foregroundStyle(palette.statusDanger)
                  } else {
                    Image(systemName: "checkmark.circle").foregroundStyle(palette.statusSuccess)
                  }
                }
                .font(.system(size: 11))

                Text(step.name)
                  .font(.system(size: 12, weight: .medium, design: .monospaced))
                  .foregroundStyle(palette.fgSecondary)

                if !step.argsSummary.isEmpty {
                  Text(step.argsSummary)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.fgMuted)
                    .lineLimit(1)
                }

                Spacer(minLength: 8)

                if !step.output.isEmpty {
                  Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(palette.fgMuted)
                }
              }
              .padding(.horizontal, 2)
              .padding(.vertical, 3)
              .contentShape(Rectangle())
            }
            .buttonStyle(ADEPressableButtonStyle())
            .accessibilityLabel("Tool call \(step.name)")
            .accessibilityValue(step.status)

            if expanded && !step.output.isEmpty {
              ScrollView(.horizontal, showsIndicators: false) {
                Text(step.output)
                  .font(.system(size: 11.5, design: .monospaced))
                  .foregroundStyle(palette.fgSecondary)
                  .textSelection(.enabled)
                  .padding(10)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
              .frame(maxHeight: 200)
              .background(palette.codeSurface)
              .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusSmall))
              .overlay(
                RoundedRectangle(cornerRadius: ADETypography.radiusSmall)
                  .stroke(palette.borderSubtle, lineWidth: 1)
              )
              .padding(.leading, 18)
            }
          }
        }
      }
    }
  }
}

// MARK: - Assistant Action Strip

public struct ADEAssistantActionStrip: View {
  let msg: ADEChatMessage
  let isCopied: Bool
  let onCopy: () -> Void
  let onQuote: () -> Void
  let onRetry: (() -> Void)?
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  public init(
    msg: ADEChatMessage,
    isCopied: Bool,
    onCopy: @escaping () -> Void,
    onQuote: @escaping () -> Void,
    onRetry: (() -> Void)?
  ) {
    self.msg = msg
    self.isCopied = isCopied
    self.onCopy = onCopy
    self.onQuote = onQuote
    self.onRetry = onRetry
  }

  public var body: some View {
    HStack(spacing: 12) {
      Button(action: onCopy) {
        HStack(spacing: 4) {
          Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
          Text(isCopied ? "Copied" : "Copy")
        }
        .font(.system(size: 11.5))
        .foregroundStyle(isCopied ? palette.statusSuccess : palette.fgSecondary)
        .contentShape(Rectangle())
      }
      .buttonStyle(ADEPressableButtonStyle())
      .accessibilityLabel(isCopied ? "Response copied" : "Copy response")

      Button(action: onQuote) {
        HStack(spacing: 4) {
          Image(systemName: "text.quote")
          Text("Quote")
        }
        .font(.system(size: 11.5))
        .foregroundStyle(palette.fgSecondary)
        .contentShape(Rectangle())
      }
      .buttonStyle(ADEPressableButtonStyle())
      .accessibilityLabel("Quote response into composer")

      if let onRetry = onRetry {
        Button(action: onRetry) {
          HStack(spacing: 4) {
            Image(systemName: "arrow.clockwise")
            Text("Retry")
          }
          .font(.system(size: 11.5))
          .foregroundStyle(palette.fgSecondary)
          .contentShape(Rectangle())
        }
        .buttonStyle(ADEPressableButtonStyle())
        .accessibilityLabel("Retry last prompt")
      }

      Spacer()

      if msg.turnCachePct > 0 || msg.turnCostUsd > 0 {
        let metaText: String = {
          if msg.turnCachePct > 0 && msg.turnCostUsd > 0 {
            return String(format: "cache %d%% · $%.4f", msg.turnCachePct, msg.turnCostUsd)
          } else if msg.turnCachePct > 0 {
            return "cache \(msg.turnCachePct)%"
          } else {
            return String(format: "$%.4f", msg.turnCostUsd)
          }
        }()
        Text(metaText)
          .font(.system(size: 11, design: .monospaced))
          .monospacedDigit()
          .foregroundStyle(palette.fgMuted)
      }
    }
    .padding(.top, 2)
  }
}

// MARK: - Welcome Empty State Hero

public struct ADEEmptyChatHero: View {
  let workspaceName: String
  let modelLabel: String
  let agulPureAlien: Bool
  let liveLlmReady: Bool
  let onSelectStarter: (String) -> Void
  @Environment(\.colorScheme) private var colorScheme

  private var palette: ADEPalette { ADEPalette.forScheme(colorScheme) }

  public init(
    workspaceName: String,
    modelLabel: String,
    agulPureAlien: Bool,
    liveLlmReady: Bool,
    onSelectStarter: @escaping (String) -> Void
  ) {
    self.workspaceName = workspaceName
    self.modelLabel = modelLabel
    self.agulPureAlien = agulPureAlien
    self.liveLlmReady = liveLlmReady
    self.onSelectStarter = onSelectStarter
  }

  public var body: some View {
    VStack(spacing: 18) {
      ZStack {
        Circle()
          .fill(palette.accentSoftBg)
          .frame(width: 46, height: 46)
        Image(systemName: "cpu.fill")
          .font(.system(size: 20, weight: .medium))
          .foregroundStyle(palette.accentHero)
      }

      VStack(spacing: 5) {
        Text("Alien Harness")
          .font(.title2.weight(.semibold))
          .foregroundStyle(palette.fgPrimary)
        Text("\(workspaceName) · \(modelLabel)")
          .font(.system(size: 12.5))
          .foregroundStyle(palette.fgSecondary)
      }

      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
        heroCard(
          icon: "point.3.connected.trianglepath.dotted",
          title: "Explore CodeGraph",
          subtitle: "Run /graph audit on \(workspaceName)",
          prompt: "/graph audit"
        )
        heroCard(
          icon: "flag.checkered",
          title: "Start Goal Loop",
          subtitle: "Run a bounded /goal inspection round",
          prompt: "/goal Audit workspace structure and key tests"
        )
        heroCard(
          icon: "doc.text.magnifyingglass",
          title: "Summarize Repository",
          subtitle: "Map architecture, hubs, and test gates",
          prompt: "Summarize the architecture, key modules, and test commands in this workspace."
        )
        heroCard(
          icon: "chart.bar",
          title: "Token & Cache Ledger",
          subtitle: "Inspect /cost, cache hit rate, and budget",
          prompt: "/cost"
        )
      }
      .frame(maxWidth: 560)
      .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    .padding(24)
  }

  private func heroCard(icon: String, title: String, subtitle: String, prompt: String) -> some View {
    Button {
      onSelectStarter(prompt)
    } label: {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: icon)
          .font(.system(size: 13))
          .foregroundStyle(palette.accentHero)
          .frame(width: 18)
          .padding(.top, 1)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.fgPrimary)
          Text(subtitle).font(.system(size: 11.5)).foregroundStyle(palette.fgSecondary).lineLimit(2)
        }
        Spacer()
      }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(palette.elevatedSurface)
      .clipShape(RoundedRectangle(cornerRadius: ADETypography.radiusMedium))
      .overlay(
        RoundedRectangle(cornerRadius: ADETypography.radiusMedium)
          .stroke(palette.borderSubtle, lineWidth: 1)
      )
    }
    .buttonStyle(ADEPressableButtonStyle())
    .accessibilityLabel(title)
    .accessibilityHint(subtitle)
  }
}
