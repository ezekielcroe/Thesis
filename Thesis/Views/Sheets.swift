// Sheets.swift — Thesis
// Adding a note, the key reference, and Settings.

import SwiftUI

// MARK: - Note

struct NoteSheet: View {
    let anchorText: String
    let onSave: (String, NoteCategory) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var category: NoteCategory = .note

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add note").font(.headline)
            Text("“\(String(anchorText.prefix(160)))\(anchorText.count > 160 ? "…" : "")”")
                .font(.prose(14).italic())
                .foregroundColor(.ink)
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.bluePencil).frame(width: 3)
                }
            Picker("", selection: $category) {
                ForEach(NoteCategory.allCases) { Label($0.displayName, systemImage: $0.icon).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField("Your note…", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...8)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Note") {
                    onSave(text, category)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

// MARK: - Help

struct HelpSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let sections: [(title: String, items: [(String, String)])] = [
        ("Modes", [
            ("i", "Insert at the cursor — type freely, ESC to finish"),
            ("a / A", "Append a new sentence after this one / at the end of the paragraph"),
            ("I", "Insert at the start of this sentence"),
            ("o / O", "New paragraph below / above"),
            ("v", "Visual: select whole sentences (or the units you move by)"),
            ("drag / double-click", "Selecting with the mouse in Normal mode also enters Visual mode"),
            (":", "Command line"),
            ("/", "Search"),
        ]),
        ("Move", [
            ("h / l", "Previous / next sentence"),
            ("H / L", "Previous / next clause"),
            ("k / j", "Previous / next paragraph"),
            ("b / w", "Previous / next word"),
            ("K / J", "Up / down one displayed line"),
            ("gg / G", "Top / bottom"),
            ("[ / ]", "Previous / next note"),
            ("n / N", "Next / previous search match"),
        ]),
        ("Act on a unit: verb + w c s p (word, clause, sentence, paragraph)", [
            ("d", "Delete (kept in the register)"),
            ("c", "Change: delete and start typing in its place"),
            ("y", "Yank (copy to the register)"),
            ("m", "Add a note"),
            ("p / P", "Put the register after / before the current unit"),
            ("D / C", "Delete / change to the end of the sentence"),
            ("x", "Delete one character"),
            (".", "Repeat the last change"),
            ("u / Ctrl-r", "Undo / redo"),
        ]),
        ("Moving text", [
            ("ds … p", "Cut a sentence, move, put it after the sentence there"),
            ("dp … p", "Same for a paragraph"),
        ]),
        ("Markdown", [
            ("# Heading", "Headings (## and ### for smaller ones)"),
            ("**bold**  *italic*", "Emphasis; ~~strikethrough~~ and `code` too"),
            ("- item  /  1. item", "Bulleted and numbered lists (indent to nest)"),
            ("> quote", "Block quote"),
            ("```", "A line of three backticks opens and closes a code block"),
            ("[text](https://…)", "Link"),
            ("⇧⌘P  or  :preview", "Formatted preview; ESC to go back"),
        ]),
        ("Commands", [
            ("⌘S  or  :w", "Review changes, give reasons, save a named snapshot"),
            (":w name", "Save a named snapshot straight away"),
            (":review", "Review changes since the last named snapshot"),
            (":history  :darlings  :notes", "Open the Evolution panel"),
            (":rename  or  ⇧⌘R", "Rename the document (:rename New title does it directly)"),
            (":stats  or  ⇧⌘I", "Statistics: lengths, rhythm, repeated words and openers"),
            (":progress", "Progress: words added and cut, pace, milestone and finish date"),
            ("v … ⇧⌘I", "Statistics for just the selected passage"),
            ("Copy as Table", "In Statistics: paste into Excel, Numbers, Word or Pages, or save CSV"),
            (":export txt|md|pdf", "Export the current text"),
            (":export docx", "Export the document for Word"),
            (":export archive", "Export a .thesis archive with full history (File ▸ Open… reads it)"),
            (":export log [pdf|docx]", "Export the evolution log as a document (Markdown by default)"),
            ("⌘O", "Open .thesis archives, or import .txt, .md, Word, RTF or ODT files"),
            ("Sidebar + menu", "New project or shelf; drag documents onto them, or right-click ▸ Move to"),
            ("Right-click a group", "Export all its documents as .txt or .md files, keeping the structure"),
            ("⌘,", "Settings — when automatic snapshots are taken"),
            (":help", "This sheet"),
        ]),
    ]

    var body: some View {
        VStack(spacing: 14) {
            Text("Quick reference").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(sections, id: \.title) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary)
                            Divider()
                            ForEach(section.items, id: \.0) { item in
                                HStack(alignment: .top, spacing: 12) {
                                    Text(item.0)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.bluePencil)
                                        .frame(width: 190, alignment: .trailing)
                                    Text(item.1).font(.system(size: 12)).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 520)
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .frame(width: 600)
    }
}

// MARK: - Appearance menu

/// View ▸ Appearance: Match the Mac, Light or Dark.
struct AppearanceMenu: View {
    @AppStorage(Theme.Appearance.key) private var appearance: Theme.Appearance = .system

    var body: some View {
        Picker("Appearance", selection: $appearance) {
            ForEach(Theme.Appearance.allCases) { Text($0.title).tag($0) }
        }
        .onChange(of: appearance) { _, new in new.apply() }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @AppStorage(SnapshotSettings.triggerKey) private var trigger: SnapshotTrigger = .pause
    @AppStorage(SnapshotSettings.pauseKey) private var pauseSeconds = SnapshotSettings.defaultPauseSeconds
    @AppStorage(SnapshotSettings.intervalKey) private var intervalMinutes = SnapshotSettings.defaultIntervalMinutes
    @AppStorage(MarkdownSettings.styleEditorKey) private var markdownStyling = true
    @AppStorage(Theme.Appearance.key) private var appearance: Theme.Appearance = .system

    var body: some View {
        Form {
            Picker("Appearance:", selection: $appearance) {
                ForEach(Theme.Appearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { _, new in new.apply() }

            Divider().padding(.vertical, 6)

            Picker("Take snapshots:", selection: $trigger) {
                ForEach(SnapshotTrigger.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.radioGroup)

            switch trigger {
            case .pause:
                Stepper("After \(pauseSeconds) seconds without typing",
                        value: $pauseSeconds, in: 5...600, step: 5)
            case .interval:
                Stepper("Every \(intervalMinutes) minute\(intervalMinutes == 1 ? "" : "s")",
                        value: $intervalMinutes, in: 1...120)
            case .manual:
                EmptyView()
            }

            Text(trigger.detail)
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Named snapshots (⌘S or :w) are always available, whichever you choose.")
                .font(.callout)
                .foregroundColor(.secondary)

            Divider().padding(.vertical, 6)

            Toggle("Format Markdown while writing", isOn: $markdownStyling)
            Text("Shows headings, **bold**, *italic*, `code`, quotes and lists formatted in the editor. The Markdown characters stay visible but faint. The preview (⇧⌘P) and PDF export always show the formatted result.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 460)
    }
}
