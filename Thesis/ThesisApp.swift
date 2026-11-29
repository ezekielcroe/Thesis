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
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Document") { documentManager.createNewDocument() }
                    .keyboardShortcut("n", modifiers: [.command])
                Button("New Project") { documentManager.createGroup(.project) }
                Button("New Shelf") { documentManager.createGroup(.shelf) }
                Button("Rename Document") {
                    if let doc = documentManager.selectedDocument { documentManager.requestName(for: doc) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(documentManager.selectedDocument == nil)
                Divider()
                Button("Open…") { Exporter.showOpenPanel(into: documentManager) }
                    .keyboardShortcut("o", modifiers: [.command])
            }
            CommandGroup(replacing: .importExport) {
                Menu("Export") {
                    ForEach(ExportFormat.allCases) { format in
                        Button(format.menuTitle) {
                            if let doc = documentManager.selectedDocument { Exporter.export(doc, as: format) }
                        }
                    }
                    Divider()
                    ForEach(EvolutionLogFormat.allCases) { format in
                        Button(format.menuTitle) {
                            if let doc = documentManager.selectedDocument { Exporter.exportEvolutionLog(doc, as: format) }
                        }
                    }
                }
                .disabled(documentManager.selectedDocument == nil)
                Button("Back Up All Documents…") { Exporter.backUpAll(documentManager.documents, groups: documentManager.groups) }
                    .disabled(documentManager.documents.isEmpty)
            }
            // View ▸ Show/Hide Sidebar (⌃⌘S), for the Library.
            SidebarCommands()
            // View ▸ Appearance, the same choice as in Settings.
            CommandGroup(after: .toolbar) {
                AppearanceMenu()
            }
            // Documents save themselves; ⌘S belongs to the editor (review + named snapshot).
            CommandGroup(replacing: .saveItem) {}
        }

        // One Progress window per project (or per document that isn't in a project).
        WindowGroup("Progress", id: ProgressWindow.windowID, for: ProgressScope.self) { $scope in
            if let scope {
                ProgressWindow(scope: scope).environmentObject(documentManager)
            }
        }
        .defaultSize(width: 820, height: 780)
        .handlesExternalEvents(matching: [])     // files opened from Finder go to the main window

        Settings {
            SettingsView()
        }
    }
}
