// SaveStrip.swift — Thesis
// The strip under the page for saving a named snapshot (⌘S or :w): its name, and what changed
// in the writer's thinking. The text above it can still be read, scrolled and edited. What is
// typed here is kept with the document until it is saved (SnapshotDraft).

import SwiftUI
import AppKit

struct SaveStrip: View {
    @ObservedObject var document: Document
    /// The keyboard should come here.
    let wantsKeyboard: Bool
    /// Room for the fields side by side.
    let isWide: Bool
    let window: () -> NSWindow?
    /// The keyboard came here, or went elsewhere.
    let onKeyboard: (Bool) -> Void
    let onSave: (_ name: String) -> Void
    let onClose: () -> Void

    /// Narrower than this, the fields go one above the other.
    static let wideWidth: CGFloat = 720

    private enum Field { case name, thinking, close, save }
    @FocusState private var field: Field?
    @State private var suggestedName = Date().formatted(date: .abbreviated, time: .shortened)
    @State private var nameError: String?

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                label("Version name")
                TextField("", text: name)
                    .accessibilityLabel("Version name")
                    .focused($field, equals: .name)
                    .onSubmit { isNameBlank ? askForName() : (field = .thinking) }
                if let nameError {
                    Text(nameError)
                        .font(.ui(.secondary))
                        .foregroundColor(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: isWide ? 220 : .infinity)

            VStack(alignment: .leading, spacing: 4) {
                label("What changed in your thinking (optional)")
                TextField("", text: thinking, axis: .vertical)
                    .lineLimit(1...4)
                    .accessibilityLabel("What changed in your thinking")
                    .focused($field, equals: .thinking)
                    .onSubmit(save)
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 4) {
                // Level with the fields beside them.
                if isWide { label(" ").accessibilityHidden(true) }
                HStack(spacing: 8) {
                    if !isWide { Spacer(minLength: 0) }
                    Button("Close", action: onClose)
                        .focused($field, equals: .close)
                        .help("Close (esc). What you typed is kept.")
                    Button("Save Version", action: save)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .focused($field, equals: .save)
                        .help("Save the text as it is now, under this name (⌘Return)")
                }
                .fixedSize(horizontal: isWide, vertical: true)
            }
        }
        .textFieldStyle(.roundedBorder)
        .font(.ui(.body))
        .padding(16)
        .background(Color.pane)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Save version")
        .onExitCommand(perform: onClose)
        .onAppear { if wantsKeyboard { field = .name } }
        .onChange(of: wantsKeyboard) { _, wanted in if wanted { field = .name } }
        .onChange(of: field) { old, new in
            if old == .name, new != nil, isNameBlank { nameError = Self.nameNeeded }
            placeCaret()
            onKeyboard(new != nil)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.ui(.secondary)).foregroundColor(.secondary).lineLimit(1)
    }

    // MARK: What is typed

    private var name: Binding<String> {
        Binding(get: { document.snapshotDraft.name ?? suggestedName },
                set: { new in
                    var draft = document.snapshotDraft
                    // The suggestion isn't kept: by next time it would be the wrong date.
                    draft.name = new == suggestedName ? nil : new
                    if !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { nameError = nil }
                    if draft != document.snapshotDraft { document.snapshotDraft = draft }
                })
    }

    private var thinking: Binding<String> {
        Binding(get: { document.snapshotDraft.thinking },
                set: { if $0 != document.snapshotDraft.thinking { document.snapshotDraft.thinking = $0 } })
    }

    private static let nameNeeded = "Give the version a name, such as “Second draft”."

    private var isNameBlank: Bool {
        name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func askForName() {
        nameError = Self.nameNeeded
        field = .name
    }

    private func save() {
        if isNameBlank { askForName() } else { onSave(name.wrappedValue) }
    }

    /// A field selects all of its text when the keyboard comes to it, so the next key would
    /// replace it. That suits a suggested name; what the writer typed is carried on from its end.
    private func placeCaret() {
        guard field == .thinking || (field == .name && document.snapshotDraft.name != nil) else { return }
        func place() {
            guard let editor = window()?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
            let length = editor.string.utf16Length
            if length > 0, editor.selectedRange().length == length {
                editor.setSelectedRange(NSRange(location: length, length: 0))
            }
        }
        place()
        DispatchQueue.main.async(execute: place)
    }
}

/// In the status line while the keyboard is in the strip.
struct SaveStatus {
    /// Whether there are changes since the last named snapshot, in words; nil if this will be
    /// the first.
    let statement: String?
    /// nil while they are being compared.
    let changes: ExplainedChanges?
    let onReview: () -> Void
}

struct SaveHints: View {
    let status: SaveStatus

    var body: some View {
        HStack(spacing: 16) {
            if let statement = status.statement {
                if let changes = status.changes {
                    if changes.total == 0 {
                        Text(statement).foregroundColor(.secondary)
                    } else {
                        Button(changes.title, action: status.onReview)
                            .buttonStyle(.link)
                            .help(changes.explained < changes.total
                                  ? "Open the first change without a reason, beside the text (:review)"
                                  : "Open the first change, beside the text (:review)")
                    }
                }
            } else {
                Text("Your first saved version").foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            KeyHint(key: "⌘return", label: "save")
            KeyHint(key: "esc", label: "close")
        }
        .lineLimit(1)
    }
}
