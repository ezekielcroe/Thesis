import XCTest
import SwiftUI
@testable import Thesis

/// A document with a history, from a file, as only files have dates of their own.
@MainActor
private func document(_ text: String = "Now.", snapshots: [(text: String, at: Int, name: String?)] = [],
                      darlings: [(text: String, at: Int)] = [], notes: [(text: String, at: Int, resolved: Bool, place: Int, length: Int)] = []) throws -> Thesis.Document {
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    let date = { (minutes: Int) in ISO8601DateFormatter().string(from: start.addingTimeInterval(Double(minutes) * 60)) }
    let file: [String: Any] = [
        "id": UUID().uuidString, "title": "History", "content": text, "lastModified": date(0),
        "snapshots": snapshots.map { snapshot in
            var fields = ["id": UUID().uuidString, "content": snapshot.text, "timestamp": date(snapshot.at)]
            fields["name"] = snapshot.name
            return fields
        },
        "darlings": darlings.map { ["id": UUID().uuidString, "text": $0.text, "cutAt": date($0.at), "fingerprint": "x"] },
        "notes": notes.map { ["id": UUID().uuidString, "text": $0.text, "category": "note", "resolved": $0.resolved,
                              "location": $0.place, "length": $0.length, "anchorText": "words",
                              "createdAt": date(0), "updatedAt": date($0.at)] as [String: Any] }
    ]
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Thesis.Document.self, from: JSONSerialization.data(withJSONObject: file))
}

/// What the timeline holds, and in what order. No views.
@MainActor
final class TimelineTests: XCTestCase {
    private func names(_ rows: [TimelineRow]) -> [String] {
        rows.map { row in
            switch row {
            case .named(let snapshot): snapshot.name ?? ""
            case .automatic(let run): "\(run.count) automatic"
            case .darling(let darling): darling.text
            case .note(let note): note.text
            }
        }
    }

    func testSnapshotsAndDarlingsAreInOneOrderNewestFirst() throws {
        let doc = try document(snapshots: [("a", 0, "First"), ("b", 10, nil), ("c", 20, nil), ("d", 30, "Second"), ("e", 40, nil)],
                               darlings: [("cut early", 5), ("cut late", 25), ("cut since", 50)])
        XCTAssertEqual(names(Timeline.rows(for: doc)),
                       ["cut since", "1 automatic", "Second", "cut late", "2 automatic", "cut early", "First"])
    }

    func testWhatWasCutOnTheWayToASnapshotIsBelowIt() throws {
        // Files keep dates to the second, so the two are often the same.
        let doc = try document(snapshots: [("a", 0, "First"), ("b", 10, "Second")], darlings: [("one", 10), ("two", 10)])
        XCTAssertEqual(names(Timeline.rows(for: doc)), ["Second", "two", "one", "First"])
    }

    func testFinishedNotesAreInItAndOpenOnesAreNot() throws {
        let doc = try document(snapshots: [("a", 0, "First")],
                               notes: [("open", 5, false, 0, 3), ("resolved", 9, true, 0, 3), ("adrift", 7, false, 0, 0)])
        XCTAssertEqual(names(Timeline.rows(for: doc)), ["resolved", "adrift", "First"])
    }

    func testNotesAloneStartWithTheOpenOnesInTheOrderOfTheText() throws {
        let doc = try document(notes: [("done first", 1, true, 0, 1), ("last", 9, false, 3, 1), ("top", 2, false, 0, 1), ("done last", 8, true, 0, 1)])
        XCTAssertEqual(names(Timeline.rows(for: doc, showing: .notes)), ["top", "last", "done last", "done first"])
    }

    func testEachFilterShowsItsOwn() throws {
        let doc = try document(snapshots: [("a", 0, "First"), ("b", 10, nil)], darlings: [("cut", 5)], notes: [("done", 6, true, 0, 1)])
        XCTAssertEqual(names(Timeline.rows(for: doc, showing: .versions)), ["1 automatic", "First"])
        XCTAssertEqual(names(Timeline.rows(for: doc, showing: .darlings)), ["cut"])
        XCTAssertEqual(names(Timeline.rows(for: doc, showing: .notes)), ["done"])
        XCTAssertEqual(Timeline.rows(for: doc).count, 4)
    }

    func testAnOpenRunStaysOpenAsMoreAreTaken() throws {
        let earlier = try document(snapshots: [("a", 0, nil), ("b", 10, nil)])
        let id = try XCTUnwrap(Timeline.rows(for: earlier).first?.id)
        earlier.content = "More."
        earlier.takeSnapshot()
        XCTAssertEqual(names(Timeline.rows(for: earlier, showing: .versions)), ["3 automatic"])
        XCTAssertEqual(Timeline.rows(for: earlier).first?.id, id)
    }

    func testWhatARestoreCutLeavesTheListWhenItIsUndone() throws {
        let doc = try document("One is here. Two has come home now.", snapshots: [("One is here.", 0, "First")])
        let engine = EditorEngine(document: doc)
        let buffer = TestBuffer(doc.content)
        buffer.onChange = { doc.content = buffer.bufferText }
        engine.attach(buffer)
        let cut = { self.names(Timeline.rows(for: doc, showing: .darlings)) }

        engine.restore(doc.snapshots[0])
        XCTAssertEqual(doc.content, "One is here.")
        XCTAssertEqual(cut(), ["Two has come home now."])
        engine.handle(.char("u"))
        XCTAssertEqual(doc.content, "One is here. Two has come home now.")
        XCTAssertEqual(cut(), [], "it is in the text again")
        doc.takeSnapshot()
        XCTAssertTrue(doc.darlings.isEmpty)

        engine.restore(doc.snapshots[0])
        doc.takeSnapshot(name: "Second")
        doc.content += " Two has come home now."
        XCTAssertEqual(cut(), ["Two has come home now."], "it was gone when the snapshot was taken, so it stays")
    }

    func testNothingHasHappenedYet() throws {
        for filter in HistoryFilter.allCases { XCTAssertTrue(Timeline.rows(for: try document(), showing: filter).isEmpty) }
    }

    func testASummarySaysHowManyOfEachKind() {
        XCTAssertEqual([ProseChange]().summary, "No changes")
        XCTAssertEqual(ProseDiff.changes(from: "One is here. Two went home.", to: "One is here. New words arrive now. Two went home.").summary, "1 added")
    }
}

/// Choosing what to compare the text with, from the command line. No views.
@MainActor
final class ChangesCommandTests: XCTestCase {
    private var doc: Thesis.Document!
    private var engine: EditorEngine!
    private var buffer: TestBuffer!

    private func open(_ names: [String?]) throws {
        doc = try document("Now it is here.", snapshots: names.enumerated().map { ("Text \($0.offset) is here.", $0.offset * 10, $0.element) })
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(doc.content)
        engine.attach(buffer)
    }

    private func run(_ command: String) {
        for key in ":" + command { engine.handle(.char(key)) }
        engine.handle(.enter)
    }

    func testChangesOpensThePage() throws {
        try open(["First"])
        for command in ["changes", "diff", "trace"] {
            engine.pageViewRequest = nil
            run(command)
            XCTAssertEqual(engine.pageViewRequest, .changes, command)
            XCTAssertNil(engine.compareRequest)
        }
    }

    func testANameChoosesTheSnapshot() throws {
        try open(["First full draft", nil, "Second draft", "Draft"])
        for (typed, name) in [("Second draft", "Second draft"), ("first", "First full draft"), ("full", "First full draft"),
                              ("draft", "Draft"), ("SECOND", "Second draft")] {
            run("changes \(typed)")
            XCTAssertEqual(engine.compareRequest?.name, name, typed)
        }
    }

    func testTheNewestOfTwoWithOneNameIsChosen() throws {
        try open(["Draft", "Draft"])
        run("changes draft")
        XCTAssertEqual(engine.compareRequest?.content, "Text 1 is here.")
    }

    func testANameThatIsNotThereIsSaid() throws {
        try open(["First"])
        run("changes third")
        XCTAssertNil(engine.compareRequest)
        XCTAssertNil(engine.pageViewRequest)
        XCTAssertEqual(engine.message, "No version is called “third”. :history lists them.")
    }

    func testHistoryDarlingsAndNotesOpenThePanel() throws {
        try open([])
        for (command, filter) in [("history", HistoryFilter.everything), ("darlings", .darlings), ("notes", .notes)] {
            run(command)
            XCTAssertEqual(engine.panelRequest, filter)
        }
    }

    func testTheStatusLineSaysWhatThePageIsComparedWith() throws {
        try open(["First", nil, "Second"])
        let day = doc.snapshots[2].timestamp.addingTimeInterval(86_400 * 2)
        XCTAssertEqual(ChangeStatus(of: doc, now: day).full, "Changes since “Second”, 2 days ago")
        XCTAssertEqual(ChangeStatus(of: doc, since: doc.snapshots[0], now: day).statement, "Changes since “First”")
        let automatic = ChangeStatus(of: doc, since: doc.snapshots[1], now: day)
        XCTAssertTrue(automatic.full.hasPrefix("Changes since the automatic version from "), automatic.full)
        XCTAssertNil(automatic.when, "its date is its name")
        doc.content = doc.snapshots[0].content
        XCTAssertEqual(ChangeStatus(of: doc, since: doc.snapshots[0], now: day).statement, "No changes since “First”")
        XCTAssertEqual(ChangeStatus(of: doc, now: day).statement, "Changes since “Second”")
    }
}

/// The Changes page and the panel, in a window.
@MainActor
final class ChangesPageTests: XCTestCase {
    private var window: NSWindow!
    private var doc: Thesis.Document!
    private var textView: ModalTextView!

    override func tearDown() {
        window?.close()
        super.tearDown()
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func settle(_ seconds: Double = 0.35) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func show(_ view: some View, width: CGFloat) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        settle()
    }

    private func open(_ document: Thesis.Document) throws {
        doc = document
        let manager = DocumentManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        show(EditorView(document: doc, panelFits: false).environmentObject(manager), width: 900)
        textView = try XCTUnwrap(find(ModalTextView.self, in: window.contentView!))
        window.makeFirstResponder(textView)
    }

    private var engine: EditorEngine { textView.engine! }
    private var page: PreviewTextView? { find(PreviewTextView.self, in: window.contentView!) }

    private func press(_ key: Character, code: UInt16 = 0) {
        window.firstResponder?.keyDown(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: String(key), charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: code)!)
    }

    private func threeDrafts() throws -> Thesis.Document {
        try document("One is here. Two has come home.",
                     snapshots: [("One is here. The lake was cold.", 0, "First"), ("One is here. The harbour slept late.", 10, "Second")])
    }

    func testChangesOpensOverTheDraftAndEscGoesBack() throws {
        try open(threeDrafts())
        engine.pageViewRequest = .changes
        settle()
        XCTAssertEqual(page?.accessibilityLabel(), "Changes")
        XCTAssertTrue(window.firstResponder === page, "its own keys work at once")
        XCTAssertTrue(page!.string.contains("harbour"), "compared with the last named snapshot")
        XCTAssertFalse(page!.string.contains("lake"))
        press("\u{1b}", code: 53)
        settle()
        XCTAssertNil(page)
        XCTAssertTrue(window.firstResponder === textView)
        XCTAssertEqual(doc.content, "One is here. Two has come home.")
    }

    func testItCanBeComparedWithAnySnapshotAndThenAnother() throws {
        try open(threeDrafts())
        engine.compareRequest = doc.snapshots[0]
        settle()
        let first = try XCTUnwrap(page)
        XCTAssertTrue(first.string.contains("lake"))
        engine.compareRequest = doc.snapshots[1]
        settle()
        XCTAssertTrue(page === first, "the same page, marked again")
        XCTAssertTrue(first.string.contains("harbour"))
        XCTAssertFalse(first.string.contains("lake"))
        // Opened by itself, it is the last named one again.
        engine.compareRequest = doc.snapshots[0]
        settle()
        press("\u{1b}", code: 53)
        settle()
        engine.pageViewRequest = .changes
        settle()
        XCTAssertTrue(page!.string.contains("harbour"))
    }

    func testComparingWithAnotherKeepsThePlace() throws {
        let paragraphs = (1...60).map { "Paragraph \($0) says what it has to say about the river and the town." }
        var early = paragraphs, late = paragraphs
        early.insert("Something long gone stood at the very start of this.", at: 0)
        late[2] = "A wholly different thing."
        try open(document(paragraphs.joined(separator: "\n"),
                          snapshots: [(early.joined(separator: "\n"), 0, "First"), (late.joined(separator: "\n"), 10, "Second")]))
        engine.pageViewRequest = .changes
        settle()
        let page = try XCTUnwrap(page)
        let place = (page.string as NSString).range(of: "Paragraph 30 ").location
        page.scrollRangeToVisible(NSRange(location: place, length: 1))
        settle(0.1)
        let before = try XCTUnwrap(page.readingPosition())
        engine.compareRequest = doc.snapshots[0]
        settle()
        XCTAssertTrue(page.string.contains("long gone"))
        XCTAssertEqual(page.readingPosition()?.words, before.words)
        XCTAssertEqual(page.readingPosition()?.offset ?? 0, before.offset, accuracy: 1)
    }

    func testPreviewComesAndGoesOverChanges() throws {
        try open(threeDrafts())
        engine.pageViewRequest = .changes
        settle()
        engine.pageViewRequest = .preview
        settle(0.6)
        XCTAssertNotEqual(page?.accessibilityLabel(), "Changes", "the changes are gone once they are covered")
        XCTAssertTrue(window.firstResponder === page)
        engine.pageViewRequest = .changes
        settle(0.6)
        XCTAssertEqual(page?.accessibilityLabel(), "Changes")
        XCTAssertTrue(window.firstResponder === page)
    }

    func testSwitchingFastEndsWhereTheWriterAskedLast() throws {
        try open(threeDrafts())
        for view in [PageView.changes, .text, .preview, .changes, .text, .changes, .text] {
            engine.pageViewRequest = view
            settle(0.03)
        }
        settle(0.6)
        XCTAssertNil(page)
        XCTAssertTrue(window.firstResponder === textView)
    }

    func testWithNothingToCompareWithItSaysSo() throws {
        try open(document("One is here."))
        engine.pageViewRequest = .changes
        settle()
        XCTAssertNil(page)
        engine.pageViewRequest = .text
        settle()
        XCTAssertTrue(window.firstResponder === textView)
    }

    func testSwitchingIsQuick() {
        let motion = Theme.Motion.self
        XCTAssertLessThanOrEqual(motion.fade, 0.15)
        XCTAssertLessThanOrEqual(motion.frame + motion.slideIn + motion.frame + motion.inkIn, 0.3)
        XCTAssertLessThanOrEqual(motion.inkOut + motion.slideOut, 0.3)
    }

    /// The panel takes no more width than it is given, whatever is in it.
    func testRowsFitTheNarrowestPanel() throws {
        let long = String(repeating: "a long name for a draft ", count: 6)
        doc = try document(snapshots: [("a", 0, long), ("b", 10, nil), ("c", 20, long)],
                           darlings: [(String(repeating: "Some words that were cut. ", count: 30), 15)],
                           notes: [(long, 16, true, 0, 1)])
        for filter in HistoryFilter.allCases {
            for compared in [nil, doc.snapshots[2].id] {
                let panel = HistoryPanel(document: doc, filter: .constant(filter), compared: compared, actions: HistoryActions(
                    compare: { _ in }, stopComparing: {}, restore: { _ in }, review: {}, saveSnapshot: {}, putInRegister: { _ in },
                    exportLog: { _ in }, jump: { _ in }, addNote: {}, editNote: { _ in }, showKeys: {}))
                let size = NSHostingController(rootView: panel).sizeThatFits(in: NSSize(width: PaneLayout.panelWidth, height: 600))
                XCTAssertLessThanOrEqual(size.width, PaneLayout.panelWidth, filter.title)
            }
        }
    }
}
