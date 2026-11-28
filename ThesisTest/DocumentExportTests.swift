import XCTest
@testable import Thesis

@MainActor
final class DocumentExportTests: XCTestCase {

    private func sampleDocument() -> Document {
        let doc = Document(title: "On Rivers")
        doc.content = "Rivers carve valleys.\nThey also carry silt."
        doc.takeSnapshot(name: "First draft", note: "Got the idea down")
        doc.content = "Rivers carve valleys.\nThey carry silt to the sea."
        doc.addNote("cite this", category: .todo, range: NSRange(location: 0, length: 21))
        return doc
    }

    func testPlainTextIsTheTextAsWritten() {
        XCTAssertEqual(DocumentExport.plainText(sampleDocument()),
                       "Rivers carve valleys.\nThey carry silt to the sea.\n")
    }

    func testMarkdownHasTitleAndBlankLinesBetweenParagraphs() {
        XCTAssertEqual(DocumentExport.markdown(sampleDocument()),
                       "# On Rivers\n\nRivers carve valleys.\n\nThey carry silt to the sea.\n")
    }

    func testSuggestedFileNameIsSafe() {
        XCTAssertEqual(DocumentExport.suggestedFileName(title: "Draft 2/3: ideas", format: .pdf), "Draft 2-3- ideas.pdf")
        XCTAssertEqual(DocumentExport.suggestedFileName(title: "  ", format: .markdown), "Untitled.md")
    }

    func testExportFormatFromCommand() {
        XCTAssertEqual(ExportFormat(command: "MD"), .markdown)
        XCTAssertEqual(ExportFormat(command: "backup"), .archive)
        XCTAssertEqual(ExportFormat(command: "docx"), .word)
        XCTAssertNil(ExportFormat(command: "pages"))
    }

    func testArchiveRoundTripKeepsEverything() throws {
        let doc = sampleDocument()
        let restored = try DocumentExport.library(fromArchive: DocumentExport.archiveData([doc])).documents
        XCTAssertEqual(restored.count, 1)
        let copy = try XCTUnwrap(restored.first)
        XCTAssertEqual(copy.id, doc.id)
        XCTAssertEqual(copy.title, doc.title)
        XCTAssertEqual(copy.content, doc.content)
        // (Compared field by field: ISO 8601 dates drop fractions of a second.)
        XCTAssertEqual(copy.snapshots.map(\.id), doc.snapshots.map(\.id))
        XCTAssertEqual(copy.snapshots.map(\.content), doc.snapshots.map(\.content))
        XCTAssertEqual(copy.snapshots.map(\.name), ["First draft"])
        XCTAssertEqual(copy.notes.map(\.text), ["cite this"])
    }

    func testImportAcceptsTheAppsOwnLibraryFile() throws {
        // documents.json is written in the archive format, with the shelves and projects.
        let library = try DocumentExport.archiveData([sampleDocument(), Document(title: "Second")], groups: [])
        XCTAssertEqual(try DocumentExport.library(fromArchive: library).documents.map(\.title), ["On Rivers", "Second"])
    }

    func testImportRejectsOtherFiles() {
        XCTAssertThrowsError(try DocumentExport.library(fromArchive: Data("{\"hello\": 1}".utf8)))
        // A bare list of documents (the pre-archive save format) is no longer read.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        XCTAssertThrowsError(try DocumentExport.library(fromArchive: encoder.encode([sampleDocument()])))
    }

    func testNewIdentityForKeepBoth() {
        let doc = Document()
        let original = doc.id
        doc.assignNewIdentity()
        XCTAssertNotEqual(doc.id, original)
    }
}
