import XCTest
import SwiftUI
@testable import Thesis

/// What is kept of an unsaved name and thinking. No views.
@MainActor
final class SnapshotDraftTests: XCTestCase {
    private func reopened(_ doc: Thesis.Document) throws -> Thesis.Document {
        try JSONDecoder().decode(Thesis.Document.self, from: JSONEncoder().encode(doc))
    }

    func testADraftIsSavedWithTheDocument() throws {
        let doc = Thesis.Document(title: "Draft")
        doc.snapshotDraft = SnapshotDraft(name: "Second draft", thinking: "It is about who notices.")
        XCTAssertEqual(try reopened(doc).snapshotDraft, doc.snapshotDraft)
        doc.snapshotDraft = SnapshotDraft(name: nil, thinking: "Only this")
        XCTAssertEqual(try reopened(doc).snapshotDraft, doc.snapshotDraft)
    }

    func testAFileWithoutADraftOpens() throws {
        let doc = Thesis.Document(title: "Older")
        let data = try JSONEncoder().encode(doc)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("snapshotDraft"), "nothing typed, nothing written")
        XCTAssertTrue(try JSONDecoder().decode(Thesis.Document.self, from: data).snapshotDraft.isEmpty)
    }

    func testHowManyAreExplainedIsSaidInWords() {
        XCTAssertEqual(ExplainedChanges(total: 1, explained: 0).title, "1 Change, Not Explained")
        XCTAssertEqual(ExplainedChanges(total: 1, explained: 1).title, "1 Change, Explained")
        XCTAssertEqual(ExplainedChanges(total: 4, explained: 0).title, "4 Changes, None Explained")
        XCTAssertEqual(ExplainedChanges(total: 4, explained: 2).title, "4 Changes, 2 Explained")
        XCTAssertEqual(ExplainedChanges(total: 4, explained: 4).title, "4 Changes, All Explained")
    }
}

/// Saving and reviewing from the engine. No views.
@MainActor
final class SavingTests: XCTestCase {
    private var doc: Thesis.Document!
    private var engine: EditorEngine!
    private var buffer: TestBuffer!

    private func open(was before: String? = nil, _ text: String) {
        doc = Thesis.Document(title: "Saving")
        if let before {
            doc.content = before
            doc.takeSnapshot(name: "v1")
        }
        doc.content = text
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(text)
        buffer.onSelect = { [unowned self] in self.engine.selectionDidChange() }
        engine.attach(buffer)
    }

    private func run(_ command: String) {
        for key in ":" + command { engine.handle(.char(key)) }
        engine.handle(.enter)
    }

    private let before = "The quick brown fox jumps. Then we went home."
    private let after = "The quick red fox jumps. Then we went home. A new ending arrives."

    func testSavingTakesTheThinkingAndClearsTheDraft() {
        open("Some text.")
        engine.openSaveStrip()
        doc.snapshotDraft = SnapshotDraft(name: " Second draft ", thinking: "Who notices.\n")
        engine.saveSnapshot(name: " Second draft ")
        XCTAssertEqual(doc.latestNamedSnapshot?.name, "Second draft")
        XCTAssertEqual(doc.latestNamedSnapshot?.note, "Who notices.")
        XCTAssertTrue(doc.snapshotDraft.isEmpty)
        XCTAssertNil(engine.saveStrip)
        XCTAssertEqual(engine.message, "Saved version “Second draft”, with your thinking")
    }

    func testSavingFromTheCommandLineKeepsTheThinkingToo() {
        open("Some text.")
        doc.snapshotDraft.thinking = "Who notices."
        run("w Second draft")
        XCTAssertEqual(doc.latestNamedSnapshot?.note, "Who notices.")
        XCTAssertTrue(doc.snapshotDraft.isEmpty)
        run("w Third draft")
        XCTAssertEqual(doc.latestNamedSnapshot?.note, "")
        XCTAssertEqual(engine.message, "Saved version “Third draft”")
    }

    func testClosingKeepsTheDraft() {
        open("Some text.")
        engine.openSaveStrip()
        doc.snapshotDraft.thinking = "Half a thou"
        engine.closeSaveStrip()
        XCTAssertNil(engine.saveStrip)
        XCTAssertEqual(doc.snapshotDraft.thinking, "Half a thou")
        XCTAssertEqual(engine.message, "Not saved yet. What you typed is kept: ⌘S opens it again.")
    }

    func testClosingWithNothingTypedSaysNothing() {
        open("Some text.")
        engine.openSaveStrip()
        engine.closeSaveStrip()
        XCTAssertNil(engine.message)
    }

    func testAClearedNameIsSuggestedAgainNextTime() {
        open("Some text.")
        engine.openSaveStrip()
        doc.snapshotDraft = SnapshotDraft(name: " ", thinking: "Kept")
        engine.saveStripKeyboard(isInStrip: false)
        engine.openSaveStrip()
        XCTAssertEqual(doc.snapshotDraft.name, " ", "not while it is open")
        engine.closeSaveStrip()
        engine.openSaveStrip()
        XCTAssertEqual(doc.snapshotDraft, SnapshotDraft(name: nil, thinking: "Kept"))
    }

    func testTheStripKnowsWhereTheKeyboardIs() {
        open("Some text.")
        engine.saveStripKeyboard(isInStrip: true)
        XCTAssertNil(engine.saveStrip, "a closed strip stays closed")
        engine.openSaveStrip()
        XCTAssertEqual(engine.saveStrip, .wanted)
        engine.saveStripKeyboard(isInStrip: true)
        engine.openSaveStrip()
        XCTAssertEqual(engine.saveStrip, .inStrip, "already there")
        engine.saveStripKeyboard(isInStrip: false)
        engine.openSaveStrip()
        XCTAssertEqual(engine.saveStrip, .wanted, "⌘S brings it back")
    }

    func testOpeningKeepsTheModeButDropsHalfACommand() {
        open("Some text.")
        engine.handle(.char("i"))
        engine.openSaveStrip()
        XCTAssertEqual(engine.mode, .insert, "typing carries on afterwards")
        engine.closeSaveStrip()
        engine.handle(.escape)
        engine.handle(.char("d"))
        engine.openSaveStrip()
        XCTAssertEqual(engine.pending, .none)
        engine.closeSaveStrip()
        engine.handle(.char(":"))
        engine.openSaveStrip()
        XCTAssertEqual(engine.mode, .normal)
    }

    func testReviewOpensTheFirstChangeWithoutAReason() {
        open(was: before, after)
        run("review")
        XCTAssertEqual(engine.margin.opened?.index, 0)
        XCTAssertNil(engine.margin.edit, "with the keyboard in the text")
        let changes = doc.changesSinceLastNamedSnapshot()
        doc.setReason("Warmer", for: changes[0], among: changes)
        run("review")
        XCTAssertEqual(engine.margin.opened?.index, 1)
        XCTAssertEqual(engine.explainedChanges, ExplainedChanges(total: 2, explained: 1))
        doc.setReason("It needed one", for: changes[1], among: changes)
        run("review")
        XCTAssertEqual(engine.margin.opened?.index, 0, "all explained: from the top")
        XCTAssertEqual(engine.explainedChanges, ExplainedChanges(total: 2, explained: 2))
    }

    func testReviewSaysWhenThereIsNothingToShow() {
        open("Some text.")
        run("review")
        XCTAssertEqual(engine.message, "No saved version to compare with yet. Save one with ⌘S.")
        XCTAssertNil(engine.explainedChanges)
        run("w v1")
        run("review")
        XCTAssertEqual(engine.message, "No changes since “v1”")
    }
}

/// The strip in the editor, in a window.
@MainActor
final class SaveStripInTheEditorTests: XCTestCase {
    private var window: NSWindow!
    private var doc: Thesis.Document!
    private var manager: DocumentManager!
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

    private func settle(_ seconds: Double = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func open(width: CGFloat = 1100) throws {
        doc = Thesis.Document(title: "Strip")
        doc.content = text
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        manager = DocumentManager(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        window.contentView = NSHostingView(rootView: EditorView(document: doc, panelFits: false).environmentObject(manager))
        window.makeKeyAndOrderFront(nil)
        settle(0.4)
        textView = try XCTUnwrap(find(ModalTextView.self, in: window.contentView!))
        window.makeFirstResponder(textView)
    }

    private func event(_ key: Character, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        let code: UInt16 = switch key { case "\r": 36; case "\u{1b}": 53; case "\t": 48; default: 0 }
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                windowNumber: window.windowNumber, context: nil, characters: String(key),
                                charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: code)!
    }

    private func type(_ keys: String) { for key in keys { window.firstResponder?.keyDown(with: event(key)) } }

    /// What File ▸ Save Snapshot… does.
    private func commandS() { manager.menu.send(.save) }

    private var isInStrip: Bool { (window.firstResponder as? NSTextView)?.isFieldEditor == true }

    func testCommandSIsInTheFileMenu() throws {
        let file = try XCTUnwrap(NSApp.mainMenu?.items.first { $0.title == "File" }?.submenu)
        let item = try XCTUnwrap(file.items.first { $0.title == "Save Version…" })
        XCTAssertEqual(item.keyEquivalent, "s")
        XCTAssertEqual(item.keyEquivalentModifierMask, .command)
    }

    func testANameAndTheThinkingAreTypedAndSaved() throws {
        try open()
        commandS()
        settle()
        XCTAssertTrue(isInStrip)
        type("Second draft")
        settle(0.05)
        XCTAssertEqual(doc.snapshotDraft.name, "Second draft", "the suggested name is typed over")
        type("\r")
        settle()
        type("Who notices")
        type("\r")
        settle()
        XCTAssertEqual(doc.latestNamedSnapshot?.name, "Second draft")
        XCTAssertEqual(doc.latestNamedSnapshot?.note, "Who notices")
        XCTAssertTrue(doc.snapshotDraft.isEmpty)
        XCTAssertTrue(window.firstResponder === textView, "the keyboard is back in the text")
        XCTAssertEqual(textView.string, text)
    }

    func testKeysTypedStraightAfterOpeningGoToTheStrip() throws {
        try open()
        commandS()
        type("dpdd x")          // in the text these would delete
        settle(0.3)
        XCTAssertEqual(textView.string, text)
        XCTAssertEqual(doc.snapshotDraft.name, "dpdd x")
    }

    func testEscClosesAndWhatWasTypedIsThereNextTime() throws {
        try open()
        commandS()
        settle()
        type("Half")
        type("\t")
        settle()
        type("A thought")
        type("\u{1b}")
        XCTAssertTrue(window.firstResponder === textView, "at once, so the next key is a command again")
        settle()
        XCTAssertNil(textView.engine?.saveStrip)
        XCTAssertNil(doc.latestNamedSnapshot)
        commandS()
        settle()
        type(" done")
        settle(0.05)
        XCTAssertEqual(doc.snapshotDraft.name, "Half done", "carried on from its end")
        type("\t")
        settle()
        type(" more")
        settle(0.05)
        XCTAssertEqual(doc.snapshotDraft.thinking, "A thought more")
    }

    func testASuggestedNameIsNotKept() throws {
        try open()
        commandS()
        settle()
        type("\t")
        settle()
        type("\u{1b}")
        settle()
        XCTAssertTrue(doc.snapshotDraft.isEmpty)
    }

    func testReturnTwiceSavesUnderTheSuggestedName() throws {
        try open()
        commandS()
        settle()
        type("\r")
        settle()
        XCTAssertNil(doc.latestNamedSnapshot, "the thinking comes next")
        type("\r")
        settle()
        XCTAssertNotNil(doc.latestNamedSnapshot)
    }

    func testABlankNameIsAskedForAndNothingIsSaved() throws {
        try open()
        commandS()
        settle()
        type(" ")
        type("\r")
        settle()
        XCTAssertTrue(isInStrip)
        _ = window.performKeyEquivalent(with: event("\r", .command))
        settle()
        XCTAssertNil(doc.latestNamedSnapshot)
        XCTAssertEqual(textView.engine?.saveStrip, .inStrip)
    }

    func testCommandReturnSavesFromTheName() throws {
        try open()
        commandS()
        settle()
        type("Quick")
        XCTAssertTrue(window.performKeyEquivalent(with: event("\r", .command)))
        settle()
        XCTAssertEqual(doc.latestNamedSnapshot?.name, "Quick")
    }

    func testTheTextStaysPutAndCanBeEditedWithTheStripOpen() throws {
        try open()
        let before = textView.enclosingScrollView!.contentView.bounds.origin
        let line = textView.layoutManager!.lineFragmentRect(forGlyphAt: 34, effectiveRange: nil)
        let height = textView.enclosingScrollView!.frame.height
        commandS()
        settle()
        XCTAssertEqual(textView.enclosingScrollView!.contentView.bounds.origin, before)
        XCTAssertEqual(textView.layoutManager!.lineFragmentRect(forGlyphAt: 34, effectiveRange: nil), line)
        XCTAssertLessThan(textView.enclosingScrollView!.frame.height, height - 60, "under the page, not over it")
        type("Kept")
        window.makeFirstResponder(textView)
        settle()
        XCTAssertEqual(textView.engine?.saveStrip, .elsewhere)
        type("dw")
        XCTAssertEqual(textView.string, "is here now. Two is here now.\nThree is here now.")
        commandS()
        settle()
        XCTAssertTrue(isInStrip)
        XCTAssertEqual(doc.snapshotDraft.name, "Kept")
    }

    func testClickingTheTextTakesTheKeyboardFromTheStrip() throws {
        try open()
        commandS()
        settle()
        type("Kept")
        let point = textView.convert(NSPoint(x: textView.textContainerOrigin.x + 60, y: textView.textContainerOrigin.y + 8), to: nil)
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        // As the window does with a click on the text, once the app is active.
        NSApp.postEvent(mouse(.leftMouseUp), atStart: false)
        window.makeFirstResponder(textView)
        textView.mouseDown(with: mouse(.leftMouseDown))
        settle()
        XCTAssertTrue(window.firstResponder === textView)
        XCTAssertEqual(textView.engine?.saveStrip, .elsewhere, "still open")
        XCTAssertEqual(doc.snapshotDraft.name, "Kept")
    }

    func testSavingWhileRenamingGoesToTheStrip() throws {
        try open()
        manager.requestName(for: doc)
        settle(0.3)
        commandS()
        settle(0.3)
        XCTAssertEqual(textView.engine?.saveStrip, .inStrip)
        XCTAssertTrue(isInStrip)
    }

    func testOptionReturnStartsANewLineInTheThinking() throws {
        try open()
        commandS()
        settle()
        type("Name\r")
        settle()
        type("One")
        window.firstResponder?.keyDown(with: event("\r", .option))
        type("Two")
        settle()
        XCTAssertNil(doc.latestNamedSnapshot)
        XCTAssertEqual(doc.snapshotDraft.thinking, "One\nTwo")
        type("\r")
        settle()
        XCTAssertEqual(doc.latestNamedSnapshot?.note, "One\nTwo")
    }

    func testItSavesFromPreview() throws {
        try open()
        textView.engine?.pageViewRequest = .preview
        settle(1.6)
        commandS()
        settle()
        XCTAssertTrue(isInStrip)
        type("Read through\r")
        settle()
        type("\r")
        settle()
        XCTAssertEqual(doc.latestNamedSnapshot?.name, "Read through")
        XCTAssertFalse(window.firstResponder === textView, "still reading")
    }

    func testItOpensOverChangesAndGivesTheKeyboardBackToIt() throws {
        try open()
        doc.takeSnapshot(name: "v1")
        doc.content += " Four."
        textView.engine?.pageViewRequest = .changes
        settle(1.6)
        commandS()
        settle()
        XCTAssertTrue(isInStrip)
        type("\u{1b}")
        settle()
        let responder = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertFalse(responder === textView)
        XCTAssertFalse(responder.isFieldEditor)
    }
}
