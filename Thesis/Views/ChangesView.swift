// ChangesView.swift — Thesis
// The Changes page: the text with what has changed since a snapshot marked on it, the last
// named one or any the writer chooses in History. What hasn't changed is faded; new and moved
// words are in full ink (underlined: solid for new, dashed for moved); cut words are struck
// through where they used to be. Read-only, so the text can reflow freely; Esc goes back.
// Opened from the toolbar, ⇧⌘D, :changes, or "Compare with Now" in History.

import SwiftUI
import AppKit

// MARK: - What to show (worked out off the main thread)

nonisolated enum ChangedText {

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

struct ChangesView: View {
    @ObservedObject var document: Document
    /// The snapshot the text is compared with; nil if there is none yet.
    let base: Snapshot?
    let onClose: () -> Void
    let onSaveSnapshot: () -> Void
    /// The face and size; a change sets the page again.
    let proseStyle: Theme.ProseStyle
    /// The margin share (Settings ▸ Margins), the same as the editor's.
    let margin: Double
    /// Format Markdown as the draft does (Settings), so the two look the same.
    let markdownStyling: Bool
    /// Where to open: the paragraph the writer was reading.
    let startAt: ReadingPosition?
    /// Hands over the text view, so the page can ask where the writer is reading.
    let onAppear: (NSTextView) -> Void
    /// The text is in the window, and can take the keyboard.
    let onArrive: () -> Void

    /// What is on the page. While another comparison is being worked out, the last one stays.
    @State private var segments: [ChangedText.Segment]?
    /// What `segments` were built from, so the first comparison isn't done twice.
    @State private var builtFor: Key?

    /// - Parameter precomputed: the editor's own comparison of the text with `base`, when it is
    ///   current. With it the page opens with its text already in place; without it, the
    ///   comparison is worked out here, off the main thread.
    init(document: Document, base: Snapshot?, precomputed: [ProseChange]? = nil,
         proseStyle: Theme.ProseStyle = .current, margin: Double = Theme.Margins.current,
         markdownStyling: Bool = true, startAt: ReadingPosition? = nil,
         onAppear: @escaping (NSTextView) -> Void = { _ in }, onArrive: @escaping () -> Void = {},
         onClose: @escaping () -> Void, onSaveSnapshot: @escaping () -> Void) {
        self.document = document
        self.base = base
        self.proseStyle = proseStyle
        self.margin = margin
        self.markdownStyling = markdownStyling
        self.startAt = startAt
        self.onAppear = onAppear
        self.onArrive = onArrive
        self.onClose = onClose
        self.onSaveSnapshot = onSaveSnapshot
        if let precomputed {
            _segments = State(initialValue: ChangedText.segments(current: document.content, changes: precomputed))
            _builtFor = State(initialValue: Key(content: document.content, base: base?.id))
        }
    }

    /// The same page as the draft: the running head in the same place, then the text, set where
    /// the draft's is. The draft shows until there is something to put over it.
    var body: some View {
        VStack(spacing: 0) {
            if base == nil {
                head
                noBase
            } else if let segments {
                head
                ChangesText(segments: segments, proseStyle: proseStyle, margin: margin,
                            markdownStyling: markdownStyling, startAt: startAt,
                            onAppear: onAppear, onArrive: onArrive, onClose: onClose)
            } else {
                Color.clear
            }
        }
        .background(base == nil || segments != nil ? Color.changesPage : .clear)
        .task(id: Key(content: document.content, base: base?.id)) { await compare() }
        .onExitCommand(perform: onClose)
    }

    private struct Key: Equatable {
        let content: String
        let base: Snapshot.ID?
    }

    private func compare() async {
        let current = document.content
        let key = Key(content: current, base: base?.id)
        guard key != builtFor, let old = base?.content else { return }
        let built = await Task.detached(priority: .userInitiated) {
            ChangedText.segments(current: current, changes: ProseDiff.changes(from: old, to: current))
        }.value
        guard !Task.isCancelled else { return }
        segments = built
        builtFor = key
    }

    /// The draft's running head, not editable here.
    private var head: some View {
        Text(document.title.isEmpty ? "Untitled" : document.title)
            .font(proseStyle.family.swiftUIFont(size: Theme.TextSize.subheading.rawValue).italic())
            .foregroundColor(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .runningHead(margin: margin)
    }

    /// Empty state: nothing to compare with yet.
    private var noBase: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nothing to compare with yet")
                .font(.prose(Theme.TextSize.title.rawValue))
            Text("This page marks what has changed since the last version you saved: new words are underlined and cut words struck through. Save a version to start.")
                .font(.ui(.body))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Save Version…", action: onSaveSnapshot)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 4)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The marked text, set like the editor's page, in a read-only text view with the
/// preview's keys (j / k, space, gg / G, Esc).
private struct ChangesText: NSViewRepresentable {
    let segments: [ChangedText.Segment]
    let proseStyle: Theme.ProseStyle
    let margin: Double
    let markdownStyling: Bool
    let startAt: ReadingPosition?
    let onAppear: (NSTextView) -> Void
    let onArrive: () -> Void
    let onClose: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.changesPage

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
        textView.backgroundColor = Theme.changesPage
        textView.onClose = onClose
        textView.setAccessibilityLabel("Changes")
        textView.marginShare = margin
        scrollView.documentView = textView
        render(into: textView, coordinator: context.coordinator)
        onAppear(textView)
        textView.arrives(at: startAt, then: onArrive)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? PreviewTextView else { return }
        textView.onClose = onClose
        textView.marginShare = margin
        render(into: textView, coordinator: context.coordinator)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// What was last set, so the text is only set again when it changed.
    final class Coordinator {
        var rendered: (segments: [ChangedText.Segment], style: Theme.ProseStyle, markdown: Bool)?
    }

    private func render(into textView: PreviewTextView, coordinator: Coordinator? = nil) {
        if let last = coordinator?.rendered,
           last.style == proseStyle, last.markdown == markdownStyling, last.segments == segments { return }
        // Another snapshot to compare with: the writer goes on reading the same paragraph.
        let position = coordinator?.rendered == nil ? nil : textView.readingPosition()
        coordinator?.rendered = (segments, proseStyle, markdownStyling)
        textView.textStorage?.setAttributedString(
            Self.attributed(segments: segments, style: proseStyle, markdownStyling: markdownStyling))
        if let position { textView.scroll(to: position) }
    }

    /// The text, set exactly as the draft is (face, size, spacing and, if the draft formats
    /// Markdown, the same headings, emphasis and faint markers), with the changes marked on
    /// it: unchanged text faded, new text underlined, moved text dashed, cut text struck
    /// through where it was.
    static func attributed(segments: [ChangedText.Segment], style: Theme.ProseStyle = .current,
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

    /// Quietens unchanged text. Markdown markers keep the draft's fainter colour, so they stay a
    /// step quieter than the words.
    private static func fade(_ range: NSRange, in text: NSMutableAttributedString) {
        guard range.length > 0 else { return }
        text.enumerateAttribute(.foregroundColor, in: range) { value, run, _ in
            if (value as? NSColor) == nil || (value as? NSColor) == NSColor.labelColor {
                text.addAttribute(.foregroundColor, value: Theme.unchanged, range: run)
            }
        }
    }
}
