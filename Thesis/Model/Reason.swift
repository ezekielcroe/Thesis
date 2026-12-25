// Reason.swift — Thesis
// Why a change was made, in the writer's words, and how it is found again.
//
// Changes are worked out afresh each time (ProseDiff), so a reason needs something
// steadier to hold on to:
// - While its change is open (made since the last named snapshot), a reason follows its
//   sentence through every edit, as a note does, and remembers the old wording, which is
//   all a cut leaves behind.
// - Saving a named snapshot settles its changes, so each reason stays where it is in that
//   snapshot's text. It is still matched to its change by place and wording, never by an
//   exact key, so a better comparison can't lose it. If its change was undone before the
//   snapshot was saved, it is kept with the snapshot by itself.

import Foundation

nonisolated struct Reason: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var text: String
    /// The old wording of what changed; nil for added text.
    private(set) var before: String?
    /// The new wording when the reason was given; nil for a cut.
    private(set) var after: String?
    /// The new wording as it reads now, kept up to date as it is edited; empty for a cut.
    private(set) var words: String
    /// Where the new wording is (UTF-16), in the current text or, once saved, in the
    /// snapshot's; length 0 if it isn't there.
    private var location: Int
    private var length: Int
    /// The named snapshot it was saved with; nil while it is open.
    var savedWith: UUID?
    var isOpen: Bool { savedWith == nil }

    var range: NSRange {
        get { NSRange(location: location, length: length) }
        set { location = newValue.location; length = newValue.length }
    }

    /// The text to show beside a reason whose change is gone.
    var quote: String { after ?? before ?? words }

    init(text: String, for change: ProseChange, savedWith snapshot: UUID? = nil, id: UUID = UUID()) {
        self.id = id
        self.text = text
        savedWith = snapshot
        words = ""
        location = 0
        length = 0
        attach(to: change)
    }

    /// Holds on to `change` as it stands now.
    mutating func attach(to change: ProseChange) {
        before = change.before
        after = change.after
        words = change.after ?? ""
        range = change.range
    }

    /// Keeps the reason on its sentence through an edit (see `NoteAnchor.follow`).
    mutating func follow(editLocation: Int, removed: Int, inserted: Int, in newText: NSString) {
        range = NoteAnchor.follow(range, words: words, editLocation: editLocation,
                                  removed: removed, inserted: inserted, in: newText)
        guard length > 0 else { return }
        guard location + length <= newText.length else { length = 0; return }   // never read past the end
        // Remember the sentence as it reads now, so it is recognised if it is cut and put
        // elsewhere. A scrap of it isn't remembered: backspacing it away would otherwise
        // leave one letter, which would be found again in the wrong place.
        let current = newText.substring(with: range)
        guard current != words else { return }
        if ProseDiff.words(current).count >= Self.recognisableWords
            || ProseDiff.words(words).count < Self.recognisableWords { words = current }
    }

    /// Fewer words than this are too common to recognise a passage by.
    static let recognisableWords = 3

    // MARK: Codable

    private enum CodingKeys: String, CodingKey {
        case id, text, before, after, words, location, length, savedWith
    }

    /// Written for a few builds in December 2026.
    private enum OlderKeys: String, CodingKey { case leftoverIn }

    /// Lenient, like the rest of the library: a missing field never stops a file opening.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        before = try c.decodeIfPresent(String.self, forKey: .before)
        after = try c.decodeIfPresent(String.self, forKey: .after)
        words = try c.decodeIfPresent(String.self, forKey: .words) ?? ""
        location = max(0, try c.decodeIfPresent(Int.self, forKey: .location) ?? 0)
        length = max(0, try c.decodeIfPresent(Int.self, forKey: .length) ?? 0)
        savedWith = try c.decodeIfPresent(UUID.self, forKey: .savedWith)
            ?? decoder.container(keyedBy: OlderKeys.self).decodeIfPresent(UUID.self, forKey: .leftoverIn)
    }

    // MARK: Older files

    /// Files used to hold saved reasons as `filed`: text by the fingerprint of its change, and
    /// a fingerprint depends on how sentences were paired. This finds those changes again, by
    /// the pairing of the time, and gives each reason its wording and snapshot.
    /// - Parameter versions: the named snapshots, oldest first.
    static func saved(filed: [String: String], versions: [(id: UUID, content: String)]) -> [Reason] {
        guard !filed.isEmpty else { return [] }
        var result: [Reason] = []
        var previous = ""
        for version in versions {
            for change in ProseDiff.changes(from: previous, to: version.content, pairing: .everyWord) {
                if let text = filed[change.fingerprint] {
                    result.append(Reason(text: text, for: change, savedWith: version.id))
                }
            }
            previous = version.content
        }
        return result
    }
}

/// Which change each reason explains.
nonisolated enum ReasonPlacement {

    /// The reasons for each change, by its index in `changes`. A reason goes to one change
    /// at most; two changes that have become one have both their reasons.
    static func place(_ reasons: [Reason], on changes: [ProseChange]) -> [Int: [Reason]] {
        guard !reasons.isEmpty else { return [:] }
        let olds = changes.map { $0.before.map(ProseDiff.normalize) }
        var placed: [Int: [Reason]] = [:]
        for reason in reasons {
            let before = reason.before.map(ProseDiff.normalize)
            var best: (index: Int, fit: Double)?
            for (index, change) in changes.enumerated() {
                let fit = self.fit(reason, before: before, with: change, old: olds[index])
                if fit > (best?.fit ?? 0) { best = (index, fit) }
            }
            if let best { placed[best.index, default: []].append(reason) }
        }
        return placed
    }

    /// How well a reason fits a change; 0 if it isn't about it. The sentence it is on comes
    /// first, then the old wording, then (for an added sentence deleted and typed again)
    /// likeness, by the same measure that pairs sentences in a comparison.
    private static func fit(_ reason: Reason, before: String?, with change: ProseChange, old: String?) -> Double {
        let overlap = NSIntersectionRange(reason.range, change.range).length
        let sameOld = before != nil && before == old
        if overlap > 0 { return sameOld ? 5 : 3 + Double(overlap) / Double(reason.range.length) }
        if sameOld { return 2 }
        if let before, let old, isPart(before, old) { return 1 }
        if before == nil, reason.range.length == 0, let after = change.after, old == nil {
            let likeness = ProseDiff.similarity(reason.words, after)
            if likeness >= ProseDiff.pairingThreshold { return likeness }
        }
        return 0
    }

    /// Whether one normalized passage holds the other: a cut that has since grown to take in
    /// its neighbour, or a darling that was part of a longer cut.
    static func isPart(_ a: String, _ b: String) -> Bool {
        let (short, long) = a.utf8.count <= b.utf8.count ? (a, b) : (b, a)
        return long.contains(short) && ProseDiff.words(short).count >= Reason.recognisableWords
    }

    /// Several reasons for one change, as one line of text.
    static func joined(_ reasons: [Reason]) -> String? {
        guard var result = reasons.first?.text else { return nil }
        for reason in reasons.dropFirst() {
            let ended = result.last.map { ".!?…".contains($0) } ?? false
            result += (ended ? " " : "; ") + reason.text
        }
        return result
    }
}
