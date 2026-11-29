// PaneLayout.swift — Thesis
// Which panes fit in the main window. The text always shows; the Library (left) and the
// Evolution panel (right) show when the writer wants them and there is room. As the
// window narrows the Library gives way first, then the Evolution panel, and both come
// back when it widens again. The window can't be made narrower than the text needs.
// The panes themselves are the system's (a NavigationSplitView sidebar and an
// inspector), so they slide like any Mac app's; these rules decide when they show.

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

    /// The width the wanted panes need side by side.
    static func width(library: Bool, panel: Bool) -> CGFloat {
        editorWidth + (library ? libraryWidth : 0) + (panel ? panelWidth : 0)
    }

    /// What a window `width` wide has room for. It changes only at the thresholds, so the
    /// layout isn't redone on every frame of a resize. Each pane's divider takes 1 pt.
    nonisolated struct Room: Equatable, Sendable {
        var both: Bool
        var library: Bool
        var panel: Bool
    }

    static func room(forWidth width: CGFloat) -> Room {
        Room(both: width >= self.width(library: true, panel: true) + 2,
             library: width >= self.width(library: true, panel: false) + 1,
             panel: width >= self.width(library: false, panel: true) + 1)
    }

    struct Visibility: Equatable {
        var library: Bool
        var panel: Bool
    }

    /// The panes to show, given the room: the Library gives way first.
    static func visible(_ room: Room, wantsLibrary: Bool, wantsPanel: Bool) -> Visibility {
        switch (wantsLibrary, wantsPanel) {
        case (true, true): return Visibility(library: room.both, panel: room.both || room.panel)
        case (true, false): return Visibility(library: room.library, panel: false)
        case (false, true): return Visibility(library: false, panel: room.panel)
        case (false, false): return Visibility(library: false, panel: false)
        }
    }

    static func visible(width: CGFloat, wantsLibrary: Bool, wantsPanel: Bool) -> Visibility {
        visible(room(forWidth: width), wantsLibrary: wantsLibrary, wantsPanel: wantsPanel)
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
