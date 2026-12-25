// HeldPlace.swift — Thesis
// Keeps the writer's place while a text view changes size: when the window is resized, a side
// pane opens or the margins change. Left alone, NSTextView scrolls itself on every change of
// size, even away from the top of the text.

import AppKit

@MainActor
final class HeldPlace {
    /// The character at the start of the window's top line, and how far that line is below the
    /// top edge. Kept from one step of a resize to the next, as picking it afresh from a line that
    /// wraps differently each time would creep up the text.
    private var character = 0
    private var offset: CGFloat = 0
    /// Where the last change left the page; if it has been scrolled since, the place is taken again.
    private var restingY: CGFloat?
    private var length = 0
    private var isHolding = false

    /// Makes `change`, which alters only the height, so every line stays where it is. Nothing is
    /// laid out here: the text view also grows in the middle of its own layout, as lines are added.
    func holdHeight(in view: NSTextView, during change: () -> Void) {
        guard !isHolding, let scrollView = view.enclosingScrollView else { return change() }
        let clip = scrollView.contentView
        let y = clip.bounds.minY
        change()
        let held = min(max(0, y), max(0, view.frame.height - clip.bounds.height))
        guard clip.bounds.minY != held else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: held))
        scrollView.reflectScrolledClipView(clip)
    }

    /// Makes `change`, which may wrap the text differently, with the same line at the top after it.
    func hold(in view: NSTextView, during change: () -> Void) {
        guard !isHolding, let scrollView = view.enclosingScrollView, scrollView.contentView.bounds.height > 0 else {
            return change()
        }
        isHolding = true
        defer { isHolding = false }
        let clip = scrollView.contentView
        let isAtTop = clip.bounds.minY <= 1
        let textLength = (view.string as NSString).length
        if !isAtTop, restingY != clip.bounds.minY || length != textLength {
            character = view.character(atHeight: clip.bounds.minY)
            offset = view.lineTop(at: character) - clip.bounds.minY
            length = textLength
        }
        change()
        if isAtTop {
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 0))
        } else {
            let y = view.lineTop(at: character) - offset
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(0, y), max(0, view.frame.height - clip.bounds.height))))
        }
        scrollView.reflectScrolledClipView(clip)
        restingY = clip.bounds.minY
    }
}
