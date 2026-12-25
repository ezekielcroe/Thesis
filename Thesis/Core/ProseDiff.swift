// ProseDiff.swift — Thesis
// Works out what changed between two versions of a text, at the level writers think
// in: sentences added, cut, reworded, rewritten or moved.
//
// Nothing here is recorded while you type. Changes are derived by comparing two
// snapshots, so every way of editing (typing, pasting, commands) is covered equally.

import Foundation
import CryptoKit

nonisolated enum ChangeKind: String, Codable, CaseIterable {
    case added       // new sentence(s) with no counterpart in the old text
    case cut         // sentence(s) removed with no counterpart in the new text
    case reworded    // same sentence, wording adjusted (high word overlap)
    case rewritten   // same slot, substantially different sentence (low word overlap)
    case moved       // identical sentence(s) in a different place

    var displayName: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .added: return "plus.circle"
        case .cut: return "scissors"
        case .reworded: return "pencil"
        case .rewritten: return "arrow.triangle.2.circlepath"
        case .moved: return "arrow.up.arrow.down"
        }
    }
}

nonisolated struct WordDiffPart: Equatable {
    enum Kind: Equatable { case same, added, removed }
    let kind: Kind
    let text: String
}

nonisolated struct ProseChange: Equatable, Sendable {
    let kind: ChangeKind
    /// Text in the old version (nil for additions).
    let before: String?
    /// Text in the new version (nil for cuts).
    let after: String?
    /// UTF-16 offset in the new text where the change sits (for cuts: where the text used to be).
    let location: Int

    /// Stable identity derived from the change itself, so a reason ("why") attached to it
    /// can be found again whenever the same change is recomputed.
    var fingerprint: String { ProseDiff.fingerprint(kind: kind, before: before, after: after) }

    var wordDiff: [WordDiffPart] { ProseDiff.wordDiff(from: before ?? "", to: after ?? "") }

    /// Where its new wording is in the new text (for cuts: a position, length 0).
    var range: NSRange { NSRange(location: location, length: (after ?? "").utf16Length) }

    /// Text this change took out of the document — what becomes a darling.
    var lostText: String? { (kind == .cut || kind == .rewritten) ? before : nil }
}

nonisolated enum ProseDiff {
    /// Below this word overlap, two sentences in the same gap aren't considered related.
    static let pairingThreshold = 0.3
    /// At or above this overlap a related pair counts as reworded, below it as rewritten.
    static let rewordedThreshold = 0.6

    /// How sentences in the same gap are matched up.
    enum Pairing {
        /// By the words that carry the meaning. Two sentences that share only "the", "of"
        /// and "it" have nothing to do with each other.
        case contentWords
        /// By every word, as versions before December 2026 did. Kept to find the changes that
        /// reasons in older files were filed under (see `Reason.saved(filed:versions:)`).
        case everyWord
    }

    static func changes(from oldText: String, to newText: String,
                        pairing: Pairing = .contentWords) -> [ProseChange] {
        let oldUnits = TextUnits(oldText).sentences
        let newUnits = TextUnits(newText).sentences
        let oldKeys = oldUnits.map { normalize($0.text) }
        let newKeys = newUnits.map { normalize($0.text) }

        let oldPlaces = SentencePlaces(units: oldUnits, text: oldText)
        let newPlaces = SentencePlaces(units: newUnits, text: newText)

        // 1. Align unchanged sentences; what's between two aligned sentences is a gap.
        struct Gap { let old: [Int]; let new: [Int]; let location: Int }
        var gaps: [Gap] = []
        var nextOld = 0, nextNew = 0
        for (i, j) in alignedPairs(oldKeys, newKeys) + [(oldUnits.count, newUnits.count)] {
            let newIndices = Array(nextNew..<j)
            let location = newIndices.first.map { newUnits[$0].location }
                ?? (nextNew > 0 ? newUnits[nextNew - 1].end : 0)
            let gap = Gap(old: Array(nextOld..<i), new: newIndices, location: location)
            if !gap.old.isEmpty || !gap.new.isEmpty { gaps.append(gap) }
            nextOld = i + 1
            nextNew = j + 1
        }

        struct Item { var kind: ChangeKind; var old: [Int]; var new: [Int]; var location: Int; var rank: Int }
        var items: [Item] = []

        // 2. Moves: an identical sentence that left one gap and turned up in another.
        var unmatchedOld: [String: [Int]] = [:]
        for gap in gaps { for i in gap.old { unmatchedOld[oldKeys[i], default: []].append(i) } }
        var movedOld = Set<Int>(), movedNew = Set<Int>()
        for gap in gaps {
            for j in gap.new {
                guard var candidates = unmatchedOld[newKeys[j]], !candidates.isEmpty else { continue }
                let i = candidates.removeFirst()
                unmatchedOld[newKeys[j]] = candidates
                movedOld.insert(i)
                movedNew.insert(j)
                items.append(Item(kind: .moved, old: [i], new: [j], location: newUnits[j].location, rank: 1))
            }
        }

        // 3. Within each gap, pair related sentences by word overlap.
        for gap in gaps {
            let olds = gap.old.filter { !movedOld.contains($0) }
            let news = gap.new.filter { !movedNew.contains($0) }

            var candidates: [(i: Int, j: Int, score: Double)] = []
            let oldWords = olds.map { SentenceWords(oldUnits[$0].text) }
            let newWords = news.map { SentenceWords(newUnits[$0].text) }
            for (i, wordsBefore) in zip(olds, oldWords) {
                for (j, wordsAfter) in zip(news, newWords) {
                    let score = similarity(wordsBefore, wordsAfter, pairing: pairing)
                    if score >= pairingThreshold { candidates.append((i: i, j: j, score: score)) }
                }
            }
            candidates.sort { $0.score > $1.score }

            var pairedOld: [Int: Int] = [:], pairedNew = Set<Int>()
            for c in candidates where pairedOld[c.i] == nil && !pairedNew.contains(c.j) {
                pairedOld[c.i] = c.j
                pairedNew.insert(c.j)
                let kind: ChangeKind = c.score >= rewordedThreshold ? .reworded : .rewritten
                items.append(Item(kind: kind, old: [c.i], new: [c.j], location: newUnits[c.j].location, rank: 1))
            }

            let leftoverOld = olds.filter { pairedOld[$0] == nil }
            let leftoverNew = news.filter { !pairedNew.contains($0) }
            if pairedOld.isEmpty && leftoverOld.count == 1 && leftoverNew.count == 1,
               pairing == .everyWord || oldPlaces.place(leftoverOld[0]) == newPlaces.place(leftoverNew[0]) {
                // One sentence out, one in, at the same place in a paragraph: the writer
                // replaced it, whatever the words.
                items.append(Item(kind: .rewritten, old: leftoverOld, new: leftoverNew,
                                  location: newUnits[leftoverNew[0]].location, rank: 1))
            } else {
                for i in leftoverOld {
                    // Where it was: below what the sentence before it has become, and, if it
                    // opened a paragraph, below anything added to the paragraph before.
                    var above: [Int] = []
                    if pairing == .contentWords {
                        above += pairedOld.filter { $0.key < i }.max { $0.key < $1.key }.map { [$0.value] } ?? []
                        if oldPlaces.place(i).opens { above += gap.new.prefix { !newPlaces.place($0).opens }.suffix(1) }
                    }
                    items.append(Item(kind: .cut, old: [i], new: [],
                                      location: above.max().map { newUnits[$0].end } ?? gap.location, rank: 0))
                }
                for j in leftoverNew {
                    items.append(Item(kind: .added, old: [], new: [j], location: newUnits[j].location, rank: 1))
                }
            }
        }

        // 4. Order by position in the new text (cuts just before what replaced them).
        items.sort { a, b in
            if a.location != b.location { return a.location < b.location }
            if a.rank != b.rank { return a.rank < b.rank }
            return (a.old.first ?? -1, a.new.first ?? -1) < (b.old.first ?? -1, b.new.first ?? -1)
        }

        // 5. Merge runs, so "added a paragraph" is one change rather than five.
        func follows(_ a: [Int], _ b: [Int]) -> Bool {
            guard let last = a.last, let first = b.first else { return false }
            return first == last + 1
        }
        var merged: [Item] = []
        for item in items {
            if var last = merged.last, last.kind == item.kind {
                let joinable: Bool
                switch item.kind {
                case .added: joinable = follows(last.new, item.new)
                case .cut: joinable = follows(last.old, item.old) && last.location == item.location
                case .moved: joinable = follows(last.old, item.old) && follows(last.new, item.new)
                case .reworded, .rewritten: joinable = false
                }
                if joinable {
                    last.old += item.old
                    last.new += item.new
                    merged[merged.count - 1] = last
                    continue
                }
            }
            merged.append(item)
        }

        // 6. Build the changes, taking text spans verbatim (keeps original spacing).
        let oldNS = oldText as NSString, newNS = newText as NSString
        func span(_ indices: [Int], _ units: [TextUnit], _ ns: NSString) -> String? {
            guard let first = indices.first, let last = indices.last else { return nil }
            let start = units[first].location
            return ns.substring(with: NSRange(location: start, length: units[last].end - start))
        }
        return merged.map {
            ProseChange(kind: $0.kind,
                        before: span($0.old, oldUnits, oldNS),
                        after: span($0.new, newUnits, newNS),
                        location: $0.location)
        }
    }

    /// Whether `changes(from:to:)` would find anything, without working out what: quick enough
    /// to ask of every document in the library at every keystroke.
    static func hasChanges(from oldText: String, to newText: String) -> Bool {
        if oldText == newText { return false }
        // A sentence never crosses a paragraph, so the paragraphs that are the same at the
        // start have the same sentences. The next one usually settles it.
        let old = TextUnits(oldText), new = TextUnits(newText)
        let same = zip(old.paragraphs, new.paragraphs).prefix { $0.text == $1.text }.count
        let restOfOld = old.paragraphs.dropFirst(same), restOfNew = new.paragraphs.dropFirst(same)
        func sentences(_ paragraph: TextUnit) -> [String] { TextUnits(paragraph.text).sentences.map { normalize($0.text) } }
        guard let nextOld = restOfOld.first, let nextNew = restOfNew.first else {
            return (restOfOld + restOfNew).contains { !sentences($0).isEmpty }
        }
        if zip(sentences(nextOld), sentences(nextNew)).contains(where: !=) { return true }
        // Different spacing, or a paragraph split or joined there.
        return !old.sentences.elementsEqual(new.sentences) { normalize($0.text) == normalize($1.text) }
    }

    // MARK: - Building blocks

    /// Collapses whitespace so re-spacing a sentence isn't reported as a change.
    static func normalize(_ s: String) -> String {
        // Most sentences are already single-spaced with no padding: return them as they
        // are rather than splitting and re-joining (a large share of a diff's time).
        if isNormalized(s) { return s }
        return s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// No whitespace other than single spaces between non-space characters.
    private static func isNormalized(_ s: String) -> Bool {
        var previousWasSpace = true          // so a leading space fails
        for scalar in s.unicodeScalars {
            if scalar == " " {
                if previousWasSpace { return false }
                previousWasSpace = true
            } else if scalar.properties.isWhitespace || scalar == "\u{85}" || scalar == "\u{2028}" || scalar == "\u{2029}" {
                return false
            } else {
                previousWasSpace = false
            }
        }
        return !previousWasSpace || s.isEmpty  // a trailing space fails
    }

    /// Whether a sentence opens or closes its paragraph.
    private struct SentencePlaces {
        struct Place: Equatable { var opens: Bool; var closes: Bool }
        let units: [TextUnit]
        let ns: NSString

        init(units: [TextUnit], text: String) {
            self.units = units
            ns = text as NSString
        }

        func place(_ index: Int) -> Place {
            Place(opens: index == 0 || breaks(after: index - 1),
                  closes: index == units.count - 1 || breaks(after: index))
        }

        private func breaks(after index: Int) -> Bool {
            let start = units[index].end
            let between = NSRange(location: start, length: max(0, units[index + 1].location - start))
            return ns.rangeOfCharacter(from: .newlines, options: [], range: between).location != NSNotFound
        }
    }

    /// A sentence's words, split once however many sentences it is compared with.
    struct SentenceWords {
        let all: [String]
        /// Those that carry the meaning: all but "the", "of", "it" and their like.
        let content: [String]

        init(_ sentence: String) {
            all = ProseDiff.words(sentence)
            content = all.filter { !ProseStatistics.stopWords.contains($0) }
        }
    }

    static func similarity(_ a: String, _ b: String, pairing: Pairing = .contentWords) -> Double {
        similarity(SentenceWords(a), SentenceWords(b), pairing: pairing)
    }

    /// Word overlap in 0...1; 0 if the sentences are unrelated.
    ///
    /// They are related if enough of their content words match, in the same order. One shared
    /// word is weak evidence ("Cut this sentence", "A new sentence arrives"), so then the
    /// small words have to agree as well.
    static func similarity(_ a: SentenceWords, _ b: SentenceWords, pairing: Pairing) -> Double {
        guard pairing == .contentWords, !a.content.isEmpty, !b.content.isEmpty else {
            return overlap(a.all, b.all).score
        }
        let content = overlap(a.content, b.content)
        guard content.score >= pairingThreshold else { return 0 }
        let every = overlap(a.all, b.all)
        guard content.shared > 1 || every.score >= pairingThreshold else { return 0 }
        return max(content.score, every.score)
    }

    /// The longest common word sequence, and the share of both sentences it makes up (Dice).
    private static func overlap(_ a: [String], _ b: [String]) -> (shared: Int, score: Double) {
        if a.isEmpty && b.isEmpty { return (0, 1) }
        guard !a.isEmpty, !b.isEmpty else { return (0, 0) }
        let shared = lcs(a, b).count
        return (shared, 2 * Double(shared) / Double(a.count + b.count))
    }

    static func words(_ s: String) -> [String] {
        s.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    static func fingerprint(kind: ChangeKind, before: String?, after: String?) -> String {
        let key = [kind.rawValue, normalize(before ?? ""), normalize(after ?? "")].joined(separator: "\u{1F}")
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Word-by-word comparison of two sentences, for showing a rewording inline.
    static func wordDiff(from old: String, to new: String) -> [WordDiffPart] {
        let a = tokens(old), b = tokens(new)
        let aKeys = a.map { normalize($0) }, bKeys = b.map { normalize($0) }
        var parts: [WordDiffPart] = []
        func add(_ kind: WordDiffPart.Kind, _ text: String) {
            if let last = parts.last, last.kind == kind {
                parts[parts.count - 1] = WordDiffPart(kind: kind, text: last.text + text)
            } else {
                parts.append(WordDiffPart(kind: kind, text: text))
            }
        }
        var i = 0, j = 0
        for (pi, pj) in lcs(aKeys, bKeys) + [(a.count, b.count)] {
            while i < pi { add(.removed, a[i]); i += 1 }
            while j < pj { add(.added, b[j]); j += 1 }
            if pi < a.count && pj < b.count {
                add(.same, b[pj])
                i += 1
                j += 1
            }
        }
        return parts
    }

    /// Splits into words that carry their trailing whitespace: "The cat " → ["The ", "cat "].
    static func tokens(_ s: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inTrailingSpace = false
        for ch in s {
            if ch.isWhitespace {
                current.append(ch)
                inTrailingSpace = true
            } else {
                if inTrailingSpace {
                    result.append(current)
                    current = ""
                    inTrailingSpace = false
                }
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Index pairs of a longest common subsequence. Trims the common prefix and suffix
    /// first, since consecutive snapshots are usually almost identical.
    static func alignedPairs(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }

        let middleA = Array(a[prefix..<(a.count - suffix)])
        let middleB = Array(b[prefix..<(b.count - suffix)])
        var pairs: [(Int, Int)] = (0..<prefix).map { ($0, $0) }
        pairs += lcs(middleA, middleB).map { ($0.0 + prefix, $0.1 + prefix) }
        pairs += (0..<suffix).map { (a.count - suffix + $0, b.count - suffix + $0) }
        return pairs
    }

    static func lcs<T: Equatable>(_ a: [T], _ b: [T]) -> [(Int, Int)] {
        let m = a.count, n = b.count
        guard m > 0, n > 0 else { return [] }
        // dp[i][j] = LCS length of a[i...] and b[j...]
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0, j = 0
        while i < m && j < n {
            if a[i] == b[j] {
                pairs.append((i, j))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }
}
