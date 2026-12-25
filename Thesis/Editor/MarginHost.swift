// MarginHost.swift — Thesis
// Puts the margin (MarginView) in the text view, so it scrolls with the text it is beside.

import SwiftUI
import AppKit

/// Lies over the whole page, but is only there for the mouse where there is an entry.
final class MarginHost: NSHostingView<MarginView> {
    private var frames: [MarginView.Piece: CGRect] = [:]

    init(engine: EditorEngine) {
        weak var host: MarginHost?
        super.init(rootView: MarginView(engine: engine) { host?.piece($0, movedTo: $1) })
        host = self
        sizingOptions = []        // the text view decides how big it is
        safeAreaRegions = []      // and the window's toolbar doesn't push it down
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable) required init(rootView: MarginView) { fatalError() }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func holds(_ point: NSPoint) -> Bool {
        rootView.isShown && frames.values.contains { $0.contains(point) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard holds(convert(point, from: superview)) else { return nil }
        return super.hitTest(point)
    }

    private func piece(_ piece: MarginView.Piece, movedTo frame: CGRect?) {
        frames[piece] = frame
        guard let textView = superview as? ModalTextView else { return }
        // Not while SwiftUI is laying out.
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, self.rootView.isShown else { return }
            textView.makeRoom(forMarginTo: self.frames.values.map(\.maxY).max() ?? 0)
            // The open entry stays in view as it grows.
            if let open = self.rootView.openEntry, piece == .entry(open), let frame = self.frames[piece] {
                textView.scrollToVisible(frame.insetBy(dx: 0, dy: -16))
            }
        }
    }
}

extension ModalTextView {

    /// Shows what is in the margin now, each entry level with its text.
    func layOutMargin() {
        guard let engine else { return }
        openChange = mode == .insert ? nil : engine.margin.opened
        guard mode != .insert else {
            // Fades out where it is.
            if marginHost?.rootView.isShown == true { marginHost?.rootView.isShown = false }
            return
        }
        let entries = engine.marginEntries
        if marginHost == nil {
            guard !entries.isEmpty else { return }
            let host = MarginHost(engine: engine)
            host.frame = bounds
            addSubview(host)
            marginHost = host
        }
        guard let host = marginHost else { return }
        var view = host.rootView
        view.items = entries.map(item(for:))
        view.placement = MarginPlacement(pageWidth: frame.width, side: textContainerInset.width)
        view.editing = engine.margin.edit?.id
        view.openEntry = view.editing ?? entries.first { $0.detail != nil }?.id
        view.isShown = true
        host.rootView = view
    }

    private func item(for entry: MarginEntry) -> MarginView.Item {
        let ns = string as NSString
        let origin = textContainerOrigin.y
        var top = origin, bottom = origin
        if let layoutManager, ns.length > 0 {
            let start = min(entry.range.location, ns.length - 1)
            top += typeBox(atGlyph: layoutManager.glyphIndexForCharacter(at: start)).minY
            let end = min(max(start, NSMaxRange(entry.range) - 1), ns.length - 1)
            let paragraph = ns.paragraphRange(for: NSRange(location: end, length: 0))
            let last = layoutManager.glyphIndexForCharacter(at: max(paragraph.location, NSMaxRange(paragraph) - 1))
            bottom += layoutManager.lineFragmentUsedRect(forGlyphAt: last, effectiveRange: nil).maxY
        }
        return MarginView.Item(entry: entry, top: top, paragraphBottom: bottom,
                               isCurrent: unitRange.map(entry.isAbout) ?? false)
    }

    /// Entries can run past the end of the text; the page grows so they can be scrolled to.
    func makeRoom(forMarginTo bottom: CGFloat) {
        let height = max(enclosingScrollView?.contentSize.height ?? 0, bottom + textContainerInset.height)
        guard minSize.height != height else { return }
        minSize.height = height
        sizeToFit()
    }

    /// Puts the keyboard in the entry just opened, there and then: the next key may already
    /// be on its way, and in the text it would be a command.
    func openMarginNow() {
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// The keyboard is in the margin, not in the text.
    var isWritingInMargin: Bool {
        guard let host = marginHost, let responder = window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: host)
    }
}
