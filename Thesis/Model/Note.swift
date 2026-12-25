// Note.swift — Thesis
// Notes attached to a span of text. The span is kept up to date on every edit
// (typing, commands, undo), so notes stay attached to the words they describe.

import Foundation

enum NoteCategory: String, Codable, CaseIterable, Identifiable {
    case note, question, todo

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .note: return "Note"
        case .question: return "Question"
        case .todo: return "To do"
        }
    }

    var icon: String {
        switch self {
        case .note: return "note.text"
        case .question: return "questionmark.circle"
        case .todo: return "checkmark.circle"
        }
    }

    /// An unknown category reads as a plain note rather than failing the whole library.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = NoteCategory(rawValue: raw) ?? .note
    }
}

struct Note: Identifiable, Codable, Equatable {
    let id: UUID
    var text: String
    var category: NoteCategory
    var resolved: Bool
    /// Current UTF-16 span of the annotated text.
    var location: Int
    var length: Int
    /// The annotated text when the note was made (shown if that text is later deleted).
    let anchorText: String
    let createdAt: Date
    var updatedAt: Date
    var range: NSRange {
        get { NSRange(location: location, length: length) }
        set { location = newValue.location; length = newValue.length }
    }

    /// The annotated text has been deleted; the note is kept but no longer points anywhere.
    var isDetached: Bool { length == 0 }

    init(text: String, category: NoteCategory, range: NSRange, anchorText: String, id: UUID = UUID()) {
        self.id = id
        self.text = text
        self.category = category
        self.resolved = false
        self.location = range.location
        self.length = range.length
        self.anchorText = anchorText
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, category, resolved, location, length, anchorText, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        category = try c.decodeIfPresent(NoteCategory.self, forKey: .category) ?? .note
        resolved = try c.decodeIfPresent(Bool.self, forKey: .resolved) ?? false
        anchorText = try c.decodeIfPresent(String.self, forKey: .anchorText) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        location = try c.decodeIfPresent(Int.self, forKey: .location) ?? 0
        length = try c.decodeIfPresent(Int.self, forKey: .length) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        try c.encode(category, forKey: .category)
        try c.encode(resolved, forKey: .resolved)
        try c.encode(location, forKey: .location)
        try c.encode(length, forKey: .length)
        try c.encode(anchorText, forKey: .anchorText)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

nonisolated enum NoteAnchor {
    /// Where a span ends up after the text in `editLocation ..< editLocation + removed`
    /// is replaced by `inserted` characters.
    /// - Edits entirely before the span shift it; edits entirely after leave it alone.
    /// - Typing exactly at the span's start or end does not join the span.
    /// - Typing inside the span grows it; deleting all of it leaves length 0 (detached).
    /// - A detached span only moves: text put over its place isn't the text it was on.
    static func adjust(_ range: NSRange, editLocation: Int, removed: Int, inserted: Int) -> NSRange {
        let editEnd = editLocation + removed
        let delta = inserted - removed
        func mapStart(_ p: Int) -> Int {
            if p < editLocation { return p }
            if p >= editEnd { return p + delta }
            return editLocation
        }
        func mapEnd(_ p: Int) -> Int {
            if p <= editLocation { return p }
            if p >= editEnd { return p + delta }
            return editLocation + inserted
        }
        let start = mapStart(range.location)
        let end = mapEnd(NSMaxRange(range))
        return NSRange(location: max(0, start), length: range.length == 0 ? 0 : max(0, end - start))
    }

    /// `adjust`, and then a second look for a span whose `words` were deleted:
    /// - when the whole text is replaced (restoring a snapshot), the nearest place they are;
    /// - when an edit brings them back (undo, put), where it put them.
    static func follow(_ range: NSRange, words: String, editLocation: Int, removed: Int, inserted: Int,
                       in newText: NSString) -> NSRange {
        let oldLength = newText.length - inserted + removed
        if editLocation == 0 && removed == oldLength && removed > 0 {
            return find(words, in: newText, near: range.location)
                ?? NSRange(location: min(range.location, newText.length), length: 0)
        }
        let moved = adjust(range, editLocation: editLocation, removed: removed, inserted: inserted)
        guard moved.length == 0, inserted > 0, !words.isEmpty else { return moved }
        let window = words.utf16Length
        let start = max(0, editLocation - window)
        let end = min(newText.length, editLocation + inserted + window)
        let found = newText.range(of: words, options: [], range: NSRange(location: start, length: end - start))
        return found.location == NSNotFound ? moved : found
    }

    /// The occurrence of `anchor` closest to `position`.
    static func find(_ anchor: String, in text: NSString, near position: Int) -> NSRange? {
        guard !anchor.isEmpty, text.length > 0 else { return nil }
        var best: NSRange?
        var searchStart = 0
        while searchStart < text.length {
            let found = text.range(of: anchor, options: [],
                                   range: NSRange(location: searchStart, length: text.length - searchStart))
            if found.location == NSNotFound { break }
            if let current = best, abs(current.location - position) <= abs(found.location - position) {
                // keep current
            } else {
                best = found
            }
            searchStart = found.location + max(found.length, 1)
        }
        return best
    }
}
