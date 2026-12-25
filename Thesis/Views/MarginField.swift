// MarginField.swift — Thesis
// Where a margin entry is written. A text view of its own rather than SwiftUI's field, so that
// - it takes the keyboard the moment it is made, before another key can reach the text, where
//   keys are commands;
// - the caret starts at the end, where a field would select everything to be typed over;
// - undo in a note never reaches the text's history.

import SwiftUI
import AppKit

struct MarginField: NSViewRepresentable {
    @Binding var text: String
    let label: String
    /// Every change, as it is made: the next event may already be the click that leaves.
    let onWrite: (String) -> Void
    let onFinish: () -> Void
    let onStep: (_ forward: Bool) -> Void
    /// ⌘ and a digit; true if it did something.
    let onDigit: (Int) -> Bool
    /// The keyboard went elsewhere.
    let onLeave: () -> Void

    func makeNSView(context: Context) -> FieldTextView {
        let view = FieldTextView(frame: .zero)
        view.isRichText = false
        view.allowsUndo = true
        view.isContinuousSpellCheckingEnabled = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: Theme.TextSize.secondary.rawValue)
        view.textColor = .labelColor
        view.insertionPointColor = Theme.accent
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.string = text
        view.setSelectedRange(NSRange(location: text.utf16Length, length: 0))
        view.setAccessibilityLabel(label)
        view.delegate = context.coordinator
        view.onLeave = onLeave
        view.onDigit = onDigit
        return view
    }

    func updateNSView(_ view: FieldTextView, context: Context) {
        context.coordinator.field = self
        view.onDigit = onDigit
        view.setAccessibilityLabel(label)
        if view.string != text, !view.hasMarkedText() { view.string = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FieldTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(forWidth: width))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var field: MarginField
        private let undoManager = UndoManager()

        init(_ field: MarginField) { self.field = field }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            field.onWrite(view.string)
            field.text = view.string
        }

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.cancelOperation(_:)):
                field.onFinish()
            case #selector(NSResponder.insertLineBreak(_:)):       // ⇧Return, like ⌥Return
                view.insertNewlineIgnoringFieldEditor(nil)
            case #selector(NSResponder.insertTab(_:)):
                field.onStep(true)
            case #selector(NSResponder.insertBacktab(_:)):
                field.onStep(false)
            default:
                return false
            }
            return true
        }
    }
}

final class FieldTextView: NSTextView {
    var onLeave: (() -> Void)?
    var onDigit: ((Int) -> Bool)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           let digit = event.charactersIgnoringModifiers.flatMap(Int.init), onDigit?(digit) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        onLeave?()
        return true
    }

    /// Room for every line at this width, an empty last one included.
    func height(forWidth width: CGFloat) -> CGFloat {
        let measure = NSTextStorage(string: string + "\u{200B}", attributes: [.font: font as Any])
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        measure.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height)
    }
}
