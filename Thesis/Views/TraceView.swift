// TraceView.swift — Thesis
// The Trace view: the text as if seen through tracing paper laid over the last named
// snapshot. What hasn't changed sits faded underneath; new and moved words are in full
// ink on top (underlined: solid for new, dashed for moved); cut words are struck through
// where they used to be. Read-only, so the text can reflow freely; Esc goes back.
// Opened from the Draft / Trace / Preview switch, ⇧⌘P, or :trace.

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
            if !isSpace(at: location - 1), result.last?.text.last?.isWhitespace == false,
               text.first?.isWhitespace == false { append(.same, " ") }
            append(.cut, text)
            if !isSpace(at: location), text.last?.isWhitespace == false { append(.same, " ") }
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
                    case .removed: cut(part.text, at: cursor)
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
    /// The face and size; a change re-renders the trace.
    let proseStyle: Theme.ProseStyle
    /// The margin share (Settings ▸ Margins), the same as the editor's.
    let margin: Double
    /// Format Markdown as the draft does (Settings), so the two look the same.
    let markdownStyling: Bool
    /// Where to open: the paragraph the writer was reading.
    let startAt: ReadingPosition?
    /// Hands over the text view, so the page can ask where the writer is reading.
    let onAppear: (NSTextView) -> Void

    @State private var segments: [TraceBuilder.Segment]?
    /// What `segments` were built from, so the first comparison isn't done twice.
    @State private var builtFor: TraceKey?

    /// - Parameter precomputed: the editor's own comparison with the last named snapshot,
    ///   when it is current. With it the sheet lands with its text already in place;
    ///   without it, the comparison is worked out here, off the main thread.
    init(document: Document, precomputed: [ProseChange]? = nil,
         proseStyle: Theme.ProseStyle = .current, margin: Double = Theme.Margins.current,
         markdownStyling: Bool = true, startAt: ReadingPosition? = nil,
         onAppear: @escaping (NSTextView) -> Void = { _ in },
         onClose: @escaping () -> Void, onSaveSnapshot: @escaping () -> Void) {
        self.document = document
        self.proseStyle = proseStyle
        self.margin = margin
        self.markdownStyling = markdownStyling
        self.startAt = startAt
        self.onAppear = onAppear
        self.onClose = onClose
        self.onSaveSnapshot = onSaveSnapshot
        if let precomputed {
            _segments = State(initialValue: TraceBuilder.segments(current: document.content, changes: precomputed))
            _builtFor = State(initialValue: TraceKey(content: document.content,
                                                     baseline: document.latestNamedSnapshot?.id))
        }
    }

    /// The same page as the draft: the running head in the same place (with what this is
    /// compared with on its trailing side), then the text, set where the draft's is.
    var body: some View {
        VStack(spacing: 0) {
            head
            if document.latestNamedSnapshot != nil {
                if let segments {
                    TraceText(segments: segments, proseStyle: proseStyle, margin: margin,
                              markdownStyling: markdownStyling, startAt: startAt,
                              onAppear: onAppear, onClose: onClose)
                } else {
                    Color.clear
                }
            } else {
                noBaseline
            }
        }
        .background(Color.tracePage)
        .task(id: TraceKey(content: document.content, baseline: document.latestNamedSnapshot?.id)) {
            let key = TraceKey(content: document.content, baseline: document.latestNamedSnapshot?.id)
            guard key != builtFor, let baseline = document.latestNamedSnapshot?.content else { return }
            let current = document.content
            let built = await Task.detached(priority: .userInitiated) {
                TraceBuilder.segments(current: current, changes: ProseDiff.changes(from: baseline, to: current))
            }.value
            if !Task.isCancelled {
                segments = built
                builtFor = key
            }
        }
        .onExitCommand(perform: onClose)
    }

    private struct TraceKey: Equatable {
        let content: String
        let baseline: UUID?
    }

    /// The draft's running head, not editable here, with a quiet caption on its trailing
    /// side. Both are one line, so the text starts exactly where the draft's does.
    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(document.title.isEmpty ? "Untitled" : document.title)
                .font(proseStyle.family.swiftUIFont(size: Theme.TextSize.subheading.rawValue).italic())
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let caption {
                Text(caption)
                    .font(.ui(.meta))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .help("New words are underlined, cut words struck through, and moved text has a dashed underline.")
            }
        }
        .runningHead(margin: margin)
    }

    private var caption: String? {
        guard let named = document.latestNamedSnapshot else { return nil }
        let name = "“\(named.name ?? "")”"
        guard let segments else { return "Comparing with \(name)…" }
        let when = named.timestamp.formatted(.dateTime.day().month(.abbreviated))
        if segments.allSatisfy({ $0.kind == .same }) { return "No changes since \(name)" }
        return "Changes since \(name), \(when)"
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
    let segments: [TraceBuilder.Segment]
    let proseStyle: Theme.ProseStyle
    let margin: Double
    let markdownStyling: Bool
    let startAt: ReadingPosition?
    let onAppear: (NSTextView) -> Void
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
        textView.marginShare = margin
        scrollView.documentView = textView
        render(into: textView, coordinator: context.coordinator)
        onAppear(textView)
        let start = startAt
        DispatchQueue.main.async {
            if let start { textView.scroll(to: start) }
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? PreviewTextView else { return }
        textView.onClose = onClose
        textView.marginShare = margin
        render(into: textView, coordinator: context.coordinator)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// What was last set, so the trace is only set again when it changed.
    final class Coordinator {
        var rendered: (segments: [TraceBuilder.Segment], style: Theme.ProseStyle, markdown: Bool)?
    }

    private func render(into textView: PreviewTextView, coordinator: Coordinator? = nil) {
        if let last = coordinator?.rendered,
           last.style == proseStyle, last.markdown == markdownStyling, last.segments == segments { return }
        coordinator?.rendered = (segments, proseStyle, markdownStyling)
        textView.textStorage?.setAttributedString(
            Self.attributed(segments: segments, style: proseStyle, markdownStyling: markdownStyling))
    }

    /// The trace, set exactly as the draft is (face, size, spacing and, if the draft formats
    /// Markdown, the same headings, emphasis and faint markers), with the trace laid over
    /// it: unchanged text faded, new text underlined, moved text dashed, cut text struck
    /// through where it was.
    static func attributed(segments: [TraceBuilder.Segment], style: Theme.ProseStyle = .current,
                           markdownStyling: Bool = true) -> NSAttributedString {
        let (font, paragraph) = EditorTextView.type(for: style)
        let result = NSTextStorage(string: segments.map(\.text).joined(),
                                   attributes: [.font: font, .paragraphStyle: paragraph,
                                                .foregroundColor: NSColor.labelColor])
        MarkdownStyler(baseFont: font, baseParagraphStyle: paragraph, enabled: markdownStyling)
            .restyleAll(result)

        var location = 0
        for segment in segments {
            let range = NSRange(location: location, length: segment.text.utf16Length)
            location = NSMaxRange(range)
            switch segment.kind {
            case .same:
                fade(range, in: result)
            case .added:
                result.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue,
                                      .underlineColor: Theme.added], range: range)
            case .moved:
                result.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDash.rawValue,
                                      .underlineColor: NSColor.secondaryLabelColor], range: range)
            case .cut:
                fade(range, in: result)
                result.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                      .strikethroughColor: Theme.cut], range: range)
            }
        }
        return result
    }

    /// Puts unchanged text "under the paper". Markdown markers keep the draft's fainter
    /// colour, so they stay a step quieter than the words.
    private static func fade(_ range: NSRange, in text: NSMutableAttributedString) {
        guard range.length > 0 else { return }
        text.enumerateAttribute(.foregroundColor, in: range) { value, run, _ in
            if (value as? NSColor) == nil || (value as? NSColor) == NSColor.labelColor {
                text.addAttribute(.foregroundColor, value: Theme.traceFaded, range: run)
            }
        }
    }
}
