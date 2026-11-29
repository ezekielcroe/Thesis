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
    @State private var error: String?
    @State private var saved = false
    @FocusState private var noteFocused: Bool

    /// A note closed without saving is kept, and comes back when the same text is noted again.
    private static let draftKey = "noteDraft"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Note").font(.ui(.body, weight: .semibold))
            Text("“\(String(anchorText.prefix(160)))\(anchorText.count > 160 ? "…" : "")”")
                .font(.prose(Theme.TextSize.subheading.rawValue).italic())
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1).fill(Color.secondary).frame(width: 2)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text("Kind").font(.ui(.secondary)).foregroundColor(.secondary)
                Picker("Kind", selection: $category) {
                    ForEach(NoteCategory.allCases) { Label($0.displayName, systemImage: $0.icon).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Note").font(.ui(.secondary)).foregroundColor(.secondary)
                TextField("", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...8)
                    .focused($noteFocused)
                    .accessibilityLabel("Note")
                    .onChange(of: text) { _, new in
                        if error != nil, !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { error = nil }
                    }
                if let error {
                    Text(error).font(.ui(.secondary)).foregroundColor(Color(nsColor: .systemRed))
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Note", action: save)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear {
            if let draft = UserDefaults.standard.dictionary(forKey: Self.draftKey) as? [String: String],
               draft["anchor"] == anchorText {
                text = draft["text"] ?? ""
            }
            noteFocused = true
        }
        .onDisappear {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if saved || trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: Self.draftKey)
            } else {
                UserDefaults.standard.set(["anchor": anchorText, "text": text], forKey: Self.draftKey)
            }
        }
    }

    private func save() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "Write the note before saving it."
            noteFocused = true
            return
        }
        onSave(text, category)
        saved = true
        dismiss()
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
            ("> / <", "Next / previous change since the last named snapshot"),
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
            (":trace  :preview  :draft", "Trace of changes; formatted preview; back to the draft"),
            ("⇧⌘P", "Step through Draft, Trace and Preview; Esc goes back to the draft"),
        ]),
        ("Commands", [
            ("⌘S  or  :w", "Review changes, give reasons, save a named snapshot"),
            (":w name", "Save a named snapshot straight away"),
            (":review", "Review changes since the last named snapshot"),
            (":history  :darlings  :notes", "Open the Evolution panel"),
            (":rename  or  ⇧⌘R", "Rename the document in place (:rename New title does it directly)"),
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
        VStack(spacing: 16) {
            Text("Quick reference").font(.ui(.body, weight: .semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(sections, id: \.title) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title)
                                .font(.ui(.body, weight: .semibold))
                                .foregroundColor(.primary)
                            Divider()
                            ForEach(section.items, id: \.0) { item in
                                HStack(alignment: .top, spacing: 12) {
                                    Text(item.0)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .frame(width: 190, alignment: .trailing)
                                    Text(item.1).font(.ui(.secondary)).foregroundColor(.secondary)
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
        .padding(24)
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

/// Thesis ▸ Settings (⌘,): a standard Mac settings window. Tabs in the toolbar, each a
/// grouped form (labels on the left, controls on the right, a short note under a group
/// where a choice needs explaining). The window takes each tab's height.
struct SettingsView: View {
    enum Tab: Hashable { case general, writing, snapshots }
    @State private var tab: Tab = .general

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(Tab.general)
            WritingSettings()
                .tabItem { Label("Writing", systemImage: "textformat") }
                .tag(Tab.writing)
            SnapshotSettingsPane()
                .tabItem { Label("Snapshots", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.snapshots)
        }
        .frame(width: SettingsView.width)
    }

    static let width: CGFloat = 520
}

/// One tab's form, sized to its content.
private struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form(content: content)
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @AppStorage(Theme.Appearance.key) private var appearance: Theme.Appearance = .system

    var body: some View {
        SettingsForm {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Theme.Appearance.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: appearance) { _, new in new.apply() }
            } footer: {
                Text("Applies to every Thesis window. Match the Mac follows System Settings ▸ Appearance.")
                    .settingsNote()
            }
        }
    }
}

struct WritingSettings: View {
    @AppStorage(Theme.ProseStyle.familyKey) private var proseFamily: Theme.ProseStyle.Family = .charter
    @AppStorage(Theme.ProseStyle.sizeKey) private var proseSize = Theme.ProseStyle.defaultSize
    @AppStorage(Theme.Margins.key) private var pageMargin = Theme.Margins.defaultValue
    @AppStorage(MarkdownSettings.styleEditorKey) private var markdownStyling = true

    private var isStandard: Bool {
        proseFamily == .charter && proseSize == Theme.ProseStyle.defaultSize
            && pageMargin == Theme.Margins.defaultValue && markdownStyling
    }

    var body: some View {
        SettingsForm {
            Section {
                Picker("Font", selection: $proseFamily) {
                    ForEach(Theme.ProseStyle.Family.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Size") {
                    HStack(spacing: 8) {
                        Text("\(proseSize) pt").monospacedDigit()
                        Stepper("Size", value: $proseSize, in: Theme.ProseStyle.sizes).labelsHidden()
                    }
                }
                Text("The quick brown fox jumps over the lazy dog, and the draft reads like this.")
                    .font(proseFamily.swiftUIFont(size: CGFloat(proseSize)))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Sample text in \(proseFamily.title), \(proseSize) points")
            } header: {
                Text("Type")
            } footer: {
                Text("Draft, Trace and Preview all use these. Exports use the same face at 12 pt.")
                    .settingsNote()
            }

            Section {
                LabeledContent("Margins") {
                    HStack(spacing: 8) {
                        Slider(value: $pageMargin, in: Theme.Margins.range, step: 0.02) {
                            Text("Margins")
                        } minimumValueLabel: {
                            Text("Narrow")
                        } maximumValueLabel: {
                            Text("Wide")
                        }
                        .labelsHidden()
                        .frame(width: 220)
                        Text("\(Int((pageMargin * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            } footer: {
                Text("The space either side of the text, measured from the window's edges, or from the Library and Evolution panes when they're open.")
                    .settingsNote()
            }

            Section {
                Toggle("Format Markdown while writing", isOn: $markdownStyling)
            } footer: {
                VStack(alignment: .trailing, spacing: 16) {
                    Text("Headings, emphasis, code, quotes and lists are shown formatted in Draft and Trace, with the Markdown characters kept faint. Preview and exports always show the formatted page.")
                        .settingsNote()
                    Button("Restore Defaults") {
                        proseFamily = .charter
                        proseSize = Theme.ProseStyle.defaultSize
                        pageMargin = Theme.Margins.defaultValue
                        markdownStyling = true
                    }
                    .disabled(isStandard)
                }
            }
        }
    }
}

struct SnapshotSettingsPane: View {
    @AppStorage(SnapshotSettings.triggerKey) private var trigger: SnapshotTrigger = .pause
    @AppStorage(SnapshotSettings.pauseKey) private var pauseSeconds = SnapshotSettings.defaultPauseSeconds
    @AppStorage(SnapshotSettings.intervalKey) private var intervalMinutes = SnapshotSettings.defaultIntervalMinutes

    var body: some View {
        SettingsForm {
            Section {
                Picker("Take snapshots", selection: $trigger) {
                    ForEach(SnapshotTrigger.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                switch trigger {
                case .pause:
                    LabeledContent("Pause length") {
                        HStack(spacing: 8) {
                            Text("\(pauseSeconds) seconds").monospacedDigit()
                            Stepper("Pause length", value: $pauseSeconds, in: 5...600, step: 5).labelsHidden()
                        }
                    }
                case .interval:
                    LabeledContent("Every") {
                        HStack(spacing: 8) {
                            Text(intervalMinutes == 1 ? "1 minute" : "\(intervalMinutes) minutes").monospacedDigit()
                            Stepper("Every", value: $intervalMinutes, in: 1...120).labelsHidden()
                        }
                    }
                case .manual:
                    EmptyView()
                }
            } footer: {
                Text(trigger.detail + " Named snapshots (⌘S or :w) are always available.")
                    .settingsNote()
            }
        }
    }
}

private extension Text {
    /// A short explanation under a group of settings.
    func settingsNote() -> some View {
        self.font(.ui(.secondary))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
