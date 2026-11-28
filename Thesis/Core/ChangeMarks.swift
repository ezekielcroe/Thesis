// ChangeMarks.swift — Thesis
// Marks in the left margin, in Normal mode, beside text that differs from the last named
// snapshot (like a Git gutter): what was added, changed or moved, and where something was
// cut. They come from the same sentence comparison as Review and the Trace view.

import Foundation

nonisolated struct ChangeMark: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// New text: a solid bar.
        case added
        /// Reworded or rewritten: a solid neutral bar.
        case changed
        /// The same text in a new place: an outlined bar.
        case moved
        /// Something was cut here: a small wedge.
        case cut
    }

    let kind: Kind
    /// Where it is in the current text (UTF-16). For a cut, a position (length 0).
    let range: NSRange
}

nonisolated enum ChangeMarks {

    /// The marks for `changes`, which compare the baseline with the current text.
    static func marks(for changes: [ProseChange]) -> [ChangeMark] {
        changes.map { change in
            let length = (change.after ?? "").utf16Length
            switch change.kind {
            case .added: return ChangeMark(kind: .added, range: NSRange(location: change.location, length: length))
            case .reworded, .rewritten:
                return ChangeMark(kind: .changed, range: NSRange(location: change.location, length: length))
            case .moved: return ChangeMark(kind: .moved, range: NSRange(location: change.location, length: length))
            case .cut: return ChangeMark(kind: .cut, range: NSRange(location: change.location, length: 0))
            }
        }
        .sorted { $0.range.location < $1.range.location }
    }

    /// Where `<` / `>` go: the start of the nearest change before or after `position`.
    static func jump(from position: Int, forward: Bool, in marks: [ChangeMark]) -> Int? {
        let starts = Array(Set(marks.map(\.range.location))).sorted()
        return forward ? starts.first(where: { $0 > position }) : starts.last(where: { $0 < position })
    }
}
