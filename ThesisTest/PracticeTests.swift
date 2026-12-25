import XCTest
@testable import Thesis

/// Follows Help ▸ Practice as it is written, one key at a time. A lesson that asks for
/// something the editor doesn't do fails here.
@MainActor
final class PracticeTests: XCTestCase {
    private var doc: Thesis.Document!
    private var engine: EditorEngine!
    private var buffer: TestBuffer!

    override func setUp() async throws {
        doc = Practice.document()
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(doc.content)
        buffer.onSelect = { [weak self] in self?.engine.selectionDidChange() }
        buffer.onChange = { [weak self] in self?.reportEdit() }
        engine.attach(buffer)
    }

    /// What the text view tells the document after an edit, so that notes and reasons move.
    private func reportEdit() {
        let old = doc.content as NSString, new = buffer.bufferText as NSString
        guard old != new else { return }
        let shorter = min(old.length, new.length)
        var head = 0, tail = 0
        while head < shorter, old.character(at: head) == new.character(at: head) { head += 1 }
        while tail < shorter - head, old.character(at: old.length - 1 - tail) == new.character(at: new.length - 1 - tail) { tail += 1 }
        doc.content = new as String
        doc.applyEdit(location: head, removed: old.length - head - tail, inserted: new.length - head - tail, newText: new as String)
        engine.textDidChange()
    }

    private func press(_ keys: String) { for key in keys { engine.handle(.char(key)) } }

    private func here(_ kind: UnitKind) -> String {
        TextUnits(buffer.bufferText).unit(kind, at: buffer.cursorRange.location)?.text ?? ""
    }

    /// Presses `key` until `isThere`, as in “Press j until you reach…”.
    private func press(_ key: String, until isThere: () -> Bool, line: UInt = #line) {
        for _ in 0..<80 where !isThere() { press(key) }
        XCTAssertTrue(isThere(), "\(key) never got there. At: \(here(.sentence))", line: line)
    }

    private func goToParagraph(_ start: String, line: UInt = #line) {
        press("j", until: { here(.paragraph).hasPrefix(start) }, line: line)
    }

    private func goToSentence(_ start: String, with key: String = "l", line: UInt = #line) {
        press(key, until: { here(.sentence).hasPrefix(start) }, line: line)
    }

    // MARK: What is in it to begin with

    func testItOpensWithSomethingToLookBackOn() {
        XCTAssertEqual(doc.snapshots.map(\.name), ["First draft", nil])
        let changes = doc.changesSinceLastNamedSnapshot()
        XCTAssertEqual(changes.map(\.kind), [.cut, .reworded])
        XCTAssertEqual(doc.openReasons(for: changes), ["If a good deal could be said, say it.", nil])
        XCTAssertEqual(doc.notes.map(\.anchorText), [Practice.questioned])
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertEqual(Practice.text.components(separatedBy: Practice.revised).count, 2)
    }

    /// The tint covers one whole sentence, with its number.
    func testTheTintCoversOneInstructionAtATime() {
        for sentence in TextUnits(Practice.text).sentences {
            XCTAssertNotNil(sentence.text.rangeOfCharacter(from: .letters), sentence.text)
            // A sentence that starts with a key is taken as part of the one before it.
            XCTAssertNil(sentence.text.range(of: #"[^0-9][.] `"#, options: .regularExpression), sentence.text)
        }
    }

    /// It isn't the writer's work, so Progress has nothing to add up.
    func testItIsNotWordsWritten() {
        XCTAssertEqual(doc.activity?.map(\.isBaseline), [true, true])
    }

    // MARK: The lessons, in order

    func testEachLessonDoesWhatItSays() throws {
        move(); write(); cutAndMove(); change(); leaveANote()
        lookBack()
        try saveAVersion()
        findTheRest()
    }

    private func move() {
        goToParagraph("The ferry")
        press("l"); XCTAssertTrue(here(.sentence).hasPrefix("In winter"))
        press("h"); XCTAssertEqual(here(.sentence), "The ferry leaves at six.")
        press("w"); XCTAssertEqual(here(.word), "ferry")
        press("b"); XCTAssertEqual(here(.word), "The")
        press("k"); XCTAssertTrue(here(.paragraph).hasPrefix("4."))
    }

    private func write() {
        goToParagraph("The man who sells")
        goToSentence("Mine is blue.")
        press("a"); XCTAssertEqual(engine.mode, .insert)
        buffer.type("It has a dent."); engine.handle(.escape)
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertTrue(here(.paragraph).hasSuffix("regulars. Mine is blue. It has a dent."))
    }

    private func cutAndMove() {
        goToParagraph("By the time we dock")
        press("ds")
        goToSentence("Then the gulls")
        press("p")
        XCTAssertEqual(here(.paragraph), "The engine starts with a cough. It is what it is. Then the gulls arrive. By the time we dock, the tea is cold and everyone is awake.")
        goToSentence("It is what it is.", with: "h")
        press("ds")
        let done = "The engine starts with a cough. Then the gulls arrive. By the time we dock, the tea is cold and everyone is awake."
        XCTAssertEqual(here(.paragraph), done)
        press("u"); XCTAssertTrue(here(.paragraph).contains("It is what it is."))
        press("ds"); XCTAssertEqual(here(.paragraph), done)
    }

    private func change() {
        goToParagraph("The top deck")
        press("w", until: { here(.word) == "utilised" })
        press("cw"); buffer.type("used"); engine.handle(.escape)
        press("w", until: { here(.word) == "utilised" })
        press(".")
        goToSentence("It should perhaps")
        press("cs"); buffer.type("I sit in the cabin."); engine.handle(.escape)
        XCTAssertEqual(here(.paragraph), "The top deck is used by people who smoke. The cabin is used by people who sleep. I sit in the cabin.")
    }

    private func leaveANote() {
        goToParagraph("1. The paragraph below has a question")
        press("]"); XCTAssertEqual(here(.sentence), Practice.questioned)
        engine.handle(.enter); XCTAssertNotNil(engine.margin.edit)
        engine.resolveMarginNote()
        XCTAssertTrue(doc.notes[0].resolved)
        press("l"); press("ms")
        engine.margin.write("Which shop?"); engine.leaveMargin()
        XCTAssertEqual(doc.notes.last?.text, "Which shop?")
        XCTAssertEqual(doc.notes.last?.anchorText, "The shop opens when the shopkeeper wakes up.")
    }

    private func lookBack() {
        func reason() -> String? { engine.marginEntries.first { $0.detail != nil }?.text }
        goToParagraph("1. The marks in the left margin")
        press(">")
        XCTAssertEqual(engine.margin.opened?.change.kind, .cut)
        XCTAssertEqual(reason(), "If a good deal could be said, say it.")
        press(">")
        XCTAssertEqual(engine.margin.opened?.change.kind, .reworded)
        XCTAssertEqual(reason(), "")
        engine.handle(.enter); engine.margin.write("The hour was padding."); engine.leaveMargin()
        XCTAssertEqual(reason(), "The hour was padding.")

        // Back up the page, through what lessons 2 to 4 changed.
        let changes = doc.changesSinceLastNamedSnapshot()
        XCTAssertGreaterThanOrEqual(changes.count, 7, "\(changes.map(\.kind))")
        for _ in 1..<changes.count { press("<") }
        XCTAssertEqual(engine.margin.opened?.index, 0)
        XCTAssertEqual(here(.sentence), "It has a dent.")
    }

    private func saveAVersion() throws {
        engine.openSaveStrip(); XCTAssertNotNil(engine.saveStrip)
        engine.saveSnapshot(name: "After practice")
        XCTAssertFalse(doc.isChanged)
        let cuts = doc.darlingsOutOfText.map(\.text)
        XCTAssertTrue(cuts.contains("It is what it is."), "\(cuts)")
        XCTAssertFalse(cuts.contains { $0.hasPrefix("By the time we dock") }, "it was moved")
        engine.putInRegister("It is what it is."); press("p")
        XCTAssertTrue(buffer.bufferText.contains("It is what it is."))
        press("u")
        let first = try XCTUnwrap(doc.snapshots.first { $0.name == "First draft" })
        XCTAssertTrue(doc.isChanged(since: first))
    }

    private func findTheRest() {
        press(":st"); XCTAssertEqual(engine.suggestions.list.first?.line, "stats")
        engine.handle(.enter); XCTAssertEqual(engine.request, .statistics)
        press("v"); XCTAssertEqual(engine.mode, .visual)
        press("l"); press(":stats"); engine.handle(.enter)
        XCTAssertEqual(engine.statistics.scope, .passage)
        press("/ferry"); engine.handle(.enter)
        let first = buffer.cursorRange.location
        press("n"); XCTAssertNotEqual(buffer.cursorRange.location, first)
        XCTAssertEqual(here(.word), "ferry")
    }
}

/// Opening it from Help or the start screen.
@MainActor
final class OpenPracticeTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ThesisPractice-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    func testItIsAddedToTheLibraryAndOpened() {
        let manager = DocumentManager(directory: directory)
        let mine = Thesis.Document(title: "Mine")
        manager.importDocuments([mine]) { _ in .skip }
        manager.openPractice()
        XCTAssertEqual(manager.documents.map(\.title), ["Practice", "Mine"])
        XCTAssertEqual(manager.selectedDocument?.title, "Practice")
        XCTAssertNil(manager.renaming, "the keyboard goes to the text, not to its name")
        XCTAssertEqual(mine.content, "")
    }

    func testOneNotYetStartedIsOpenedAgain() {
        let manager = DocumentManager(directory: directory)
        manager.openPractice()
        manager.selectedDocument = nil
        manager.openPractice()
        XCTAssertEqual(manager.documents.count, 1)
        XCTAssertNotNil(manager.selectedDocument)

        // It is still unused after quitting, which is when automatic versions are taken.
        manager.documents[0].takeSnapshot()
        manager.saveDocuments()
        let reopened = DocumentManager(directory: directory)
        reopened.openPractice()
        XCTAssertEqual(reopened.documents.count, 1)
    }

    func testAUsedOneIsLeftAloneAndAFreshCopyAdded() throws {
        let manager = DocumentManager(directory: directory)
        manager.openPractice()
        let used = try XCTUnwrap(manager.selectedDocument)
        used.content += " More."
        manager.openPractice()
        XCTAssertEqual(manager.documents.count, 2)
        XCTAssertEqual(manager.selectedDocument?.content, Practice.text)
        XCTAssertTrue(used.content.hasSuffix(" More."))
    }

    func testItIsInTheHelpMenu() {
        let help = NSApp.mainMenu?.items.first { $0.submenu?.items.contains { $0.title == "Keys and Commands" } ?? false }
        XCTAssertNotNil(help?.submenu?.items.first { $0.title == "Practice" })
    }
}

/// How a numbered line is split into sentences.
final class NumberedLineTests: XCTestCase {
    private func sentences(_ text: String) -> [String] { TextUnits(text).sentences.map(\.text) }

    func testTheNumberBelongsToTheFirstSentence() {
        XCTAssertEqual(sentences("1. Go home. Sleep."), ["1. Go home.", "Sleep."])
        XCTAssertEqual(sentences("12) Go home. Sleep."), ["12) Go home.", "Sleep."])
        XCTAssertEqual(sentences("## 1. Home"), ["## 1. Home"])
        XCTAssertEqual(sentences("> 3. Go home. Sleep."), ["> 3. Go home.", "Sleep."])
        XCTAssertEqual(sentences("One.\n2. Two is here. Three."), ["One.", "2. Two is here.", "Three."])
    }

    func testOtherShortSentencesStayAsTheyAre() {
        XCTAssertEqual(sentences("Yes. I went in 1987. It rained."), ["Yes.", "I went in 1987.", "It rained."])
        XCTAssertEqual(sentences("1."), ["1."])
        XCTAssertEqual(sentences("No. Go home."), ["No.", "Go home."])
    }
}
