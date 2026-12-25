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
        textView.takesKeyboardOnArrival = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ModalTextView else { return }
        textView.mode = engine.mode
        textView.showNotes(document.notes)
        textView.needsLayout = true        // the margin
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

        /// `ds` is a key to press, not a misspelling.
        func textView(_ textView: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int {
            guard let storage = textView.textStorage, range.location < storage.length,
                  storage.attribute(.isCode, at: range.location, effectiveRange: nil) != nil else { return value }
            return 0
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
            DispatchQueue.main.async { [document, engine = (textView as? ModalTextView)?.engine] in
                document.applyEdit(location: editedRange.location, removed: removed,
                                   inserted: inserted, newText: newText)
                engine?.statistics.textEdited(location: editedRange.location, removed: removed, inserted: inserted)
            }
        }
    }
}

// MARK: - The text view

final class ModalTextView: NSTextView, TextBuffer {
    weak var engine: EditorEngine?
    /// The right margin, once there is something in it (see MarginHost.swift).
    var marginHost: MarginHost?
    let markTips = MarkTips()

    /// Set on a new view, for a document that has just been opened: it takes the keyboard once
    /// it is in a window, which can be some time after it is made.
    var takesKeyboardOnArrival = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard takesKeyboardOnArrival, window != nil else { return }
        takesKeyboardOnArrival = false
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            // A new document's name is typed before its text.
            if let field = window.firstResponder as? NSText, field.isFieldEditor { return }
            window.makeFirstResponder(self)
        }
    }

    /// The editing mode, shown by the caret's shape: Vim's block in Normal and Visual
    /// mode, the usual bar while writing in Insert mode.
    var mode: EditorMode = .insert {
        didSet {
            guard mode != oldValue else { return }
            // The bar is the system caret; in other modes it is hidden and the block drawn.
            insertionPointColor = mode == .insert ? Theme.accent : .clear
            setNeedsDisplay(visibleRect)
            needsLayout = true
        }
    }

    /// Changes since the last named snapshot, drawn in the margin outside Insert mode.
    var changeMarks: [ChangeMark] = [] {
        didSet {
            needsLayout = true        // the reasons in the margin go by the same comparison
            if changeMarks != oldValue { setNeedsDisplay(visibleRect) }
        }
    }

    /// Keys pressed while the save strip is about to take the keyboard.
    private var heldKeys: [NSEvent] = []

    /// The change opened in the margin. Its new words are underlined on the page.
    var openChange: Margin.Opened? {
        didSet {
            guard openChange != oldValue else { return }
            underline()
            if let openChange, openChange.change != oldValue?.change { announce(openChange) }
        }
    }
    private var openNotes: [NSRange] = []

    /// The sentence at the cursor, tinted in Normal mode.
    private(set) var unitRange: NSRange? {
        didSet {
            guard unitRange != oldValue else { return }
            setNeedsDisplay(visibleRect)
            needsLayout = true        // the entries about it are tinted too
        }
    }

    // MARK: Page layout

    /// The share of the page's width left as margin either side (Settings ▸ Margins).
    var marginShare: Double = Theme.Margins.current {
        didSet { if marginShare != oldValue { heldPlace.hold(in: self) { layOutColumn() } } }
    }

    private let heldPlace = HeldPlace()

    /// Keeps the text in a centred column between equal margins, measured from the edges of
    /// the page (the window's, or the panes' when they are open). The left margin is never
    /// narrower than the gutter the change marks sit in.
    override func setFrameSize(_ newSize: NSSize) {
        guard newSize.width != frame.width else {
            heldPlace.holdHeight(in: self) { super.setFrameSize(newSize) }
            needsLayout = true
            return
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

    private func layOutColumn() {
        let side = Theme.Margins.side(forWidth: frame.width, share: marginShare)
        if textContainerInset.width != side {
            textContainerInset = NSSize(width: side, height: 32)
        }
        needsLayout = true
    }

    /// Everything that can move the margin's entries asks for a layout, so several changes
    /// at once are worked out once.
    override func layout() {
        super.layout()
        layOutMargin()
        placeMarkTips()
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard mode != .insert else { return }
        drawUnit()
        drawChangeMarks(in: rect)
        drawBlockCaret()
    }

    // MARK: The current sentence

    /// A pale wash behind the sentence at the cursor, line by line, so it is plain what
    /// `ds`, `cs` or `ms` would take. It sits behind the text and moves nothing.
    private func drawUnit() {
        guard let unitRange, let layoutManager = layoutManager, let container = textContainer else { return }
        let range = clamp(unitRange)
        guard range.length > 0 else { return }
        let origin = textContainerOrigin
        let sentence = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let path = NSBezierPath()
        let ns = string as NSString
        let spaces = CharacterSet.whitespaces.inverted
        layoutManager.enumerateLineFragments(forGlyphRange: sentence) { _, _, _, line, _ in
            // Up to the last word on the line: a wrapped line ends in a space.
            var words = layoutManager.characterRange(forGlyphRange: NSIntersectionRange(line, sentence),
                                                     actualGlyphRange: nil)
            let last = ns.rangeOfCharacter(from: spaces, options: .backwards, range: words)
            guard last.location != NSNotFound else { return }
            words.length = NSMaxRange(last) - words.location
            let part = layoutManager.glyphRange(forCharacterRange: words, actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: part, in: container)
            let type = self.typeBox(atGlyph: part.location)
            let wash = NSRect(x: box.minX, y: type.minY, width: box.width, height: type.height)
                .insetBy(dx: -2, dy: -2).offsetBy(dx: origin.x, dy: origin.y)
            path.append(NSBezierPath(roundedRect: wash, xRadius: 3, yRadius: 3))
        }
        Theme.unit.setFill()
        path.fill()
    }

    /// The top and height of the letters at a glyph, from its own font and baseline: the line
    /// it sits in also holds the space between lines, and a heading's font is taller.
    func typeBox(atGlyph glyph: Int) -> (minY: CGFloat, height: CGFloat) {
        guard let layoutManager = layoutManager, let storage = textStorage, storage.length > 0 else { return (0, 0) }
        let character = min(layoutManager.characterIndexForGlyph(at: glyph), storage.length - 1)
        let font = storage.attribute(.font, at: character, effectiveRange: nil) as? NSFont
            ?? Theme.prose(Theme.proseSize)
        let baseline = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
            + layoutManager.location(forGlyphAt: glyph).y
        return (baseline - font.ascender, font.ascender - font.descender)
    }

    // MARK: The block caret

    /// Vim's block caret over the character at the cursor (or one character wide after
    /// the end of a line). Drawn behind the text, so the character stays readable.
    private func drawBlockCaret() {
        guard selectedRange().length == 0, let layoutManager = layoutManager,
              let container = textContainer else { return }
        let ns = string as NSString
        let location = min(selectedRange().location, ns.length)
        // For an empty line. (The view's own `font` is that of its first letter, which may
        // be a heading's.)
        let font = Theme.prose(Theme.proseSize)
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
            let type = typeBox(atGlyph: glyphs.location)
            block = NSRect(x: box.minX, y: type.minY, width: max(box.width, 2), height: type.height)
        } else if location > 0, !isNewline(location - 1) {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location - 1, length: 1),
                                                  actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            let type = typeBox(atGlyph: glyphs.location)
            block = NSRect(x: box.maxX, y: type.minY, width: blankWidth, height: type.height)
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
        // The save strip takes a moment to get the keyboard. Until then keys are held for it:
        // here they would be commands.
        if engine.saveStrip == .wanted { heldKeys.append(event); return }
        // A key the margin had no use for isn't a command for the text.
        if isWritingInMargin, !event.modifierFlags.contains(.command) { return }
        // Nor is one meant for an entry that hasn't got the keyboard yet.
        if engine.margin.edit != nil {
            openMarginNow()
            if isWritingInMargin { window?.firstResponder?.keyDown(with: event); return }
        }

        if event.modifierFlags.contains(.command) {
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
        // After `:` the arrows go through the list, and after `/` they have nothing to do.
        let isForTheLine = engine.isTypingInLine && (123...126).contains(event.keyCode)
        if Self.passthroughKeyCodes.contains(event.keyCode), !isForTheLine {
            super.keyDown(with: event)
            // Shift-arrows select, like the mouse.
            if event.modifierFlags.contains(.shift) { reportUserSelection() }
            return
        }
        if let key = KeyInput(event: event) { engine.handle(key) }
        if engine.margin.edit != nil { openMarginNow() }
    }

    /// The save strip has the keyboard now: what was typed on the way there follows it.
    func releaseHeldKeys() {
        let keys = heldKeys
        heldKeys = []
        for key in keys { window?.sendEvent(key) }
    }

    /// NSTextView tracks the whole click or drag inside mouseDown, so when it returns the
    /// selection is final (this also covers double- and triple-clicks and shift-clicks).
    override func mouseDown(with event: NSEvent) {
        if engine?.saveStrip == .wanted { engine?.saveStripKeyboard(isInStrip: false) }
        heldKeys = []
        // AppKit leaves the keyboard with a view inside the one that is clicked.
        if isWritingInMargin { window?.makeFirstResponder(self) }
        if let mark = changeMark(at: convert(event.locationInWindow, from: nil)) {
            window?.makeFirstResponder(self)
            if event.clickCount == 1 { engine?.toggleChange(mark) }
            return
        }
        super.mouseDown(with: event)
        reportUserSelection()
    }

    /// The text's I-beam stops where an entry or a change's mark starts.
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard marginHost?.holds(point) == true || changeMark(at: point) != nil else {
            super.mouseMoved(with: event)
            return
        }
        if !isWritingInMargin { NSCursor.arrow.set() }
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

    /// VoiceOver finds the margin's entries inside the text, after its own.
    override func accessibilityChildren() -> [Any]? {
        let own = super.accessibilityChildren() ?? []
        guard let marginHost, marginHost.rootView.isShown else { return own }
        return own + NSAccessibility.unignoredChildren(from: [marginHost])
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

    func showUnit(_ range: NSRange?) {
        unitRange = range
    }

    func showChanges(_ marks: [ChangeMark]) {
        changeMarks = marks
    }

    func showNotes(_ notes: [Note]) {
        openNotes = notes.filter { !$0.resolved && !$0.isDetached }.map(\.range)
        underline()
    }

    /// A dotted underline under text that has an open note (the dots, not a colour, mark it),
    /// and over that, as on the Changes page, a solid one under the open change's new words or a
    /// dashed one under text that moved.
    private func underline() {
        guard let layoutManager = layoutManager else { return }
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
        func mark(_ ranges: [NSRange], _ pattern: NSUnderlineStyle, _ colour: NSColor) {
            for target in ranges.map(clamp) where target.length > 0 {
                layoutManager.addTemporaryAttributes(
                    [.underlineStyle: NSUnderlineStyle.single.rawValue | pattern.rawValue, .underlineColor: colour],
                    forCharacterRange: target
                )
            }
        }
        mark(openNotes, .patternDot, .secondaryLabelColor)
        if let openChange {
            let isMove = openChange.change.kind == .moved
            mark(openChange.newWords, isMove ? .patternDash : [], isMove ? .secondaryLabelColor : Theme.added)
        }
    }

    /// The keyboard stays in the text when a change opens, so VoiceOver has to be told.
    private func announce(_ opened: Margin.Opened) {
        let words = "\(opened.change.kind.displayName), change \(opened.index + 1) of \(opened.total)"
        NSAccessibility.post(element: window ?? self, notification: .announcementRequested,
                             userInfo: [.announcement: words,
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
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
        case 48: self = event.modifierFlags.contains(.shift) ? .up : .tab; return
        case 125: self = .down; return
        case 126: self = .up; return
        default: break
        }
        if event.modifierFlags.contains(.control) {
            guard let c = event.charactersIgnoringModifiers?.lowercased().first else { return nil }
            self = .ctrl(c)
            return
        }
        // Keys without a character, such as the arrows and forward delete, come as private ones.
        guard let c = event.characters?.first, let code = c.unicodeScalars.first?.value,
              code >= 0x20, !(0xF700...0xF8FF).contains(code) else { return nil }
        self = .char(c)
    }
}
