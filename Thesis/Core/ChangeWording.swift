// ChangeWording.swift — Thesis
// What a change says beside the text: the wording it replaced, short enough for a margin,
// and where its new words are on the page.

import Foundation

nonisolated extension ProseChange {
    /// Unchanged words kept either side of a rewording. Longer stretches are cut to "…".
    static let wordingContext = 3

    /// What the text used to say here, for showing beside what it says now. Empty if nothing
    /// was taken out: the new words are marked on the page.
    var oldWording: [WordDiffPart] {
        switch kind {
        case .added, .moved:
            return []
        case .cut, .rewritten:
            return before.map { [WordDiffPart(kind: .removed, text: $0)] } ?? []
        case .reworded:
            var old: [WordDiffPart] = []
            for part in wordDiff where part.kind != .added {
                if let last = old.last, last.kind == part.kind {
                    old[old.count - 1] = WordDiffPart(kind: part.kind, text: last.text + part.text)
                } else {
                    old.append(part)
                }
            }
            guard old.contains(where: { $0.kind == .removed }) else { return [] }
            return old.enumerated().map { index, part in
                guard part.kind == .same else { return part }
                return WordDiffPart(kind: .same, text: Self.shortened(part.text, afterCut: index > 0,
                                                                      beforeCut: index < old.count - 1))
            }
        }
    }

    /// Where the words that are new here are, in the new text. Text that moved is all new to
    /// its place; a cut has none.
    var newWords: [NSRange] {
        switch kind {
        case .cut: return []
        case .added, .rewritten, .moved: return [range]
        case .reworded:
            // Same and new words together spell out the sentence as it is now.
            var position = location
            var result: [NSRange] = []
            for part in wordDiff where part.kind != .removed {
                if part.kind == .added {
                    let words = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    result.append(NSRange(location: position, length: words.utf16Length))
                }
                position += part.text.utf16Length
            }
            return result
        }
    }

    /// The words of an unchanged stretch nearest what was taken out either side of it.
    private static func shortened(_ text: String, afterCut: Bool, beforeCut: Bool) -> String {
        let words = ProseDiff.tokens(text)
        let head = afterCut ? wordingContext : 0, tail = beforeCut ? wordingContext : 0
        // "…" in place of a word or two saves nothing.
        guard words.count > head + tail + 2 else { return text }
        let start = words.prefix(head).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let end = words.suffix(tail).joined()
        return [start, "…", end].filter { !$0.isEmpty }.joined(separator: " ")
    }
}
