import XCTest
@testable import Thesis

/// Change marks in the margin, < / > between them, the pieces of the Changes page, and renaming
/// in place.
@MainActor
final class TraceAndMarksTests: XCTestCase {

    // MARK: Change marks

    func testMarksFollowTheKindOfChange() {
        let old = "Keep this one. Cut this sentence here. The quick brown fox jumps."
        let new = "Keep this one. The quick red fox jumps. A brand new sentence arrives."
        let marks = ChangeMarks.marks(for: ProseDiff.changes(from: old, to: new))
        XCTAssertEqual(marks.map(\.kind), [.cut, .changed, .added])
        let ns = new as NSString
        XCTAssertEqual(ns.substring(with: marks[1].range), "The quick red fox jumps.")
        XCTAssertEqual(ns.substring(with: marks[2].range), "A brand new sentence arrives.")
        XCTAssertEqual(marks[0].range.length, 0, "a cut is a position")
    }

    func testJumpingBetweenChanges() {
        let marks = [ChangeMark(kind: .added, range: NSRange(location: 10, length: 5)),
                     ChangeMark(kind: .cut, range: NSRange(location: 40, length: 0)),
                     ChangeMark(kind: .changed, range: NSRange(location: 40, length: 8))]
        XCTAssertEqual(ChangeMarks.jump(from: 0, forward: true, in: marks), 10)
        XCTAssertEqual(ChangeMarks.jump(from: 10, forward: true, in: marks), 40)
        XCTAssertNil(ChangeMarks.jump(from: 40, forward: true, in: marks))
        XCTAssertEqual(ChangeMarks.jump(from: 40, forward: false, in: marks), 10)
        XCTAssertNil(ChangeMarks.jump(from: 5, forward: false, in: marks))
    }

    func testAngleBracketsMoveBetweenChangesInTheEditor() async throws {
        let doc = Document()
        doc.content = "One sentence. Two sentence."
        doc.takeSnapshot(name: "Base")
        let text = "One sentence. Two sentence. Three is new."
        doc.content = text
        let engine = EditorEngine(document: doc)
        let buffer = TestBuffer(text)
        engine.attach(buffer)
        engine.handle(.escape)                         // Normal mode
        engine.refreshChanges()
        for _ in 0..<50 where buffer.changeMarks.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(buffer.changeMarks.map(\.kind), [.added])

        buffer.cursorRange = NSRange(location: 0, length: 0)
        engine.handle(.char(">"))
        XCTAssertEqual(buffer.cursorRange.location, 28)
        engine.handle(.char(">"))
        XCTAssertEqual(engine.message, "No more changes below")
        engine.handle(.char("<"))
        XCTAssertEqual(engine.message, "No more changes above")
    }

    func testWithoutANamedSnapshotThereAreNoMarks() {
        let doc = Document()
        doc.content = "Some text."
        let engine = EditorEngine(document: doc)
        let buffer = TestBuffer(doc.content)
        engine.attach(buffer)
        engine.refreshChanges()
        XCTAssertTrue(buffer.changeMarks.isEmpty)
        engine.handle(.escape)
        engine.handle(.char(">"))
        XCTAssertEqual(engine.message, "No saved version to compare with yet. Save one with ⌘S.")
    }

    // MARK: The Changes page

    private func marked(_ old: String, _ new: String) -> [ChangedText.Segment] {
        ChangedText.segments(current: new, changes: ProseDiff.changes(from: old, to: new))
    }

    func testCutsAreInterleavedWithTheCurrentText() {
        let segments = marked("Keep this. Cut me now please. End here.", "Keep this. End here.")
        XCTAssertEqual(segments.map(\.kind), [.same, .cut, .same])
        XCTAssertEqual(segments[1].text, "Cut me now please.")
        // Without the cut, the pieces spell out the current text.
        XCTAssertEqual(segments.filter { $0.kind != .cut }.map(\.text).joined()
                           .replacingOccurrences(of: "  ", with: " "),
                       "Keep this. End here.")
    }

    func testARewordingIsMarkedWordByWord() {
        let segments = marked("The quick brown fox jumps over the dog.", "The quick red fox jumps over the dog.")
        XCTAssertEqual(segments.first { $0.kind == .cut }?.text.trimmingCharacters(in: .whitespaces), "brown")
        XCTAssertEqual(segments.first { $0.kind == .added }?.text.trimmingCharacters(in: .whitespaces), "red")
        XCTAssertEqual(segments.filter { $0.kind != .cut }.map(\.text).joined(), "The quick red fox jumps over the dog.")
    }

    func testAddedAndMovedTextAreMarked() {
        let added = marked("First line.", "First line.\nA second line.")
        XCTAssertEqual(added.last, ChangedText.Segment(kind: .added, text: "A second line."))
        let moved = marked("Alpha one.\nBeta two.\nGamma three.", "Beta two.\nGamma three.\nAlpha one.")
        XCTAssertTrue(moved.contains { $0.kind == .moved })
    }

    func testACutParagraphIsBelowTheSentenceAddedBeforeIt() {
        let segments = marked("Alpha one.\nCut paragraph goes away.\nGamma three.", "Alpha one. Fresh words arrive.\nGamma three.")
        XCTAssertEqual(segments.filter { $0.kind != .same }.map(\.kind), [.added, .cut])
        XCTAssertEqual(segments.filter { $0.kind != .cut }.map(\.text).joined()
                           .replacingOccurrences(of: " \n", with: "\n"), "Alpha one. Fresh words arrive.\nGamma three.")
    }

    func testUnchangedTextIsAllUnchanged() {
        XCTAssertEqual(marked("Same text.", "Same text."), [ChangedText.Segment(kind: .same, text: "Same text.")])
    }

    // MARK: Renaming in place

    func testNewThingsAreNamedInPlace() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = DocumentManager(directory: directory)

        manager.createNewDocument(inGroup: nil)
        let doc = manager.documents[0]
        XCTAssertEqual(manager.renaming, .title(doc.id))
        manager.commitRename(.title(doc.id), to: "  Chapter One  ")
        XCTAssertEqual(doc.title, "Chapter One")
        XCTAssertNil(manager.renaming)

        manager.createGroup(.project)
        let project = manager.groups[0]
        XCTAssertEqual(project.name, "New Project")
        XCTAssertEqual(manager.renaming, .group(project.id))
        manager.commitRename(.group(project.id), to: "")
        XCTAssertEqual(manager.groups[0].name, "New Project", "an empty name keeps the current one")

        manager.renaming = .sidebar(doc.id)
        manager.cancelRename()
        XCTAssertNil(manager.renaming)
        XCTAssertEqual(doc.title, "Chapter One")
    }
}
