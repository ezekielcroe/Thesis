import XCTest
import SwiftUI
import AppKit
@testable import Thesis

/// Reasons stay with the change they explain while the text goes on changing.
@MainActor
final class ReasonTests: XCTestCase {

    private var doc: Thesis.Document!

    /// A document saved as `old`, now reading `new`.
    private func open(_ old: String, now new: String) {
        doc = Thesis.Document()
        doc.content = old
        doc.takeSnapshot(name: "v1")
        doc.content = new
    }

    /// One edit, reported the way the text view reports it.
    private func edit(_ find: String, to replacement: String) {
        let range = (doc.content as NSString).range(of: find)
        XCTAssertNotEqual(range.location, NSNotFound, "“\(find)” isn't in the text")
        replace(range, with: replacement)
    }

    private func replace(_ range: NSRange, with replacement: String) {
        doc.content = (doc.content as NSString).replacingCharacters(in: range, with: replacement)
        doc.applyEdit(location: range.location, removed: range.length,
                      inserted: replacement.utf16Length, newText: doc.content)
    }

    private var changes: [ProseChange] { doc.changesSinceLastNamedSnapshot() }

    private func give(_ reason: String, to kind: ChangeKind, file: StaticString = #filePath, line: UInt = #line) {
        guard let change = changes.first(where: { $0.kind == kind }) else {
            return XCTFail("no \(kind) change", file: file, line: line)
        }
        doc.setReason(reason, for: change, among: changes)
    }

    /// What the margin would show: each change's kind with its reason.
    private var shown: [String] {
        zip(changes, doc.openReasons(for: changes)).map { "\($0.kind.rawValue): \($1 ?? "-")" }
    }

    // MARK: Further edits

    func testAReasonSurvivesFurtherRewording() {
        open("Keep this one. The quick brown fox jumps over the dog.",
             now: "Keep this one. The quick red fox jumps over the dog.")
        give("Red is warmer", to: .reworded)
        edit("jumps", to: "leaps")
        XCTAssertEqual(shown, ["reworded: Red is warmer"])
        edit("The quick", to: "A quick")
        XCTAssertEqual(shown, ["reworded: Red is warmer"])
    }

    func testAReasonSurvivesARewordingThatBecomesARewrite() {
        open("Keep this one. The quick brown fox jumps over the dog.",
             now: "Keep this one. The quick red fox jumps over the dog.")
        give("Red is warmer", to: .reworded)
        edit("The quick red fox jumps over the dog.", to: "Nothing moved in the yard that night.")
        XCTAssertEqual(shown, ["rewritten: Red is warmer"])
    }

    func testAReasonOnAddedTextFollowsItsSentence() {
        open("One here now. Two here now.", now: "One here now. A new thought arrives. Two here now.")
        give("It needed a bridge", to: .added)
        edit("One here", to: "One is here")
        edit("arrives", to: "arrives at last")
        XCTAssertEqual(shown, ["reworded: -", "added: It needed a bridge"])
    }

    func testAnAddedSentenceTypedAgainKeepsItsReason() {
        open("One here now. Two here now.", now: "One here now. A new thought arrives. Two here now.")
        give("It needed a bridge", to: .added)
        edit("A new thought arrives.", to: "")                 // cs
        for (index, character) in "A second thought arrives.".enumerated() {
            replace(NSRange(location: 14 + index, length: 0), with: String(character))
        }
        XCTAssertEqual(shown, ["added: It needed a bridge"])
    }

    func testAnUnrelatedSentenceInTheSamePlaceDoesNotTakeTheReason() {
        open("One here now. Two here now.", now: "One here now. A new thought arrives. Two here now.")
        give("It needed a bridge", to: .added)
        edit("A new thought arrives. ", to: "")
        replace(NSRange(location: 14, length: 0), with: "Rain fell on every roof. ")
        XCTAssertEqual(shown, ["added: -"])
    }

    // MARK: Cuts, which leave no text to hold on to

    func testAReasonOnACutSurvivesEditsAroundIt() {
        open("One here now. Cut this sentence please. Two here now.", now: "One here now. Two here now.")
        give("It repeated the intro", to: .cut)
        edit("Two here now.", to: "Two is here now, and stays.")
        XCTAssertTrue(shown.contains("cut: It repeated the intro"), "\(shown)")
    }

    func testAReasonOnACutSurvivesTheNextSentenceBeingCutToo() {
        open("One here now. Cut this sentence please. And cut this one too. Two here now.",
             now: "One here now. And cut this one too. Two here now.")
        give("It repeated the intro", to: .cut)
        edit("And cut this one too. ", to: "")
        XCTAssertEqual(shown, ["cut: It repeated the intro"])
    }

    func testAReasonOnACutSurvivesBeingReplaced() {
        open("One here now. Cut this sentence please. Two here now.", now: "One here now. Two here now.")
        give("It repeated the intro", to: .cut)
        replace(NSRange(location: 14, length: 0), with: "Something else entirely stands there. ")
        XCTAssertEqual(shown, ["rewritten: It repeated the intro"])
    }

    // MARK: Undo and moving

    func testAReasonComesBackWhenItsChangeDoes() {
        let old = "Keep this one. The quick brown fox jumps.", new = "Keep this one. The quick red fox jumps."
        open(old, now: new)
        give("Red is warmer", to: .reworded)
        edit("red", to: "brown")                               // undone
        XCTAssertEqual(shown, [])
        edit("brown", to: "red")                               // redone
        XCTAssertEqual(shown, ["reworded: Red is warmer"])
    }

    func testAReasonSurvivesItsSentenceBeingCutAndPutElsewhere() {
        open("One here now. Two here now. Three here now.",
             now: "One here now. A new thought arrives. Two here now. Three here now.")
        give("It needed a bridge", to: .added)
        edit("new", to: "fresh")                               // no longer the words it was given for
        edit("A fresh thought arrives. ", to: "")
        edit("Three here now.", to: "Three here now. A fresh thought arrives.")
        XCTAssertEqual(shown, ["added: It needed a bridge"])
    }

    func testBackspacingASentenceAwayAndUndoingKeepsItsReason() {
        open("One here now.", now: "One here now. A new thought arrives.")
        give("It needed a bridge", to: .added)
        while doc.content.utf16Length > 13 {
            replace(NSRange(location: doc.content.utf16Length - 1, length: 1), with: "")
        }
        XCTAssertEqual(shown, [])
        replace(NSRange(location: 13, length: 0), with: " A new thought arrives.")
        XCTAssertEqual(shown, ["added: It needed a bridge"])
    }

    func testAReasonSurvivesTheWholeTextBeingReplacedAndPutBack() {
        open("One here now.", now: "One here now. A new thought arrives.")
        give("It needed a bridge", to: .added)
        let working = doc.content
        replace(NSRange(location: 0, length: working.utf16Length), with: "One here now.")   // restore
        XCTAssertEqual(shown, [])
        replace(NSRange(location: 0, length: 13), with: working)                            // undo
        XCTAssertEqual(shown, ["added: It needed a bridge"])
    }

    // MARK: Editing reasons

    func testTwoChangesThatBecomeOneKeepBothReasons() {
        open("One here now. Cut this sentence please. Two here now.", now: "One here now. Two here now.")
        give("It repeated the intro", to: .cut)
        doc.content = "One here now. Two here now."
        replace(NSRange(location: 27, length: 0), with: " A closing line.")
        give("An ending", to: .added)
        XCTAssertEqual(shown, ["cut: It repeated the intro", "added: An ending"])
        // The new line moves to where the cut was, so the two read as one rewrite.
        edit(" A closing line.", to: "")
        replace(NSRange(location: 14, length: 0), with: "A closing line. ")
        XCTAssertEqual(shown, ["rewritten: It repeated the intro; An ending"])
        // Editing the pair makes it one reason, and clearing it clears both.
        give("Tighter", to: .rewritten)
        XCTAssertEqual(shown, ["rewritten: Tighter"])
        give("  ", to: .rewritten)
        XCTAssertEqual(shown, ["rewritten: -"])
        XCTAssertTrue(doc.reasons.isEmpty)
    }

    func testTwoIdenticalChangesHaveTheirOwnReasons() {
        open("One here now. Two here now.",
             now: "One here now. And yet it moves. Two here now. And yet it moves.")
        let all = changes
        XCTAssertEqual(all.count, 2)
        doc.setReason("First echo", for: all[0], among: all)
        doc.setReason("Second echo", for: all[1], among: all)
        XCTAssertEqual(shown, ["added: First echo", "added: Second echo"])
    }

    // MARK: Saving a named snapshot

    func testSavingFilesReasonsWithTheirSnapshot() {
        open("Keep this one. The quick brown fox jumps over the dog.",
             now: "Keep this one. The quick red fox jumps over the dog.")
        give("Red is warmer", to: .reworded)
        edit("jumps", to: "leaps")
        let v2 = doc.takeSnapshot(name: "v2")!
        XCTAssertEqual(doc.settledChanges(in: v2).reasons, ["Red is warmer"])
        XCTAssertFalse(doc.reasons.contains(where: \.isOpen), "nothing is left open")
        // Work after the snapshot doesn't disturb it, and starts with no reason.
        edit("leaps", to: "bounds")
        XCTAssertEqual(doc.settledChanges(in: v2).reasons, ["Red is warmer"])
        XCTAssertEqual(shown, ["reworded: -"])
    }

    func testNamingAnAutomaticSnapshotFilesReasonsToo() {
        open("One here now.", now: "One here now. A new thought arrives.")
        doc.takeSnapshot()
        give("It needed a bridge", to: .added)
        let v2 = doc.takeSnapshot(name: "v2")!
        XCTAssertEqual(doc.settledChanges(in: v2).reasons, ["It needed a bridge"])
        XCTAssertFalse(doc.reasons.contains(where: \.isOpen))
    }

    func testAnAutomaticSnapshotLeavesReasonsOpen() {
        open("One here now.", now: "One here now. A new thought arrives.")
        give("It needed a bridge", to: .added)
        doc.takeSnapshot()
        edit("arrives", to: "lands")
        XCTAssertEqual(shown, ["added: It needed a bridge"])
    }

    func testAReasonWhoseChangeIsGoneIsKeptWithTheSnapshot() {
        open("One here now.", now: "One here now. A new thought arrives.")
        give("It needed a bridge", to: .added)
        edit(" A new thought arrives.", to: "")
        edit("One here", to: "One is here")
        let v2 = doc.takeSnapshot(name: "v2")!
        XCTAssertEqual(doc.settledChanges(in: v2).undone.map(\.text), ["It needed a bridge"])
        XCTAssertEqual(doc.settledChanges(in: v2).undone.map(\.quote), ["A new thought arrives."])
        edit("One is", to: "One was")
        XCTAssertEqual(shown, ["reworded: -"], "it isn't offered for later changes")
        XCTAssertTrue(EvolutionReport.markdown(for: doc).contains("It needed a bridge"))
    }

    func testAnUndoneRewordingIsQuotedAsItWasWhenTheReasonWasGiven() {
        open("Keep this one. The quick brown fox jumps.", now: "Keep this one. The quick red fox jumps.")
        give("Red is warmer", to: .reworded)
        edit("red", to: "")
        for (index, character) in "brown".enumerated() {
            replace(NSRange(location: 25 + index, length: 0), with: String(character))
        }
        XCTAssertEqual(doc.content, "Keep this one. The quick brown fox jumps.")
        let v2 = doc.takeSnapshot(name: "v2")!
        XCTAssertEqual(doc.settledChanges(in: v2).undone.map(\.quote), ["The quick red fox jumps."])
    }

    // MARK: Darlings and the log

    func testADarlingShowsItsReasonAfterFurtherEdits() {
        open("One here now. Cut this sentence please. And cut this one too. Two here now.",
             now: "One here now. And cut this one too. Two here now.")
        give("It repeated the intro", to: .cut)
        doc.takeSnapshot()                                     // the darling: the first sentence alone
        XCTAssertEqual(doc.darlings.map { doc.reason(for: $0) }, ["It repeated the intro"])
        edit("And cut this one too. ", to: "")
        doc.takeSnapshot(name: "v2")                           // the change: both sentences
        XCTAssertEqual(doc.reason(for: doc.darlings[0]), "It repeated the intro")
    }

    func testTheLogShowsOpenAndSavedReasons() {
        open("One here now.", now: "One here now. A new thought arrives.")
        give("It needed a bridge", to: .added)
        doc.takeSnapshot(name: "v2")
        edit("thought", to: "idea")
        give("Shorter word", to: .reworded)
        edit("arrives", to: "lands")
        let log = EvolutionReport.markdown(for: doc)
        XCTAssertTrue(log.contains("*Why:* It needed a bridge"))
        XCTAssertTrue(log.contains("*Why:* Shorter word"))
    }

    // MARK: Notes share the tracking

    func testADetachedNoteDoesNotLatchOntoTextPastedOverItsPlace() {
        doc = Thesis.Document()
        doc.content = "One here. Two here. Three here."
        doc.addNote("check", category: .note, range: NSRange(location: 10, length: 9))
        edit("Two here. ", to: "")
        XCTAssertTrue(doc.notes[0].isDetached)
        replace(NSRange(location: 4, length: 12), with: "goes on and on")
        XCTAssertTrue(doc.notes[0].isDetached)
    }
}

/// Files written before reasons followed their sentences.
@MainActor
final class ReasonFileTests: XCTestCase {

    private static let v1 = "Keep this one. The quick brown fox jumps over the dog."
    private static let v2 = "Keep this one. The quick red fox jumps over the dog."
    private static let now = "Keep this one. The quick red fox leaps over the dog. A closing line."

    private func fingerprint(_ old: String, _ new: String, _ kind: ChangeKind) -> String {
        ProseDiff.changes(from: old, to: new).first { $0.kind == kind }!.fingerprint
    }

    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func encoded(_ doc: Thesis.Document) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(doc)) as? [String: Any])
    }

    /// As the last release wrote it: two named snapshots, unsaved work, and reasons for a
    /// saved change, an open one, and one that had already come loose.
    private func oldFile() -> [String: Any] {
        ["id": UUID().uuidString, "title": "Old", "content": Self.now,
         "snapshots": [["id": UUID().uuidString, "content": Self.v1, "timestamp": "2026-11-01T10:00:00Z",
                        "name": "v1", "note": ""],
                       ["id": UUID().uuidString, "content": Self.v2, "timestamp": "2026-11-02T10:00:00Z",
                        "name": "v2", "note": "Warmer"]],
         "darlings": [], "notes": [], "lastModified": "2026-11-02T10:00:00Z",
         "reasons": [fingerprint(Self.v1, Self.v2, .reworded): "Red is warmer",
                     fingerprint(Self.v2, Self.now, .added): "It needed an ending",
                     "0123456789abcdef01234567": "Already loose"]]
    }

    private func document(_ json: [String: Any]) throws -> Thesis.Document {
        try decoder().decode(Thesis.Document.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func shown(_ doc: Thesis.Document) -> [String?] {
        doc.openReasons(for: doc.changesSinceLastNamedSnapshot())
    }

    func testAnOldFileShowsEveryReasonBeforeAnythingIsMoved() throws {
        let doc = try document(oldFile())
        XCTAssertEqual(shown(doc), [nil, "It needed an ending"])
        XCTAssertEqual(doc.settledChanges(in: doc.snapshots[1]).reasons, ["Red is warmer"])
    }

    func testOpeningAnOldFileAnchorsTheReasonsOfOpenChanges() throws {
        let doc = try document(oldFile())
        doc.anchorOldReasons()
        doc.anchorOldReasons()                                 // harmless twice
        XCTAssertEqual(doc.reasons.map(\.text), ["It needed an ending"])
        let place = (doc.content as NSString).range(of: "closing")
        doc.content = (doc.content as NSString).replacingCharacters(in: place, with: "final")
        doc.applyEdit(location: place.location, removed: place.length, inserted: 5, newText: doc.content)
        XCTAssertEqual(shown(doc), [nil, "It needed an ending"])
    }

    func testSavingAnOldFileUnopenedLosesNothing() throws {
        let old = oldFile()
        let written = try encoded(document(old))
        XCTAssertEqual(written["reasons"] as? [String: String], old["reasons"] as? [String: String])
        // Still recognised as an old file, so its reasons are anchored when it is opened.
        let again = try document(written)
        again.anchorOldReasons()
        XCTAssertEqual(again.reasons.map(\.text), ["It needed an ending"])
    }

    func testAnchoredReasonsRoundTripAndOldReasonsStayInTheFile() throws {
        let old = oldFile()
        let doc = try document(old)
        doc.anchorOldReasons()
        let written = try encoded(doc)
        XCTAssertEqual(written["reasons"] as? [String: String], old["reasons"] as? [String: String],
                       "an earlier version of the app can still read them")
        let again = try document(written)
        // Dates are written to the second, so compare what a reason holds on to.
        XCTAssertEqual(again.reasons.map(\.id), doc.reasons.map(\.id))
        XCTAssertEqual(again.reasons.map(\.range), doc.reasons.map(\.range))
        XCTAssertEqual(shown(again), [nil, "It needed an ending"])
    }

    func testSavedReasonsAreBroughtAcrossOnce() async throws {
        let doc = try document(oldFile())
        doc.anchorOldReasons()
        await doc.placeOldSavedReasons()
        await doc.placeOldSavedReasons()
        XCTAssertEqual(doc.reasons.map(\.text), ["Red is warmer", "It needed an ending"])
        XCTAssertEqual(doc.settledChanges(in: doc.snapshots[1]).reasons, ["Red is warmer"])
        let again = try document(encoded(doc))
        await again.placeOldSavedReasons()
        XCTAssertEqual(again.reasons.map(\.text), ["Red is warmer", "It needed an ending"])
        XCTAssertEqual(again.settledChanges(in: again.snapshots[1]).reasons, ["Red is warmer"])
    }

    /// The old pairing called this "rewritten"; now it is a cut and an addition. The reasons
    /// filed under the old change must still show, saved or open.
    func testReasonsSurviveTheNewPairing() async throws {
        let v1 = "The road went on and on to the sea.\nThere is an anecdote about the war that he told to the men in the bar, and it was long."
        let v2 = "The road went on and on to the sea. And it is the shape of the thing that he left to the reader."
        let old = ProseDiff.changes(from: v1, to: v2, pairing: .everyWord)
        XCTAssertEqual(old.map(\.kind), [.rewritten])
        XCTAssertEqual(ProseDiff.changes(from: v1, to: v2).map(\.kind), [.added, .cut])
        var json = oldFile()
        json["reasons"] = [old[0].fingerprint: "It buried the point"]
        json["snapshots"] = [["id": UUID().uuidString, "content": v1, "timestamp": "2026-11-01T10:00:00Z", "name": "v1", "note": ""],
                             ["id": UUID().uuidString, "content": v2, "timestamp": "2026-11-02T10:00:00Z", "name": "v2", "note": ""]]
        json["content"] = v2
        let saved = try document(json)
        XCTAssertEqual(saved.settledChanges(in: saved.snapshots[1]).reasons.compactMap { $0 }, ["It buried the point"], "before it is opened")
        await saved.placeOldSavedReasons()
        XCTAssertEqual(saved.settledChanges(in: saved.snapshots[1]).reasons.compactMap { $0 }, ["It buried the point"])
        XCTAssertTrue(saved.settledChanges(in: saved.snapshots[1]).undone.isEmpty)

        json["snapshots"] = [["id": UUID().uuidString, "content": v1, "timestamp": "2026-11-01T10:00:00Z", "name": "v1", "note": ""]]
        let open = try document(json)
        XCTAssertEqual(shown(open).compactMap { $0 }, ["It buried the point"], "before it is opened")
        open.anchorOldReasons()
        XCTAssertEqual(shown(open).compactMap { $0 }, ["It buried the point"])
    }

    func testClearingAnAnchoredOldReasonStaysCleared() throws {
        let doc = try document(oldFile())
        doc.anchorOldReasons()
        let changes = doc.changesSinceLastNamedSnapshot()
        doc.setReason("", for: changes[1], among: changes)
        XCTAssertEqual(shown(doc), [nil, nil])
        let again = try document(encoded(doc))
        again.anchorOldReasons()
        XCTAssertEqual(shown(again), [nil, nil])
    }

    func testADamagedReasonDoesNotStopTheDocumentOpening() throws {
        var json = oldFile()
        json["anchoredReasons"] = [["id": UUID().uuidString, "text": "Past the end", "location": 5000, "length": 40]]
        let doc = try document(json)
        XCTAssertEqual(doc.reasons.map(\.text), ["Past the end"])
        XCTAssertLessThanOrEqual(NSMaxRange(doc.reasons[0].range), doc.content.utf16Length)
    }

    func testAnArchiveKeepsAnchoredReasons() throws {
        let doc = try document(oldFile())
        doc.anchorOldReasons()
        let data = try DocumentExport.archiveData([doc], groups: [])
        let restored = try DocumentExport.library(fromArchive: data).documents[0]
        XCTAssertEqual(shown(restored), [nil, "It needed an ending"])
    }
}

/// Reasons followed through edits made in the text view itself, undo included.
@MainActor
final class ReasonEditingTests: XCTestCase {
    private var window: NSWindow!

    override func tearDown() {
        window?.close()
        super.tearDown()
    }

    private func findTextView(in view: NSView) -> ModalTextView? {
        if let found = view as? ModalTextView { return found }
        return view.subviews.lazy.compactMap { self.findTextView(in: $0) }.first
    }

    private func settle(_ seconds: Double = 0.1) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func testAReasonFollowsItsSentenceThroughEditsAndUndoInTheEditor() throws {
        let doc = Thesis.Document(title: "Reasons")
        doc.content = "One here now. Two here now."
        doc.takeSnapshot(name: "v1")
        doc.content = "One here now. A new thought arrives. Two here now."
        let changes = doc.changesSinceLastNamedSnapshot()
        doc.setReason("It needed a bridge", for: changes[0], among: changes)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let manager = DocumentManager(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        window.contentView = NSHostingView(rootView: EditorView(document: doc).environmentObject(manager))
        window.makeKeyAndOrderFront(nil)
        settle(0.5)
        let textView = try XCTUnwrap(findTextView(in: window.contentView!))
        let engine = try XCTUnwrap(textView.engine)

        // In the app, the event loop makes each command one undo step. A test has no such
        // loop, so it groups them itself.
        let undo = try XCTUnwrap(textView.undoManager)
        undo.groupsByEvent = false
        func press(_ keys: String) {
            if keys != "u" { undo.beginUndoGrouping() }
            for key in keys { engine.handle(.char(key)) }
            if keys != "u" { undo.endUndoGrouping() }
            settle()
        }
        func shown() -> [String] {
            let changes = doc.changesSinceLastNamedSnapshot()
            return zip(changes, doc.openReasons(for: changes)).map { "\($0.kind.rawValue): \($1 ?? "-")" }
        }

        textView.setSelectedRange(NSRange(location: 16, length: 0))
        press("dw")                                            // "A thought arrives."
        XCTAssertEqual(textView.string, "One here now. A thought arrives. Two here now.")
        XCTAssertEqual(shown(), ["added: It needed a bridge"])
        press("ds")
        XCTAssertEqual(shown(), [])
        press("u")
        XCTAssertEqual(shown(), ["added: It needed a bridge"])
        press("ds")
        press("p")                                             // moved after the next sentence
        XCTAssertEqual(textView.string, "One here now. Two here now. A thought arrives.")
        XCTAssertEqual(shown(), ["added: It needed a bridge"])
    }

    func testOpeningAnOldDocumentAnchorsItsReasons() throws {
        let old = "One here now.", new = "One here now. A new thought arrives."
        let change = ProseDiff.changes(from: old, to: new)[0]
        let json: [String: Any] = ["id": UUID().uuidString, "title": "Old", "content": new,
                                   "snapshots": [["id": UUID().uuidString, "content": old, "name": "v1",
                                                  "timestamp": "2026-11-01T10:00:00Z", "note": ""]],
                                   "darlings": [], "notes": [], "reasons": [change.fingerprint: "It needed a bridge"]]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let doc = try decoder.decode(Thesis.Document.self, from: JSONSerialization.data(withJSONObject: json))

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let manager = DocumentManager(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        window.contentView = NSHostingView(rootView: EditorView(document: doc).environmentObject(manager))
        window.makeKeyAndOrderFront(nil)
        settle(0.5)
        XCTAssertEqual(doc.reasons.map(\.text), ["It needed a bridge"])
    }
}
