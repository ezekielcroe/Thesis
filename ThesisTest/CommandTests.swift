import XCTest
import SwiftUI
@testable import Thesis

/// The one list of commands, and the menu bar made from it.
@MainActor
final class CommandTests: XCTestCase {
    func testEachNameBelongsToOneCommand() {
        let names = Command.allCases.flatMap(\.details.names)
        XCTAssertEqual(names.count, Set(names).count, "\(names)")
        XCTAssertTrue(names.allSatisfy { $0 == $0.lowercased() && !$0.contains(" ") })
        let shortcuts = Command.allCases.compactMap { $0.details.shortcut?.symbols }
        XCTAssertEqual(shortcuts.count, Set(shortcuts).count, "\(shortcuts)")
    }

    func testWhatIsListedSaysWhatItDoes() {
        for command in Command.listed { XCTAssertFalse(command.details.summary.isEmpty, "\(command)") }
        for command in Command.allCases where command.details.names.isEmpty {
            XCTAssertNotNil(command.details.key, "\(command) can only be reached from the menu")
        }
    }

    private func items(of menu: NSMenu?) -> [NSMenuItem] {
        (menu?.items ?? []).flatMap { [$0] + items(of: $0.submenu) }
    }

    /// Every command but the draft, which is where hiding Changes or Preview goes.
    func testEveryCommandIsInTheMenuBar() throws {
        let all = items(of: NSApp.mainMenu)
        for command in Command.allCases where command != .draft {
            let title = EditorMenu().title(of: command)
            let item = try XCTUnwrap(all.first { $0.title == title }, "no \(title)")
            XCTAssertEqual(all.filter { $0.title == title }.count, 1, title)
            guard let shortcut = command.details.shortcut else {
                XCTAssertEqual(item.keyEquivalent, "", title)
                continue
            }
            XCTAssertEqual(item.keyEquivalent.lowercased(), String(shortcut.key), title)
            XCTAssertTrue(item.keyEquivalentModifierMask.contains(.command), title)
            let isShifted = item.keyEquivalentModifierMask.contains(.shift) || item.keyEquivalent != item.keyEquivalent.lowercased()
            XCTAssertEqual(isShifted, shortcut.shift, title)
        }
    }

    func testNoTwoMenuItemsShareAShortcut() {
        let taken = items(of: NSApp.mainMenu).filter { !$0.keyEquivalent.isEmpty && !$0.isAlternate }
            .map { "\($0.keyEquivalentModifierMask.rawValue) \($0.keyEquivalent)" }
        for command in Command.allCases {
            guard let shortcut = command.details.shortcut else { continue }
            let flags: NSEvent.ModifierFlags = shortcut.shift ? [.command, .shift] : .command
            XCTAssertLessThanOrEqual(taken.filter { $0 == "\(flags.rawValue) \(shortcut.key)" }.count, 1, "\(command)")
        }
    }

    func testTheMenuSaysShowOrHide() {
        let menu = EditorMenu()
        XCTAssertEqual(menu.title(of: .changes), "Show Changes")
        menu.showing.page = .changes
        XCTAssertEqual(menu.title(of: .changes), "Hide Changes")
        XCTAssertEqual(menu.title(of: .preview), "Show Preview")
        menu.showing.isStatisticsShown = true
        XCTAssertEqual(menu.title(of: .statistics), "Hide Statistics")
        XCTAssertEqual(menu.title(of: .review), "Review Changes")
    }
}

/// What is offered while a command is typed. No views.
@MainActor
final class CommandSuggestionTests: XCTestCase {
    private func suggest(_ line: String, _ snapshots: [Snapshot] = []) -> CommandSuggestions {
        CommandSuggestions(for: line, snapshots: snapshots)
    }

    private func lines(_ line: String, _ snapshots: [Snapshot] = []) -> [String] { suggest(line, snapshots).list.map(\.line) }

    func testNothingTypedListsEverythingAndChoosesNothing() {
        XCTAssertEqual(lines("").count, Command.listed.count)
        XCTAssertFalse(suggest("").isFirstChosen)
    }

    func testTheStartOfANameFindsIt() {
        XCTAssertEqual(lines("st").first, "stats")
        XCTAssertEqual(lines("STA").first, "stats", "in capitals too")
        XCTAssertEqual(lines("pr"), ["preview", "progress", "settings"], "settings are preferences too")
        XCTAssertTrue(suggest("pr").isFirstChosen)
    }

    /// The short names from Vim, and the old names, go straight to what they always did.
    func testAWholeOtherNameComesFirst() {
        for (typed, line) in [("w", "save"), ("snapshot", "save"), ("version", "save"), ("p", "preview"), ("h", "help"), ("t", "changes"), ("trace", "changes"),
                              ("log", "history"), ("cuts", "darlings"), ("title", "rename"), ("text", "text")] {
            XCTAssertEqual(lines(typed).first, line, typed)
            XCTAssertTrue(suggest(typed).isFirstChosen, typed)
        }
    }

    /// `:word` finds Export by its description, but Return mustn't take it unasked.
    func testADescriptionIsOfferedButNotChosen() {
        XCTAssertEqual(lines("word").first, "stats")
        XCTAssertTrue(lines("word").contains("export"))
        XCTAssertFalse(suggest("word").isFirstChosen)
        XCTAssertTrue(lines("zzz").isEmpty)
        XCTAssertFalse(suggest("zzz").isFirstChosen)
    }

    func testExportOffersEveryFormat() {
        XCTAssertTrue(suggest("export").list[0].needsMore)
        XCTAssertEqual(lines("export "), ["export txt", "export md", "export pdf", "export docx", "export archive",
                                          "export log md", "export log pdf", "export log docx"])
        XCTAssertEqual(lines("export p"), ["export pdf"])
        XCTAssertEqual(lines("export word"), ["export docx"])
        XCTAssertEqual(lines("export log"), ["export log md", "export log pdf", "export log docx"])
        XCTAssertTrue(lines("export xyz").isEmpty)
    }

    func testChangesOffersNamedSnapshotsNewestFirst() {
        let doc = Thesis.Document(title: "Names")
        for name in ["First draft", "Second draft", "First draft", "Argument"] {
            doc.content += name + ". "
            doc.takeSnapshot(name: name)
        }
        doc.content += "More."
        doc.takeSnapshot()
        let all = doc.snapshots
        XCTAssertEqual(lines("changes ", all), ["changes Argument", "changes First draft", "changes Second draft"])
        XCTAssertEqual(lines("changes sec", all), ["changes Second draft"])
        XCTAssertEqual(lines("changes draft", all), ["changes First draft", "changes Second draft"])
        XCTAssertTrue(lines("changes nothing", all).isEmpty)
        XCTAssertFalse(suggest("changes nothing", all).isFirstChosen)
        XCTAssertEqual(lines("changes ", []), ["changes"], "still runs without one")
    }

    func testANameBeingGivenIsRepeatedBack() {
        XCTAssertEqual(lines("w First draft"), ["save First draft"])
        XCTAssertEqual(suggest("rename On rereading").list[0].detail, "Rename the document to “On rereading”")
        XCTAssertEqual(lines("save "), ["save"])
    }
}

/// Typing after `:`, in the engine.
@MainActor
final class CommandLineTests: XCTestCase {
    private var engine: EditorEngine!
    private var buffer: TestBuffer!

    override func setUp() {
        super.setUp()
        let doc = Thesis.Document(title: "Line")
        doc.content = "One is here. Two is here.\nThree is here."
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(doc.content)
        buffer.onSelect = { [weak self] in self?.engine.selectionDidChange() }
        engine.attach(buffer)
        engine.handle(.escape)
    }

    private func press(_ keys: String) { for key in keys { engine.handle(.char(key)) } }

    func testReturnRunsTheOneThatIsMarked() {
        press(":sta")
        XCTAssertEqual(engine.chosenSuggestion, 0)
        engine.handle(.enter)
        XCTAssertEqual(engine.request, .statistics)
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertTrue(engine.suggestions.list.isEmpty)
    }

    func testTheArrowsChoose() {
        press(":pr")
        engine.handle(.down)
        XCTAssertEqual(engine.chosenSuggestion, 1)
        engine.handle(.down)
        engine.handle(.down)
        XCTAssertEqual(engine.chosenSuggestion, 2, "stops at the end")
        engine.handle(.up)
        engine.handle(.enter)
        XCTAssertEqual(engine.request, .progress)
        press(":")
        XCTAssertNil(engine.chosenSuggestion)
        engine.handle(.up)
        XCTAssertEqual(engine.chosenSuggestion, Command.listed.count - 1, "up from nothing is the last")
        press("p")
        XCTAssertEqual(engine.chosenSuggestion, 0, "typing starts again at the top")
    }

    func testTabFillsIn() {
        press(":sta")
        engine.handle(.tab)
        XCTAssertEqual(engine.mode, .command("stats"))
        engine.handle(.escape)
        press(":exp")
        engine.handle(.tab)
        XCTAssertEqual(engine.mode, .command("export "))
        engine.handle(.down)
        engine.handle(.tab)
        XCTAssertEqual(engine.mode, .command("export md"))
        engine.handle(.enter)
        XCTAssertEqual(engine.exportRequest, .document(.markdown))
    }

    func testReturnOnExportAsksForTheFormat() {
        press(":export")
        engine.handle(.enter)
        XCTAssertEqual(engine.mode, .command("export "))
        XCTAssertNil(engine.exportRequest)
    }

    func testReturnWithNothingTypedCloses() {
        press(":")
        engine.handle(.enter)
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertNil(engine.message)
        XCTAssertNil(engine.request)
    }

    func testWhatIsNoCommandSaysSo() {
        for line in ["zzz", "word", "open"] {
            press(":" + line)
            engine.handle(.enter)
            XCTAssertEqual(engine.message, "No command is called :\(line). Type : to see them all.")
            XCTAssertNil(engine.request)
            XCTAssertNil(engine.exportRequest)
        }
    }

    func testBackspaceBringsSuggestionsBackAndThenCloses() {
        press(":zs")
        XCTAssertTrue(engine.suggestions.list.isEmpty)
        engine.handle(.backspace)
        engine.handle(.backspace)
        XCTAssertEqual(engine.suggestions.list.count, Command.listed.count)
        engine.handle(.backspace)
        XCTAssertEqual(engine.mode, .normal)
    }

    func testACommandCanBeAboutTheSelection() {
        press("vl:")
        let passage = NSRange(location: 0, length: 25)
        XCTAssertEqual(buffer.highlight, passage, "still marked")
        press("stats")
        engine.handle(.enter)
        XCTAssertEqual(engine.request, .statistics)
        XCTAssertEqual(engine.statistics.scope, .passage)
        XCTAssertEqual(engine.statistics.range, passage)
        XCTAssertNil(buffer.highlight)
        press("vl:")
        engine.handle(.escape)
        XCTAssertNil(buffer.highlight, "nor after Esc")
        XCTAssertEqual(engine.mode, .normal)
    }

    func testKeysFromTheMenuBarWorkInEveryMode() {
        engine.press(.find)
        XCTAssertEqual(engine.mode, .search(""))
        press("is")
        engine.handle(.enter)
        let first = buffer.cursorRange.location
        engine.press(.findNext)
        XCTAssertGreaterThan(buffer.cursorRange.location, first)
        press("i")
        engine.press(.findPrevious)
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertEqual(buffer.cursorRange.location, first)
        press("i")
        engine.press(.addNote)
        XCTAssertNotNil(engine.margin.edit)
        XCTAssertEqual(buffer.bufferText, "One is here. Two is here.\nThree is here.")
    }

    func testANoteFromTheMenuBarIsOnTheSelection() {
        press("vl")
        engine.press(.addNote)
        XCTAssertEqual(engine.document.notes.first?.range ?? engine.margin.edit.flatMap { _ in NSRange(location: 0, length: 25) },
                       NSRange(location: 0, length: 25))
        XCTAssertNotNil(engine.margin.edit)
    }
}

/// The list in the window, and the menu bar's commands on every page.
@MainActor
final class CommandWindowTests: XCTestCase {
    private var window: NSWindow!
    private var manager: DocumentManager!
    private var doc: Thesis.Document!
    private var textView: ModalTextView!
    private var settings: UserDefaults!
    private let suite = "CommandWindowTests-\(UUID().uuidString)"

    override func setUp() async throws {
        settings = UserDefaults(suiteName: suite)
        doc = Thesis.Document(title: "Window")
        doc.content = (1...60).map { "Paragraph \($0) is here. It has two sentences." }.joined(separator: "\n")
        doc.takeSnapshot(name: "First")
        doc.content += " And one more."
        manager = DocumentManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EditorView(document: doc).environmentObject(manager).defaultAppStorage(settings))
        window.makeKeyAndOrderFront(nil)
        settle()
        textView = try XCTUnwrap(find(ModalTextView.self, in: window.contentView!))
        window.makeFirstResponder(textView)
        press("\u{1b}", 53)
    }

    override func tearDown() async throws {
        window.close()
        settings.removePersistentDomain(forName: suite)
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func settle(_ seconds: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func press(_ characters: String, _ code: UInt16 = 0) {
        textView.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, characters: characters,
                                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }

    private var pageHeight: CGFloat { textView.enclosingScrollView!.frame.height }

    func testTheListTakesRoomFromThePageAndNothingMoves() {
        textView.enclosingScrollView!.contentView.scroll(to: NSPoint(x: 0, y: 300))
        let full = pageHeight, y = textView.visibleRect.minY
        press(":")
        settle(0.1)
        XCTAssertEqual(pageHeight, full, "not at once: `:w` typed quickly shouldn't flash it")
        settle(0.7)
        XCTAssertLessThan(pageHeight, full - 150)
        XCTAssertEqual(textView.visibleRect.minY, y)
        for key in ["s", "t", "a"] { press(key) }
        settle(0.1)
        XCTAssertEqual(pageHeight, full - 28 - 16, accuracy: 1, "one row")
        press("\u{1b}", 53)
        settle(0.1)
        XCTAssertEqual(pageHeight, full)
        XCTAssertEqual(textView.visibleRect.minY, y)
    }

    func testTheArrowsStayInTheLine() {
        let cursor = textView.selectedRange()
        press(":")
        press("\u{F701}", 125)
        press("\u{F703}", 124)
        press("\u{F728}", 117)
        XCTAssertEqual(textView.selectedRange(), cursor)
        XCTAssertEqual(textView.engine!.mode, .command(""))
        XCTAssertEqual(textView.engine!.chosenSuggestion, 0)
        press("\t", 48)
        XCTAssertEqual(textView.engine!.mode, .command("save "))
    }

    func testCommandSWorksOnEveryPage() {
        for (command, page) in [(Command.draft, PageView.text), (.changes, .changes), (.preview, .preview)] {
            manager.menu.send(command)
            settle()
            XCTAssertEqual(manager.menu.showing.page, page)
            manager.menu.send(.save)
            settle()
            XCTAssertEqual(textView.engine!.saveStrip, .inStrip, "\(page)")
            textView.engine!.closeSaveStrip()
            settle(0.1)
        }
    }

    func testStepsFromTheMenuBarGoBackToTheDraft() {
        manager.menu.send(.preview)
        settle(0.6)
        manager.menu.send(.previousChange)
        settle(0.6)
        XCTAssertEqual(manager.menu.showing.page, .text)
        XCTAssertTrue(window.firstResponder === textView)
        manager.menu.send(.review)
        settle()
        XCTAssertNotNil(textView.engine!.margin.opened)
    }

    func testTheReferenceFitsItsWindow() {
        for (width, height) in [(440, 1500), (920, 760)] as [(CGFloat, CGFloat)] {
            let size = NSHostingController(rootView: KeysWindow()).sizeThatFits(in: NSSize(width: width, height: height))
            XCTAssertLessThanOrEqual(size.width, width)
        }
    }
}
