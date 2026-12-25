// Menus.swift — Thesis
// The menu bar. Every command is in it, with its shortcut, so the menus teach the keys.

import SwiftUI

struct ThesisCommands: Commands {
    @ObservedObject var documentManager: DocumentManager

    private var document: Document? { documentManager.selectedDocument }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document") { documentManager.createNewDocument() }
                .keyboardShortcut("n", modifiers: [.command])
            Button("New Project") { documentManager.createGroup(.project) }
            Button("New Shelf") { documentManager.createGroup(.shelf) }
            items([.rename])
            Divider()
            Button("Open…") { Exporter.showOpenPanel(into: documentManager) }
                .keyboardShortcut("o", modifiers: [.command])
        }
        CommandGroup(replacing: .importExport) {
            // Here because only document-based apps have the `.saveItem` group: anything
            // put in it doesn't appear.
            items([.save])
            Menu(Command.export.details.title) {
                if let document { ExportItems(document: document) }
            }
            .disabled(document == nil)
            Button("Back Up All Documents…") { Exporter.backUpAll(documentManager.documents, groups: documentManager.groups) }
                .disabled(documentManager.documents.isEmpty)
        }
        // Documents save themselves (see Save Version… above).
        CommandGroup(replacing: .saveItem) {}
        CommandGroup(after: .pasteboard) {
            Divider()
            items([.find, .findNext, .findPrevious])
        }
        // View ▸ Show/Hide Sidebar (⌃⌘S), for the Library.
        SidebarCommands()
        CommandGroup(after: .toolbar) {
            items([.changes, .preview])
            Divider()
            items([.history, .darlings, .notes, .statistics, .progress])
            Divider()
            // The same choice as in Settings.
            AppearanceMenu()
        }
        CommandMenu("Revise") {
            items([.review, .nextChange, .previousChange, .explain])
            Divider()
            items([.addNote, .nextNote, .previousNote])
        }
        CommandGroup(replacing: .help) {
            Button(Practice.title) { documentManager.openPractice() }
            WindowItem(title: TutorialWindow.title, id: TutorialWindow.windowID)
            WindowItem(title: Command.keys.details.title, id: KeysWindow.windowID)
                .keyboardShortcut(Command.keys.keyboardShortcut)
        }
    }

    private func items(_ commands: [Command]) -> some View {
        ForEach(commands) { CommandItem(command: $0, menu: documentManager.menu, isAvailable: document != nil) }
    }
}

/// One command in a menu.
private struct CommandItem: View {
    let command: Command
    @ObservedObject var menu: EditorMenu
    let isAvailable: Bool

    var body: some View {
        Button(menu.title(of: command)) { menu.send(command) }
            .keyboardShortcut(command.keyboardShortcut)
            .help(command.details.key.map { "\($0) in Normal mode" } ?? command.details.summary)
            .disabled(!isAvailable)
    }
}

/// Opens a window from the Help menu, with or without a document.
private struct WindowItem: View {
    let title: String
    let id: String
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(title) { openWindow(id: id) }
    }
}

/// Every way to export a document and its history (File menu, toolbar).
struct ExportItems: View {
    let document: Document

    var body: some View {
        ForEach(ExportFormat.allCases) { format in
            Button(format.menuTitle) { Exporter.export(document, as: format) }
        }
        Divider()
        ForEach(EvolutionLogFormat.allCases) { format in
            Button(format.menuTitle) { Exporter.exportEvolutionLog(document, as: format) }
        }
    }
}

extension Command {
    var keyboardShortcut: KeyboardShortcut? {
        details.shortcut.map {
            KeyboardShortcut(KeyEquivalent($0.key), modifiers: $0.shift ? [.command, .shift] : .command)
        }
    }
}
