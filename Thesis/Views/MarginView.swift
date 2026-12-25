// MarginView.swift — Thesis
// The right margin as drawn: an entry beside each note and reason, or a mark on a narrow
// page (see MarginPlacement). An entry is written in place: the text stays in the same box.

import SwiftUI

struct MarginView: View {
    /// An entry and where its text is on the page.
    struct Item: Identifiable, Equatable {
        let entry: MarginEntry
        /// The top of the line its text starts on, and the bottom of the paragraph it is in.
        let top: CGFloat
        let paragraphBottom: CGFloat
        /// Its text is in the tinted sentence.
        let isCurrent: Bool
        var id: UUID { entry.id }
    }

    /// What is on screen: an entry's mark and the entry itself are separate on a narrow page.
    enum Piece: Hashable { case entry(UUID), mark(UUID) }

    var items: [Item] = []
    var placement = MarginPlacement(pageWidth: 0, side: 0)
    var editing: UUID?
    /// The entry being written, or else the open change's: on a narrow page, the one that isn't
    /// only a mark.
    var openEntry: UUID?
    var isShown = false
    let engine: EditorEngine
    /// Where each piece is, for the text view to know which clicks are the margin's.
    let onMove: (Piece, CGRect?) -> Void

    static let space = "margin"

    var body: some View {
        MarginColumn {
            ForEach(items) { item in
                if let width = placement.entryWidth {
                    entry(item, width: width)
                        .marginPosition(x: placement.x, y: item.top - MarginPlacement.padding, stacks: true,
                                        isOpen: item.id == openEntry)
                } else {
                    MarginMark(entry: item.entry, isCurrent: item.isCurrent) { engine.openMarginEntry(item.entry) }
                        .modifier(Tracked(piece: .mark(item.id), onMove: onMove))
                        .marginPosition(x: placement.x, y: item.top - 4, stacks: true)
                }
            }
            if placement.entryWidth == nil, let open = items.first(where: { $0.id == openEntry }) {
                entry(open, width: placement.openWidth)
                    .id(open.id)        // the next one opened is another entry, not this one changed
                    .background {
                        RoundedRectangle(cornerRadius: 6).fill(Color.page)
                            .shadow(color: .black.opacity(0.16), radius: 8, y: 2)
                    }
                    .marginPosition(x: placement.openX, y: open.paragraphBottom + 4, stacks: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        // Only the fade: entries take their places at once.
        .animation(.easeOut(duration: Theme.Motion.fade)) { $0.opacity(isShown ? 1 : 0) }
        .accessibilityHidden(!isShown)
    }

    private func entry(_ item: Item, width: CGFloat) -> some View {
        MarginEntryView(entry: item.entry, isCurrent: item.isCurrent, isEditing: item.id == editing, engine: engine)
            .frame(width: width)
            .modifier(Tracked(piece: .entry(item.id), onMove: onMove))
    }
}

// MARK: - An entry

private struct MarginEntryView: View {
    let entry: MarginEntry
    let isCurrent: Bool
    let isEditing: Bool
    let engine: EditorEngine

    @State private var isHovering = false

    var body: some View {
        Group {
            if isEditing { MarginEntryEditor(entry: entry, engine: engine) } else { reader }
        }
        .font(.ui(.secondary))
        .background {
            RoundedRectangle(cornerRadius: 6).fill(background)
        }
        .overlay {
            if isEditing {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
            }
        }
    }

    private var background: Color {
        if isEditing { return .page }
        if isCurrent { return Color(nsColor: Theme.unit) }
        return isHovering ? .pane : .clear
    }

    private var reader: some View {
        Button { engine.openMarginEntry(entry) } label: {
            VStack(alignment: .leading, spacing: 4) {
                MarginTitle(entry: entry)
                if let detail = entry.detail { MarginChangeDetail(detail: detail) }
                if entry.text.isEmpty {
                    Text("Add a Reason").foregroundColor(.accentColor)
                } else {
                    Text(entry.text)
                        .lineLimit(entry.detail == nil ? 8 : nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(MarginPlacement.padding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(entry.text.isEmpty ? "Say why (Return)" : "Edit (Return, with the cursor on its sentence)")
        .accessibilityLabel(entry.spoken)
        .accessibilityHint(entry.text.isEmpty ? "Says why, here" : "Edits it here")
    }
}

private extension MarginEntry {
    /// All of it, for VoiceOver and tooltips.
    var spoken: String {
        guard let detail else { return "\(title): \(text)" }
        var parts = [title]
        if !detail.oldWording.isEmpty { parts.append("It said: " + detail.oldWording.map(\.text).joined()) }
        parts.append(text.isEmpty ? "No reason yet" : "Why: " + text)
        return parts.joined(separator: "\n")
    }
}

/// What the text used to say, over the reason it was changed. The new words are underlined on
/// the page.
private struct MarginChangeDetail: View {
    let detail: MarginEntry.Detail

    var body: some View {
        if !detail.oldWording.isEmpty {
            Text(diff: detail.oldWording)
                .font(.prose(Theme.TextSize.body.rawValue))
                .lineSpacing(2)
                .lineLimit(12)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("It said: " + detail.oldWording.map(\.text).joined())
        }
        Text("Why")
            .font(.ui(.meta, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.top, 4)
            .accessibilityHidden(true)
    }
}

/// The kind of entry, over its text.
private struct MarginTitle: View {
    let entry: MarginEntry

    var body: some View {
        Label(entry.title, systemImage: entry.icon)
            .font(.ui(.meta, weight: .semibold))
            .foregroundColor(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.title)
    }
}

/// An entry being written, in the box it is read in.
private struct MarginEntryEditor: View {
    let entry: MarginEntry
    let engine: EditorEngine
    @State private var text: String

    init(entry: MarginEntry, engine: EditorEngine) {
        self.entry = entry
        self.engine = engine
        _text = State(initialValue: entry.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if case .note(let category) = entry.kind {
                kindMenu(category)
            } else {
                MarginTitle(entry: entry)
            }
            if let detail = entry.detail { MarginChangeDetail(detail: detail) }
            MarginField(text: $text, label: entry.isReason ? "Why" : entry.title,
                        onWrite: { engine.margin.write($0) },
                        onFinish: { engine.leaveMargin() },
                        onStep: { engine.stepMargin(forward: $0) },
                        onDigit: setKind,
                        // Clicking elsewhere keeps what was typed.
                        onLeave: { if engine.margin.edit?.id == entry.id { engine.margin.finish() } })
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MarginPlacement.padding)
    }

    @ViewBuilder private var actions: some View {
        let isBlank = text.allSatisfy(\.isWhitespace)
        HStack(spacing: 12) {
            if case .note = entry.kind {
                Button("Resolve") { engine.resolveMarginNote() }
                    .keyboardShortcut("r", modifiers: .command)
                    .help("Resolve this note (⌘R)")
                    .disabled(isBlank)
            }
            Button("Delete…", action: delete)
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
                .help("Delete (⇧⌘⌫)")
                .disabled(isBlank)
        }
        .buttonStyle(.link)
        .padding(.top, 4)
    }

    /// The title of a note being written, which is also where its kind is changed.
    private func kindMenu(_ category: NoteCategory) -> some View {
        Menu {
            Picker("Kind", selection: Binding(get: { category }, set: { engine.margin.setCategory($0) })) {
                ForEach(NoteCategory.allCases) { Label($0.displayName, systemImage: $0.icon).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                MarginTitle(entry: entry)
                Image(systemName: "chevron.down").font(.ui(.meta, weight: .semibold)).foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Kind: \(category.displayName)")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .help("Note, question or to do (⌘1, ⌘2, ⌘3)")
    }

    /// ⌘1 to ⌘3. A menu's items only answer to shortcuts while it is open, so the field does.
    private func setKind(_ digit: Int) -> Bool {
        guard case .note = entry.kind, NoteCategory.allCases.indices.contains(digit - 1) else { return false }
        engine.margin.setCategory(NoteCategory.allCases[digit - 1])
        return true
    }

    private func delete() {
        let excerpt = text.count > 80 ? String(text.prefix(80)) + "…" : text
        let noun = entry.isReason ? "reason" : "note"
        if Confirmation.destructive("Delete this \(noun)?", message: "“\(excerpt)” will be deleted. This can't be undone.",
                                    confirm: "Delete \(noun.capitalized)") {
            engine.deleteMarginEntry()
        }
    }
}

// MARK: - A mark

private struct MarginMark: View {
    let entry: MarginEntry
    let isCurrent: Bool
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            Image(systemName: entry.icon)
                .font(.ui(.body))
                .foregroundColor(.secondary)
                .frame(width: MarginPlacement.mark, height: MarginPlacement.mark)
                .background {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isCurrent ? Color(nsColor: Theme.unit) : isHovering ? .pane : .clear)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("\(entry.spoken)\n(Return, with the cursor on its sentence)")
        .accessibilityLabel(entry.spoken)
        .accessibilityHint("Opens it for editing")
    }
}

// MARK: - Layout

private nonisolated struct MarginPosition: LayoutValueKey {
    static let defaultValue: (x: CGFloat, y: CGFloat, stacks: Bool, isOpen: Bool) = (0, 0, false, false)
}

private extension View {
    func marginPosition(x: CGFloat, y: CGFloat, stacks: Bool, isOpen: Bool = false) -> some View {
        layoutValue(key: MarginPosition.self, value: (x, y, stacks, isOpen))
    }
}

/// Puts each piece level with its text. Pieces that stack give way to each other when they
/// would overlap, and to the open one; one opened under a paragraph lies over whatever is
/// there.
private struct MarginColumn: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let stacked = subviews.filter { $0[MarginPosition.self].stacks }
        let tops = MarginPlacement.tops(anchors: stacked.map { $0[MarginPosition.self].y },
                                        heights: stacked.map { $0.sizeThatFits(.unspecified).height },
                                        open: stacked.firstIndex { $0[MarginPosition.self].isOpen })
        for (piece, top) in zip(stacked, tops) {
            piece.place(at: CGPoint(x: bounds.minX + piece[MarginPosition.self].x, y: bounds.minY + top),
                        proposal: .unspecified)
        }
        for piece in subviews where !piece[MarginPosition.self].stacks {
            let position = piece[MarginPosition.self]
            piece.place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }
}

/// Reports where a piece is.
private struct Tracked: ViewModifier {
    let piece: MarginView.Piece
    let onMove: (MarginView.Piece, CGRect?) -> Void

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(MarginView.space)) } action: { onMove(piece, $0) }
            .onDisappear { onMove(piece, nil) }
    }
}
