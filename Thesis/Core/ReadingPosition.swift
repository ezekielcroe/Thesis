// ReadingPosition.swift — Thesis
// Where the writer is reading, in a form each view of the page can find again: the first
// words of the paragraph at the top of the window. Draft, Changes and Preview set the same
// text differently (cut words shown again, Markdown rendered), so a character offset in
// one means nothing in another; the words are the same in all three.

import Foundation

nonisolated struct ReadingPosition: Equatable, Sendable {
    /// The first words of the paragraph at the top of the window.
    var words: [String]
    /// How far through the text that paragraph starts (0–1): picks between repeats, and is
    /// the fallback if the words can't be found.
    var fraction: Double
    /// How far below the top of the window the paragraph's first line sits, in points.
    var offset: Double
    /// Scrolled right to the top: the other view opens at its top too, title and all.
    var atTop: Bool

    /// The words a paragraph is found by.
    static let wordCount = 6

    /// The paragraph `location` is in, or the next one that has words: its first words and
    /// where it starts.
    static func paragraph(in text: String, at location: Int) -> (words: [String], start: Int)? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        var range = ns.paragraphRange(for: NSRange(location: min(max(location, 0), ns.length - 1), length: 0))
        for _ in 0..<50 {
            let words = self.words(ns.substring(with: range))
            if !words.isEmpty { return (Array(words.prefix(wordCount)), range.location) }
            let next = NSMaxRange(range)
            guard next < ns.length else { return nil }
            range = ns.paragraphRange(for: NSRange(location: next, length: 0))
        }
        return nil
    }

    /// Where the paragraph starting with `words` is in `text` (the first word's location),
    /// taking the match nearest `fraction` of the way through. Markdown markers, cut words
    /// shown again or different spacing between the words don't stop a match: if all the
    /// words aren't found together, fewer are tried.
    static func locate(_ words: [String], in text: String, near fraction: Double) -> Int? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        let target = fraction * Double(ns.length)
        for count in stride(from: min(words.count, wordCount), through: 1, by: -1) {
            let pattern = words.prefix(count)
                .map { NSRegularExpression.escapedPattern(for: $0) }
                .joined(separator: "[^\\p{L}\\p{N}]+")
            guard let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + pattern + "(?![\\p{L}\\p{N}])") else { continue }
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            if let best = matches.min(by: { abs(Double($0.range.location) - target) < abs(Double($1.range.location) - target) }) {
                return best.range.location
            }
        }
        return nil
    }

    /// Letters and digits only, so `**Bold** start` and `Bold start` read the same.
    static func words(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
