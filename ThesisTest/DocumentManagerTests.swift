import XCTest
@testable import Thesis

/// The library on disk: saving, loading, recovering from an unreadable file, importing,
/// deleting and grouping. Each test gets its own temporary folder.
@MainActor
final class DocumentManagerTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DocumentManagerTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private var saveURL: URL { directory.appendingPathComponent("documents.json") }

    private func makeDocument(_ title: String, _ content: String = "Some text.") -> Document {
        let doc = Document(title: title)
        doc.content = content
        return doc
    }

    // MARK: - Save and load

    func testSavedLibraryLoadsBackWithGroups() {
        let manager = DocumentManager(directory: directory)
        let project = LibraryGroup(name: "Book", kind: .project)
        let doc = makeDocument("Chapter 1", "It was a dark night. The rain fell.")
        doc.groupID = project.id
        doc.takeSnapshot(name: "First draft")
        manager.groups.append(project)
        manager.documents.append(doc)
        manager.saveDocuments()

        let reloaded = DocumentManager(directory: directory)
        XCTAssertEqual(reloaded.documents.map(\.id), [doc.id])
        XCTAssertEqual(reloaded.documents.first?.content, "It was a dark night. The rain fell.")
        XCTAssertEqual(reloaded.documents.first?.snapshots.map(\.name), ["First draft"])
        XCTAssertEqual(reloaded.groups, [project])
        XCTAssertEqual(reloaded.selectedDocument?.id, doc.id, "the first document opens on launch")
    }

    func testNoSaveFileMeansAnEmptyLibrary() {
        let manager = DocumentManager(directory: directory)
        XCTAssertTrue(manager.documents.isEmpty)
        XCTAssertNil(manager.loadErrorMessage)
    }

    func testUnreadableFileIsKeptAsABackupBeforeAnythingOverwritesIt() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: saveURL)

        let manager = DocumentManager(directory: directory)
        XCTAssertNotNil(manager.loadErrorMessage)
        XCTAssertTrue(manager.documents.isEmpty)

        let backups = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("documents-unreadable-") }
        XCTAssertEqual(backups.count, 1)
        let kept = try Data(contentsOf: directory.appendingPathComponent(backups[0]))
        XCTAssertEqual(String(decoding: kept, as: UTF8.self), "not json")
    }

    func testAFailedSaveIsReportedAndClearsOnceSavingWorks() throws {
        let manager = DocumentManager(directory: directory)
        manager.documents = [makeDocument("A")]
        // A folder where the save file should be: writing it fails.
        try FileManager.default.createDirectory(at: saveURL, withIntermediateDirectories: true)

        manager.saveDocuments()
        XCTAssertNotNil(manager.saveErrorMessage)

        try FileManager.default.removeItem(at: saveURL)
        manager.saveDocuments()
        XCTAssertNil(manager.saveErrorMessage)
        XCTAssertEqual(DocumentManager(directory: directory).documents.map(\.title), ["A"])
    }

    // MARK: - Import

    func testImportingANewDocumentSelectsIt() {
        let manager = DocumentManager(directory: directory)
        let doc = makeDocument("Imported")
        manager.importDocuments([doc]) { _ in XCTFail("no conflict expected"); return .skip }
        XCTAssertEqual(manager.documents.map(\.id), [doc.id])
        XCTAssertEqual(manager.selectedDocument?.id, doc.id)
    }

    func testImportConflictKeepBothReplaceAndSkip() throws {
        let manager = DocumentManager(directory: directory)
        let original = makeDocument("Essay", "Original text.")
        manager.documents.append(original)
        let archive = try DocumentExport.archiveData([original])

        func archivedCopy() throws -> Document {
            let copy = try DocumentExport.library(fromArchive: archive).documents[0]
            copy.content = "Archived text."
            return copy
        }

        manager.importDocuments([try archivedCopy()]) { _ in .skip }
        XCTAssertEqual(manager.documents.count, 1)

        manager.importDocuments([try archivedCopy()]) { _ in .keepBoth }
        XCTAssertEqual(manager.documents.count, 2)
        XCTAssertEqual(manager.documents.first?.title, "Essay (archived)")
        XCTAssertNotEqual(manager.documents.first?.id, original.id)

        manager.importDocuments([try archivedCopy()]) { _ in .replace }
        XCTAssertEqual(manager.documents.count, 2)
        XCTAssertEqual(manager.documents.first(where: { $0.id == original.id })?.content, "Archived text.")
    }

    // MARK: - Recently Deleted

    func testDeletingMovesToRecentlyDeletedAndSelectsTheNeighbour() {
        let manager = DocumentManager(directory: directory)
        let a = makeDocument("A"), b = makeDocument("B"), c = makeDocument("C")
        manager.documents = [a, b, c]
        manager.selectedDocument = b

        manager.deleteDocument(b)
        XCTAssertEqual(manager.documents.map(\.title), ["A", "C"])
        XCTAssertEqual(manager.recentlyDeleted.map(\.title), ["B"])
        XCTAssertNotNil(b.deletedAt)
        XCTAssertEqual(manager.selectedDocument?.title, "C", "the next document opens, not the first")
    }

    func testRecentlyDeletedSurvivesRelaunchAndRestoresWithItsHistory() {
        let manager = DocumentManager(directory: directory)
        let project = LibraryGroup(name: "Book", kind: .project)
        let doc = makeDocument("Chapter", "First line. Second line.")
        doc.groupID = project.id
        doc.takeSnapshot(name: "Draft")
        manager.groups = [project]
        manager.documents = [doc]
        manager.deleteDocument(doc)

        let reloaded = DocumentManager(directory: directory)
        XCTAssertTrue(reloaded.documents.isEmpty)
        XCTAssertEqual(reloaded.recentlyDeleted.map(\.id), [doc.id])

        let deleted = reloaded.recentlyDeleted[0]
        reloaded.restoreDocument(deleted)
        XCTAssertTrue(reloaded.recentlyDeleted.isEmpty)
        XCTAssertEqual(reloaded.documents.map(\.id), [doc.id])
        XCTAssertNil(deleted.deletedAt)
        XCTAssertEqual(deleted.groupID, project.id, "back in its project")
        XCTAssertEqual(deleted.snapshots.map(\.name), ["Draft"])
        XCTAssertEqual(reloaded.selectedDocument?.id, doc.id)
    }

    func testRestoringWhenItsProjectIsGoneGoesToTheTopLevel() {
        let manager = DocumentManager(directory: directory)
        let project = LibraryGroup(name: "Book", kind: .project)
        let doc = makeDocument("Chapter")
        doc.groupID = project.id
        manager.groups = [project]
        manager.documents = [doc]
        manager.deleteDocument(doc)
        manager.removeGroup(project.id)

        manager.restoreDocument(doc)
        XCTAssertNil(doc.groupID)
        XCTAssertEqual(manager.documents.map(\.id), [doc.id])
    }

    func testDocumentsDeletedOverThirtyDaysAgoAreRemovedOnLaunch() throws {
        let old = makeDocument("Old"), recent = makeDocument("Recent")
        old.deletedAt = Date().addingTimeInterval(-31 * 24 * 60 * 60)
        recent.deletedAt = Date().addingTimeInterval(-29 * 24 * 60 * 60)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try DocumentExport.archiveData([], groups: [], recentlyDeleted: [old, recent]).write(to: saveURL)

        let manager = DocumentManager(directory: directory)
        XCTAssertEqual(manager.recentlyDeleted.map(\.title), ["Recent"])
    }

    func testDeletePermanentlyAndEmpty() {
        let manager = DocumentManager(directory: directory)
        let a = makeDocument("A"), b = makeDocument("B")
        manager.documents = [a, b]
        manager.deleteDocument(a)
        manager.deleteDocument(b)

        manager.deletePermanently(a)
        XCTAssertEqual(manager.recentlyDeleted.map(\.title), ["B"])
        manager.emptyRecentlyDeleted()
        XCTAssertTrue(manager.recentlyDeleted.isEmpty)
        XCTAssertTrue(DocumentManager(directory: directory).recentlyDeleted.isEmpty)
    }

    func testImportingACopyOfADeletedDocumentGivesItItsOwnIdentity() throws {
        let manager = DocumentManager(directory: directory)
        let doc = makeDocument("Essay")
        manager.documents = [doc]
        let archive = try DocumentExport.archiveData([doc])
        manager.deleteDocument(doc)

        let copy = try DocumentExport.library(fromArchive: archive).documents[0]
        manager.importDocuments([copy]) { _ in XCTFail("not a conflict"); return .skip }
        XCTAssertNotEqual(copy.id, doc.id)
        manager.restoreDocument(doc)
        XCTAssertEqual(Set(manager.documents.map(\.id)).count, 2)
    }

    // MARK: - Groups and order

    func testRemovingAProjectMovesItsDocumentsOntoItsShelf() {
        let manager = DocumentManager(directory: directory)
        let shelf = LibraryGroup(name: "Shelf", kind: .shelf)
        let project = LibraryGroup(name: "Project", kind: .project, parentID: shelf.id)
        let doc = makeDocument("In project")
        doc.groupID = project.id
        manager.groups = [shelf, project]
        manager.documents = [doc]

        manager.removeGroup(project.id)
        XCTAssertEqual(manager.groups, [shelf])
        XCTAssertEqual(doc.groupID, shelf.id)

        manager.removeGroup(shelf.id)
        XCTAssertTrue(manager.groups.isEmpty)
        XCTAssertNil(doc.groupID)
        XCTAssertEqual(manager.documents.count, 1, "removing a group never removes documents")
    }

    func testMovingADocumentOnlySwapsWithItsSiblings() {
        let manager = DocumentManager(directory: directory)
        let project = LibraryGroup(name: "Project", kind: .project)
        let a = makeDocument("A"), b = makeDocument("B"), loose = makeDocument("Loose")
        a.groupID = project.id
        b.groupID = project.id
        manager.groups = [project]
        manager.documents = [a, loose, b]

        manager.moveDocument(b, by: -1)
        XCTAssertEqual(manager.documents.map(\.title), ["B", "Loose", "A"])
        manager.moveDocument(b, by: -1)
        XCTAssertEqual(manager.documents.map(\.title), ["B", "Loose", "A"], "already first in its project")
    }
}

/// Automatic snapshots beyond the most recent 50 are thinned to one per day.
@MainActor
final class SnapshotPruningTests: XCTestCase {

    private func decodeDocument(snapshots: [(Date, String?)], content: String) throws -> Document {
        let formatter = ISO8601DateFormatter()
        let list = snapshots.enumerated().map { index, item -> [String: Any] in
            var s: [String: Any] = ["id": UUID().uuidString, "content": "Version \(index).",
                                    "timestamp": formatter.string(from: item.0), "note": ""]
            if let name = item.1 { s["name"] = name }
            return s
        }
        let json: [String: Any] = ["id": UUID().uuidString, "title": "T", "content": content,
                                   "snapshots": list, "darlings": [], "notes": [], "reasons": [:]]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Document.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testOlderAutomaticSnapshotsKeepOnePerDayAndNamedOnesAreKept() throws {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: noon)!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: noon)!

        var history: [(Date, String?)] = (0..<10).map { (threeDaysAgo.addingTimeInterval(Double($0) * 60), nil) }
        history.append((threeDaysAgo.addingTimeInterval(700), "Named"))
        history += (0..<50).map { (yesterday.addingTimeInterval(Double($0) * 60), nil) }

        let doc = try decodeDocument(snapshots: history, content: "Brand new text.")
        doc.takeSnapshot()

        // 61 automatic: the oldest 11 are thinned to one per day (two days), so 9 go.
        XCTAssertEqual(doc.snapshots.filter(\.isAutomatic).count, 52)
        XCTAssertEqual(doc.snapshots.filter { !$0.isAutomatic }.map(\.name), ["Named"])
        XCTAssertEqual(doc.snapshots.last?.content, "Brand new text.")
        XCTAssertEqual(doc.snapshots.first?.content, "Version 9.", "the last one of the oldest day survives")
    }
}
