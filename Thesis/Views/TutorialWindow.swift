// TutorialWindow.swift — Thesis
// Help ▸ Tutorial: the written tutorial, with its sections beside it. A window of its own, like the
// keys, so it can stay open while the writer tries things in the text.

import Combine
import SwiftUI

struct TutorialWindow: View {
    static let windowID = "tutorial"
    static let title = "Tutorial"

    @StateObject private var reader = TutorialReader()

    var body: some View {
        if let tutorial = Tutorial.shared {
            NavigationSplitView {
                List(tutorial.sections, selection: Binding(get: { reader.section },
                                                           set: { if let anchor = $0 { reader.go(to: anchor) } })) {
                    Text($0.title).help($0.title)
                }
                .navigationSplitViewColumnWidth(min: 180, ideal: 280, max: 360)
            } detail: {
                TutorialPage(tutorial: tutorial, reader: reader)
                    .frame(minWidth: 400, minHeight: 320)
            }
        } else {
            Text("The tutorial is missing from this copy of Thesis. Help ▸ Practice teaches the keys.")
                .font(.ui(.body))
                .foregroundColor(.secondary)
                .padding(24)
        }
    }
}

/// Keeps the list of sections and the page together: choosing a section goes there, and the section
/// being read is the one chosen in the list.
@MainActor
final class TutorialReader: ObservableObject {
    /// Where the tutorial opens next time.
    static let sectionKey = "tutorialSection"

    /// The anchor of the section at the top of the page.
    @Published private(set) var section: String?
    private weak var page: PreviewTextView?
    private var places: [(anchor: String, location: Int)] = []
    private var scrolling: NSObjectProtocol?

    func shows(_ tutorial: Tutorial, on page: PreviewTextView) {
        self.page = page
        places = tutorial.sections.compactMap { section in
            page.location(ofHeading: section.anchor).map { (section.anchor, $0) }
        }
        section = places.first?.anchor
        guard let clip = page.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        scrolling = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                           object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pageScrolled() }
        }
    }

    deinit {
        if let scrolling { NotificationCenter.default.removeObserver(scrolling) }
    }

    /// Back to where the writer left off.
    func resume() {
        guard let last = UserDefaults.standard.string(forKey: Self.sectionKey), last != places.first?.anchor else { return }
        go(to: last)
    }

    func go(to anchor: String) {
        page?.scroll(toHeading: anchor)
    }

    private func pageScrolled() {
        guard let page, let clip = page.enclosingScrollView?.contentView else { return }
        let top = page.character(atHeight: clip.bounds.minY + 1)
        let current = (places.last { $0.location <= top } ?? places.first)?.anchor
        guard current != section else { return }
        section = current
        UserDefaults.standard.set(current, forKey: Self.sectionKey)
    }
}

/// The page: the same text view as Preview, in a column of its own.
private struct TutorialPage: NSViewRepresentable {
    let tutorial: Tutorial
    let reader: TutorialReader

    func makeNSView(context: Context) -> NSScrollView {
        let (scrollView, textView) = PreviewTextView.inScrollView()
        textView.columnSide = { max(32, (($0 - 640) / 2).rounded()) }
        textView.isSearchable = true
        var style = MarkdownRenderer.Style.screen
        style.baseSize = Theme.TextSize.subheading.rawValue
        style.headingSpace = 1.4
        textView.textStorage?.setAttributedString(
            MarkdownRenderer.render(title: nil, markdown: tutorial.markdown, style: style, eachLineIsAParagraph: false)
        )
        textView.setSelectedRange(NSRange(location: 0, length: 0))      // where Find starts
        textView.arrives(at: nil) { [weak textView] in
            guard let textView else { return }
            reader.shows(tutorial, on: textView)
            reader.resume()
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {}
}
