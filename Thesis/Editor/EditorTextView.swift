// EditorTextView.swift — Thesis
// The NSTextView that holds the text. It is the single source of truth while editing:
// every change (typing, engine commands, undo) flows from here into the Document.

import SwiftUI
import AppKit

struct EditorTextView: NSViewRepresentable {
    @ObservedObject var document: Document
    @ObservedObject var engine: EditorEngine
    /// Format Markdown while writing (Settings).
    var markdownStyling: Bool
    /// The face and size (Settings ▸ Font); changing it resets the type in place.
    var proseStyle: Theme.ProseStyle = .current
    /// The margin share (Settings ▸ Margins).
    var margin: Double = Theme.Margins.current

    func makeCoordinator() -> Coordinator {
        Coordinator(document: document, engine: engine)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let contentSize = scrollView.contentSize
        let textContainer = NSTextContainer(
            containerSize: NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        let layoutManager = NSLayoutManager()
        layoutManager.addTextContainer(textContainer)
        let textStorage = NSTextStorage()
        textStorage.addLayoutManager(layoutManager)

        let textView = ModalTextView(frame: NSRect(origin: .zero, size: contentSize), textContainer: textContainer)
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]

        let (font, paragraph) = Self.type(for: proseStyle)
        context.coordinator.proseStyle = proseStyle
        textView.marginShare = margin

        textView.isRichText = false
        textView.font = font
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.labelColor]
        textView.textColor = NSColor.labelColor
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.isAutomaticDashSubstitutionEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.allowsUndo = true
        textView.isEditable = true    // always: normal mode blocks typing in keyDown instead,
                                      // so engine edits still go through the undo system
        textView.drawsBackground = true
        textView.backgroundColor = Theme.page
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.page

        textView.string = document.content
        if let storage = textView.textStorage, storage.length > 0 {
            storage.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: storage.length))
        }
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        // Delegates last, so loading the text isn't treated as an edit.
        textView.delegate = context.coordinator
        textView.textStorage?.delegate = context.coordinator
        context.coordinator.textView = textView
        textView.engine = engine
        engine.attach(textView)

        let styler = MarkdownStyler(baseFont: font, baseParagraphStyle: paragraph, enabled: markdownStyling)
        context.coordinator.styler = styler
        if let storage = textView.textStorage { styler.restyleAll(storage) }

        scrollView.documentView = textView
        DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ModalTextView else { return }
        textView.mode = engine.mode
        textView.showNotes(document.notes)
        textView.marginShare = margin
        if context.coordinator.proseStyle != proseStyle {
            context.coordinator.proseStyle = proseStyle
            apply(proseStyle, to: textView, styler: context.coordinator.styler)
        }
        if let styler = context.coordinator.styler, styler.enabled != markdownStyling,
           let storage = textView.textStorage {
            styler.enabled = markdownStyling
            styler.restyleAll(storage)
        }
    }

    /// The base font and paragraph style for a prose style.
    static func type(for style: Theme.ProseStyle) -> (NSFont, NSMutableParagraphStyle) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.lineSpacing
        paragraph.paragraphSpacing = style.paragraphSpacing
        return (style.family.font(size: style.size), paragraph)
    }

    /// Resets the type of the whole text after the writer picks another face or size,
    /// keeping the cursor, the selection and the undo history.
    private func apply(_ style: Theme.ProseStyle, to textView: ModalTextView, styler: MarkdownStyler?) {
        let (font, paragraph) = Self.type(for: style)
        textView.font = font
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.labelColor]
        guard let storage = textView.textStorage else { return }
        storage.beginEditing()
        let all = NSRange(location: 0, length: storage.length)
        storage.addAttribute(.font, value: font, range: all)
        storage.addAttribute(.paragraphStyle, value: paragraph, range: all)
        storage.endEditing()
        styler?.baseFont = font
        styler?.baseParagraphStyle = paragraph
        styler?.restyleAll(storage)
        textView.needsDisplay = true
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        let document: Document
        let engine: EditorEngine
        /// One undo history per document, separate from the title field's.
        let undoManager = UndoManager()
        var styler: MarkdownStyler?
        /// The prose style the text is set in.
        var proseStyle: Theme.ProseStyle?
        weak var textView: NSTextView?
        /// Text changed since it was last styled (post-edit coordinates).
        private var unstyledRange: NSRange?

        init(document: Document, engine: EditorEngine) {
            self.document = document
            self.engine = engine
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            styleChangedText()
            document.content = textView.string
            document.lastModified = Date()
            engine.textDidChange()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            engine.selectionDidChange()
        }

        /// Notes what changed so it can be styled once the edit is finished.
        ///
        /// Styling here, inside the text system's editing pass, widens the edit to the
        /// whole paragraph: the text view then puts the cursor at the end of that
        /// paragraph (so typing mid-paragraph jumped to the next one), and notes were
        /// adjusted as if the whole paragraph had been replaced.
        func textStorage(_ textStorage: NSTextStorage,
                         willProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange,
                         changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            unstyledRange = unstyledRange.map { NSUnionRange($0, editedRange) } ?? editedRange
            // Normally styled straight away by textDidChange; this covers any edit that
            // doesn't end with one.
            DispatchQueue.main.async { [weak self] in self?.styleChangedText() }
        }

        /// Restyles the lines changed since last time, as an attribute-only edit that
        /// leaves the selection where it is. Waits while an input method is composing.
        func styleChangedText() {
            guard let range = unstyledRange, let textView = textView, let storage = textView.textStorage else { return }
            guard !textView.hasMarkedText() else { return }
            unstyledRange = nil
            let selection = textView.selectedRanges
            let length = storage.length
            let start = min(range.location, length)
            storage.beginEditing()
            styler?.restyle(storage, editedRange: NSRange(location: start, length: min(NSMaxRange(range), length) - start))
            storage.endEditing()
            if textView.selectedRanges != selection { textView.selectedRanges = selection }
        }

        /// Sees every character change, whatever caused it, so notes stay attached.
        func textStorage(_ textStorage: NSTextStorage,
                         didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange,
                         changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            let inserted = editedRange.length
            let removed = inserted - delta
            let newText = textStorage.string
            // Don't publish from inside the text system's editing pass.
            DispatchQueue.main.async { [document] in
                document.applyEdit(location: editedRange.location, removed: removed,
                                   inserted: inserted, newText: newText)
            }
        }
    }
}

// MARK: - The text view

final class ModalTextView: NSTextView, TextBuffer {
    weak var engine: EditorEngine?

    /// The editing mode, shown by the caret's shape: Vim's block in Normal and Visual
    /// mode, the usual bar while writing in Insert mode.
    var mode: EditorMode = .insert {
        didSet {
            guard mode != oldValue else { return }
            // The bar is the system caret; in other modes it is hidden and the block drawn.
            insertionPointColor = mode == .insert ? Theme.accent : .clear
            setNeedsDisplay(visibleRect)
        }
    }

    /// Changes since the last named snapshot, drawn in the margin outside Insert mode.
    var changeMarks: [ChangeMark] = [] {
        didSet { if changeMarks != oldValue { setNeedsDisplay(visibleRect) } }
    }

    // MARK: Page layout

    /// The share of the page's width left as margin either side (Settings ▸ Margins).
    var marginShare: Double = Theme.Margins.current {
        didSet { if marginShare != oldValue { layOutColumn() } }
    }

    /// Keeps the text in a centred column between equal margins, measured from the edges of
    /// the page (the window's, or the panes' when they are open). The left margin is never
    /// narrower than the gutter the change marks sit in.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layOutColumn()
    }

    private func layOutColumn() {
        let side = Theme.Margins.side(forWidth: frame.width, share: marginShare)
        if textContainerInset.width != side {
            textContainerInset = NSSize(width: side, height: 32)
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard mode != .insert else { return }
        drawChangeMarks(in: rect)
        drawBlockCaret()
    }

    // MARK: The block caret

    /// Vim's block caret over the character at the cursor (or one character wide after
    /// the end of a line). Drawn behind the text, so the character stays readable.
    private func drawBlockCaret() {
        guard selectedRange().length == 0, let layoutManager = layoutManager,
              let container = textContainer, let font = font else { return }
        let ns = string as NSString
        let location = min(selectedRange().location, ns.length)
        let lineHeight = layoutManager.defaultLineHeight(for: font)
        let blankWidth = ("0" as NSString).size(withAttributes: [.font: font]).width
        func isNewline(_ index: Int) -> Bool {
            guard let scalar = Unicode.Scalar(ns.character(at: index)) else { return false }
            return CharacterSet.newlines.contains(scalar)
        }

        var block: NSRect
        if location < ns.length, !isNewline(location) {
            let glyphs = layoutManager.glyphRange(forCharacterRange: ns.rangeOfComposedCharacterSequence(at: location),
                                                  actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            block = NSRect(x: box.minX, y: box.minY, width: max(box.width, 2), height: lineHeight)
        } else if location > 0, !isNewline(location - 1) {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location - 1, length: 1),
                                                  actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            block = NSRect(x: box.maxX, y: box.minY, width: blankWidth, height: lineHeight)
        } else {
            // An empty line, or an empty document.
            let fragment = location < ns.length
                ? layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: location),
                                                 effectiveRange: nil)
                : layoutManager.extraLineFragmentRect
            block = NSRect(x: fragment.minX + container.lineFragmentPadding, y: fragment.minY,
                           width: blankWidth, height: lineHeight)
        }
        block = block.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        let colour: NSColor
        switch mode {
        case .normal, .visual: colour = Theme.accent.withAlphaComponent(0.35)
        default: colour = NSColor.secondaryLabelColor.withAlphaComponent(0.3)
        }
        colour.setFill()
        NSBezierPath(roundedRect: block, xRadius: 2, yRadius: 2).fill()
    }

    // MARK: Change marks

    /// In the gutter: a solid green bar beside added text, a solid neutral bar beside
    /// reworded or rewritten text, an outlined bar beside moved text, and a red wedge where
    /// something was cut. Shapes differ, so colour is never the only signal.
    private func drawChangeMarks(in rect: NSRect) {
        guard !changeMarks.isEmpty, let layoutManager = layoutManager, let container = textContainer else { return }
        let ns = string as NSString
        let origin = textContainerOrigin
        let x = origin.x - 24
        for mark in changeMarks {
            let location = min(mark.range.location, ns.length)
            if mark.kind == .cut {
                let line: NSRect
                if ns.length == 0 {
                    line = layoutManager.extraLineFragmentRect
                } else {
                    let glyph = layoutManager.glyphIndexForCharacter(at: min(location, ns.length - 1))
                    line = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
                }
                let top = origin.y + line.minY + (location >= ns.length ? line.height : 0)
                let wedge = NSBezierPath()
                wedge.move(to: NSPoint(x: x - 1, y: top - 4))
                wedge.line(to: NSPoint(x: x + 6, y: top))
                wedge.line(to: NSPoint(x: x - 1, y: top + 4))
                wedge.close()
                guard wedge.bounds.intersects(rect) else { continue }
                Theme.cut.setFill()
                wedge.fill()
                continue
            }
            let range = NSRange(location: location, length: min(mark.range.length, ns.length - location))
            guard range.length > 0 else { continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            let bar = NSRect(x: x, y: origin.y + box.minY + 2, width: 3,
                             height: max(8, box.height - Theme.proseParagraphSpacing - 4))
            guard bar.intersects(rect) else { continue }
            let path = NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5)
            switch mark.kind {
            case .added:
                Theme.added.setFill()
                path.fill()
            case .changed:
                NSColor.secondaryLabelColor.setFill()
                path.fill()
            case .moved:
                NSColor.secondaryLabelColor.setStroke()
                path.lineWidth = 1
                path.stroke()
            case .cut:
                break
            }
        }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        setNeedsDisplay(visibleRect)
    }

    override func didChangeText() {
        super.didChangeText()
        setNeedsDisplay(visibleRect)
    }

    /// Arrows, Home/End, Page Up/Down keep their usual meaning in every mode.
    private static let passthroughKeyCodes: Set<UInt16> = [123, 124, 125, 126, 115, 116, 119, 121]

    override func keyDown(with event: NSEvent) {
        guard let engine = engine else { super.keyDown(with: event); return }

        if event.modifierFlags.contains(.command) {
            if event.charactersIgnoringModifiers == "s", !event.modifierFlags.contains(.control) {
                engine.openReview()
                return
            }
            if event.charactersIgnoringModifiers == "v", engine.isTypingInLine {
                engine.pasteIntoLine(NSPasteboard.general.string(forType: .string) ?? "")
                return
            }
            super.keyDown(with: event)
            return
        }
        if engine.mode == .insert {
            if event.keyCode == 53 { engine.handle(.escape) } else { super.keyDown(with: event) }
            return
        }
        if Self.passthroughKeyCodes.contains(event.keyCode) {
            super.keyDown(with: event)
            // Shift-arrows select, like the mouse.
            if event.modifierFlags.contains(.shift) { reportUserSelection() }
            return
        }
        if let key = KeyInput(event: event) { engine.handle(key) }
    }

    /// NSTextView tracks the whole click or drag inside mouseDown, so when it returns the
    /// selection is final (this also covers double- and triple-clicks and shift-clicks).
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        reportUserSelection()
    }

    /// ⌘X is a deliberate cut in any mode, so what it removes is kept in Darlings.
    override func cut(_ sender: Any?) {
        let range = selectedRange()
        if range.length > 0, let engine = engine {
            engine.document.recordCut((string as NSString).substring(with: range))
        }
        super.cut(sender)
        reportUserSelection()
    }

    override func selectAll(_ sender: Any?) {
        super.selectAll(sender)
        reportUserSelection()
    }

    /// Outside Insert mode, a selection made by hand puts the editor in Visual mode.
    private func reportUserSelection() {
        guard let engine = engine, engine.mode != .insert else { return }
        engine.userSelected(selectedRange())
    }

    // MARK: TextBuffer

    var bufferText: String { string }

    var cursorRange: NSRange {
        get { selectedRange() }
        set { setSelectedRange(clamp(newValue)) }
    }

    func replaceText(in range: NSRange, with replacement: String) {
        let target = clamp(range)
        guard shouldChangeText(in: target, replacementString: replacement) else { return }
        textStorage?.replaceCharacters(in: target, with: replacement)
        didChangeText()
        setSelectedRange(NSRange(location: target.location + replacement.utf16Length, length: 0))
    }

    func undoEdit() {
        if undoManager?.canUndo == true { undoManager?.undo() } else { NSSound.beep() }
    }

    func redoEdit() {
        if undoManager?.canRedo == true { undoManager?.redo() } else { NSSound.beep() }
    }

    func endTyping() { breakUndoCoalescing() }

    func moveVisualLine(down: Bool) {
        if down { moveDown(nil) } else { moveUp(nil) }
    }

    func revealCursor() { scrollRangeToVisible(selectedRange()) }

    func focus() { window?.makeFirstResponder(self) }

    func flash(_ range: NSRange) {
        let target = clamp(range)
        guard target.length > 0 else { return }
        showFindIndicator(for: target)
    }

    /// The Visual selection, in the system's selection colour. nil clears any highlight.
    func setHighlight(_ range: NSRange?) {
        highlight(range, colour: NSColor.selectedTextBackgroundColor)
    }

    /// The match a search would go to, in the system's find highlight.
    func setSearchHighlight(_ range: NSRange?) {
        highlight(range, colour: NSColor.findHighlightColor)
    }

    private func highlight(_ range: NSRange?, colour: NSColor) {
        guard let layoutManager = layoutManager else { return }
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)
        guard let range = range else { return }
        let target = clamp(range)
        guard target.length > 0 else { return }
        layoutManager.addTemporaryAttribute(.backgroundColor, value: colour, forCharacterRange: target)
    }

    func showChanges(_ marks: [ChangeMark]) {
        changeMarks = marks
    }

    /// A dotted underline under text that has an open note (the dots, not a colour, mark it).
    func showNotes(_ notes: [Note]) {
        guard let layoutManager = layoutManager else { return }
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
        let style = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
        for note in notes where !note.resolved && !note.isDetached {
            let target = clamp(note.range)
            guard target.length > 0 else { continue }
            layoutManager.addTemporaryAttributes(
                [.underlineStyle: style, .underlineColor: NSColor.secondaryLabelColor],
                forCharacterRange: target
            )
        }
    }

    private var fullRange: NSRange { NSRange(location: 0, length: string.utf16Length) }

    private func clamp(_ range: NSRange) -> NSRange {
        let length = string.utf16Length
        let location = max(0, min(range.location, length))
        return NSRange(location: location, length: max(0, min(range.length, length - location)))
    }
}

extension KeyInput {
    init?(event: NSEvent) {
        switch event.keyCode {
        case 53: self = .escape; return
        case 36, 76: self = .enter; return
        case 51: self = .backspace; return
        default: break
        }
        if event.modifierFlags.contains(.control) {
            guard let c = event.charactersIgnoringModifiers?.lowercased().first else { return nil }
            self = .ctrl(c)
            return
        }
        guard let c = event.characters?.first else { return nil }
        self = .char(c)
    }
}
