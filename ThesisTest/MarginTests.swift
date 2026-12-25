import XCTest
import SwiftUI
@testable import Thesis

/// What is in the margin, and what writing in it does. No views.
@MainActor
final class MarginTests: XCTestCase {
    private var doc: Thesis.Document!
    private var engine: EditorEngine!
    private var buffer: TestBuffer!
    private let text = "One is here now. Two is here now.\nThree is here now."

    private func open(_ text: String, was before: String? = nil) {
        doc = Thesis.Document(title: "Margin")
        if let before {
            doc.content = before
            doc.takeSnapshot(name: "v1")
        }
        doc.content = text
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(text)
        engine.attach(buffer)
    }

    private func press(_ keys: String) { for key in keys { engine.handle(.char(key)) } }
    private var shown: [String] { engine.marginEntries.map { "\($0.title): \($0.text)" } }

    // MARK: A new note

    func testANoteIsBegunInTheMarginWithoutASheet() {
        open(text)
        press("ms")
        XCTAssertEqual(shown, ["Note: "], "its place is there at once")
        XCTAssertTrue(doc.notes.isEmpty, "and nothing is kept until it says something")
        engine.margin.write("Is ")
        XCTAssertEqual(doc.notes.map(\.text), ["Is "], "kept as it is typed")
        engine.margin.write("Is it? ")
        engine.leaveMargin()
        XCTAssertEqual(doc.notes.map(\.text), ["Is it?"])
        XCTAssertEqual(doc.notes[0].anchorText, "One is here now.")
        XCTAssertEqual(doc.notes[0].range, NSRange(location: 0, length: 16))
        XCTAssertNil(engine.margin.edit)
    }

    func testANewNoteLeftBlankIsGone() {
        open(text)
        press("ms")
        engine.leaveMargin()
        XCTAssertTrue(shown.isEmpty)
        press("ms")
        engine.margin.write("x")
        engine.margin.write(" \n")
        engine.leaveMargin()
        XCTAssertTrue(doc.notes.isEmpty, "typed and then cleared")
    }

    func testTheKindCanBeChosenBeforeOrAfterWriting() {
        open(text)
        press("ms")
        engine.margin.setCategory(.question)
        XCTAssertEqual(shown, ["Question: "])
        engine.margin.write("Why?")
        XCTAssertEqual(doc.notes.map(\.category), [.question])
        engine.margin.setCategory(.todo)
        XCTAssertEqual(shown, ["To do: Why?"])
    }

    func testANoteCanBeBegunOnTheParagraphFromWriting() {
        open(text)
        press("i")
        engine.noteCurrentParagraph()
        XCTAssertEqual(engine.mode, .normal, "the margin is only there outside Insert")
        engine.margin.write("Whole paragraph")
        XCTAssertEqual(doc.notes.map(\.anchorText), ["One is here now. Two is here now."])
    }

    // MARK: An existing one

    func testReturnOpensTheNoteAtTheCursor() {
        open(text)
        doc.addNote("On two", category: .note, range: NSRange(location: 17, length: 16))
        doc.addNote("On the paragraph", category: .note, range: NSRange(location: 0, length: 33))
        engine.handle(.enter)
        XCTAssertEqual(engine.margin.edit?.text, "On the paragraph")
        engine.leaveMargin()
        press("l")
        engine.handle(.enter)
        XCTAssertEqual(engine.margin.edit?.text, "On two", "the nearest one, where two overlap")
        engine.leaveMargin()
        press("j")
        engine.handle(.enter)
        XCTAssertNil(engine.margin.edit)
        XCTAssertEqual(engine.message, "No note on this sentence. Press m then s to add one.")
    }

    func testANoteClearedByMistakeKeepsItsText() {
        open(text)
        doc.addNote("Keep me", category: .note, range: NSRange(location: 0, length: 16))
        engine.handle(.enter)
        engine.margin.write("Keep")
        engine.margin.write("")
        engine.leaveMargin()
        XCTAssertEqual(doc.notes.map(\.text), ["Keep me"])
    }

    func testOpeningANoteAndLeavingItChangesNothing() {
        open(text)
        doc.addNote("As it was", category: .note, range: NSRange(location: 0, length: 16))
        let before = doc.notes
        engine.handle(.enter)
        engine.leaveMargin()
        XCTAssertEqual(doc.notes, before, "the time it was last edited included")
    }

    func testTabStepsThroughTheEntriesAndStopsAtTheEnds() {
        open(text)
        doc.addNote("Third", category: .note, range: NSRange(location: 34, length: 18))
        doc.addNote("First", category: .note, range: NSRange(location: 0, length: 16))
        doc.addNote("Second", category: .note, range: NSRange(location: 17, length: 16))
        engine.handle(.enter)
        var steps: [String?] = [engine.margin.edit?.text]
        for forward in [true, true, true, false] {
            engine.stepMargin(forward: forward)
            steps.append(engine.margin.edit?.text)
        }
        XCTAssertEqual(steps, ["First", "Second", "Third", "Third", "Second"])
        XCTAssertEqual(buffer.cursorRange.location, 17, "the cursor goes along, so the tint shows which text")
    }

    func testOpeningAnEntryLeavesTheCursorIfItIsAlreadyInThatSentence() {
        open(text)
        doc.addNote("Here", category: .note, range: NSRange(location: 7, length: 4))
        buffer.cursorRange = NSRange(location: 4, length: 0)
        engine.openMarginEntry(engine.marginEntries[0])
        XCTAssertEqual(buffer.cursorRange.location, 4)
    }

    func testResolvedNotesAndNotesWithoutTheirTextAreNotInTheMargin() {
        open(text)
        doc.addNote("Settled", category: .note, range: NSRange(location: 0, length: 16))
        doc.addNote("Its text goes", category: .note, range: NSRange(location: 17, length: 16))
        engine.handle(.enter)
        engine.resolveMarginNote()
        XCTAssertEqual(shown, ["Note: Its text goes"])
        doc.applyEdit(location: 16, removed: 17, inserted: 0, newText: "One is here now.\nThree is here now.")
        XCTAssertEqual(shown, [])
        XCTAssertEqual(doc.notes.map(\.text), ["Settled", "Its text goes"], "both are still in the panel")
    }

    func testDeletingANote() {
        open(text)
        doc.addNote("Not needed", category: .note, range: NSRange(location: 0, length: 16))
        engine.handle(.enter)
        engine.deleteMarginEntry()
        XCTAssertTrue(doc.notes.isEmpty)
        XCTAssertNil(engine.margin.edit)
    }

    // MARK: Reasons

    private func openWithReasons() {
        open("The quick red fox jumps. Then we went home.",
             was: "The quick brown fox jumps. It was cut from here. Then we went home.")
        let changes = doc.changesSinceLastNamedSnapshot()
        XCTAssertEqual(changes.map(\.kind), [.reworded, .cut])
        doc.setReason("Warmer", for: changes[0], among: changes)
        doc.setReason("Slowed it down", for: changes[1], among: changes)
    }

    private var entries: [String] {
        engine.margin.entries(changes: doc.changesSinceLastNamedSnapshot()).map { "\($0.title): \($0.text)" }
    }

    func testReasonsForOpenChangesAreInTheMargin() {
        openWithReasons()
        XCTAssertEqual(entries, ["Reworded, why: Warmer", "Cut, why: Slowed it down"])
        doc.takeSnapshot(name: "v2")
        XCTAssertEqual(entries, [], "a named snapshot settles them; they are in the history")
    }

    func testAReasonIsEditedInPlace() {
        openWithReasons()
        let entry = engine.margin.entries(changes: doc.changesSinceLastNamedSnapshot())[1]
        engine.openMarginEntry(entry)
        engine.margin.write("Slowed the opening down")
        engine.leaveMargin()
        XCTAssertEqual(entries, ["Reworded, why: Warmer", "Cut, 2 of 2: Slowed the opening down"],
                       "its change is still open")
        engine.handle(.escape)
        XCTAssertEqual(entries, ["Reworded, why: Warmer", "Cut, why: Slowed the opening down"])
        engine.openMarginEntry(entry)
        engine.deleteMarginEntry()
        engine.handle(.escape)
        XCTAssertEqual(entries, ["Reworded, why: Warmer"])
    }

    func testAReasonStaysPutBetweenAnEditAndTheNextComparison() {
        openWithReasons()
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(engine.margin.entries(changes: nil).map(\.text), ["Warmer", "Slowed it down"])
    }

    func testReasonsShownAsOneAreEditedIntoOne() throws {
        open("Keep this one here.", was: "Keep this one here. First cut sentence goes. Second cut sentence goes.")
        // Two cuts made one after the other, each with its reason, have become one.
        let changes = doc.changesSinceLastNamedSnapshot()
        XCTAssertEqual(changes.map(\.kind), [.cut])
        for words in ["First cut sentence goes.", "Second cut sentence goes."] {
            let part = ProseChange(kind: .cut, before: words, after: nil, location: 19)
            doc.setReason("Why \(words.prefix(5))", for: part, among: [part])
        }
        guard doc.reasons.count == 2 else { throw XCTSkip("the parts were taken for one change") }
        let entry = engine.margin.entries(changes: changes)[0]
        XCTAssertEqual(entry.text, "Why First; Why Secon")
        engine.openMarginEntry(entry)
        engine.leaveMargin()
        XCTAssertEqual(doc.reasons.count, 2, "looking doesn't join them")
        engine.openMarginEntry(entry)
        engine.margin.write("Neither was needed")
        engine.leaveMargin()
        XCTAssertEqual(doc.reasons.map(\.text), ["Neither was needed"])
    }
}

@MainActor
final class MarginPlacementTests: XCTestCase {

    func testEntriesSitLevelWithTheirTextUnlessTheyWouldOverlap() {
        XCTAssertEqual(MarginPlacement.tops(anchors: [10, 200, 400], heights: [50, 50, 50], gap: 8), [10, 200, 400])
        XCTAssertEqual(MarginPlacement.tops(anchors: [10, 20, 30, 400], heights: [50, 50, 50, 50], gap: 8), [10, 68, 126, 400])
        XCTAssertEqual(MarginPlacement.tops(anchors: [], heights: []), [])
    }

    func testTheOpenEntryStaysLevelWithItsTextAndTheOthersMakeRoom() {
        XCTAssertEqual(MarginPlacement.tops(anchors: [100, 110, 120, 130], heights: [40, 40, 40, 40], open: 2, gap: 8),
                       [24, 72, 120, 168])
        XCTAssertEqual(MarginPlacement.tops(anchors: [0, 300], heights: [40, 40], open: 1, gap: 8), [0, 300],
                       "with room already, nothing moves")
        XCTAssertEqual(MarginPlacement.tops(anchors: [10, 20], heights: [40, 40], open: 1, gap: 8), [0, 48],
                       "never off the top of the page")
        XCTAssertEqual(MarginPlacement.tops(anchors: [10], heights: [40], open: 3, gap: 8), [10])
    }

    func testAWideMarginHoldsEntriesAndANarrowOneMarks() throws {
        let wide = MarginPlacement(pageWidth: 1000, side: 200)
        let width = try XCTUnwrap(wide.entryWidth)
        XCTAssertGreaterThan(wide.x, 800, "clear of the text")
        XCTAssertLessThanOrEqual(wide.x + width, 1000, "and on the page")
        let narrow = MarginPlacement(pageWidth: 480, side: 80)
        XCTAssertNil(narrow.entryWidth)
        XCTAssertLessThanOrEqual(narrow.x + MarginPlacement.mark, 480)
        XCTAssertEqual(narrow.openX + narrow.openWidth, 400, "the open entry ends where the text does")
        XCTAssertGreaterThanOrEqual(narrow.openX, 80)
    }

    /// Every width the window can have, at every margin in Settings.
    func testNothingEverRunsOffThePageOrOverTheText() {
        for width in stride(from: CGFloat(480), through: 2400, by: 10) {
            for share in stride(from: 0.04, through: 0.3, by: 0.02) {
                let side = Theme.Margins.side(forWidth: width, share: share)
                let place = MarginPlacement(pageWidth: width, side: side)
                XCTAssertGreaterThanOrEqual(place.x, width - side)
                XCTAssertLessThanOrEqual(place.x + (place.entryWidth ?? MarginPlacement.mark), width)
                XCTAssertGreaterThanOrEqual(place.openX, side - 0.01)
            }
        }
    }
}

/// The margin in the window: who has the keyboard, and that the text stays where it is.
@MainActor
final class MarginInTheEditorTests: XCTestCase {
    private var window: NSWindow!
    private var doc: Thesis.Document!
    private var textView: ModalTextView!
    private let text = "One is here now. Two is here now.\nThree is here now."

    override func tearDown() {
        window?.close()
        super.tearDown()
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func settle(_ seconds: Double = 0.1) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func open(width: CGFloat = 1100, was before: String? = nil) throws {
        doc = Thesis.Document(title: "Margin")
        if let before {
            doc.content = before
            doc.takeSnapshot(name: "v1")
        }
        doc.content = text
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let manager = DocumentManager(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        // Without the panel, whatever the settings on this Mac say, so the page has the whole width.
        window.contentView = NSHostingView(rootView: EditorView(document: doc, panelFits: false).environmentObject(manager))
        window.makeKeyAndOrderFront(nil)
        settle(0.4)
        textView = try XCTUnwrap(find(ModalTextView.self, in: window.contentView!))
        window.makeFirstResponder(textView)
    }

    /// Straight to whatever has the keyboard, with no pause for anything to catch up.
    private func type(_ keys: String) {
        for key in keys {
            let code: UInt16 = switch key { case "\r": 36; case "\u{1b}": 53; case "\t": 48; default: 0 }
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: String(key),
                                         charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: code)!
            window.firstResponder?.keyDown(with: event)
        }
    }

    func testKeysTypedStraightAfterTheVerbGoToTheNote() throws {
        try open()
        type("msddxx dw")
        XCTAssertTrue(textView.isWritingInMargin)
        XCTAssertEqual(doc.notes.map(\.text), ["ddxx dw"])
        XCTAssertEqual(textView.string, text, "none of them were commands")
        type("\u{1b}")
        XCTAssertTrue(window.firstResponder === textView, "Esc gives the keyboard back")
        type("dw")
        XCTAssertEqual(textView.string, "is here now. Two is here now.\nThree is here now.")
    }

    func testAnExistingNoteIsCarriedOnFromItsEnd() throws {
        try open()
        doc.addNote("Check", category: .note, range: NSRange(location: 0, length: 16))
        type("\r this\r")
        XCTAssertEqual(doc.notes.map(\.text), ["Check this"])
        XCTAssertTrue(window.firstResponder === textView)
    }

    func testCommandAndADigitChooseTheKindWithoutLeavingTheNote() throws {
        try open()
        type("msWhy")
        func command(_ key: String) -> Bool {
            window.performKeyEquivalent(with: NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
        }
        for (key, category) in zip(["3", "2", "1"], NoteCategory.allCases.reversed()) {
            XCTAssertTrue(command(key))
            XCTAssertEqual(doc.notes.map(\.category), [category])
        }
        settle()
        type("?")
        XCTAssertEqual(doc.notes.map(\.text), ["Why?"], "still writing it")
    }

    func testUndoInANoteLeavesTheTextsHistoryAlone() throws {
        try open()
        type("msHello")
        let field = try XCTUnwrap(window.firstResponder as? FieldTextView)
        XCTAssertFalse(try XCTUnwrap(textView.undoManager).canUndo)
        XCTAssertFalse(field.undoManager === textView.undoManager)
        XCTAssertTrue(try XCTUnwrap(field.undoManager).canUndo)
        field.undoManager?.undo()
        XCTAssertEqual(field.string, "")
        XCTAssertEqual(textView.string, text)
    }

    func testOpeningAndWritingAnEntryNeverMovesTheText() throws {
        for width in [1100, 700, 480] as [CGFloat] {
            try open(width: width)
            func position() -> NSRect {
                let glyphs = textView.layoutManager!.glyphRange(forCharacterRange: NSRange(location: 34, length: 5), actualCharacterRange: nil)
                return textView.layoutManager!.boundingRect(forGlyphRange: glyphs, in: textView.textContainer!)
                    .offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
            }
            let before = position()
            type("msA note long enough to need several lines wherever it is put, narrow margin or wide.")
            settle()
            XCTAssertEqual(position(), before)
            XCTAssertEqual(textView.visibleRect.minY, 0, "nor scrolls it, when there is room")
            type("\r")
            settle()
            XCTAssertEqual(position(), before)
            window.close()
        }
    }

    func testOnlyTheEntriesTakeClicks() throws {
        try open()
        let page = try XCTUnwrap(window.contentView)
        func hit(_ point: NSPoint) -> NSView? { page.hitTest(textView.convert(point, to: nil)) }
        let onText = NSPoint(x: 300, y: 40), inMargin = NSPoint(x: 916, y: 336), onEntry = NSPoint(x: 916, y: 40)
        let before = [onText, inMargin, onEntry].map(hit)
        XCTAssertTrue(before[0] === textView)

        type("msHere\r")
        settle()
        let host = try XCTUnwrap(textView.marginHost)
        XCTAssertTrue(try XCTUnwrap(hit(onEntry)).isDescendant(of: host))
        XCTAssertTrue(hit(onText) === before[0])
        XCTAssertTrue(hit(inMargin) === before[1], "the margin below an entry is as it was")
        type("i")
        settle()
        XCTAssertTrue(hit(onEntry) === before[2], "and all of it is while writing, when entries don't show")
    }

    /// How the text is underlined at `location`, and in what colour.
    private func underline(at location: Int) -> (style: Int?, colour: NSColor?) {
        let attributes = textView.layoutManager!.temporaryAttributes(atCharacterIndex: location, effectiveRange: nil)
        return (attributes[.underlineStyle] as? Int, attributes[.underlineColor] as? NSColor)
    }

    func testAChangeIsOpenedExplainedAndLeftFromTheKeyboard() throws {
        try open(was: "One was here now. Two is here now.\nThree is here now.")
        let line = textView.layoutManager!.lineFragmentRect(forGlyphAt: 34, effectiveRange: nil)
        type(">")
        settle()
        XCTAssertTrue(window.firstResponder === textView, "looking leaves the keyboard in the text")
        XCTAssertEqual(underline(at: 4).colour, Theme.added, "the new word is underlined on the page")
        XCTAssertNil(underline(at: 0).style)
        type("\rNow, not then\r")
        XCTAssertEqual(doc.reasons.map(\.text), ["Now, not then"])
        XCTAssertTrue(window.firstResponder === textView)
        XCTAssertEqual(doc.content, text)
        settle()
        XCTAssertEqual(textView.layoutManager!.lineFragmentRect(forGlyphAt: 34, effectiveRange: nil), line)
        type("\u{1b}")
        settle()
        XCTAssertNil(underline(at: 4).style)
    }

    func testClickingAMarkOpensItsChange() throws {
        try open(was: "One is here now. Two is here now.")
        settle(0.3)
        let mark = try XCTUnwrap(textView.changeMarks.first)
        XCTAssertEqual(mark.kind, .added)
        let gutter = textView.textContainerOrigin.x - 24
        let y = try XCTUnwrap(stride(from: 0.0, to: 300, by: 4).first {
            textView.changeMark(at: NSPoint(x: gutter, y: $0)) == mark
        })
        XCTAssertNil(textView.changeMark(at: NSPoint(x: gutter + 40, y: y)), "the text isn't part of it")
        func click(_ point: NSPoint) {
            textView.mouseDown(with: NSEvent.mouseEvent(
                with: .leftMouseDown, location: textView.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        click(NSPoint(x: gutter, y: y + 4))
        settle()
        XCTAssertEqual(textView.engine?.margin.opened?.change.after, "Three is here now.")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 34, length: 0))
        click(NSPoint(x: gutter, y: y + 4))
        XCTAssertNil(textView.engine?.margin.opened)
        type("i")
        settle()
        XCTAssertNil(textView.changeMark(at: NSPoint(x: gutter, y: y + 4)), "marks are hidden while writing")
    }

    func testClickingTheTextFinishesTheNote() throws {
        try open()
        type("msHalf a thought")
        let point = textView.convert(NSPoint(x: 400, y: 80), to: nil)
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(mouse(.leftMouseUp), atStart: false)       // ends the click's tracking
        textView.mouseDown(with: mouse(.leftMouseDown))
        XCTAssertTrue(window.firstResponder === textView)
        XCTAssertNil(textView.engine?.margin.edit)
        XCTAssertEqual(doc.notes.map(\.text), ["Half a thought"])
    }

    func testThePageGrowsForEntriesPastTheEndOfTheText() throws {
        try open()
        for _ in 0..<12 { doc.addNote("One of many notes on the last sentence.", category: .note, range: NSRange(location: 34, length: 18)) }
        settle(0.4)
        let host = try XCTUnwrap(textView.marginHost)
        XCTAssertEqual(host.rootView.items.count, 12)
        XCTAssertGreaterThan(textView.frame.height, 600)
        XCTAssertEqual(textView.string, text)
    }
}
