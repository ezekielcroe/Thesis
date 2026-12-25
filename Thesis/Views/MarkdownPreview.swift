// MarkdownPreview.swift — Thesis
// Read-only rendering of the document as formatted text (⇧⌘P, :preview).
// Keys: j/k or arrows scroll, space / shift-space page, gg / G top and bottom,
// ESC (or ⇧⌘P) goes back to the draft. Links can be clicked.

import SwiftUI
import AppKit

struct MarkdownPreview: NSViewRepresentable {
    let title: String
    let markdown: String
    /// Re-rendered when the writer changes the face or size.
    var proseStyle: Theme.ProseStyle = .current
    /// The margin share (Settings ▸ Margins), the same as the editor's.
    var margin: Double = Theme.Margins.current
    /// Where to open: the paragraph the writer was reading.
    var startAt: ReadingPosition?
    /// Hands over the text view, so the page can ask where the writer is reading.
    var onAppear: (NSTextView) -> Void = { _ in }
    /// It is in the window, and can take the keyboard.
    var onArrive: () -> Void = {}
    let onClose: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let (scrollView, textView) = PreviewTextView.inScrollView()
        textView.onClose = onClose
        textView.marginShare = margin
        render(into: textView)
        onAppear(textView)
        textView.arrives(at: startAt, then: onArrive)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? PreviewTextView else { return }
        textView.onClose = onClose
        textView.marginShare = margin
        if textView.renderedTitle != title || textView.renderedMarkdown != markdown
            || textView.renderedStyle != proseStyle {
            render(into: textView)
        }
    }

    private func render(into textView: PreviewTextView) {
        textView.renderedTitle = title
        textView.renderedMarkdown = markdown
        textView.renderedStyle = proseStyle
        textView.textStorage?.setAttributedString(
            MarkdownRenderer.render(title: title, markdown: markdown, style: .screen)
        )
    }
}

/// Formatted text to read: the preview of a document, and the tutorial.
final class PreviewTextView: NSTextView {
    static func inScrollView() -> (NSScrollView, PreviewTextView) {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let contentSize = scrollView.contentSize
        let textView = PreviewTextView(frame: NSRect(origin: .zero, size: contentSize))
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = true
        textView.backgroundColor = Theme.page
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.page
        textView.linkTextAttributes = [.foregroundColor: NSColor.linkColor,
                                       .underlineStyle: NSUnderlineStyle.single.rawValue,
                                       .cursor: NSCursor.pointingHand]
        scrollView.documentView = textView
        return (scrollView, textView)
    }

    var onClose: (() -> Void)?
    var renderedTitle = ""
    var renderedMarkdown = ""
    var renderedStyle: Theme.ProseStyle?
    private var pendingG = false
    private var arrival: (() -> Void)?

    /// Once it is in the window, scrolls to where the writer was reading.
    func arrives(at position: ReadingPosition?, then done: @escaping () -> Void) {
        arrival = { [weak self] in
            if let position { self?.scroll(to: position) }
            done()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, let arrival else { return }
        self.arrival = nil
        DispatchQueue.main.async(execute: arrival)      // laid out by then
    }

    /// The margin share, the same as the editor's.
    var marginShare: Double = Theme.Margins.current {
        didSet { if marginShare != oldValue { heldPlace.hold(in: self) { layOutColumn() } } }
    }

    private let heldPlace = HeldPlace()

    /// The same centred column as the editor.
    override func setFrameSize(_ newSize: NSSize) {
        guard newSize.width != frame.width else {
            return heldPlace.holdHeight(in: self) { super.setFrameSize(newSize) }
        }
        heldPlace.hold(in: self) {
            super.setFrameSize(newSize)
            layOutColumn()
        }
    }

    /// The page starts at the top of its scroll view. NSTextView moves itself up by half of any
    /// change to its top inset, which would leave the text too close to the title.
    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(.zero)
    }

    /// NSTextView scrolls once more when a resize ends.
    override func viewDidEndLiveResize() {
        heldPlace.hold(in: self) { super.viewDidEndLiveResize() }
    }

    /// The space either side of the text, where it isn't the editor's.
    var columnSide: ((CGFloat) -> CGFloat)?

    private func layOutColumn() {
        let side = columnSide?(frame.width) ?? Theme.Margins.side(forWidth: frame.width, share: marginShare)
        // The same top inset as the editor, so the first line sits where the text's does.
        if textContainerInset.width != side { textContainerInset = NSSize(width: side, height: 32) }
    }

    // MARK: Links within the page

    /// Where the heading that `#anchor` links to starts.
    func location(ofHeading anchor: String) -> Int? {
        guard let textStorage else { return nil }
        var found: Int?
        textStorage.enumerateAttribute(.headingAnchor, in: NSRange(location: 0, length: textStorage.length)) { value, range, stop in
            guard value as? String == anchor else { return }
            found = range.location
            stop.pointee = true
        }
        return found
    }

    /// Puts the heading at the top of the window. Its line includes the space above it.
    func scroll(toHeading anchor: String) {
        guard let location = location(ofHeading: anchor) else { return }
        let y = lineTop(at: location)
        layOut(downTo: y + pageHeight * 2)
        scrollPreview(to: y)
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        if let url = link as? URL, url.scheme == nil, url.path.isEmpty, let anchor = url.fragment {
            scroll(toHeading: anchor)
        } else {
            super.clicked(onLink: link, at: charIndex)
        }
    }

    // MARK: Finding

    /// Whether ⌘F, ⌘G and ⇧⌘G search this page while its window is in front. The same shortcuts
    /// in the menu bar are for the open document.
    var isSearchable = false {
        didSet {
            usesFindBar = isSearchable
            isIncrementalSearchingEnabled = isSearchable
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isSearchable, let action = Self.findAction(for: event) else { return super.performKeyEquivalent(with: event) }
        let item = NSMenuItem()
        item.tag = action.rawValue
        performTextFinderAction(item)
        return true
    }

    static func findAction(for event: NSEvent) -> NSTextFinder.Action? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("f", .command): return .showFindInterface
        case ("g", .command): return .nextMatch
        case ("g", [.command, .shift]): return .previousMatch
        default: return nil
        }
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers ?? ""
        let shift = event.modifierFlags.contains(.shift)
        if event.modifierFlags.contains(.command) { super.keyDown(with: event); return }
        defer { if key != "g" { pendingG = false } }
        switch (event.keyCode, key) {
        case (53, _): onClose?()                               // ESC
        case (_, "j"), (125, _): scrollPreview(by: 48)                // j, down arrow
        case (_, "k"), (126, _): scrollPreview(by: -48)               // k, up arrow
        case (_, " "): scrollPreview(by: (shift ? -1 : 1) * pageHeight)
        case (_, "G"): scrollPreview(to: .greatestFiniteMagnitude)
        case (_, "g"):
            if pendingG { scrollPreview(to: 0); pendingG = false } else { pendingG = true }
        default: super.keyDown(with: event)
        }
    }

    private var pageHeight: CGFloat {
        max(100, (enclosingScrollView?.contentView.bounds.height ?? 400) - 48)
    }

    private func scrollPreview(by delta: CGFloat) {
        guard let clip = enclosingScrollView?.contentView else { return }
        scrollPreview(to: clip.bounds.origin.y + delta)
    }

    private func scrollPreview(to y: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        let clip = scrollView.contentView
        let maxY = max(0, frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(0, y), maxY)))
        scrollView.reflectScrolledClipView(clip)
    }
}
