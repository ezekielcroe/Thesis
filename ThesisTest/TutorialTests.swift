import XCTest
import AppKit
@testable import Thesis

/// The written tutorial, as Help ▸ Tutorial shows it.
@MainActor
final class TutorialTests: XCTestCase {

    private func tutorial() throws -> Tutorial { try XCTUnwrap(Tutorial.shared, "Tutorial.md isn't in the app") }

    private func rendered(_ tutorial: Tutorial) -> NSAttributedString {
        MarkdownRenderer.render(title: nil, markdown: tutorial.markdown, style: .print, eachLineIsAParagraph: false)
    }

    private func anchors(in text: NSAttributedString) -> [String] {
        var found: [String] = []
        text.enumerateAttribute(.headingAnchor, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let anchor = value as? String { found.append(anchor) }
        }
        return found
    }

    func testEverySectionIsListedAndCanBeGoneTo() throws {
        let tutorial = try tutorial()
        let anchors = anchors(in: rendered(tutorial))
        XCTAssertGreaterThanOrEqual(tutorial.sections.count, 18)
        for (index, section) in tutorial.sections.enumerated() {
            XCTAssertTrue(section.title.hasPrefix("\(index + 1). "), section.title)
            XCTAssertTrue(anchors.contains(section.anchor), section.anchor)
        }
        XCTAssertEqual(Set(anchors).count, anchors.count, "two headings share an anchor")
    }

    func testEveryLinkWithinTheTextLandsOnAHeading() throws {
        let text = rendered(try tutorial())
        let anchors = Set(anchors(in: text))
        var links = 0
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let url = value as? URL else { return }
            links += 1
            if url.scheme == nil {
                XCTAssertTrue(anchors.contains(url.fragment ?? ""), "\(url) in “\((text.string as NSString).substring(with: range))”")
            }
        }
        XCTAssertGreaterThan(links, 5)
    }

    /// GitHub shows the contents list, so its links have to land too.
    func testTheContentsListMatchesTheSections() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Tutorial", withExtension: "md"))
        let source = try String(contentsOf: url, encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "**Contents**"))
        let end = try XCTUnwrap(source.range(of: "\n---\n", range: start.upperBound..<source.endIndex))
        let listed = source[start.upperBound..<end.lowerBound].components(separatedBy: "](#").dropFirst()
            .map { String($0.prefix { $0 != ")" }) }
        XCTAssertEqual(listed, try tutorial().sections.map(\.anchor))
    }

    func testNoMarkdownIsLeftInTheText() throws {
        let text = rendered(try tutorial())
        XCTAssertFalse(text.string.contains("<a "))
        XCTAssertFalse(text.string.contains("**Contents**"))
        // Outside code, where the tutorial shows Markdown on purpose.
        text.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard value == nil else { return }
            let piece = (text.string as NSString).substring(with: range)
            for mark in ["**", "](", "|--", "~~"] { XCTAssertFalse(piece.contains(mark), "\(mark) in “\(piece.prefix(120))”") }
        }
    }

    func testAParagraphOverSeveralLinesIsOneParagraph() {
        let text = MarkdownRenderer.render(title: nil, markdown: "One line\nand the next.\n\nAnother.", style: .print,
                                           eachLineIsAParagraph: false)
        XCTAssertEqual(text.string, "One line and the next.\nAnother.")
    }

    func testAnchorsFollowGitHubsRule() {
        XCTAssertEqual(MarkdownSource.anchor(forHeading: "7. Search and the command line"), "7-search-and-the-command-line")
        XCTAssertEqual(MarkdownSource.anchor(forHeading: "What you'll see"), "what-youll-see")
        let repeated = MarkdownRenderer.render(title: nil, markdown: "# Notes\n# Notes", style: .print)
        XCTAssertEqual(anchors(in: repeated), ["notes", "notes-1"])
    }
}

/// Tables, in Preview, the tutorial and exports.
@MainActor
final class MarkdownTableTests: XCTestCase {

    /// The cells as laid out: row, column and text.
    private func cells(_ text: NSAttributedString) -> [[String]] {
        var rows: [[String]] = []
        let string = text.string as NSString
        var location = 0
        while location < string.length {
            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            if let block = style?.textBlocks.first as? NSTextTableBlock {
                while rows.count <= block.startingRow { rows.append([]) }
                XCTAssertEqual(block.startingColumn, rows[block.startingRow].count)
                rows[block.startingRow].append(string.substring(with: range).trimmingCharacters(in: .newlines))
            }
            location = NSMaxRange(range)
        }
        return rows
    }

    private func rendered(_ markdown: String) -> NSAttributedString {
        MarkdownRenderer.render(title: nil, markdown: markdown, style: .print)
    }

    func testEachCellHasItsPlace() {
        let text = rendered("| Key | Does |\n|---|---|\n| `d` | **Cuts** it |\n| `y` | Copies |\n\nAfter.")
        XCTAssertEqual(cells(text), [["Key", "Does"], ["d", "Cuts it"], ["y", "Copies"]])
        XCTAssertTrue(text.string.hasSuffix("\nAfter."))
    }

    func testEmptyCellsKeepTheirColumns() {
        XCTAssertEqual(cells(rendered("| a | b | c |\n|---|---|---|\n|  | 2 |  |\n| 1 |  | 3 |\n\nAfter.")),
                       [["a", "b", "c"], ["", "2", ""], ["1", "", "3"]])
        XCTAssertEqual(cells(rendered("| a | b |\n|---|---|\n| 1 |  |")), [["a", "b"], ["1", ""]])
    }

    func testTwoTablesStayApart() throws {
        let text = rendered("| a |\n|---|\n| 1 |\n\nBetween.\n\n| b |\n|---|\n| 2 |")
        var tables: [NSTextTable] = []
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            guard let block = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock else { return }
            if !tables.contains(where: { $0 === block.table }) { tables.append(block.table) }
        }
        XCTAssertEqual(tables.count, 2)
        let between = (text.string as NSString).range(of: "Between.").location
        let style = try XCTUnwrap(text.attribute(.paragraphStyle, at: between, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertTrue(style.textBlocks.isEmpty)
    }

    /// Where each cell of the first row starts, laid out 600 points wide.
    private func columnStarts(_ markdown: String) -> [CGFloat] {
        let storage = NSTextStorage(attributedString: rendered(markdown))
        let layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 600, height: 10_000))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        var starts: [CGFloat] = []
        storage.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let block = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock, block.startingRow == 0 else { return }
            starts.append(layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: range.location), effectiveRange: nil).minX)
        }
        return starts
    }

    func testAShortColumnIsOnlyAsWideAsItsText() {
        let long = "goes to the next sentence, or the one after that when it is pressed twice in a row"
        let two = columnStarts("| Key | Does |\n|---|---|\n| `d` | \(long) |")
        XCTAssertEqual(two.count, 2)
        XCTAssertLessThan(two[1], 80)
        let three = columnStarts("| Key | Does | Why |\n|---|---|---|\n| `d` | \(long) | \(long) |")
        XCTAssertLessThan(three[1], 80)
        XCTAssertEqual(three[2] - three[1], 600 - three[2], accuracy: 24)
        let short = columnStarts("| Key | Does |\n|---|---|\n| `d` | cuts |")
        XCTAssertLessThan(short[1], 80)
        let numbers = columnStarts("| Day | Words |\n|---|--:|\n| 1 | 200 |")
        XCTAssertGreaterThan(numbers[1], 250)
    }

    /// macOS leaves tables out of Word files, so a row has to stay on one line there.
    func testAWordFileKeepsEachRowOnALine() throws {
        let data = try Exporter.wordData(title: nil, markdown: "Before.\n| a | b | c |\n|---|---|---|\n| 1 |  | 3 |\n|  | 2 |  |\n\nAfter.")
        let read = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
                                          documentAttributes: nil)
        XCTAssertEqual(read.string.trimmingCharacters(in: .newlines), "Before.\na\tb\tc\n1\t\t3\n\t2\nAfter.")
    }

    func testAlignmentIsKept() throws {
        let text = rendered("| a | b |\n|:--|--:|\n| 1 | 2 |")
        let two = (text.string as NSString).range(of: "2").location
        let style = try XCTUnwrap(text.attribute(.paragraphStyle, at: two, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(style.alignment, .right)
    }
}

/// The page of the tutorial window: links and the list of sections.
@MainActor
final class TutorialPageTests: XCTestCase {
    private var window: NSWindow!
    private var page: PreviewTextView!
    private var reader: TutorialReader!
    private var tutorial: Tutorial!
    private var savedSection: String?

    override func setUp() async throws {
        savedSection = UserDefaults.standard.string(forKey: TutorialReader.sectionKey)
        UserDefaults.standard.removeObject(forKey: TutorialReader.sectionKey)
        tutorial = try XCTUnwrap(Tutorial.shared)
        let (scrollView, textView) = PreviewTextView.inScrollView()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scrollView.frame = window.contentView!.bounds
        window.contentView!.addSubview(scrollView)
        textView.textStorage?.setAttributedString(
            MarkdownRenderer.render(title: nil, markdown: tutorial.markdown, style: .print, eachLineIsAParagraph: false))
        page = textView
        reader = TutorialReader()
        reader.shows(tutorial, on: page)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedSection, forKey: TutorialReader.sectionKey)
        window.close()
        (window, page, reader) = (nil, nil, nil)
    }

    private var top: CGFloat { page.enclosingScrollView!.contentView.bounds.minY }

    func testChoosingASectionGoesThereAndMarksIt() {
        XCTAssertEqual(reader.section, tutorial.sections[0].anchor)
        for section in tutorial.sections.dropLast() {
            reader.go(to: section.anchor)
            XCTAssertEqual(reader.section, section.anchor)
            XCTAssertEqual(page.lineTop(at: page.location(ofHeading: section.anchor)!) - top, 0, accuracy: 1, section.title)
        }
    }

    func testALinkInTheTextGoesToItsHeading() {
        page.clicked(onLink: URL(string: "#darlings")!, at: 0)
        XCTAssertEqual(page.lineTop(at: page.location(ofHeading: "darlings")!) - top, 0, accuracy: 1)
        XCTAssertTrue(reader.section?.hasPrefix("10-") == true)
    }

    func testItOpensWhereTheWriterLeftOff() {
        let left = tutorial.sections[6].anchor
        reader.go(to: left)
        page.enclosingScrollView!.contentView.scroll(to: .zero)
        UserDefaults.standard.set(left, forKey: TutorialReader.sectionKey)
        let next = TutorialReader()
        next.shows(tutorial, on: page)
        next.resume()
        XCTAssertEqual(next.section, left)
    }

    func testTheFindShortcutsAreForThisPage() throws {
        func event(_ key: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                           context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
        }
        XCTAssertEqual(PreviewTextView.findAction(for: try event("f", .command)), .showFindInterface)
        XCTAssertEqual(PreviewTextView.findAction(for: try event("g", .command)), .nextMatch)
        XCTAssertEqual(PreviewTextView.findAction(for: try event("G", [.command, .shift])), .previousMatch)
        XCTAssertNil(PreviewTextView.findAction(for: try event("f", [.command, .option])))
        XCTAssertFalse(try XCTUnwrap(page).performKeyEquivalent(with: try event("f", .command)), "Preview leaves ⌘F to the menu")
    }
}

/// Preview, opened partway through a long document.
@MainActor
final class LongPreviewTests: XCTestCase {
    func testItOpensAtTheParagraphBeingRead() {
        let (scrollView, page) = PreviewTextView.inScrollView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        scrollView.frame = window.contentView!.bounds
        window.contentView!.addSubview(scrollView)
        let markdown = (1...600).map { "Paragraph number \($0) goes on for a while, so that it takes more than one line of the page to set." }
            .joined(separator: "\n")
        page.textStorage?.setAttributedString(MarkdownRenderer.render(title: nil, markdown: markdown, style: .screen))
        page.scroll(to: ReadingPosition(words: ["Paragraph", "number", "300"], fraction: 0.5, offset: 12, atTop: false))
        let start = (page.string as NSString).range(of: "Paragraph number 300 ").location
        XCTAssertEqual(page.lineTop(at: start) - scrollView.contentView.bounds.minY, 12, accuracy: 1)
    }
}
