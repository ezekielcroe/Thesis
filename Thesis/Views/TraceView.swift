// TraceView.swift — Thesis
// The Trace view: the text as if seen through tracing paper laid over the last named
// snapshot. What hasn't changed sits faded underneath; new and moved words are in full
// ink on top (underlined: solid for new, dashed for moved); cut words are struck through
// where they used to be. Read-only, so the text can reflow freely; Esc goes back.
// Opened from the Text / Preview / Trace switch, ⇧⌘P, or :trace.

import SwiftUI
import AppKit

// MARK: - What to show (worked out off the main thread)

nonisolated enum TraceBuilder {

    struct Segment: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case same, added, cut, moved }
        let kind: Kind
        let text: String
    }

    /// The current text, interleaved with what was cut from it, each piece marked by
    /// kind. `changes` compare the baseline with `current` (ProseDiff).
    static func segments(current: String, changes: [ProseChange]) -> [Segment] {
        let ns = current as NSString
        var result: [Segment] = []
        var cursor = 0

        func append(_ kind: Segment.Kind, _ text: String) {
            guard !text.isEmpty else { return }
            if let last = result.last, last.kind == kind {
                result[result.count - 1] = Segment(kind: kind, text: last.text + text)
            } else {
                result.append(Segment(kind: kind, text: text))
            }
        }
        func unchanged(upTo end: Int) {
            guard end > cursor else { return }
            append(.same, ns.substring(with: NSRange(location: cursor, length: end - cursor)))
            cursor = end
        }
        func isSpace(at index: Int) -> Bool {
            guard index >= 0, index < ns.length, let scalar = Unicode.Scalar(ns.character(at: index)) else { return true }
            return CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
        /// Cut text goes back where it was, with a space either side if it would touch a word.
        func cut(_ text: String, at location: Int) {
            if !isSpace(at: location - 1), result.last?.text.last?.isWhitespace == false { append(.same, " ") }
            append(.cut, text)
            if !isSpace(at: location) { append(.same, " ") }
        }
        /// Takes `length` characters of the current text as one kind.
        func take(_ kind: Segment.Kind, _ length: Int) {
            let end = min(ns.length, cursor + length)
            append(kind, ns.substring(with: NSRange(location: cursor, length: end - cursor)))
            cursor = end
        }

        let ordered = changes.sorted {
            ($0.location, $0.kind == .cut ? 0 : 1) < ($1.location, $1.kind == .cut ? 0 : 1)
        }
        for change in ordered {
            unchanged(upTo: min(max(change.location, cursor), ns.length))
            let afterLength = (change.after ?? "").utf16Length
            switch change.kind {
            case .cut:
                cut(change.before ?? "", at: cursor)
            case .added:
                take(.added, afterLength)
            case .moved:
                take(.moved, afterLength)
            case .rewritten:
                cut(change.before ?? "", at: cursor)
                take(.added, afterLength)
            case .reworded:
                // Same and new words together spell out the current sentence exactly.
                let start = cursor
                for part in change.wordDiff {
                    switch part.kind {
                    case .same: take(.same, part.text.utf16Length)
                    case .added: take(.added, part.text.utf16Length)
                    case .removed: append(.cut, part.text)
                    }
                }
                cursor = min(ns.length, max(cursor, start + afterLength))
            }
        }
        unchanged(upTo: ns.length)
        return result
    }
}

// MARK: - The view

struct TraceView: View {
    @ObservedObject var document: Document
    let onClose: () -> Void
    let onSaveSnapshot: () -> Void

    @State private var segments: [TraceBuilder.Segment]?

    var body: some View {
        Group {
            if let named = document.latestNamedSnapshot {
                if let segments {
                    TraceText(header: header(for: named, isEmpty: segments.allSatisfy { $0.kind == .same }),
                              segments: segments, onClose: onClose)
                } else {
                    Text("Comparing with “\(named.name ?? "")”…")
                        .font(.ui(.secondary))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                noBaseline
            }
        }
        .background(Color.tracePage)
        .task(id: TraceKey(content: document.content, baseline: document.latestNamedSnapshot?.id)) {
            guard let baseline = document.latestNamedSnapshot?.content else { return }
            let current = document.content
            let built = await Task.detached(priority: .userInitiated) {
                TraceBuilder.segments(current: current, changes: ProseDiff.changes(from: baseline, to: current))
            }.value
            if !Task.isCancelled { segments = built }
        }
        .onExitCommand(perform: onClose)
    }

    private struct TraceKey: Equatable {
        let content: String
        let baseline: UUID?
    }

    private func header(for snapshot: Snapshot, isEmpty: Bool) -> String {
        let when = snapshot.timestamp.formatted(date: .abbreviated, time: .shortened)
        if isEmpty { return "No changes since “\(snapshot.name ?? "")”, \(when)." }
        return "Changes since “\(snapshot.name ?? "")”, \(when). New words are underlined, cut words struck through, and moved text has a dashed underline."
    }

    /// Empty state: nothing to compare with yet.
    private var noBaseline: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nothing to trace yet")
                .font(.prose(Theme.TextSize.title.rawValue))
            Text("Trace shows what changed since your last named snapshot, laid over it like tracing paper. Save a named snapshot to start.")
                .font(.ui(.body))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Save a Named Snapshot…", action: onSaveSnapshot)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 4)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The traced text, set like the editor's page, in a read-only text view with the
/// preview's keys (j / k, space, gg / G, Esc).
private struct TraceText: NSViewRepresentable {
    let header: String
    let segments: [TraceBuilder.Segment]
    let onClose: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.tracePage

        let size = scrollView.contentSize
        let textView = PreviewTextView(frame: NSRect(origin: .zero, size: size))
        textView.minSize = NSSize(width: 0, height: size.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = true
        textView.backgroundColor = Theme.tracePage
        textView.onClose = onClose
        textView.setAccessibilityLabel("Trace of changes")
        scrollView.documentView = textView
        render(into: textView)
        DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? PreviewTextView else { return }
        textView.onClose = onClose
        render(into: textView)
    }

    private func render(into textView: PreviewTextView) {
        textView.textStorage?.setAttributedString(Self.attributed(header: header, segments: segments))
    }

    static func attributed(header: String, segments: [TraceBuilder.Segment]) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = Theme.proseLineSpacing
        paragraph.paragraphSpacing = Theme.proseParagraphSpacing
        let headerStyle = NSMutableParagraphStyle()
        headerStyle.paragraphSpacing = 24
        headerStyle.lineSpacing = 2

        let result = NSMutableAttributedString(string: header + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: Theme.TextSize.secondary.rawValue),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: headerStyle,
        ])
        let font = Theme.prose(Theme.proseSize)
        for segment in segments {
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph]
            switch segment.kind {
            case .same:
                attributes[.foregroundColor] = Theme.traceFaded
            case .added:
                attributes[.foregroundColor] = NSColor.labelColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                attributes[.underlineColor] = Theme.added
            case .moved:
                attributes[.foregroundColor] = NSColor.labelColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDash.rawValue
                attributes[.underlineColor] = NSColor.secondaryLabelColor
            case .cut:
                attributes[.foregroundColor] = Theme.traceFaded
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.strikethroughColor] = Theme.cut
            }
            result.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        return result
    }
}
