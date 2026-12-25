// EditorToolbar.swift — Thesis
// The document's toolbar. Over the page, by name, the two other ways to see it: Changes and
// Preview. At the far end, by the side pane, History, and everything else in a menu.
// Each is pressed in while it shows. Their shortcuts are in the menu bar (Menus.swift).

import SwiftUI

struct EditorToolbar: ToolbarContent {
    let document: Document
    @Binding var changes: Bool
    @Binding var preview: Bool
    @Binding var history: Bool
    @Binding var statistics: Bool
    let onShowProgress: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle("Changes", isOn: $changes)
                .help(changes ? "Go back to the draft (\(Command.changes.details.shortcut!.symbols) or Esc)"
                              : "Mark what has changed since your last version (\(Command.changes.hint))")
            Toggle("Preview", isOn: $preview)
                .help(preview ? "Go back to the draft (\(Command.preview.details.shortcut!.symbols) or Esc)"
                              : "Show the formatted page (\(Command.preview.hint))")
        }
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .primaryAction)
        } else {
            ToolbarItem(placement: .primaryAction) { Spacer() }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle("History", isOn: $history)
                .help(history ? "Hide History (\(Command.history.hint))"
                              : "Show versions, darlings and finished notes (\(Command.history.hint))")
            Menu {
                Button(statistics ? "Hide Statistics" : "Show Statistics") { statistics.toggle() }
                Button("Show Progress", action: onShowProgress)
                Divider()
                Menu(Command.export.details.title) { ExportItems(document: document) }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuIndicator(.hidden)
            .help("Statistics, Progress and Export")
        }
    }
}
