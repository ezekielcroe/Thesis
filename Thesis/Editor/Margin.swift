// Margin.swift — Thesis
// The right margin: notes, and the reasons for open changes, beside the text they are about.
//
// - `Margin` knows what is in it, which change is open, and what editing an entry does. It
//   has no views.
// - `MarginPlacement` works out where entries go on a page.
// - MarginView.swift draws them, and MarginHost.swift puts them in the text view.

import Foundation
import Combine

/// One thing beside the text.
struct MarginEntry: Identifiable, Equatable {
    enum Kind: Equatable {
        case note(NoteCategory)
        /// Why a change was made.
        case reason(ProseChange)
    }

    /// What an open change shows besides its reason.
    struct Detail: Equatable {
        let oldWording: [WordDiffPart]
        /// Its place among the changes, from 1.
        let number: Int
        let total: Int
    }

    let id: UUID
    let kind: Kind
    /// What the writer wrote. An open change that hasn't been explained has none.
    let text: String
    /// The text it is about; length 0 (a position) for the reason for a cut.
    let range: NSRange
    /// Set while its change is open.
    var detail: Detail?

    var title: String {
        switch kind {
        case .note(let category): return category.displayName
        case .reason(let change):
            guard let detail else { return "\(change.kind.displayName), why" }
            return "\(change.kind.displayName), \(detail.number) of \(detail.total)"
        }
    }

    var icon: String {
        switch kind {
        case .note(let category): return category.icon
        case .reason(let change): return change.kind.icon
        }
    }

    var isReason: Bool {
        if case .reason = kind { return true }
        return false
    }

    /// Whether it is about any of `other`.
    func isAbout(_ other: NSRange) -> Bool { range.concerns(other) }
}

extension NSRange {
    /// Whether this is about any of `other`. A position is about the text either side of it.
    func concerns(_ other: NSRange) -> Bool {
        length > 0
            ? NSIntersectionRange(self, other).length > 0
            : location >= other.location && location <= NSMaxRange(other)
    }
}

final class Margin: ObservableObject {
    /// The entry being written.
    struct Edit: Equatable {
        let id: UUID
        /// Just begun: it goes if nothing is written.
        let isNew: Bool
        let isReason: Bool
        fileprivate let original: String
        fileprivate(set) var text: String
    }

    /// The change opened from the text, whose entry shows what it replaced.
    struct Opened: Equatable {
        /// Its entry, until it has a reason of its own to go by.
        fileprivate let id: UUID
        let change: ProseChange
        /// Its place among the changes.
        let index: Int
        let total: Int
        let oldWording: [WordDiffPart]
        /// Underlined on the page.
        let newWords: [NSRange]

        fileprivate init(id: UUID = UUID(), _ index: Int, of changes: [ProseChange]) {
            self.id = id
            self.index = index
            change = changes[index]
            total = changes.count
            oldWording = change.oldWording
            newWords = change.newWords
        }
    }

    @Published private(set) var edit: Edit?
    @Published private(set) var opened: Opened?

    private let document: Document
    /// A new note, kept out of the document until it says something.
    private var draft: (id: UUID, range: NSRange, words: String, category: NoteCategory)?
    /// Open reasons by the change they explain, as of the last comparison that matched the
    /// text. (Between an edit and the next comparison they stay as they were, so an entry
    /// doesn't blink out while you work.)
    private var explained: [(reasons: [UUID], change: ProseChange)] = []

    init(document: Document) {
        self.document = document
    }

    // MARK: What is in it

    /// In the order of the text. Resolved notes and notes whose text is gone are in the panel.
    /// - Parameter changes: the changes since the last named snapshot, or nil if the latest
    ///   comparison is behind the text.
    func entries(changes: [ProseChange]?) -> [MarginEntry] {
        let open = document.reasons.filter(\.isOpen)
        if let changes {
            explained = ReasonPlacement.place(open, on: changes).sorted { $0.key < $1.key }
                .map { ($0.value.map(\.id), changes[$0.key]) }
        }
        var entries = document.notes.filter { !$0.resolved && !$0.isDetached }.map {
            MarginEntry(id: $0.id, kind: .note($0.category), text: $0.text, range: $0.range)
        }
        if let draft, !entries.contains(where: { $0.id == draft.id }) {
            entries.append(MarginEntry(id: draft.id, kind: .note(draft.category), text: "", range: draft.range))
        }
        for (ids, change) in explained where change != opened?.change {
            let reasons = open.filter { ids.contains($0.id) }
            guard let first = reasons.first, let text = ReasonPlacement.joined(reasons) else { continue }
            entries.append(MarginEntry(id: first.id, kind: .reason(change), text: text,
                                       range: place(of: first, for: change)))
        }
        if let opened {
            let ids = reasons(for: opened)
            let reasons = open.filter { ids.contains($0.id) }
            entries.append(MarginEntry(
                id: reasons.first?.id ?? opened.id, kind: .reason(opened.change),
                text: ReasonPlacement.joined(reasons) ?? "", range: place(of: reasons.first, for: opened.change),
                detail: .init(oldWording: opened.oldWording, number: opened.index + 1, total: opened.total)))
        }
        return entries.enumerated()
            .sorted { ($0.element.range.location, $0.offset) < ($1.element.range.location, $1.offset) }
            .map(\.element)
    }

    /// A reason follows its sentence between comparisons, unless the sentence was deleted and
    /// typed again: then only the change knows where it is.
    private func place(of reason: Reason?, for change: ProseChange) -> NSRange {
        guard let range = reason?.range, range.length > 0 || change.kind == .cut else { return change.range }
        return range
    }

    // MARK: The open change

    /// Shows what a change replaced, beside it, with its reason or room for one.
    func open(_ index: Int, of changes: [ProseChange]) {
        finish()
        opened = Opened(index, of: changes)
    }

    func closeChange() {
        guard opened != nil else { return }
        if edit?.isReason == true { finish() }
        opened = nil
    }

    /// The text has been compared again: the open change may have moved, been edited, or gone.
    func compared(with changes: [ProseChange]) {
        guard let opened else { return }
        // Found again the way its reason would be.
        let index = changes.firstIndex(of: opened.change)
            ?? ReasonPlacement.place([Reason(text: "", for: opened.change)], on: changes).keys.first
        guard let index else { closeChange(); return }
        let now = Opened(id: opened.id, index, of: changes)
        if now != opened { self.opened = now }
    }

    // MARK: Writing in it

    /// Starts a note on `words`, at `range`.
    func beginNote(on range: NSRange, words: String) {
        finish()
        let id = UUID()
        draft = (id, range, words, .note)
        edit = Edit(id: id, isNew: true, isReason: false, original: "", text: "")
    }

    func begin(_ entry: MarginEntry) {
        guard edit?.id != entry.id else { return }
        finish()
        edit = Edit(id: entry.id, isNew: entry.text.isEmpty, isReason: entry.isReason,
                    original: entry.text, text: entry.text)
    }

    /// Kept as it is typed, so nothing is lost if the app quits. A blank isn't kept: see `finish`.
    func write(_ text: String) {
        guard edit != nil else { return }
        edit?.text = text
        if !Self.isBlank(text) { store(text) }
    }

    /// The writer is done. A new note or reason left blank goes; anything else left blank says
    /// what it said before, since deleting has a button of its own.
    func finish() {
        guard let done = edit else { return }
        let text = done.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            store(text)
        } else if done.isNew {
            document.deleteNote(done.id)
            document.removeReasons([done.id])
        } else {
            store(done.original)
        }
        draft = nil
        edit = nil
    }

    func setCategory(_ category: NoteCategory) {
        guard let edit else { return }
        if draft?.id == edit.id { draft?.category = category }
        document.setCategory(edit.id, category)
        objectWillChange.send()
    }

    func resolve() {
        guard let id = edit?.id else { return }
        finish()
        document.setResolved(id, true)
    }

    func delete() {
        guard let id = edit?.id else { return }
        draft = nil
        edit = nil
        document.deleteNote(id)
        document.removeReasons(reasons(with: id))
    }

    private func store(_ text: String) {
        guard let edit else { return }
        if edit.isReason {
            let ids = reasons(with: edit.id)
            if ids.isEmpty, let opened {
                document.addReason(text, for: opened.change, id: edit.id)
            } else {
                document.rewriteReasons(ids, as: text)
            }
        } else if document.notes.contains(where: { $0.id == edit.id }) {
            document.updateNote(edit.id, text: text)
        } else if let draft {
            document.addNote(text, category: draft.category, range: draft.range, id: draft.id)
        }
    }

    /// Every reason shown in the entry `id`.
    private func reasons(with id: UUID) -> [UUID] {
        explained.first { $0.reasons.contains(id) }?.reasons
            // Written since they were last placed.
            ?? document.reasons.filter { $0.id == id }.map(\.id)
    }

    private func reasons(for opened: Opened) -> [UUID] {
        explained.first { $0.change == opened.change }?.reasons ?? reasons(with: opened.id)
    }

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }
}

// MARK: - Placement

/// Where entries go on a page: beside the text where the margin is wide enough. On a narrower
/// page each is a mark at the text's edge, and the open one sits under its paragraph.
struct MarginPlacement: Equatable {
    /// The left edge of the entries, or of the marks.
    let x: CGFloat
    /// An entry's width, its padding included; nil where there is only room for marks.
    let entryWidth: CGFloat?
    /// The entry opened under its paragraph, on a page with marks.
    let openX: CGFloat
    let openWidth: CGFloat

    /// Inside an entry, all round.
    static let padding: CGFloat = 8
    static let gap: CGFloat = 8
    static let mark: CGFloat = 28
    static let narrowest: CGFloat = 148
    static let widest: CGFloat = 256

    /// - Parameter side: the page's margin either side of the text.
    init(pageWidth: CGFloat, side: CGFloat) {
        let edge = pageWidth - side
        let room = side - 24
        if room >= Self.narrowest {
            x = edge + 16
            entryWidth = min(room, Self.widest)
        } else {
            x = edge + 8
            entryWidth = nil
        }
        openWidth = min(320, pageWidth - 2 * side)
        openX = edge - openWidth
    }

    /// The top of each entry: level with its text, or just under the entry before it.
    /// - Parameter open: the open entry, which stays level with its text while those above it
    ///   move up to make room, as far as the top of the page.
    static func tops(anchors: [CGFloat], heights: [CGFloat], open: Int? = nil, gap: CGFloat = gap) -> [CGFloat] {
        func stack(from floor: CGFloat, _ anchors: [CGFloat]) -> [CGFloat] {
            var floor = floor
            return zip(anchors, heights).map { anchor, height in
                let top = max(anchor, floor)
                floor = top + height + gap
                return top
            }
        }
        var anchors = anchors
        if let open, anchors.indices.contains(open) {
            for index in (0..<open).reversed() {
                anchors[index] = min(anchors[index], anchors[index + 1] - gap - heights[index])
            }
            return stack(from: 0, anchors)
        }
        return stack(from: -.infinity, anchors)
    }
}
