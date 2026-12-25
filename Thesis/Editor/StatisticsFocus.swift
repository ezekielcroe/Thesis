// StatisticsFocus.swift — Thesis
// What Statistics is about: the whole document, the paragraph at the cursor, or the passage last
// selected in Visual mode. It follows the cursor, so the pane can stay open while the writer
// works. An object of its own, so moving the cursor redraws only the pane.

import Foundation
import Combine

@MainActor
final class StatisticsFocus: ObservableObject {
    enum Scope: CaseIterable, Identifiable {
        case document, paragraph, passage

        var id: Self { self }

        var title: String {
            switch self {
            case .document: return "Document"
            case .paragraph: return "Paragraph"
            case .passage: return "Selection"
            }
        }

        /// How the tables that are copied or saved name it.
        var tableLabel: String {
            switch self {
            case .document: return "Whole document"
            case .paragraph: return "One paragraph"
            case .passage: return "Selected passage"
            }
        }
    }

    @Published var scope: Scope = .document
    /// The paragraph at the cursor.
    @Published private(set) var paragraph: NSRange?
    /// The sentence at the cursor: the results it is in are marked.
    @Published private(set) var sentence: NSRange?
    /// The passage last selected in Visual mode. It stays on its words while the text is edited,
    /// so working through its sentences doesn't lose it.
    @Published private(set) var passage: NSRange?

    /// The part of the text in scope; nil for all of it, or if there is none.
    var range: NSRange? {
        switch scope {
        case .document: return nil
        case .paragraph: return paragraph
        case .passage: return passage
        }
    }

    func cursorMoved(sentence: NSRange?, paragraph: NSRange?) {
        if sentence != self.sentence { self.sentence = sentence }
        if paragraph != self.paragraph { self.paragraph = paragraph }
    }

    func selected(_ range: NSRange?) {
        guard let range, range.length > 0, range != passage else { return }
        passage = range
    }

    /// Called for every edit to the text, in the coordinates before the edit.
    func textEdited(location: Int, removed: Int, inserted: Int) {
        guard let old = passage else { return }
        let moved = NoteAnchor.adjust(old, editLocation: location, removed: removed, inserted: inserted)
        if moved != old { passage = moved.length > 0 ? moved : nil }
    }
}
