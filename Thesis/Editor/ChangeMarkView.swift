// ChangeMarkView.swift — Thesis
// The change marks in the left margin (see ChangeMarks.swift): where each one is, how it is
// drawn, and which one a click is on.

import AppKit

extension ModalTextView {

    /// The left margin's strip for the marks, wider than they are so they are easy to click.
    private var gutter: NSRect {
        NSRect(x: textContainerOrigin.x - 40, y: 0, width: 32, height: bounds.height)
    }
    /// The least height a mark can be clicked at.
    private static let clickHeight: CGFloat = 28

    /// The bar beside a change's text, or the wedge where something was cut.
    private func frame(of mark: ChangeMark) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        let ns = string as NSString
        let origin = textContainerOrigin
        let x = origin.x - 24
        let location = min(mark.range.location, ns.length)
        if mark.kind == .cut {
            let line: NSRect
            // At the end of a paragraph, what was cut came below it.
            let isBelow = location >= ns.length
                || CharacterSet.newlines.contains(Unicode.Scalar(ns.character(at: location)) ?? " ")
            if ns.length == 0 {
                line = layoutManager.extraLineFragmentRect
            } else {
                let glyph = layoutManager.glyphIndexForCharacter(at: min(location, ns.length - 1))
                line = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            let top = origin.y + line.minY + (isBelow ? line.height : 0)
            return NSRect(x: x - 1, y: top - 4, width: 7, height: 8)
        }
        let range = NSRange(location: location, length: min(mark.range.length, ns.length - location))
        guard range.length > 0 else { return nil }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        return NSRect(x: x, y: origin.y + box.minY + 2, width: 3,
                      height: max(8, box.height - Theme.proseParagraphSpacing - 4))
    }

    /// In the gutter: a solid green bar beside added text, a solid neutral bar beside
    /// reworded or rewritten text, an outlined bar beside moved text, and a red wedge where
    /// something was cut. Shapes differ, so colour is never the only signal.
    func drawChangeMarks(in rect: NSRect) {
        for mark in changeMarks {
            guard let frame = frame(of: mark), frame.intersects(rect) else { continue }
            let bar = NSBezierPath(roundedRect: frame, xRadius: 1.5, yRadius: 1.5)
            switch mark.kind {
            case .added:
                Theme.added.setFill()
                bar.fill()
            case .changed:
                NSColor.secondaryLabelColor.setFill()
                bar.fill()
            case .moved:
                NSColor.secondaryLabelColor.setStroke()
                bar.lineWidth = 1
                bar.stroke()
            case .cut:
                let wedge = NSBezierPath()
                wedge.move(to: NSPoint(x: frame.minX, y: frame.minY))
                wedge.line(to: NSPoint(x: frame.maxX, y: frame.midY))
                wedge.line(to: NSPoint(x: frame.minX, y: frame.maxY))
                wedge.close()
                Theme.cut.setFill()
                wedge.fill()
            }
        }
    }

    /// The mark at `point`: the nearest one, and the smaller where two are as near, so a
    /// wedge at the end of a bar can still be clicked.
    func changeMark(at point: NSPoint) -> ChangeMark? {
        guard mode != .insert, gutter.contains(point) else { return nil }
        func distance(_ frame: NSRect) -> CGFloat { max(frame.minY - point.y, point.y - frame.maxY, 0) }
        return changeMarks.compactMap { mark -> (mark: ChangeMark, frame: NSRect)? in
            guard let frame = frame(of: mark) else { return nil }
            let reach = max(0, (Self.clickHeight - frame.height) / 2)
            return distance(frame) <= reach ? (mark, frame) : nil
        }
        .min { (distance($0.frame), $0.frame.height) < (distance($1.frame), $1.frame.height) }?.mark
    }

    /// One tooltip area for the whole strip, which asks what is under the mouse.
    func placeMarkTips() {
        guard markTips.area != gutter else { return }
        if let tag = markTips.tag { removeToolTip(tag) }
        markTips.textView = self
        markTips.area = gutter
        markTips.tag = addToolTip(gutter, owner: markTips, userData: nil)
    }
}

/// Says what a mark is, and how to open it.
final class MarkTips: NSObject, NSViewToolTipOwner {
    fileprivate weak var textView: ModalTextView?
    fileprivate var area: NSRect?
    fileprivate var tag: NSView.ToolTipTag?

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        guard let mark = textView?.changeMark(at: point) else { return "" }
        let name = switch mark.kind {
        case .added: "Added"
        case .changed: "Reworded or rewritten"
        case .moved: "Moved"
        case .cut: "Cut"
        }
        return "\(name). Click to see the change and say why (> and < step through them)."
    }
}
