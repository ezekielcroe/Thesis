// ReadingPosition+TextView.swift — Thesis
// Reading the position off a scrolled text view, and scrolling another to it, so Draft,
// Changes and Preview each open at the paragraph the writer was looking at.

import AppKit

extension NSTextView {

    /// The paragraph at the top of the window, and where its first line sits.
    func readingPosition() -> ReadingPosition? {
        guard let visible = enclosingScrollView?.contentView.bounds else { return nil }
        let atTop = visible.minY <= 1
        let index = character(atHeight: visible.minY)
        guard let paragraph = ReadingPosition.paragraph(in: string, at: index) else { return nil }
        let length = max((string as NSString).length, 1)
        return ReadingPosition(words: paragraph.words,
                               fraction: Double(paragraph.start) / Double(length),
                               offset: Double(lineTop(at: paragraph.start) - visible.minY),
                               atTop: atTop)
    }

    /// Scrolls so the same paragraph sits at the same height in the window.
    func scroll(to position: ReadingPosition) {
        guard let scrollView = enclosingScrollView else { return }
        let clip = scrollView.contentView
        let y: CGFloat
        if position.atTop {
            y = 0
        } else if let location = ReadingPosition.locate(position.words, in: string, near: position.fraction) {
            y = lineTop(at: location) - CGFloat(position.offset)
            layOut(downTo: y + clip.bounds.height)
        } else {
            layoutManager?.ensureLayout(for: textContainer!)
            y = CGFloat(position.fraction) * frame.height - CGFloat(position.offset)
        }
        let maxY = max(0, frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(0, y), maxY)))
        scrollView.reflectScrolledClipView(clip)
    }

    /// The view is only as tall as the text laid out so far, so what will be in the window has to
    /// be laid out before scrolling there.
    func layOut(downTo y: CGFloat) {
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(forBoundingRect: NSRect(x: 0, y: 0, width: textContainer.size.width, height: max(y, 1)),
                                   in: textContainer)
    }

    /// The first character of the line at `y`, in the view's coordinates.
    func character(atHeight y: CGFloat) -> Int {
        guard let layoutManager, let textContainer else { return 0 }
        return layoutManager.characterIndex(for: NSPoint(x: 0, y: max(0, y - textContainerOrigin.y)), in: textContainer,
                                            fractionOfDistanceBetweenInsertionPoints: nil)
    }

    /// The top of the line `location` is on, in the view's coordinates.
    func lineTop(at location: Int) -> CGFloat {
        guard let layoutManager else { return 0 }
        let length = (string as NSString).length
        guard length > 0 else { return textContainerOrigin.y }
        let clamped = min(location, length - 1)
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: clamped + 1))
        let glyph = layoutManager.glyphIndexForCharacter(at: clamped)
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + textContainerOrigin.y
    }
}

/// The text views of the sheets on the page, so the page can ask where the writer is
/// reading when they switch away.
@MainActor
final class SheetTextViews {
    private var views: [PageView: WeakTextView] = [:]

    func register(_ textView: NSTextView, as view: PageView) { views[view] = WeakTextView(view: textView) }

    func readingPosition(in view: PageView) -> ReadingPosition? { views[view]?.view?.readingPosition() }

    /// Gives the keyboard to a sheet's text, for its own keys (j, k, Esc).
    func focus(_ view: PageView) {
        guard let textView = views[view]?.view else { return }
        textView.window?.makeFirstResponder(textView)
    }

    private struct WeakTextView { weak var view: NSTextView? }
}
