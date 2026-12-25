import XCTest
import SwiftUI
@testable import Thesis

/// What Statistics is about, and how it follows the text. No views.
@MainActor
final class StatisticsFocusTests: XCTestCase {
    private var engine: EditorEngine!
    private var buffer: TestBuffer!
    private var focus: StatisticsFocus { engine.statistics }

    private func open(_ text: String) {
        let doc = Thesis.Document(title: "Figures")
        doc.content = text
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(text)
        buffer.onSelect = { [weak self] in self?.engine.selectionDidChange() }
        engine.attach(buffer)
        engine.handle(.escape)
        engine.selectionDidChange()
    }

    private func press(_ keys: String) { for key in keys { engine.handle(.char(key)) } }

    func testItFollowsTheCursor() {
        open("One is here. Two is here.\nThree is here.")
        XCTAssertNil(focus.range, "the whole document to begin with")
        focus.scope = .paragraph
        XCTAssertEqual(focus.range, NSRange(location: 0, length: 25))
        XCTAssertEqual(focus.sentence, NSRange(location: 0, length: 12))
        buffer.cursorRange = NSRange(location: 30, length: 0)
        XCTAssertEqual(focus.range, NSRange(location: 26, length: 14))
        XCTAssertEqual(focus.sentence, NSRange(location: 26, length: 14))
    }

    func testAPassageOutlivesTheSelection() {
        open("One is here. Two is here. Three is here.")
        press("vl")
        engine.openStatistics()
        XCTAssertEqual(focus.scope, .passage)
        let passage = focus.range
        XCTAssertEqual(passage, NSRange(location: 0, length: 25))
        engine.jump(to: NSRange(location: 13, length: 12))
        XCTAssertEqual(engine.mode, .normal)
        XCTAssertEqual(focus.range, passage, "going to a result keeps it")
        XCTAssertEqual(focus.sentence, NSRange(location: 13, length: 12))
    }

    func testAPassageStaysOnItsWords() {
        open("One is here. Two is here. Three is here.")
        focus.selected(NSRange(location: 13, length: 12))
        focus.textEdited(location: 0, removed: 0, inserted: 5)
        XCTAssertEqual(focus.passage, NSRange(location: 18, length: 12))
        focus.textEdited(location: 20, removed: 2, inserted: 6)
        XCTAssertEqual(focus.passage, NSRange(location: 18, length: 16))
        focus.textEdited(location: 10, removed: 40, inserted: 0)
        XCTAssertNil(focus.passage, "it has been cut")
    }

    func testOpeningItWithoutASelectionKeepsWhatItWasAbout() {
        open("One is here.\nTwo is here.")
        focus.scope = .paragraph
        engine.openStatistics()
        XCTAssertEqual(focus.scope, .paragraph)
        XCTAssertEqual(engine.request, .statistics)
    }

    func testAResultBeyondTheEndOfTheTextIsNotGoneTo() {
        open("Short text.")
        engine.jump(to: NSRange(location: 400, length: 20))
        XCTAssertLessThanOrEqual(buffer.cursorRange.location, 11)
    }
}

/// The side pane in a window: History, and Statistics over it.
@MainActor
final class SidePaneTests: XCTestCase {
    private var window: NSWindow!
    private var doc: Thesis.Document!
    private var manager: DocumentManager!
    private var textView: ModalTextView!
    /// Settings of the test's own: the app's belong to the writer.
    private var settings: UserDefaults!
    private let suite = "SidePaneTests-\(UUID().uuidString)"
    private let long = "This is by far the longest sentence of them all, and it goes on for quite some time before it stops."

    override func setUp() {
        super.setUp()
        settings = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        window?.close()
        settings.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func settle(_ seconds: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func open() throws {
        doc = Thesis.Document(title: "Pane")
        doc.content = "One is here. Two is here.\n\(long)\nThree is here now."
        doc.takeSnapshot(name: "First")
        doc.content += " And four."
        manager = DocumentManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EditorView(document: doc)
            .environmentObject(manager).defaultAppStorage(settings))
        window.makeKeyAndOrderFront(nil)
        settle()
        textView = try XCTUnwrap(find(ModalTextView.self, in: window.contentView!))
        window.makeFirstResponder(textView)
        textView.keyDown(with: key("\u{1b}", code: 53))
    }

    private func key(_ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    /// What the menu bar does (CommandTests has the shortcuts).
    private func ask(_ command: Command) {
        manager.menu.send(command)
        settle()
    }

    private var wantsHistory: Bool { settings.bool(forKey: PaneLayout.showPanelKey) }
    private var wantsStatistics: Bool { settings.bool(forKey: PaneLayout.showStatisticsKey) }

    func testTheMenuBarShowsAndHidesThePages() throws {
        try open()
        for (command, name) in [(Command.changes, "Changes"), (.preview, "Preview")] {
            ask(command)
            XCTAssertNotNil(find(PreviewTextView.self, in: window.contentView!), name)
            XCTAssertFalse(window.firstResponder === textView, name)
            ask(command)
            XCTAssertNil(find(PreviewTextView.self, in: window.contentView!), name)
            XCTAssertTrue(window.firstResponder === textView, name)
        }
    }

    func testTheMenuBarShowsAndHidesThePanes() throws {
        try open()
        ask(.history)
        XCTAssertTrue(wantsHistory)
        ask(.statistics)
        XCTAssertTrue(wantsStatistics)
        XCTAssertTrue(wantsHistory, "still there under it")
        ask(.statistics)
        XCTAssertFalse(wantsStatistics)
        XCTAssertTrue(wantsHistory, "back to History")
        ask(.history)
        XCTAssertFalse(wantsHistory)
    }

    func testAskingForHistoryLeavesStatistics() throws {
        try open()
        textView.engine!.request = .statistics
        settle()
        XCTAssertTrue(wantsStatistics)
        XCTAssertFalse(wantsHistory)
        textView.engine!.panelRequest = .darlings
        settle()
        XCTAssertFalse(wantsStatistics)
        XCTAssertTrue(wantsHistory)
    }

    func testWithTextSelectedItOpensOnTheSelectionBeforeItCloses() throws {
        try open()
        ask(.statistics)
        textView.keyDown(with: key("v"))
        settle(0.1)
        XCTAssertEqual(textView.engine!.mode, .visual)
        ask(.statistics)
        XCTAssertTrue(wantsStatistics)
        XCTAssertEqual(textView.engine!.statistics.scope, .passage)
        ask(.statistics)
        XCTAssertFalse(wantsStatistics)
    }

    func testTheKeyboardStaysInTheText() throws {
        try open()
        ask(.statistics)
        XCTAssertTrue(window.firstResponder === textView)
        textView.keyDown(with: key("j"))
        settle(0.1)
        XCTAssertGreaterThan(textView.selectedRange().location, 0)
    }

    /// The pane takes no more width than it is given, whatever is in it.
    func testTheFiguresFitTheNarrowestPane() {
        let words = "Incomprehensibilities notwithstanding, internationalisation remains uncharacteristically straightforward here. "
        let texts = ["", "One.", String(repeating: words, count: 400), (1...300).map { "The \($0) of them went. " }.joined()]
        for text in texts {
            let figures = StatisticsFigures(statistics: ProseStatistics(text: text), sentence: nil,
                                            actions: StatisticsActions(jump: { _ in }, findWord: { _ in }, say: { _ in }, close: {}))
            let size = NSHostingController(rootView: figures).sizeThatFits(in: NSSize(width: PaneLayout.panelWidth, height: 600))
            XCTAssertLessThanOrEqual(size.width, PaneLayout.panelWidth, String(text.prefix(20)))
        }
    }

    /// A window too narrow for the panes hides them, and they come back when it widens.
    func testThePanesComeBackWhenTheWindowWidensAgain() throws {
        for key in [PaneLayout.showPanelKey, PaneLayout.showStatisticsKey] {
            settings.set(false, forKey: PaneLayout.showPanelKey)
            settings.set(false, forKey: PaneLayout.showStatisticsKey)
            settings.set(true, forKey: key)
            let manager = DocumentManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            manager.createNewDocument()
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 700),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ContentView().environmentObject(manager).defaultAppStorage(settings))
            window.makeKeyAndOrderFront(nil)
            settle()
            var page: CGFloat { find(ModalTextView.self, in: window.contentView!)?.enclosingScrollView?.frame.width ?? 0 }
            let wide = page
            XCTAssertLessThan(wide, 800, "both panes are open")
            for width in [900, 700, 480, 700, 900] as [CGFloat] {
                window.setContentSize(NSSize(width: width, height: 700))
                settle()
                XCTAssertTrue(settings.bool(forKey: key), "\(key) at \(width)")
                if width < 760 { XCTAssertEqual(page, width, accuracy: 1, "only the text at \(width)") }
            }
            window.setContentSize(NSSize(width: 1240, height: 700))
            settle()
            XCTAssertEqual(page, wide, accuracy: 1, "\(key) is back")
            window.close()
        }
    }
}
