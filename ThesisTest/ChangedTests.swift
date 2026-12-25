import XCTest
@testable import Thesis

/// "Changed" means the same thing everywhere: a sentence differs from the last named snapshot.
@MainActor
final class ChangedTests: XCTestCase {
    private var doc: Thesis.Document!

    private func open(_ text: String, named name: String? = "v1") {
        doc = Thesis.Document(title: "Changed")
        doc.content = text
        doc.takeSnapshot(name: name)
    }

    func testChangedIsMeasuredFromTheLastNamedSnapshot() {
        open("One is here. Two is here.")
        XCTAssertFalse(doc.isChanged)
        XCTAssertEqual(doc.changeStatement, "No changes since “v1”")
        doc.content = "One is here. Two was here."
        XCTAssertTrue(doc.isChanged)
        doc.takeSnapshot()
        XCTAssertTrue(doc.isChanged, "an automatic snapshot doesn't settle it")
        XCTAssertEqual(doc.changeStatement, "Changes since “v1”")
        doc.takeSnapshot(name: "v2")
        XCTAssertFalse(doc.isChanged)
        XCTAssertEqual(doc.changeStatement, "No changes since “v2”")
    }

    func testChangingItBackIsNoChange() {
        open("One is here. Two is here.")
        doc.content = "One is here."
        XCTAssertTrue(doc.isChanged)
        doc.content = "One is here. Two is here."
        XCTAssertFalse(doc.isChanged)
    }

    func testRestoringAnEarlierSnapshotIsAChange() throws {
        open("One is here.")
        doc.content = "One is here. Two is here."
        doc.takeSnapshot(name: "v2")
        let engine = EditorEngine(document: doc)
        let buffer = TestBuffer(doc.content)
        buffer.onChange = { [unowned self] in self.doc.content = buffer.bufferText }
        engine.attach(buffer)
        engine.restore(doc.snapshots[0])
        XCTAssertTrue(doc.isChanged)
        XCTAssertEqual(doc.changeStatement, "Changes since “v2”")
    }

    func testMoreOrLessSpaceIsNotAChange() {
        open("One is here. Two is here.\nThree.")
        doc.content = "One  is here.  Two is here.\n\n\nThree.\n"
        XCTAssertFalse(doc.isChanged)
        XCTAssertTrue(doc.changesSinceLastNamedSnapshot().isEmpty)
    }

    func testWithoutANamedSnapshotThereIsNothingToHaveChangedSince() {
        open("One is here.", named: nil)
        doc.content = "One is here. Two is here."
        XCTAssertFalse(doc.isChanged)
        XCTAssertNil(doc.changeStatement)
        XCTAssertEqual(ChangeStatus(of: doc).full, "No version saved yet")
    }

    func testTheStatusLineSaysWhetherAndSinceWhen() throws {
        open("One is here.")
        let saved = try XCTUnwrap(doc.latestNamedSnapshot).timestamp
        XCTAssertEqual(ChangeStatus(of: doc, now: saved.addingTimeInterval(5)).full, "No changes since “v1”, just now")
        doc.content = "One was here."
        doc.takeSnapshot()
        XCTAssertEqual(ChangeStatus(of: doc, now: saved.addingTimeInterval(3 * 3600)).full, "Changes since “v1”, 3 hours ago")
        XCTAssertEqual(ChangeStatus(of: doc, now: saved.addingTimeInterval(5 * 86_400)).full, "Changes since “v1”, 5 days ago")
    }

    func testTheMarksTheChangesPageAndTheDotAgree() async throws {
        let base = "# Head\n\nOne is here. Two is here.\n\n- item one\n- item two\n\nDr. Smith left."
        for text in [base, base + "\n\n", base.replacingOccurrences(of: "Two is", with: "Two was"),
                     base.replacingOccurrences(of: ". Two", with: ".\n\nTwo"), base.replacingOccurrences(of: "- item one\n", with: ""),
                     "Two is here. One is here.", "", " "] {
            open(base)
            doc.content = text
            let engine = EditorEngine(document: doc)
            let buffer = TestBuffer(text)
            engine.attach(buffer)
            for _ in 0..<100 where engine.knownChanges == nil { try await Task.sleep(for: .milliseconds(10)) }
            let list = try XCTUnwrap(engine.knownChanges)
            XCTAssertEqual(!list.isEmpty, doc.isChanged, text)
            XCTAssertEqual(!buffer.changeMarks.isEmpty, doc.isChanged, text)
            XCTAssertEqual(ChangedText.segments(current: text, changes: list).contains { $0.kind != .same }, doc.isChanged, text)
            XCTAssertEqual(engine.explainedChanges?.total == 0, !doc.isChanged, text)
        }
    }

    /// The quick answer is the full comparison's answer, for edits of every sort.
    func testTheQuickCheckAgreesWithTheFullComparison() {
        let bits = ["One is here. ", "Two went home! ", "* * *\n", "\n\n", "\n", "  ", "- item\n", "...", "# Head\n",
                    "é", "e\u{301}", "\u{2028}", "\t", "Dr. Smith ", "“Quoted.” ", "---\n", "3. ", "\u{A0}", "🙂 "]
        var seed: UInt64 = 5
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        var changed = 0
        for _ in 0..<1500 {
            let old = (0..<next(9)).map { _ in bits[next(bits.count)] }
            var new = old
            for _ in 0..<next(3) {
                if next(2) == 0 || new.isEmpty { new.insert(bits[next(bits.count)], at: next(new.count + 1)) }
                else { new.remove(at: next(new.count)) }
            }
            let before = old.joined(), after = new.joined()
            let full = !ProseDiff.changes(from: before, to: after).isEmpty
            if full { changed += 1 }
            XCTAssertEqual(ProseDiff.hasChanges(from: before, to: after), full, "\(before.debugDescription) \(after.debugDescription)")
        }
        XCTAssertGreaterThan(changed, 300)
        XCTAssertLessThan(changed, 1200)
    }
}
