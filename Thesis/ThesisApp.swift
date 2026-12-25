// ThesisApp.swift — Thesis
// Application entry point

import SwiftUI
import AppKit

/// Receives .thesis files opened from Finder: double-click, Open With, or dropped on the
/// Dock icon. This also works on a cold launch, before any window exists.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Theme.Appearance.current.apply()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // Let launch finish (and the window appear) before showing any import prompts.
        Task { @MainActor in Exporter.open(urls, into: DocumentManager.shared) }
    }
}

@main
struct ThesisApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var documentManager = DocumentManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(documentManager)
                // The text column's minimum; side panes hide rather than squeeze it.
                .frame(minWidth: PaneLayout.editorWidth, minHeight: PaneLayout.minimumHeight)
                // If SwiftUI routes an opened file to the window instead of the delegate,
                // import it here (Exporter.open ignores the same file arriving twice).
                .onOpenURL { url in Exporter.open([url], into: documentManager) }
                // Use the open window for opened files rather than spawning another;
                // SwiftUI only opens a new window if none is open.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1240, height: 820)
        .commands { ThesisCommands(documentManager: documentManager) }

        // One Progress window per project (or per document that isn't in a project).
        WindowGroup("Progress", id: ProgressWindow.windowID, for: ProgressScope.self) { $scope in
            if let scope {
                ProgressWindow(scope: scope).environmentObject(documentManager)
            }
        }
        .defaultSize(width: 820, height: 780)
        .handlesExternalEvents(matching: [])     // files opened from Finder go to the main window

        Window(Command.keys.details.title, id: KeysWindow.windowID) { KeysWindow() }
            .defaultSize(width: 920, height: 700)
            .windowResizability(.contentMinSize)
            .restorationBehavior(.disabled)
            .commandsRemoved()                   // it is in the Help menu
            .handlesExternalEvents(matching: [])

        Window(TutorialWindow.title, id: TutorialWindow.windowID) { TutorialWindow() }
            .defaultSize(width: 960, height: 760)
            .windowResizability(.contentMinSize)
            .restorationBehavior(.disabled)
            .commandsRemoved()                   // it is in the Help menu
            .handlesExternalEvents(matching: [])

        Settings {
            SettingsView()
        }
    }
}
