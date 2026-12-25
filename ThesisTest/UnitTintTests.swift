import XCTest
import SwiftUI
import AppKit
@testable import Thesis

/// The tinted sentence and the hints after a verb: what a key will act on, shown before it
/// is pressed.
@MainActor
final class UnitTintTests: XCTestCase {
    private var buffer: TestBuffer!
    private var engine: EditorEngine!

    private func load(_ text: String, cursor: Int = 0) {
        let doc = Thesis.Document()
        doc.content = text
        engine = EditorEngine(document: doc)
        buffer = TestBuffer(text)
        buffer.onChange = { [unowned self] in self.engine.textDidChange() }
        buffer.onSelect = { [unowned self] in self.engine.selectionDidChange() }
        engine.attach(buffer)
        buffer.cursorRange = NSRange(location: cursor, length: 0)
        engine.selectionDidChange()                               // even when it starts at 0
    }

    private func press(_ keys: String) {
        for c in keys { engine.handle(.char(c)) }
    }

    private var tinted: String? {
        buffer.unit.map { (buffer.bufferText as NSString).substring(with: $0) }
    }

    // MARK: The tint

    func testTheTintIsWhatDeleteSentenceTakes() {
        let text = "# A heading\nOne here now. Two here, and more.\n\nThree  here.  Four? \nFive."
        for position in 0...text.utf16Length {
            load(text, cursor: position)
            let shown = tinted
            press("ds")
            XCTAssertEqual(engine.register?.text, shown, "at \(position)")
        }
    }

    func testTheTintFollowsTheCursor() {
        load("One here. Two here. Three here.")
        XCTAssertEqual(tinted, "One here.")
        press("l")
        XCTAssertEqual(tinted, "Two here.")
        buffer.cursorRange = NSRange(location: 22, length: 0)     // a click
        XCTAssertEqual(tinted, "Three here.")
    }

    func testTheTintFollowsEditsAndUndo() {
        load("One here. Two small birds. Three here.", cursor: 14)
        press("ds")
        XCTAssertEqual(tinted, "Three here.")
        press("u")
        XCTAssertEqual(tinted, "Two small birds.")
        press("dw")
        XCTAssertEqual(tinted, "Two birds.")
    }

    func testThereIsNoTintWhileWritingOrSelecting() {
        load("One here. Two here.")
        press("i")
        XCTAssertNil(tinted)
        buffer.type("Zero here. ")
        XCTAssertNil(tinted)
        engine.handle(.escape)
        XCTAssertNotNil(tinted)
        press("v")
        XCTAssertNil(tinted, "Visual mode shows its own selection")
        engine.handle(.escape)
        XCTAssertEqual(tinted, "One here.")
    }

    func testTheTintStaysWhileTypingACommand() {
        load("One here. Two here.", cursor: 12)
        press(":w")
        XCTAssertEqual(tinted, "Two here.")
        engine.handle(.escape)
        XCTAssertEqual(tinted, "Two here.")
    }

    func testAnEmptyDocumentHasNoTint() {
        load("")
        engine.handle(.escape)
        XCTAssertNil(tinted)
    }

    // MARK: Verb hints

    func testAVerbListsItsObjectsAndHowMuchEachTakes() {
        load("One small step, then another one. Two here.\nNext line.")
        XCTAssertNil(engine.verbHint)
        press("d")
        let hint = engine.verbHint
        XCTAssertEqual(hint?.op, .delete)
        XCTAssertEqual(hint?.objects.map(\.key), ["w", "c", "s", "p"])
        XCTAssertEqual(hint?.objects.map(\.words), [1, 3, 6, 8])
        press("s")
        XCTAssertNil(engine.verbHint)
    }

    func testHintsNameEveryObjectAVerbAccepts() {
        for object in EditorEngine.objects {
            XCTAssertEqual(EditorEngine.object(for: object.key), object.kind)
        }
        XCTAssertEqual(Set(EditorEngine.objects.map(\.kind)), Set(UnitKind.allCases))
    }

    func testHintsInAnEmptyDocumentStillNameTheObjects() {
        load("")
        engine.handle(.escape)
        press("c")
        XCTAssertEqual(engine.verbHint?.objects.map(\.words), [0, 0, 0, 0])
    }

    // MARK: The status line

    private func bar(_ hint: VerbHint?, changes: ChangeStatus = .init(statement: "Changes since “Second draft”", when: "2 hours ago")) -> StatusBar {
        StatusBar(mode: .normal, pending: hint == nil ? .none : .op(.delete), hint: hint, message: nil,
                  stats: TextStats(words: 12_345, sentences: 600, paragraphs: 90),
                  changes: changes,
                  openNotes: 2, searchMatchCount: 0)
    }

    private func height(_ hint: VerbHint?, width: CGFloat) -> CGFloat {
        NSHostingController(rootView: bar(hint)).sizeThatFits(in: NSSize(width: width, height: 200)).height
    }

    func testHintsFitTheNarrowestWindow() {
        func width(_ view: some View) -> CGFloat {
            NSHostingController(rootView: view.fixedSize()).sizeThatFits(in: NSSize(width: 4000, height: 200)).width
        }
        for op in Operator.allCases {
            let hint = VerbHint(op: op, objects: EditorEngine.objects.map { .init(key: $0.key, kind: $0.kind, words: 9) })
            // The status line's padding, the caret's shape with its gap, the verb, and a gap.
            let label = 16 + 8 + 8 + width(Text("\(op.displayName)…").font(.ui(.secondary, weight: .medium))) + 16
            let row = width(VerbHints(hint: hint).row(amounts: false).font(.ui(.secondary)))
            XCTAssertLessThanOrEqual(label + row + 16, PaneLayout.editorWidth, op.displayName)
        }
    }

    func testTheStatusLineIsOneLineHoweverLongTheName() {
        let long = ChangeStatus(statement: "Changes since “\(String(repeating: "A long name for a draft ", count: 12))”", when: "5 days ago")
        for width in [PaneLayout.editorWidth, 700, 1240] {
            let height = NSHostingController(rootView: bar(nil, changes: long)).sizeThatFits(in: NSSize(width: width, height: 200)).height
            XCTAssertEqual(height, self.height(nil, width: width), accuracy: 0.5, "at \(width)")
        }
    }

    func testHintsDoNotChangeTheStatusLineHeight() {
        let long = VerbHint(op: .delete, objects: EditorEngine.objects.map { .init(key: $0.key, kind: $0.kind, words: 1_250) })
        for width in [PaneLayout.editorWidth, 700, 1240] {
            XCTAssertEqual(height(long, width: width), height(nil, width: width), accuracy: 0.5, "at \(width)")
        }
    }
}
