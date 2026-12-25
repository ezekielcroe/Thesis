// CommandList.swift — Thesis
// The commands that fit what has been typed after `:`, over the status line. The page above gets
// shorter while it is open and nothing in it moves, as with the save strip.

import SwiftUI

struct CommandList: View {
    let suggestions: [CommandSuggestion]
    let chosen: Int?
    let onChoose: (Int) -> Void

    private static let rowHeight: CGFloat = 28
    /// More than this many scroll: the half shows that there are more.
    private static let visibleRows: CGFloat = 7.5

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                        row(suggestion, isChosen: index == chosen) { onChoose(index) }
                    }
                }
            }
            .frame(height: Self.rowHeight * min(CGFloat(suggestions.count), Self.visibleRows))
            .onChange(of: chosenSuggestion) { _, new in
                guard let new else { return }
                scroll.scrollTo(new.id)
                // The keyboard stays in the text, so VoiceOver is told what Return would do.
                AccessibilityNotification.Announcement("\(new.line), \(new.detail)").post()
            }
        }
        .padding(8)
        .background(Color.pane)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Commands")
    }

    private var chosenSuggestion: CommandSuggestion? {
        chosen.flatMap { suggestions.indices.contains($0) ? suggestions[$0] : nil }
    }

    private func row(_ suggestion: CommandSuggestion, isChosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Text(":" + suggestion.line).fontWeight(.semibold)
                    if let argument = suggestion.argument { Text(argument).foregroundColor(.secondary) }
                }
                .font(.system(size: Theme.TextSize.secondary.rawValue, design: .monospaced))
                .frame(minWidth: 144, alignment: .leading)
                .layoutPriority(1)
                Text(suggestion.detail).foregroundColor(.secondary)
                Spacer(minLength: 0)
                if let shortcut = suggestion.shortcut {
                    Text(shortcut).foregroundColor(.secondary).layoutPriority(1)
                }
            }
            .font(.ui(.secondary))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: Self.rowHeight)
            .background { RowTint(isOn: isChosen) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// While a command is typed, in the status line.
struct CommandHints: View {
    let hasSuggestions: Bool

    var body: some View {
        if hasSuggestions {
            ViewThatFits(in: .horizontal) {
                row(withArrows: true)
                row(withArrows: false)
            }
            .lineLimit(1)
        } else {
            Text("No command starts like that").foregroundColor(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            KeyHint(key: "esc", label: "cancel")
        }
    }

    private func row(withArrows: Bool) -> some View {
        HStack(spacing: 16) {
            Spacer(minLength: 0)
            if withArrows { KeyHint(key: "↑↓", label: "choose") }
            KeyHint(key: "tab", label: "fill in")
            KeyHint(key: "return", label: "run")
            KeyHint(key: "esc", label: "cancel")
        }
    }
}
