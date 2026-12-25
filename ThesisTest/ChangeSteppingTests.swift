import XCTest
import SwiftUI
@testable import Thesis

/// What a change says beside the text.
final class ChangeWordingTests: XCTestCase {
    private func change(_ old: String, _ new: String) throws -> ProseChange {
        try XCTUnwrap(ProseDiff.changes(from: old, to: new).first)
    }
    private func shown(_ change: ProseChange) -> String {
        change.oldWording.map { $0.kind == .removed ? "[\($0.text)]" : $0.text }.joined()
    }
    private func new(_ change: ProseChange, in text: String) -> [String] {
        change.newWords.map { (text as NSString).substring(with: $0) }
    }

    func testARewordingShowsTheOldWordsAndPointsAtTheNewOnes() throws {
        let text = "Then we left. The quick red fox jumps."
        let change = try change("Then we left. The quick brown fox jumps.", text)
        XCTAssertEqual(shown(change), "The quick [brown ]fox jumps.")
        XCTAssertEqual(new(change, in: text), ["red"])
    }

    func testLongUnchangedStretchesAreShortened() throws {
        let old = "One two three four five six seven brown eight nine ten eleven twelve thirteen fourteen fifteen."
        let text = old.replacingOccurrences(of: "brown", with: "red")
        let change = try change(old, text)
        XCTAssertEqual(shown(change), "… five six seven [brown ]eight nine ten …")
        XCTAssertEqual(new(change, in: text), ["red"])
    }

    func testAWordOrTwoIsNeverSwappedForDots() throws {
        let old = "One two three four five brown eight nine ten eleven twelve."
        XCTAssertEqual(shown(try change(old, old.replacingOccurrences(of: "brown", with: "red"))),
                       "One two three four five [brown ]eight nine ten eleven twelve.")
    }

    func testWordsOnlyAddedReplacedNothing() throws {
        let text = "Then we left. The quick brown fox jumps."
        let change = try change("Then we left. The brown fox jumps.", text)
        XCTAssertEqual(change.kind, .reworded)
        XCTAssertTrue(change.oldWording.isEmpty, "the page shows what is new")
        XCTAssertEqual(new(change, in: text), ["quick"])
    }

    func testCutAndRewrittenShowAllOfTheOldText() throws {
        let cut = try change("Stay here now. This one is cut.", "Stay here now.")
        XCTAssertEqual(shown(cut), "[This one is cut.]")
        XCTAssertTrue(cut.newWords.isEmpty)
        let text = "Everything about it became different."
        let rewritten = try change("The harbour froze over that winter.", text)
        XCTAssertEqual(rewritten.kind, .rewritten)
        XCTAssertEqual(shown(rewritten), "[The harbour froze over that winter.]")
        XCTAssertEqual(new(rewritten, in: text), [text])
    }

    func testAddedAndMovedTextReplacedNothing() throws {
        let text = "Stay here now. This one is new."
        let added = try change("Stay here now.", text)
        XCTAssertTrue(added.oldWording.isEmpty)
        XCTAssertEqual(new(added, in: text), ["This one is new."])
        let moved = ProseDiff.changes(from: "First goes here. Second goes there. Third is last.",
                                      to: "Second goes there. Third is last. First goes here.")
        XCTAssertEqual(moved.map(\.kind), [.moved])
        XCTAssertTrue(moved[0].oldWording.isEmpty)
    }

    func testNewWordsAreFoundInAnyRewording() {
        // The new words are where the page says they are, whatever was put in or taken out.
        let words = "river harbour town winter boat light stone bridge evening rain".split(separator: " ").map(String.init)
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        for _ in 0..<300 {
            let old = (0..<12).map { _ in words[next(words.count)] }
            var new = old
            for _ in 0..<3 {
                switch next(3) {
                case 0: new.insert("fresh\(next(9))", at: next(new.count + 1))
                case 1 where new.count > 4: new.remove(at: next(new.count))
                default: new[next(new.count)] = "other\(next(9))"
                }
            }
            let before = "Here is a start. " + old.joined(separator: "  ") + "."
            let after = "Here is a start. " + new.joined(separator: " ") + "."
            for change in ProseDiff.changes(from: before, to: after) where change.kind == .reworded {
                let found = change.newWords.map { (after as NSString).substring(with: $0) }
                let expected = change.wordDiff.filter { $0.kind == .added }
                    .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                XCTAssertEqual(found, expected)
            }
        }
    }
}

/// `>` and `<`, and explaining changes from the keyboard. No views.
@MainActor
final class ChangeSteppingTests: XCTestCase {
    private var doc: Thesis.Document!
    private var engine: EditorEngine!
    private var buffer: TestBuffer!

    private let before = "The quick brown fox jumps. It was cut from here. Then we went home. Nothing else happened."
    private let after = "The quick red fox jumps. Then we went home. Nothing else happened. A new ending arrives."

    private func open(_ before: String, _ after: String) {
        doc = Thesis.Document(title: "Changes")
        doc.content = before
        doc.takeSnapshot(name: "v1")
        doc.content = after
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(after)
        buffer.onSelect = { [unowned self] in self.engine.selectionDidChange() }
        buffer.onChange = { [unowned self] in
            self.doc.content = self.buffer.bufferText
            self.engine.textDidChange()
        }
        engine.attach(buffer)
    }

    private func press(_ keys: String) { for key in keys { engine.handle(key == "\r" ? .enter : .char(key)) } }
    private var card: MarginEntry? { engine.marginEntries.first { $0.detail != nil } }

    func testSteppingOpensAChangeAndLeavesTheKeyboardInTheText() {
        open(before, after)
        press(">")
        XCTAssertEqual(card?.title, "Reworded, 1 of 3")
        XCTAssertEqual(card?.detail?.oldWording.filter { $0.kind == .removed }.map(\.text), ["brown "])
        XCTAssertEqual(card?.text, "")
        XCTAssertNil(engine.margin.edit)
        XCTAssertTrue(doc.reasons.isEmpty, "looking at a change keeps nothing")
        press(">")
        XCTAssertEqual(card?.title, "Cut, 2 of 3")
        press(">")
        XCTAssertEqual(card?.title, "Added, 3 of 3")
        XCTAssertEqual(buffer.cursorRange.location, 67)
        press(">")
        XCTAssertEqual(engine.message, "No more changes below")
        XCTAssertEqual(card?.title, "Added, 3 of 3", "and the last one stays open")
        press("<<")
        XCTAssertEqual(card?.title, "Reworded, 1 of 3")
        press("<")
        XCTAssertEqual(engine.message, "No more changes above")
    }

    func testChangesInTheSameSpotAreEachReached() {
        open("This was taken out entirely. The quick brown fox jumps.", "The quick red fox jumps.")
        XCTAssertEqual(doc.changesSinceLastNamedSnapshot().map(\.location), [0, 0])
        press(">")
        XCTAssertEqual(card?.title, "Cut, 1 of 2")
        press(">")
        XCTAssertEqual(card?.title, "Reworded, 2 of 2")
        press("<")
        XCTAssertEqual(card?.title, "Cut, 1 of 2")
    }

    func testEveryChangeCanBeExplainedFromTheKeyboard() {
        open(before, after)
        press(">\r")
        for (index, reason) in ["Warmer", "Slowed it down", "It needed one"].enumerated() {
            XCTAssertEqual(engine.margin.edit?.isReason, true)
            engine.margin.write(String(reason.prefix(1)))
            engine.margin.write(reason)
            if index < 2 { engine.stepMargin(forward: true) }
        }
        engine.leaveMargin()
        let changes = doc.changesSinceLastNamedSnapshot()
        XCTAssertEqual(doc.openReasons(for: changes), ["Warmer", "Slowed it down", "It needed one"])
        XCTAssertEqual(doc.reasons.count, 3, "one each, however many keys it took")
        XCTAssertEqual(card?.text, "It needed one", "it stays open, so > and < carry on from it")
        press("<")
        XCTAssertEqual(card?.text, "Slowed it down")
        press("\r")
        XCTAssertEqual(engine.margin.edit?.text, "Slowed it down")
    }

    func testSteppingPastAChangeLeavesItUnexplained() {
        open(before, after)
        press(">\r")
        engine.stepMargin(forward: true)
        engine.margin.write("x")
        engine.margin.write("")
        engine.stepMargin(forward: true)
        engine.leaveMargin()
        XCTAssertTrue(doc.reasons.isEmpty)
    }

    func testReturnOnAChangedSentenceExplainsIt() {
        open(before, after)
        press("\r")
        XCTAssertEqual(card?.title, "Reworded, 1 of 3")
        XCTAssertEqual(engine.margin.edit?.isReason, true)
        engine.leaveMargin()
        engine.handle(.escape)
        buffer.cursorRange = NSRange(location: 45, length: 0)
        press("\r")
        XCTAssertNil(engine.margin.edit)
        XCTAssertEqual(engine.message, "No note on this sentence. Press m then s to add one.")
    }

    func testANoteOnAChangedSentenceComesFirstUnlessTheChangeIsOpen() {
        open(before, after)
        doc.addNote("A note", category: .note, range: NSRange(location: 0, length: 24))
        press("\r")
        XCTAssertEqual(engine.margin.edit?.text, "A note")
        press(">\r")
        XCTAssertEqual(engine.margin.edit?.isReason, true)
    }

    func testTabFromANoteGoesToTheNextNote() {
        open(before, after)
        let changes = doc.changesSinceLastNamedSnapshot()
        doc.setReason("Warmer", for: changes[0], among: changes)
        doc.addNote("First", category: .note, range: NSRange(location: 0, length: 9))
        doc.addNote("Second", category: .note, range: NSRange(location: 25, length: 18))
        engine.openMarginEntry(engine.marginEntries.first { $0.text == "First" }!)
        engine.stepMargin(forward: true)
        XCTAssertEqual(engine.margin.edit?.text, "Second")
    }

    func testEscapeOrLeavingTheSentenceClosesTheChange() {
        open(before, after)
        press(">")
        press("w")
        XCTAssertNotNil(card, "still in it")
        press("l")
        XCTAssertNil(engine.margin.opened)
        press("<")
        XCTAssertEqual(card?.title, "Cut, 2 of 3", "the nearest one above")
        engine.handle(.escape)
        XCTAssertNil(engine.margin.opened)
        press(">")
        XCTAssertEqual(card?.title, "Cut, 2 of 3", "the one at the cursor")
    }

    func testAnOpenChangeFollowsItsSentenceThroughAnEdit() {
        open(before, after)
        press(">")
        buffer.replaceText(in: NSRange(location: 10, length: 3), with: "russet")
        press(">")
        XCTAssertEqual(card?.title, "Cut, 2 of 3", "compared again before going on")
        press("<")
        XCTAssertEqual(card?.title, "Reworded, 1 of 3")
        XCTAssertEqual(engine.margin.opened?.newWords, [NSRange(location: 10, length: 6)])
    }

    func testARewrittenSentenceKeepsItsReasonBesideIt() {
        open("Here is the start. The quick brown fox jumps. Then we went home.",
             "Here is the start. The quick red fox jumps. Then we went home.")
        press(">\r")
        engine.margin.write("Warmer")
        engine.leaveMargin()
        // As `cs` and typing do.
        buffer.replaceText(in: NSRange(location: 19, length: 24), with: "")
        doc.applyEdit(location: 19, removed: 24, inserted: 0, newText: doc.content)
        buffer.replaceText(in: NSRange(location: 19, length: 0), with: "A different animal altogether.")
        doc.applyEdit(location: 19, removed: 0, inserted: 30, newText: doc.content)
        press("\r")
        XCTAssertEqual(card?.title, "Rewritten, 1 of 1")
        XCTAssertEqual(card?.text, "Warmer")
        XCTAssertEqual(card?.range, NSRange(location: 19, length: 30))
    }

    func testAnOpenChangeThatIsUndoneCloses() {
        open("The quick brown fox jumps. Then we went home.", "The quick red fox jumps. Then we went home.")
        press(">")
        buffer.replaceText(in: NSRange(location: 10, length: 3), with: "brown")
        press("\r")
        XCTAssertNil(engine.margin.opened)
        XCTAssertNil(engine.margin.edit)
    }

    func testSavingANamedSnapshotClosesTheChange() async throws {
        open(before, after)
        press(">")
        engine.saveSnapshot(name: "v2")
        for _ in 0..<50 where engine.margin.opened != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(engine.margin.opened)
        XCTAssertTrue(engine.marginEntries.isEmpty)
    }

    func testDeletingAReasonLeavesTheChangeOpenWithoutOne() {
        open(before, after)
        press(">\r")
        engine.margin.write("Not this")
        engine.leaveMargin()
        press("\r")
        engine.deleteMarginEntry()
        XCTAssertTrue(doc.reasons.isEmpty)
        XCTAssertEqual(card?.text, "")
        press("\r")
        engine.margin.write("This")
        XCTAssertEqual(doc.reasons.map(\.text), ["This"])
    }

    func testClickingAMarkOpensItsChangeAndClickingAgainClosesIt() {
        open(before, after)
        let marks = ChangeMarks.marks(for: doc.changesSinceLastNamedSnapshot())
        engine.toggleChange(marks[2])
        XCTAssertEqual(card?.title, "Added, 3 of 3")
        XCTAssertEqual(buffer.cursorRange.location, 67)
        engine.toggleChange(marks[0])
        XCTAssertEqual(card?.title, "Reworded, 1 of 3")
        engine.toggleChange(marks[0])
        XCTAssertNil(engine.margin.opened)
    }

    func testClickingAReasonOpensItsChangeToo() {
        open(before, after)
        let changes = doc.changesSinceLastNamedSnapshot()
        doc.setReason("Slowed it down", for: changes[1], among: changes)
        press(">")
        engine.openMarginEntry(engine.marginEntries.first { $0.text == "Slowed it down" }!)
        XCTAssertEqual(card?.title, "Cut, 2 of 3")
        XCTAssertEqual(engine.margin.edit?.text, "Slowed it down")
    }

    func testInVisualModeTheKeysStillExtendTheSelection() async throws {
        open(before, after)
        for _ in 0..<50 where buffer.changeMarks.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        press("v>>")
        XCTAssertNil(engine.margin.opened)
        XCTAssertGreaterThan(buffer.highlight?.length ?? 0, 24)
    }
}
