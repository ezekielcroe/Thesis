// KeysWindow.swift — Thesis
// The key reference (:help, ⌘?, Help ▸ Keys and Commands). A window of its own, so the keys can
// be tried in the text while it is open.

import SwiftUI

struct KeysWindow: View {
    static let windowID = "keys"

    typealias Row = (keys: String, does: String)

    private struct Section: Identifiable {
        let title: String
        var note: String?
        let rows: [Row]
        var id: String { title }
    }

    private static let keys = [
        Section(title: "Move", rows: [
            ("h  l", "Previous, next sentence"),
            ("k  j", "Previous, next paragraph"),
            ("b  w", "Previous, next word"),
            ("H  L", "Previous, next clause"),
            ("K  J", "Up, down one line on the screen"),
            ("gg  G", "Top, bottom"),
            ("<  >", "Previous, next change since your last version"),
            ("[  ]", "Previous, next note"),
        ]),
        Section(title: "Change", note: "Press the key, then w, c, s or p for a word, clause, sentence or paragraph.", rows: [
            ("d", "Delete it. p puts it back somewhere else"),
            ("c", "Delete it and type in its place"),
            ("y", "Copy it"),
            ("m", "Add a note to it"),
        ]),
        Section(title: "Also", rows: [
            ("p  P", "Put what was cut or copied after, before"),
            ("D  C", "Delete, change to the end of the sentence"),
            ("x", "Delete one character"),
            (".", "Do the last change again"),
            ("u  ctrl-r", "Undo, redo"),
            ("v", "Select. Move to select more, then d, c, y or m"),
            ("return", "Say why a change was made, or edit the note here"),
            ("/", "Find. n and N go through the matches"),
            (":", "Type a command"),
        ]),
    ]

    private static let writing = [
        Section(title: "Write", rows: [
            ("i  I", "At the cursor, at the start of the sentence"),
            ("a  A", "After this sentence, at the end of the paragraph"),
            ("o  O", "In a new paragraph below, above"),
            ("esc", "Stop writing"),
        ]),
        Section(title: "Commands", note: "Type : in the text to choose from these. They are in the menu bar too.",
                rows: Command.listed.map { command in
                    let details = command.details
                    let name = ":" + details.names[0] + (details.argument.label.map { " " + $0 } ?? "")
                    return (name, details.summary + (details.shortcut.map { " (\($0.symbols))" } ?? ""))
                }),
        Section(title: "Markdown", rows: [
            ("# Heading", "## and ### for smaller ones"),
            ("**bold**  *italic*", "~~struck~~ and `code` too"),
            ("- item  1. item", "Lists. Indent to put one inside another"),
            ("> quote", "A quotation"),
            ("```", "On a line of its own, starts and ends code"),
            ("[text](address)", "A link"),
        ]),
    ]

    var body: some View {
        ScrollView {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 32) {
                    column(Self.keys, keyWidth: 72)
                    column(Self.writing, keyWidth: 144)
                }
                .frame(minWidth: 840, idealWidth: 840)
                VStack(alignment: .leading, spacing: 24) {
                    column(Self.keys, keyWidth: 144)
                    column(Self.writing, keyWidth: 144)
                }
            }
            .padding(24)
        }
        .frame(minWidth: 440, minHeight: 320)
        .background(Color.page)
    }

    private func column(_ sections: [Section], keyWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    Text(section.title).font(.ui(.body, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    if let note = section.note {
                        Text(note).font(.ui(.secondary)).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(section.rows, id: \.keys) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(row.keys)
                                .font(.system(size: Theme.TextSize.secondary.rawValue, weight: .semibold, design: .monospaced))
                                .frame(width: keyWidth, alignment: .leading)
                            Text(row.does).font(.ui(.secondary)).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
