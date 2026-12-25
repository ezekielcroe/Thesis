import XCTest
import SwiftUI
@testable import Thesis

/// The writer's place on the page while the window changes width.
@MainActor
final class ResizeTests: XCTestCase {
    private var window: NSWindow!
    private var draft: ModalTextView!
    private let widths: [CGFloat] = [1240, 1100, 1000, 900, 700, 640, 560, 480, 640, 900, 1240]

    override func tearDown() {
        window?.close()
        super.tearDown()
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func settle(_ seconds: Double = 0.06) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func open(paragraphs: Int = 80) throws {
        let doc = Thesis.Document(title: "Long")
        doc.content = (1...paragraphs).map { "Paragraph \($0) says what it has to say about the river and the town, and then it says a little more, so that it wraps." }.joined(separator: "\n")
        doc.takeSnapshot(name: "First")
        let manager = DocumentManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 700),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EditorView(document: doc, panelFits: false).environmentObject(manager))
        window.makeKeyAndOrderFront(nil)
        settle(0.3)
        draft = try XCTUnwrap(find(ModalTextView.self, in: window.contentView!))
    }

    private func resize(to width: CGFloat, height: CGFloat = 700) {
        window.setContentSize(NSSize(width: width, height: height))
        settle()
    }

    /// How far the page is scrolled from its own top edge.
    private func y(_ view: NSTextView) -> CGFloat {
        XCTAssertEqual(view.frame.origin, .zero, "the page starts at the top of its scroll view")
        return view.enclosingScrollView!.contentView.bounds.minY
    }

    private func scroll(_ view: NSTextView, toParagraph number: Int) {
        let place = (view.string as NSString).range(of: "Paragraph \(number) ").location
        let clip = view.enclosingScrollView!.contentView
        clip.scroll(to: NSPoint(x: 0, y: view.lineTop(at: place)))
        view.enclosingScrollView!.reflectScrolledClipView(clip)
        settle()
    }

    private func topParagraph(_ view: NSTextView) -> String {
        let text = view.string as NSString
        let line = text.lineRange(for: NSRange(location: view.character(atHeight: y(view) + 1), length: 0))
        return text.substring(with: line).components(separatedBy: " says").first ?? ""
    }

    func testAPageOpensAtItsTopAndStaysThere() throws {
        try open()
        XCTAssertEqual(y(draft), 0)
        for width in widths {
            resize(to: width)
            XCTAssertEqual(y(draft), 0, "\(width)")
        }
    }

    /// Around the height at which a short text starts to need scrolling.
    func testAShortPageStaysAtItsTop() throws {
        for paragraphs in [6, 8, 10] {
            try open(paragraphs: paragraphs)
            for (width, height) in [(1240, 820), (1240, 500), (900, 420), (480, 700), (700, 600), (1100, 450), (1240, 900)] {
                resize(to: CGFloat(width), height: CGFloat(height))
                XCTAssertEqual(y(draft), 0, "\(paragraphs) paragraphs at \(width) by \(height)")
            }
            window.close()
        }
    }

    /// What happens when the window's edge is dragged and let go, or the Library slides away.
    func testLettingGoOfTheEdgeKeepsThePlace() throws {
        try open()
        func drag(to width: CGFloat) {
            window.contentView!.viewWillStartLiveResize()
            draft.viewWillStartLiveResize()
            for step in 1...6 {
                window.setContentSize(NSSize(width: window.frame.width + (width - window.frame.width) * CGFloat(step) / 6, height: 700))
                settle(0.02)
            }
            draft.viewDidEndLiveResize()
            window.contentView!.viewDidEndLiveResize()
            settle()
        }
        for width in [900, 480, 700, 1240] as [CGFloat] {
            drag(to: width)
            XCTAssertEqual(y(draft), 0, "\(width)")
        }
        scroll(draft, toParagraph: 30)
        for width in [900, 480, 700, 1240] as [CGFloat] {
            drag(to: width)
            XCTAssertEqual(topParagraph(draft), "Paragraph 30", "\(width)")
        }
    }

    func testAChangeOfHeightKeepsTheLineAtTheTop() throws {
        try open()
        scroll(draft, toParagraph: 30)
        for height in [600, 420, 900, 700] as [CGFloat] {
            resize(to: 1240, height: height)
            XCTAssertEqual(topParagraph(draft), "Paragraph 30", "\(height)")
        }
    }

    func testTheLineAtTheTopStaysThere() throws {
        try open()
        scroll(draft, toParagraph: 30)
        let start = y(draft)
        for width in widths {
            resize(to: width)
            XCTAssertEqual(topParagraph(draft), "Paragraph 30", "\(width)")
        }
        XCTAssertEqual(y(draft), start, accuracy: 1, "back where it was")
    }

    func testDraggingTheEdgeBackAndForthDoesNotCreep() throws {
        try open()
        scroll(draft, toParagraph: 40)
        let clip = draft.enclosingScrollView!.contentView
        clip.scroll(to: NSPoint(x: 0, y: y(draft) + 27))        // its second line
        let start = y(draft)
        for step in 0..<60 {
            window.setContentSize(NSSize(width: 1240 - CGFloat(step % 20) * 23, height: 700))
            settle(0.005)
        }
        resize(to: 1240)
        XCTAssertEqual(y(draft), start, accuracy: 1)
    }

    func testScrollingBetweenTwoResizesIsKept() throws {
        try open()
        scroll(draft, toParagraph: 30)
        resize(to: 900)
        scroll(draft, toParagraph: 50)
        resize(to: 640)
        XCTAssertEqual(topParagraph(draft), "Paragraph 50")
    }

    func testTheEndOfTheTextIsNotScrolledPast() throws {
        try open()
        scroll(draft, toParagraph: 80)
        for width in widths {
            resize(to: width)
            let clip = draft.enclosingScrollView!.contentView
            XCTAssertLessThanOrEqual(clip.bounds.maxY, draft.frame.height + 1, "\(width)")
        }
    }

    func testTheChangesPageKeepsItsPlaceToo() throws {
        try open()
        draft.engine!.pageViewRequest = .changes
        settle(0.4)
        let page = try XCTUnwrap(find(PreviewTextView.self, in: window.contentView!))
        XCTAssertEqual(y(page), 0)
        resize(to: 700)
        XCTAssertEqual(y(page), 0)
        scroll(page, toParagraph: 30)
        for width in widths {
            resize(to: width)
            XCTAssertEqual(topParagraph(page), "Paragraph 30", "\(width)")
        }
    }
}
