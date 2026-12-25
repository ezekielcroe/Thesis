// ContentView.swift — Thesis
// Main layout: document sidebar and the editor.

import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var documentManager: DocumentManager
    @AppStorage(PaneLayout.showLibraryKey) private var wantsLibrary = true
    @AppStorage(PaneLayout.showPanelKey) private var wantsHistory = false
    @AppStorage(PaneLayout.showStatisticsKey) private var wantsStatistics = false
    /// The Library's column as shown. The system's toggle, ⌃⌘S and dragging it shut change
    /// it (and so what the writer wants); the window's width changes it without animation.
    @State private var columns: NavigationSplitViewVisibility
    /// What the window has room for (see PaneLayout).
    @State private var room = PaneLayout.Room(both: true, library: true, panel: true)

    /// The panes that fit at this width: the text always shows.
    private var fit: PaneLayout.Visibility {
        PaneLayout.visible(room, wantsLibrary: wantsLibrary,
                           wantsPanel: (wantsHistory || wantsStatistics) && documentManager.selectedDocument != nil)
    }

    init() {
        let wanted = UserDefaults.standard.object(forKey: PaneLayout.showLibraryKey) as? Bool ?? true
        _columns = State(initialValue: wanted ? .all : .detailOnly)
    }

    var body: some View {
        // The Library is the system sidebar and the side pane the system inspector,
        // so both slide the way the Mac's own panes do. Which of them fit is ours to decide
        // (PaneLayout): the window can narrow to the text's width, and the panes give way.
        AnySizeOffered {
            NavigationSplitView(columnVisibility: $columns) {
                DocumentSidebar(manager: documentManager)
                    .navigationSplitViewColumnWidth(min: PaneLayout.libraryWidth, ideal: 240, max: 320)
            } detail: {
                if let document = documentManager.selectedDocument {
                    EditorView(document: document, panelFits: fit.panel)
                        // A fresh editor per document object. Without this SwiftUI reuses the
                        // @StateObject engine, which would keep editing the previous document.
                        // (Object identity, not `id`: an import can replace a document in place.)
                        .id(ObjectIdentifier(document))
                } else {
                    EmptyStateView(onNewDocument: { documentManager.createNewDocument() },
                                   onPractice: { documentManager.openPractice() })
                }
            }
        }
        .onGeometryChange(for: PaneLayout.Room.self) { PaneLayout.room(forWidth: $0.size.width) } action: { new in
            // The window making or taking room: the panes follow at once, without a slide.
            withoutAnimation { room = new }
        }
        .onChange(of: fit.library) { _, fits in
            withoutAnimation { columns = fits ? .all : .detailOnly }
        }
        // The writer showing or hiding it.
        .onChange(of: columns) { _, new in
            let shown = new != .detailOnly
            guard shown != fit.library else { return }
            wantsLibrary = shown
            // Asked for in a narrow window: widen the window rather than squeeze the text.
            if shown { DispatchQueue.main.async { PaneLayout.makeRoom() } }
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

/// Gives its content whatever size it is offered and claims no minimum of its own, so
/// the window's minimum is the text's (set on the window), not every pane's added up.
/// Panes that don't fit are hidden instead (see PaneLayout).
private struct AnySizeOffered: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1240, height: 820))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

// MARK: - Sidebar

struct DocumentSidebar: View {
    @ObservedObject var manager: DocumentManager
    @AppStorage("showRecentlyDeleted") private var showingRecentlyDeleted = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                // Shelves and projects are native outline rows: the system draws the
                // disclosure triangle, indents what's inside, and opens and closes them
                // at once with its own animation (← and → work too).
                ForEach(Library.shelves(manager.groups)) { shelf in
                    groupDisclosure(shelf) {
                        ForEach(Library.projects(onShelf: shelf.id, groups: manager.groups)) { project in
                            groupDisclosure(project) { documentRows(in: project.id) }
                        }
                        documentRows(in: shelf.id)
                    }
                }
                ForEach(Library.projects(onShelf: nil, groups: manager.groups)) { project in
                    groupDisclosure(project) { documentRows(in: project.id) }
                }
                documentRows(in: nil)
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
        Section(isExpanded: $showingRecentlyDeleted.animation(Theme.Motion.disclosure(reduceMotion))) {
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
                                                    message: "Its text and its whole history (versions, darlings and notes) will be gone. This can't be undone.",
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

    private func documentRows(in groupID: UUID?) -> some View {
        ForEach(Library.documents(in: groupID, documents: manager.documents, groups: manager.groups)) { doc in
            documentRow(doc)
        }
    }

    private func groupDisclosure<Content: View>(_ group: LibraryGroup,
                                                @ViewBuilder content: @escaping () -> Content) -> some View {
        DisclosureGroup(isExpanded: expansion(of: group), content: content) {
            groupRow(group)
        }
    }

    /// Whether a shelf or project is open. Remembered with the library.
    private func expansion(of group: LibraryGroup) -> Binding<Bool> {
        Binding(
            get: { !(manager.groups.first(where: { $0.id == group.id })?.isCollapsed ?? false) },
            set: { open in
                guard let current = manager.groups.first(where: { $0.id == group.id }),
                      current.isCollapsed == open else { return }
                manager.toggleCollapsed(group.id)
            }
        )
    }

    private func documentRow(_ doc: Document) -> some View {
        DocumentListItem(document: doc,
                         isRenaming: manager.renaming == .sidebar(doc.id),
                         onCommit: { manager.commitRename(.sidebar(doc.id), to: $0) },
                         onCancel: { manager.cancelRename() })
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

    /// Opens or closes a shelf or project with the outline's own animation (double-click).
    private func toggle(_ group: LibraryGroup) {
        withAnimation(Theme.Motion.disclosure(reduceMotion)) { manager.toggleCollapsed(group.id) }
    }

    private func groupRow(_ group: LibraryGroup) -> some View {
        let count = Library.allDocuments(in: group, documents: manager.documents, groups: manager.groups).count
        return HStack(spacing: 8) {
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
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { toggle(group) }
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
            if document.isChanged, let statement = document.changeStatement {
                Circle().fill(Color.secondary).frame(width: 6, height: 6)
                    .help(statement)
                    .accessibilityElement()
                    .accessibilityLabel(statement)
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
    let onPractice: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nothing open")
                .font(.prose(Theme.TextSize.display.rawValue))
                .foregroundColor(.primary)
            Text("Start a document, or choose one from the library. Thesis keeps versions of the text as you write, so you can always see how it got here.")
                .font(.prose(Theme.TextSize.subheading.rawValue))
                .foregroundColor(.secondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("New Document", action: onNewDocument)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("Open or Import…") { Exporter.showOpenPanel(into: DocumentManager.shared) }
                Button(Practice.title, action: onPractice)
            }
            .controlSize(.large)
            .padding(.top, 8)
            Text("Practice is a document that teaches the keys as you edit it.")
                .font(.ui(.body))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
    }
}
