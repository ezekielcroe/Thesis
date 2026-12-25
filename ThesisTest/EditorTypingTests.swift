import XCTest
import SwiftUI
import AppKit
@testable import Thesis

/// Typing in the real text view (AppKit, Markdown styling, notes), in an offscreen window.
@MainActor
final class EditorTypingTests: XCTestCase {
    private var window: NSWindow!
    private var textView: ModalTextView!
    private var document: Thesis.Document!

    private func findTextView(in view: NSView) -> ModalTextView? {
        if let found = view as? ModalTextView { return found }
        return view.subviews.lazy.compactMap { self.findTextView(in: $0) }.first
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }

    private func open(_ text: String) throws {
        // Markdown styling on (the default), whatever an earlier run left behind.
        UserDefaults.standard.removeObject(forKey: MarkdownSettings.styleEditorKey)
        document = Thesis.Document(title: "Typing")
        document.content = text
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let manager = DocumentManager(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        window.contentView = NSHostingView(rootView: EditorView(document: document).environmentObject(manager))
        window.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        textView = try XCTUnwrap(findTextView(in: window.contentView!))
        window.makeFirstResponder(textView)
    }

    override func tearDown() {
        window?.close()
        super.tearDown()
    }

    func testCodeIsNotCheckedForSpelling() throws {
        try open("Press `ds` or dss.\n```\ndss\n```\n| dss |")
        let text = textView.string as NSString
        func state(of words: String) -> Int? {
            textView.delegate?.textView?(textView, shouldSetSpellingState: 1, range: text.range(of: words))
        }
        XCTAssertEqual(state(of: "ds`"), 0)
        XCTAssertEqual(state(of: "dss."), 1)
        XCTAssertEqual(state(of: "dss\n```"), 0)
        XCTAssertEqual(state(of: "dss |"), 1, "a table is prose")
    }

    /// The view can be made some time before SwiftUI puts it in the window.
    func testAnOpenedDocumentTakesTheKeyboardWhenItReachesTheWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let late = ModalTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        late.takesKeyboardOnArrival = true
        settle()
        window.contentView?.addSubview(late)
        settle()
        XCTAssertTrue(window.firstResponder === late)
    }

    func testAnOpenedDocumentLeavesTheKeyboardWithANameBeingTyped() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let name = NSTextField(frame: NSRect(x: 0, y: 220, width: 200, height: 24))
        window.contentView?.addSubview(name)
        window.makeFirstResponder(name)
        let late = ModalTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        late.takesKeyboardOnArrival = true
        window.contentView?.addSubview(late)
        settle()
        XCTAssertNotNil(name.currentEditor())
        XCTAssertTrue(window.firstResponder === name.currentEditor())
    }

    private func type(_ text: String) {
        for character in text {
            textView.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
            settle()
        }
    }

    func testTypingInAnEarlierParagraphKeepsTheCursorWhereYouAreTyping() throws {
        try open("First paragraph here.\nSecond paragraph here.\nThird paragraph here.")
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        type("abc")
        XCTAssertEqual(textView.string, "Firstabc paragraph here.\nSecond paragraph here.\nThird paragraph here.")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))
    }

    func testTypingInAMarkdownHeadingKeepsTheCursorToo() throws {
        try open("# Heading\nBody text with **bold** words.\nMore.")
        textView.setSelectedRange(NSRange(location: 9, length: 0))
        type(" two")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 0))
        XCTAssertTrue(textView.string.hasPrefix("# Heading two\n"))
        // The typed words are styled as part of the heading.
        let font = textView.textStorage?.attribute(.font, at: 11, effectiveRange: nil) as? NSFont
        XCTAssertEqual(font?.fontDescriptor.symbolicTraits.contains(.bold), true)
    }

    func testANoteKeepsItsWordsWhenTypingElsewhereInItsParagraph() throws {
        try open("Alpha beta gamma.\nNext line.")
        document.addNote("check", category: .note, range: NSRange(location: 6, length: 4))   // "beta"
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        type("X")
        settle()
        XCTAssertEqual(document.notes.first?.range, NSRange(location: 7, length: 4))
        XCTAssertEqual((textView.string as NSString).substring(with: document.notes.first!.range), "beta")
    }
}
