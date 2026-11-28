// PaneLayout.swift — Thesis
// Which panes fit in the main window. The text always shows; the Library (left) and the
// Evolution panel (right) show when the writer wants them and there is room. As the
// window narrows the Library gives way first, then the Evolution panel, and both come
// back when it widens again. The window can't be made narrower than the text needs.

import AppKit

enum PaneLayout {
    /// Narrowest each pane can be.
    static let libraryWidth: CGFloat = 220
    static let editorWidth: CGFloat = 480
    static let panelWidth: CGFloat = 280
    static let minimumHeight: CGFloat = 420

    /// `UserDefaults` keys for whether the writer wants each side pane.
    static let showLibraryKey = "showLibrary"
    static let showPanelKey = "showEvolutionPanel"

    struct Visibility: Equatable {
        var library: Bool
        var panel: Bool
    }

    /// The width the wanted panes need side by side.
    static func width(library: Bool, panel: Bool) -> CGFloat {
        editorWidth + (library ? libraryWidth : 0) + (panel ? panelWidth : 0)
    }

    /// The panes to show in a window `width` wide.
    static func visible(width: CGFloat, wantsLibrary: Bool, wantsPanel: Bool) -> Visibility {
        var result = Visibility(library: wantsLibrary, panel: wantsPanel)
        if self.width(library: result.library, panel: result.panel) > width { result.library = false }
        if self.width(library: result.library, panel: result.panel) > width { result.panel = false }
        return result
    }

    /// After the writer asks for a pane: widens the main window, as far as the screen
    /// allows, so everything they want fits.
    @MainActor
    static func makeRoom() {
        let defaults = UserDefaults.standard
        let wantsLibrary = defaults.object(forKey: showLibraryKey) as? Bool ?? true
        let wantsPanel = defaults.bool(forKey: showPanelKey)
        let needed = width(library: wantsLibrary, panel: wantsPanel)
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
              let screen = window.screen ?? NSScreen.main else { return }
        let content = window.contentRect(forFrameRect: window.frame)
        guard content.width < needed else { return }
        let extra = window.frame.width - content.width
        let available = screen.visibleFrame
        var frame = window.frame
        frame.size.width = min(needed + extra, available.width)
        if frame.maxX > available.maxX { frame.origin.x = max(available.minX, available.maxX - frame.width) }
        window.setFrame(frame, display: true, animate: true)
    }
}
