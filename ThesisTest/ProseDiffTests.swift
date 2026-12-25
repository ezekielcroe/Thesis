import XCTest
@testable import Thesis

@MainActor
final class ProseDiffTests: XCTestCase {

    func testIdenticalTextHasNoChanges() {
        XCTAssertTrue(ProseDiff.changes(from: "The cat sat. The dog ran.", to: "The cat sat. The dog ran.").isEmpty)
    }

    func testRespacingIsNotAChange() {
        XCTAssertTrue(ProseDiff.changes(from: "The cat sat.  The dog ran.", to: "The cat sat. The dog ran.").isEmpty)
    }

    func testNormalizeCollapsesEveryKindOfWhitespace() {
        let reference: (String) -> String = { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
        let samples = ["", " ", "One.", "One two three.", " leading", "trailing ", "double  space",
                       "tab\there", "line\nbreak", "crlf\r\nend", "nbsp\u{00A0}here", "thin\u{2009}space",
                       "para\u{2029}sep", "emoji 👩‍💻 ok", "café au lait", "  ", "a b\u{3000}c"]
        for sample in samples {
            XCTAssertEqual(ProseDiff.normalize(sample), reference(sample), "for \(sample.debugDescription)")
        }
    }

    func testAddedSentence() {
        let changes = ProseDiff.changes(from: "The cat sat.", to: "The cat sat. The dog ran.")
        XCTAssertEqual(changes.map(\.kind), [.added])
        XCTAssertEqual(changes.first?.after, "The dog ran.")
        XCTAssertNil(changes.first?.before)
    }

    func testCutSentence() {
        let changes = ProseDiff.changes(from: "The cat sat. The dog ran. The bird flew.",
                                        to: "The cat sat. The bird flew.")
        XCTAssertEqual(changes.map(\.kind), [.cut])
        XCTAssertEqual(changes.first?.before, "The dog ran.")
        XCTAssertEqual(changes.first?.lostText, "The dog ran.")
    }

    func testRewordedSentence() {
        let changes = ProseDiff.changes(from: "Intro here. The cat sat on the mat.",
                                        to: "Intro here. The cat sat quietly on the mat.")
        XCTAssertEqual(changes.map(\.kind), [.reworded])
        XCTAssertEqual(changes.first?.before, "The cat sat on the mat.")
        XCTAssertEqual(changes.first?.after, "The cat sat quietly on the mat.")
        XCTAssertNil(changes.first?.lostText, "a rewording isn't a darling")
    }

    func testRewrittenSentence() {
        let changes = ProseDiff.changes(from: "Rain fell all day. We stayed inside.",
                                        to: "Rain fell all day. Nobody wanted to leave the house.")
        XCTAssertEqual(changes.map(\.kind), [.rewritten])
        XCTAssertEqual(changes.first?.lostText, "We stayed inside.")
    }

    // MARK: Pairing by the words that carry the meaning

    func testAParagraphCutBesideAnUnrelatedNewSentenceIsACut() {
        let old = """
            The narrator models a patience the characters rarely manage.
            There is a well-known anecdote about Eliot refusing to cut a single paragraph of Middlemarch for its serial parts, which tells us something about how she valued patience.
            James inherits the method and turns it inward.
            """
        let new = """
            The narrator models a patience the characters rarely manage. That patience is itself a formal property, visible in the length of her subordinate clauses.
            James inherits the method and turns it inward.
            """
        let changes = ProseDiff.changes(from: old, to: new)
        XCTAssertEqual(changes.map(\.kind), [.added, .cut])
        // The cut paragraph was below the paragraph the new sentence was added to.
        XCTAssertEqual(changes[1].location, (new as NSString).range(of: "\nJames").location)
        XCTAssertEqual(ProseDiff.changes(from: old, to: new, pairing: .everyWord).map(\.kind), [.rewritten])
    }

    func testACutIsPlacedAfterTheRewordedSentenceItFollowed() {
        let new = "The quick red fox jumps. Then we went home."
        let changes = ProseDiff.changes(from: "The quick brown fox jumps. It was cut from here. Then we went home.", to: new)
        XCTAssertEqual(changes.map(\.kind), [.reworded, .cut])
        XCTAssertEqual(changes[1].location, 24, "at the end of the reworded sentence")
        let before = ProseDiff.changes(from: "It was cut from here. The quick brown fox jumps. Then we went home.", to: new)
        XCTAssertEqual(before.map(\.kind), [.cut, .reworded])
        XCTAssertEqual(before[0].location, 0)
    }

    func testSharingOnlyCommonWordsIsNotALikeness() {
        XCTAssertEqual(ProseDiff.similarity("It is the end of the road for him.", "It is the colour of the sky for her."), 0)
    }

    func testOneSharedWordNeedsTheSmallWordsToAgree() {
        XCTAssertEqual(ProseDiff.similarity("Cut this sentence here.", "A brand new sentence arrives."), 0)
        XCTAssertEqual(ProseDiff.similarity("The cat sat.", "The dog sat."), 2.0 / 3, accuracy: 0.001)
        // Two shared words are enough by themselves.
        XCTAssertGreaterThan(ProseDiff.similarity("The storm had flattened the village.", "What a storm: no village left."),
                             ProseDiff.pairingThreshold)
    }

    func testSentencesOfOnlyCommonWordsAreComparedWhole() {
        XCTAssertEqual(ProseDiff.similarity("It was not this.", "It was not this."), 1)
        XCTAssertGreaterThan(ProseDiff.similarity("It was not this.", "It was this."), ProseDiff.rewordedThreshold)
    }

    func testAReplacedParagraphIsStillARewrite() {
        let changes = ProseDiff.changes(from: "Opening line.\nRain fell all day.\nClosing line.",
                                        to: "Opening line.\nNobody left the house.\nClosing line.")
        XCTAssertEqual(changes.map(\.kind), [.rewritten])
    }

    func testChangingOnlyTheSmallWordsIsARewording() {
        let changes = ProseDiff.changes(from: "Start here. She walked over the bridge to her house.",
                                        to: "Start here. Then she had walked across a bridge and into the house.")
        XCTAssertEqual(changes.map(\.kind), [.reworded])
    }

    func testMovedSentence() {
        let changes = ProseDiff.changes(from: "First point. Second point. Third point.",
                                        to: "Second point. First point. Third point.")
        XCTAssertEqual(changes.map(\.kind), [.moved])
    }

    func testMovedParagraphIsOneChange() {
        let old = "Alpha one. Alpha two.\nBeta one. Beta two.\nGamma one."
        let new = "Beta one. Beta two.\nAlpha one. Alpha two.\nGamma one."
        let changes = ProseDiff.changes(from: old, to: new)
        XCTAssertEqual(changes.map(\.kind), [.moved])
    }

    func testAdjacentAdditionsAreGrouped() {
        let changes = ProseDiff.changes(from: "Intro.", to: "Intro. One more. And another.")
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes.first?.kind, .added)
        XCTAssertEqual(changes.first?.after, "One more. And another.")
    }

    func testChangesAreInDocumentOrder() {
        let changes = ProseDiff.changes(from: "A cat. B dog. C bird.",
                                        to: "New start. A cat. C bird. New end.")
        XCTAssertEqual(changes.map(\.kind), [.added, .cut, .added])
    }

    func testFingerprintIsStableAndKindSpecific() {
        let a = ProseDiff.changes(from: "Keep this. Lose this.", to: "Keep this.")
        let b = ProseDiff.changes(from: "Keep this. Lose this.", to: "Keep this.")
        XCTAssertEqual(a.first?.fingerprint, b.first?.fingerprint)
        XCTAssertNotEqual(ProseDiff.fingerprint(kind: .cut, before: "x", after: nil),
                          ProseDiff.fingerprint(kind: .added, before: nil, after: "x"))
    }

    func testWordDiff() {
        let parts = ProseDiff.wordDiff(from: "the cat sat", to: "the big cat sat")
        XCTAssertEqual(parts, [
            WordDiffPart(kind: .same, text: "the "),
            WordDiffPart(kind: .added, text: "big "),
            WordDiffPart(kind: .same, text: "cat sat"),
        ])
    }

    func testEmojiDoesNotBreakRanges() {
        let changes = ProseDiff.changes(from: "😀 One. Two.", to: "😀 One. Two. Three.")
        XCTAssertEqual(changes.first?.after, "Three.")
        XCTAssertEqual(changes.first?.location, ("😀 One. Two. " as NSString).length)
    }
}
