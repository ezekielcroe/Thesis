// ContentView.swift — Thesis
// Main layout: document sidebar and the editor.

import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var documentManager: DocumentManager
    @AppStorage(PaneLayout.showLibraryKey) private var wantsLibrary = true
    @AppStorage(PaneLayout.showPanelKey) private var wantsPanel = false

    var body: some View {
        // The panes that fit at this width (see PaneLayout): the text always shows.
        GeometryReader { geometry in
            let fit = PaneLayout.visible(width: geometry.size.width,
                                         wantsLibrary: wantsLibrary,
                                         wantsPanel: wantsPanel && documentManager.selectedDocument != nil)
            HSplitView {
                if fit.library {
                    DocumentSidebar(manager: documentManager)
                        .frame(minWidth: PaneLayout.libraryWidth, idealWidth: 260, maxWidth: 320)
                }
                if let document = documentManager.selectedDocument {
                    EditorView(document: document, panelFits: fit.panel)
                        // A fresh editor per document object. Without this SwiftUI reuses the
                        // @StateObject engine, which would keep editing the previous document.
                        // (Object identity, not `id`: an import can replace a document in place.)
                        .id(ObjectIdentifier(document))
                } else {
                    EmptyStateView(onNewDocument: { documentManager.createNewDocument() })
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    wantsLibrary.toggle()
                    if wantsLibrary { DispatchQueue.main.async { PaneLayout.makeRoom() } }
                } label: {
                    Label(wantsLibrary ? "Hide Library" : "Show Library", systemImage: "sidebar.left")
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .help(wantsLibrary ? "Hide the library (⌃⌘S)" : "Show the library (⌃⌘S)")
            }
        }
        .onChange(of: documentManager.selectedDocument) {
            documentManager.saveDocuments()
        }
        // Say so once when saving starts failing; the sidebar banner stays until it works.
        .onChange(of: documentManager.saveErrorMessage) { old, new in
            guard old == nil, let reason = new else { return }
            DispatchQueue.main.async { SaveFailureAlert.show(reason: reason) }
        }
        .alert(
            "Couldn't open your documents",
            isPresented: Binding(
                get: { documentManager.loadErrorMessage != nil },
                set: { if !$0 { documentManager.loadErrorMessage = nil } }
            )
        ) {
            Button("Copy Error Details") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(documentManager.loadErrorMessage ?? "", forType: .string)
            }
            Button("Close", role: .cancel) {}
        } message: {
            Text(documentManager.loadErrorMessage ?? "")
        }
    }
}

// MARK: - Sidebar

struct DocumentSidebar: View {
    @ObservedObject var manager: DocumentManager
    @AppStorage("showRecentlyDeleted") private var showingRecentlyDeleted = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Library")
                    .font(.ui(.body, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Menu {
                    Button("New Document") { manager.createNewDocument() }
                    Button("New Project") { manager.createGroup(.project) }
                    Button("New Shelf") { manager.createGroup(.shelf) }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("New document (⌘N), project or shelf")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)

            if let reason = manager.saveErrorMessage {
                SaveFailureBanner(reason: reason) { manager.saveDocuments() }
                Divider()
            }

            // A selectable list: arrow keys move between documents when it has focus.
            List(selection: selection) {
                ForEach(Library.rows(documents: manager.documents, groups: manager.groups)) { row in
                    switch row {
                    case .group(let group, let depth):
                        groupRow(group, depth: depth)
                    case .document(let document, let depth):
                        documentRow(document, depth: depth)
                    }
                }
                if !manager.recentlyDeleted.isEmpty {
                    recentlyDeletedSection
                }
            }
            .listStyle(.sidebar)
            // Drop .thesis archives, or text, Markdown and Word files, to open them.
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                Task { @MainActor in Exporter.open(files, into: DocumentManager.shared) }
                return true
            }
        }
    }

    private var selection: Binding<UUID?> {
        Binding(
            get: { manager.selectedDocument?.id },
            set: { id in
                guard let id, id != manager.selectedDocument?.id,
                      let doc = manager.documents.first(where: { $0.id == id }) else { return }
                manager.selectedDocument = doc
            }
        )
    }

    // MARK: - Recently Deleted

    private var recentlyDeletedSection: some View {
        Section(isExpanded: $showingRecentlyDeleted) {
            ForEach(manager.recentlyDeleted) { doc in
                VStack(alignment: .leading, spacing: 4) {
                    Text(doc.title.isEmpty ? "Untitled" : doc.title)
                        .font(.ui(.body))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if let deletedAt = doc.deletedAt {
                        Text("Deleted \(deletedAt.formatted(.relative(presentation: .named)))")
                            .font(.ui(.meta))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .contextMenu {
                    Button("Restore") { manager.restoreDocument(doc) }
                    Divider()
                    Button("Delete Permanently…", role: .destructive) {
                        let title = doc.title.isEmpty ? "Untitled" : doc.title
                        if Confirmation.destructive("Delete “\(title)” permanently?",
                                                    message: "Its text and its whole history (snapshots, darlings and notes) will be gone. This can't be undone.",
                                                    confirm: "Delete Permanently") {
                            manager.deletePermanently(doc)
                        }
                    }
                }
                .onTapGesture(count: 2) { manager.restoreDocument(doc) }
                .help("Double-click or right-click ▸ Restore to put it back")
            }
        } header: {
            HStack {
                Label("Recently Deleted", systemImage: "trash")
                Spacer()
                Text("\(manager.recentlyDeleted.count)")
                    .font(.ui(.meta))
                    .foregroundColor(.secondary)
            }
            .contextMenu {
                Button("Empty Recently Deleted…", role: .destructive) {
                    let count = manager.recentlyDeleted.count
                    if Confirmation.destructive("Empty Recently Deleted?",
                                                message: "\(count == 1 ? "1 document" : "\(count) documents"), with their whole history, will be deleted permanently. This can't be undone.",
                                                confirm: "Empty Recently Deleted") {
                        manager.emptyRecentlyDeleted()
                    }
                }
            }
            .help("Deleted documents are kept here, with their history, for 30 days")
        }
    }

    // MARK: - Rows

    private func documentRow(_ doc: Document, depth: Int) -> some View {
        DocumentListItem(document: doc,
                         isRenaming: manager.renaming == .sidebar(doc.id),
                         onCommit: { manager.commitRename(.sidebar(doc.id), to: $0) },
                         onCancel: { manager.cancelRename() })
            .padding(.leading, CGFloat(depth) * 16)
            .tag(doc.id)
            // Drag a document onto a shelf or project to move it there.
            .draggable(doc.id.uuidString)
            .contextMenu {
                Button("Rename") { manager.renaming = .sidebar(doc.id) }
                Menu("Move to") {
                    if Library.groupID(of: doc, in: manager.groups) != nil {
                        Button("Top Level") { manager.move(doc, toGroup: nil) }
                        Divider()
                    }
                    ForEach(Library.destinations(manager.groups), id: \.id) { destination in
                        Button(destination.title) { manager.move(doc, toGroup: destination.id) }
                            .disabled(doc.groupID == destination.id)
                    }
                    if manager.groups.isEmpty {
                        Text("No shelves or projects yet")
                    }
                }
                Button("Progress…") {
                    openWindow(id: ProgressWindow.windowID, value: manager.progressScope(for: doc))
                }
                Button("Move Up") { manager.moveDocument(doc, by: -1) }
                Button("Move Down") { manager.moveDocument(doc, by: 1) }
                Menu("Export") {
                    ForEach(ExportFormat.allCases) { format in
                        Button(format.menuTitle) { Exporter.export(doc, as: format) }
                    }
                }
                Divider()
                Button("Delete", role: .destructive) { manager.deleteDocument(doc) }
            }
    }

    private func groupRow(_ group: LibraryGroup, depth: Int) -> some View {
        let count = Library.allDocuments(in: group, documents: manager.documents, groups: manager.groups).count
        return HStack(spacing: 8) {
            Button {
                manager.toggleCollapsed(group.id)
            } label: {
                Image(systemName: group.isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.ui(.meta, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(group.isCollapsed ? "Expand \(group.name)" : "Collapse \(group.name)")
            .padding(.leading, -8)
            Image(systemName: group.kind.icon)
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
                .frame(width: 16)
            InlineName(text: group.name, font: .ui(.body, weight: .semibold),
                       isEditing: manager.renaming == .group(group.id),
                       onCommit: { manager.commitRename(.group(group.id), to: $0) },
                       onCancel: { manager.cancelRename() })
            Spacer()
            Text("\(count)")
                .font(.ui(.meta).monospacedDigit())
                .foregroundColor(.secondary)
                .help(count == 1 ? "1 document" : "\(count) documents")
        }
        .padding(.leading, CGFloat(depth) * 16)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { manager.toggleCollapsed(group.id) }
        .dropDestination(for: String.self) { items, _ in
            let dropped = items.compactMap { UUID(uuidString: $0) }
                .compactMap { id in manager.documents.first(where: { $0.id == id }) }
            guard !dropped.isEmpty else { return false }
            dropped.forEach { manager.move($0, toGroup: group.id) }
            return true
        }
        .contextMenu {
            Button("New Document Here") { manager.createNewDocument(inGroup: group.id) }
            if group.kind == .shelf {
                Button("New Project on This Shelf") { manager.createGroup(.project, onShelf: group.id) }
            }
            Button("Rename") { manager.renameGroup(group.id) }
            if group.kind == .project {
                Button("Progress…") { openWindow(id: ProgressWindow.windowID, value: ProgressScope.project(group.id)) }
            }
            if group.kind == .project {
                Menu("Move to") {
                    Button("Top Level") { manager.moveProject(group.id, toShelf: nil) }
                        .disabled(group.parentID == nil)
                    ForEach(Library.shelves(manager.groups)) { shelf in
                        Button(shelf.name) { manager.moveProject(group.id, toShelf: shelf.id) }
                            .disabled(group.parentID == shelf.id)
                    }
                }
            }
            Button("Move Up") { manager.moveGroup(group.id, by: -1) }
            Button("Move Down") { manager.moveGroup(group.id, by: 1) }
            Menu("Export Documents") {
                ForEach(GroupExportFormat.allCases) { format in
                    Button(format.menuTitle) { Exporter.exportGroup(group, from: manager, as: format) }
                }
            }
            Divider()
            Button("Remove \(group.kind.displayName)…") {
                let kind = group.kind.displayName.lowercased()
                if Confirmation.destructive("Remove the \(kind) “\(group.name)”?",
                                            message: "Its documents stay in the library, moved up a level. Only the \(kind) itself goes.",
                                            confirm: "Remove \(group.kind.displayName)") {
                    manager.removeGroup(group.id)
                }
            }
        }
    }
}

struct DocumentListItem: View {
    @ObservedObject var document: Document
    var isRenaming = false
    var onCommit: (String) -> Void = { _ in }
    var onCancel: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                InlineName(text: document.title.isEmpty ? "Untitled" : document.title, font: .ui(.body),
                           isEditing: isRenaming, onCommit: onCommit, onCancel: onCancel)
                if let words = document.activity?.last?.totalWords, words > 0 {
                    Text(words == 1 ? "1 word" : "\(words.formatted()) words")
                        .font(.ui(.meta).monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 4)
            if document.hasUnsnapshottedChanges {
                Circle().fill(Color.secondary).frame(width: 6, height: 6)
                    .help("Changes since the last snapshot")
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Renaming in place

/// A name that becomes a text field in exactly the same box when renaming, so nothing
/// around it moves. Return saves, Esc cancels, clicking away keeps what was typed.
struct InlineName: View {
    let text: String
    let font: Font
    let isEditing: Bool
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Text(text)
                .font(font)
                .lineLimit(1)
                .opacity(isEditing ? 0 : 1)
            if isEditing {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(font)
                    .focused($focused)
                    .onSubmit { onCommit(draft) }
                    .onExitCommand(perform: onCancel)
                    .accessibilityLabel("Name")
                    .onAppear {
                        draft = text
                        focused = true
                    }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused { onCommit(draft) }
                    }
            }
        }
    }
}

// MARK: - Save failures

/// Shown at the top of the sidebar while the library can't be written to disk.
struct SaveFailureBanner: View {
    let reason: String
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Changes aren't being saved").font(.ui(.secondary, weight: .semibold))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
            }
            Text(reason)
                .font(.ui(.meta))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try Again", action: onRetry)
                .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pane)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }
}

/// An AppKit alert, so it appears reliably over the split view.
@MainActor
enum SaveFailureAlert {
    static func show(reason: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Thesis couldn't save your documents"
        alert.informativeText = "\(reason)\n\nYour latest changes are still open here but aren't on disk yet. "
            + "Thesis keeps trying as you write. To be safe, choose File ▸ Back Up All Documents… "
            + "to save a copy somewhere else."
        alert.addButton(withTitle: "Continue Writing")
        alert.runModal()
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    let onNewDocument: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nothing open")
                .font(.prose(Theme.TextSize.display.rawValue))
                .foregroundColor(.primary)
            Text("Start a document, or choose one from the library. Thesis keeps a snapshot of the text as you write, so you can always see how it got here.")
                .font(.prose(Theme.TextSize.subheading.rawValue))
                .foregroundColor(.secondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("New Document", action: onNewDocument)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("Open or Import…") { Exporter.showOpenPanel(into: DocumentManager.shared) }
            }
            .controlSize(.large)
            .padding(.top, 8)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
    }
}
