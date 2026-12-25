import XCTest
@testable import Thesis

final class ReadingPositionTests: XCTestCase {

    private let draft = """
    # A heading

    The first paragraph starts here and goes on for a while.

    The **second** paragraph, with some _emphasis_ in it.

    The first paragraph starts here again, later on.
    """

    func testAParagraphIsKnownByItsFirstWords() {
        let location = (draft as NSString).range(of: "with some").location
        let found = ReadingPosition.paragraph(in: draft, at: location)
        XCTAssertEqual(found?.words, ["The", "second", "paragraph", "with", "some", "emphasis"])
        XCTAssertEqual(found?.start, (draft as NSString).range(of: "The **second**").location)
    }

    func testABlankLineCountsAsTheParagraphAfterIt() {
        let blank = (draft as NSString).range(of: "heading\n\n").location + "heading\n".count
        XCTAssertEqual(ReadingPosition.paragraph(in: draft, at: blank)?.words.first, "The")
    }

    func testMarkdownMarkersDoNotStopAMatch() {
        // As Preview renders it: no asterisks or underscores.
        let preview = "A heading\nThe first paragraph starts here and goes on for a while.\nThe second paragraph, with some emphasis in it."
        let words = ["The", "second", "paragraph", "with", "some", "emphasis"]
        XCTAssertEqual(ReadingPosition.locate(words, in: preview, near: 0.6),
                       (preview as NSString).range(of: "The second").location)
    }

    func testCutWordsShownAgainFallBackToFewerWords() {
        // As the Changes page shows it: a cut word between the paragraph's first words.
        let trace = "The second removed paragraph, with some emphasis in it."
        XCTAssertEqual(ReadingPosition.locate(["The", "second", "paragraph", "with"], in: trace, near: 0), 0)
    }

    func testTheNearestRepeatWins() {
        let words = ["The", "first", "paragraph", "starts", "here"]
        let ns = draft as NSString
        let early = ns.range(of: "The first paragraph").location
        let late = ns.range(of: "The first paragraph", options: .backwards).location
        XCTAssertEqual(ReadingPosition.locate(words, in: draft, near: 0.1), early)
        XCTAssertEqual(ReadingPosition.locate(words, in: draft, near: 0.95), late)
    }

    func testAWordInsideAnotherIsNotAMatch() {
        XCTAssertNil(ReadingPosition.locate(["here"], in: "Somewhere else", near: 0))
    }
}
