// EditorMenu.swift — Thesis
// Between the menu bar and the open document: what the menu asks of the page, and what the page
// is showing, so that the menu says Show or Hide. An object of its own, so typing doesn't
// rebuild the menus.

import Foundation
import Combine

@MainActor
final class EditorMenu: ObservableObject {
    struct Showing: Equatable {
        var page: PageView = .text
        var isHistoryShown = false
        var isStatisticsShown = false
    }

    @Published var showing = Showing()
    /// The page carries these out (EditorView).
    let requests = PassthroughSubject<Command, Never>()

    func send(_ command: Command) { requests.send(command) }

    /// Whether it is showing; nil for what isn't shown and hidden.
    func isShowing(_ command: Command) -> Bool? {
        switch command {
        case .changes: return showing.page == .changes
        case .preview: return showing.page == .preview
        case .history: return showing.isHistoryShown
        case .statistics: return showing.isStatisticsShown
        default: return nil
        }
    }

    func title(of command: Command) -> String {
        let title = command.details.title
        guard let isShowing = isShowing(command) else { return title }
        return (isShowing ? "Hide " : "Show ") + title
    }
}
