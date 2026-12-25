// DocumentManager.swift — Thesis
// Document persistence and lifecycle management

import Foundation
import Combine
import AppKit

/// What to do when an imported document is already in the library.
enum ImportChoice { case keepBoth, replace, skip }

final class DocumentManager: ObservableObject {
    @Published var documents: [Document] = [] {
        didSet { observeDocuments() }
    }
    @Published var selectedDocument: Document?
    /// Shelves and projects (see Library.swift). Documents point at theirs with `groupID`.
    @Published var groups: [LibraryGroup] = [] {
        didSet { saveRequests.send() }
    }
    /// Deleted documents, newest first. Kept for `deletedRetention`, then removed for good.
    @Published private(set) var recentlyDeleted: [Document] = [] {
        didSet { saveRequests.send() }
    }
    static let deletedRetention: TimeInterval = 30 * 24 * 60 * 60

    /// Non-nil when the save file existed but couldn't be read. Shown to the user.
    @Published var loadErrorMessage: String?

    /// Why the last save failed; nil once a save succeeds. Shown in the sidebar, since the
    /// writer's latest changes exist only in memory until saving works again.
    @Published private(set) var saveErrorMessage: String?

    /// False only if the save file was unreadable AND we failed to back it up.
    /// In that state, saving would replace the user's only copy with whatever is
    /// in memory (usually nothing), so we refuse.
    private var savingAllowed = true

    private let saveURL: URL
    private var cancellables = Set<AnyCancellable>()
    private var documentObservers = Set<AnyCancellable>()
    private let saveRequests = PassthroughSubject<Void, Never>()

    /// One library per app. Shared so the app delegate can hand it files opened from Finder,
    /// which can arrive before any window exists.
    static let shared = DocumentManager(directory: defaultDirectory)

    /// Where the library lives: Application Support/Thesis. When the app is only hosting
    /// unit tests, a throwaway folder instead, so a test run never reads or rewrites the
    /// writer's real documents.
    static var defaultDirectory: URL {
        // For trying things out without touching the real library:
        // launch with `-ThesisLibraryFolder Demo` to use a throwaway library of that name.
        if let folder = UserDefaults.standard.string(forKey: "ThesisLibraryFolder"), !folder.isEmpty {
            return FileManager.default.temporaryDirectory.appendingPathComponent(folder, isDirectory: true)
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("ThesisTestHost-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return appSupport.appendingPathComponent("Thesis", isDirectory: true)
    }

    /// - Parameter directory: the folder holding `documents.json` (created if missing).
    init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        saveURL = directory.appendingPathComponent("documents.json")
        loadDocuments()

        // Any change to any document (content, title, drafts, notes…) schedules a save.
        // Previously only *selection* changes triggered autosave, because Document is a
        // class and mutating it never republishes `selectedDocument`.
        saveRequests
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] in self?.saveDocuments() }
            .store(in: &cancellables)

        $selectedDocument
            .dropFirst()
            .sink { [weak self] _ in self?.saveRequests.send() }
            .store(in: &cancellables)

        // On quit: take the automatic snapshot the setting asks for (so cuts reach
        // Darlings), then flush, so the last second of typing isn't lost to the debounce.
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                guard let self = self else { return }
                if SnapshotSettings.current.trigger != .manual {
                    self.documents.forEach { _ = $0.takeSnapshot() }
                }
                self.saveDocuments()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.saveDocuments() }
            .store(in: &cancellables)
    }

    private func observeDocuments() {
        documentObservers.removeAll()
        for doc in documents {
            doc.objectWillChange
                .sink { [weak self] _ in self?.saveRequests.send() }
                .store(in: &documentObservers)
        }
    }

    /// A new document next to the selected one: in the same shelf or project, if any.
    func createNewDocument() {
        let group = selectedDocument.flatMap { Library.groupID(of: $0, in: groups) }
        createNewDocument(inGroup: group)
    }

    func createNewDocument(inGroup groupID: UUID?) {
        let doc = Document(title: "Untitled")
        doc.groupID = groupID
        if let groupID = groupID {
            documents.append(doc)                       // last in its group
            setCollapsed(false, revealing: groupID)
        } else {
            documents.insert(doc, at: 0)
        }
        selectedDocument = doc
        saveDocuments()
        renaming = .title(doc.id)     // name it straight away, on the page
    }

    /// Help ▸ Practice: a document of lessons, at the top of the library. One in which nothing
    /// has been tried yet is opened again instead of adding another.
    func openPractice() {
        if let unused = documents.first(where: { Practice.isUnused($0) }) {
            selectedDocument = unused
            return
        }
        let doc = Practice.document()
        documents.insert(doc, at: 0)
        selectedDocument = doc
        saveDocuments()
    }

    // MARK: - Shelves and projects

    /// A new shelf or project, named in place in the sidebar.
    func createGroup(_ kind: LibraryGroup.Kind, onShelf shelfID: UUID? = nil) {
        let group = LibraryGroup(name: "New \(kind.displayName)", kind: kind, parentID: shelfID)
        groups.append(group)
        if let shelfID = shelfID { setCollapsed(false, revealing: shelfID) }
        renaming = .group(group.id)
    }

    func renameGroup(_ id: UUID) {
        renaming = .group(id)
    }

    /// Removes the shelf or project but keeps what was in it, moved up one level.
    func removeGroup(_ id: UUID) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        let destination = group.kind == .project ? group.parentID : nil
        for doc in documents where doc.groupID == id { doc.groupID = destination }
        var remaining = groups.filter { $0.id != id }
        for index in remaining.indices where remaining[index].parentID == id {
            remaining[index].parentID = nil
        }
        groups = remaining
    }

    func toggleCollapsed(_ id: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[index].isCollapsed.toggle()
    }

    /// Opens a group (and the shelf it is on) so something just put in it can be seen.
    private func setCollapsed(_ collapsed: Bool, revealing id: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        if groups[index].isCollapsed != collapsed { groups[index].isCollapsed = collapsed }
        if let parent = groups[index].parentID, let parentIndex = groups.firstIndex(where: { $0.id == parent }),
           groups[parentIndex].isCollapsed != collapsed {
            groups[parentIndex].isCollapsed = collapsed
        }
    }

    /// Moves a document into a shelf or project (nil: out to the top level), as its last item.
    func move(_ doc: Document, toGroup groupID: UUID?) {
        guard let index = documents.firstIndex(where: { $0.id == doc.id }) else { return }
        doc.groupID = groupID
        var reordered = documents
        reordered.remove(at: index)
        reordered.append(doc)
        documents = reordered
        if let groupID = groupID { setCollapsed(false, revealing: groupID) }
    }

    /// Puts a project on a shelf (nil: at the top level).
    func moveProject(_ id: UUID, toShelf shelfID: UUID?) {
        guard let index = groups.firstIndex(where: { $0.id == id }), groups[index].kind == .project else { return }
        var project = groups[index]
        project.parentID = shelfID
        var reordered = groups
        reordered.remove(at: index)
        reordered.append(project)
        groups = reordered
        if let shelfID = shelfID { setCollapsed(false, revealing: shelfID) }
    }

    /// Moves a document one place up (-1) or down (+1) among the documents in its group.
    func moveDocument(_ doc: Document, by offset: Int) {
        let siblings = Library.documents(in: Library.groupID(of: doc, in: groups), documents: documents, groups: groups)
        guard let position = siblings.firstIndex(where: { $0.id == doc.id }),
              siblings.indices.contains(position + offset),
              let a = documents.firstIndex(where: { $0.id == doc.id }),
              let b = documents.firstIndex(where: { $0.id == siblings[position + offset].id }) else { return }
        documents.swapAt(a, b)
    }

    /// Moves a shelf or project one place up or down among its siblings.
    func moveGroup(_ id: UUID, by offset: Int) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        let siblings: [LibraryGroup]
        if group.kind == .shelf {
            siblings = Library.shelves(groups)
        } else {
            let shelfIDs = Set(Library.shelves(groups).map(\.id))
            let shelf = group.parentID.flatMap { shelfIDs.contains($0) ? $0 : nil }
            siblings = Library.projects(onShelf: shelf, groups: groups)
        }
        guard let position = siblings.firstIndex(where: { $0.id == id }),
              siblings.indices.contains(position + offset),
              let a = groups.firstIndex(where: { $0.id == id }),
              let b = groups.firstIndex(where: { $0.id == siblings[position + offset].id }) else { return }
        groups.swapAt(a, b)
    }

    // MARK: - Progress

    /// The Progress window for a document: its project's, or its own if it isn't in one.
    func progressScope(for doc: Document) -> ProgressScope {
        if let id = Library.groupID(of: doc, in: groups),
           groups.first(where: { $0.id == id })?.kind == .project {
            return .project(id)
        }
        return .document(doc.id)
    }

    /// The documents a Progress window covers (none if the project or document is gone).
    func documents(in scope: ProgressScope) -> [Document] {
        switch scope {
        case .project(let id):
            return Library.documents(in: id, documents: documents, groups: groups)
        case .document(let id):
            return documents.filter { $0.id == id }
        }
    }

    /// The project's or document's name, or nil if it no longer exists.
    func title(of scope: ProgressScope) -> String? {
        switch scope {
        case .project(let id): return groups.first(where: { $0.id == id })?.name
        case .document(let id): return documents.first(where: { $0.id == id }).map { $0.title.isEmpty ? "Untitled" : $0.title }
        }
    }

    func milestone(for scope: ProgressScope) -> Milestone? {
        switch scope {
        case .project(let id): return groups.first(where: { $0.id == id })?.milestone
        case .document(let id): return documents.first(where: { $0.id == id })?.milestone
        }
    }

    func setMilestone(_ milestone: Milestone?, for scope: ProgressScope) {
        switch scope {
        case .project(let id):
            guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
            groups[index].milestone = milestone
        case .document(let id):
            documents.first(where: { $0.id == id })?.milestone = milestone
        }
    }

    // MARK: - Naming

    /// What is being renamed in place: a document's title on the page, a document in the
    /// sidebar, or a shelf or project. The name is edited in the same spot it is shown.
    enum RenameTarget: Equatable {
        case title(UUID)
        case sidebar(UUID)
        case group(UUID)
    }

    @Published var renaming: RenameTarget?

    /// Between the menu bar and the open document.
    let menu = EditorMenu()

    /// Rename a document where its title is on the page (⇧⌘R, :rename, clicking the title).
    func requestName(for doc: Document) {
        renaming = .title(doc.id)
    }

    /// Return in the field: an empty name keeps the current one.
    func commitRename(_ target: RenameTarget, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            switch target {
            case .title(let id), .sidebar(let id):
                documents.first(where: { $0.id == id })?.title = trimmed
            case .group(let id):
                if let index = groups.firstIndex(where: { $0.id == id }) { groups[index].name = trimmed }
            }
        }
        if renaming == target { renaming = nil }
    }

    /// Esc in the field.
    func cancelRename() {
        renaming = nil
    }

    // MARK: - Import

    /// Adds documents read from an archive. If one is already here (same identity),
    /// `resolve` decides: keep both (the import gets its own identity), replace, or skip.
    @MainActor
    func importDocuments(_ imported: [Document], groups importedGroups: [LibraryGroup] = [],
                         resolve: @MainActor (Document) -> ImportChoice) {
        // Shelves and projects from a library backup, unless they're already here.
        let newGroups = importedGroups.filter { group in !groups.contains(where: { $0.id == group.id }) }
        if !newGroups.isEmpty { groups += newGroups }
        var lastAdded: Document?
        for doc in imported {
            // A copy of something in Recently Deleted comes in as a document of its own,
            // so restoring the deleted one later can't produce two with the same identity.
            if recentlyDeleted.contains(where: { $0.id == doc.id }) { doc.assignNewIdentity() }
            doc.deletedAt = nil
            if let index = documents.firstIndex(where: { $0.id == doc.id }) {
                switch resolve(doc) {
                case .keepBoth:
                    doc.assignNewIdentity()
                    doc.title += " (archived)"
                    documents.insert(doc, at: 0)
                case .replace:
                    if selectedDocument?.id == doc.id { selectedDocument = nil }
                    documents[index] = doc
                case .skip:
                    continue
                }
            } else {
                documents.insert(doc, at: 0)
            }
            lastAdded = doc
        }
        if let doc = lastAdded { selectedDocument = doc }
        saveDocuments()
    }

    // MARK: - Deleting

    /// Moves a document, with its whole history, to Recently Deleted.
    func deleteDocument(_ doc: Document) {
        guard let index = documents.firstIndex(where: { $0.id == doc.id }) else { return }
        if selectedDocument?.id == doc.id { selectedDocument = documentToSelect(afterRemoving: doc) }
        documents.remove(at: index)
        doc.deletedAt = Date()
        recentlyDeleted.insert(doc, at: 0)
        saveDocuments()
    }

    /// Puts a deleted document back where it was (or at the top level if its shelf or
    /// project has gone since) and opens it.
    func restoreDocument(_ doc: Document) {
        guard let index = recentlyDeleted.firstIndex(where: { $0.id == doc.id }) else { return }
        recentlyDeleted.remove(at: index)
        doc.deletedAt = nil
        if Library.groupID(of: doc, in: groups) == nil {
            doc.groupID = nil
            documents.insert(doc, at: 0)
        } else {
            documents.append(doc)
        }
        selectedDocument = doc
        saveDocuments()
    }

    func deletePermanently(_ doc: Document) {
        recentlyDeleted.removeAll { $0.id == doc.id }
        saveDocuments()
    }

    func emptyRecentlyDeleted() {
        recentlyDeleted = []
        saveDocuments()
    }

    /// The document next to `doc` in the sidebar, so deleting doesn't jump to the top.
    private func documentToSelect(afterRemoving doc: Document) -> Document? {
        let visible = Library.rows(documents: documents, groups: groups).compactMap { row -> Document? in
            if case .document(let d, _) = row { return d }
            return nil
        }
        guard let position = visible.firstIndex(where: { $0.id == doc.id }) else {
            return documents.first { $0.id != doc.id }
        }
        if position + 1 < visible.count { return visible[position + 1] }
        if position > 0 { return visible[position - 1] }
        return documents.first { $0.id != doc.id }
    }

    func saveDocuments() {
        guard savingAllowed else {
            print("Save skipped: the existing save file could not be read or backed up.")
            return
        }
        do {
            // Same format as a .thesis backup of the whole library: documents plus groups.
            let data = try DocumentExport.archiveData(documents, groups: groups, recentlyDeleted: recentlyDeleted)
            try data.write(to: saveURL, options: .atomic)
            if saveErrorMessage != nil { saveErrorMessage = nil }
        } catch {
            print("Save error: \(error)")
            let message = error.localizedDescription
            if saveErrorMessage != message { saveErrorMessage = message }
        }
    }

    private func loadDocuments() {
        guard FileManager.default.fileExists(atPath: saveURL.path) else { return }
        do {
            let data = try Data(contentsOf: saveURL)
            let library = try DocumentExport.library(fromArchive: data)
            documents = library.documents
            groups = library.groups
            // Anything deleted more than 30 days ago is gone for good.
            let cutoff = Date().addingTimeInterval(-Self.deletedRetention)
            recentlyDeleted = library.recentlyDeleted.filter { ($0.deletedAt ?? Date()) > cutoff }
            selectedDocument = documents.first
        } catch {
            // Never let a failed load turn into an overwrite. Keep a copy of the file
            // the user can recover from, and only allow saving once that copy exists.
            let backupURL = preserveUnreadableFile()
            savingAllowed = (backupURL != nil)
            if let backupURL {
                loadErrorMessage = "Your documents couldn't be opened (\(error.localizedDescription)). "
                    + "The original file was kept safe at:\n\(backupURL.path)"
            } else {
                loadErrorMessage = "Your documents couldn't be opened (\(error.localizedDescription)), "
                    + "and a backup couldn't be made. Saving is disabled so the file at "
                    + "\(saveURL.path) is not overwritten."
            }
            print("Load error: \(error)")
        }
    }

    private func preserveUnreadableFile() -> URL? {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupURL = saveURL.deletingLastPathComponent()
            .appendingPathComponent("documents-unreadable-\(stamp).json")
        do {
            try FileManager.default.copyItem(at: saveURL, to: backupURL)
            return backupURL
        } catch {
            print("Backup error: \(error)")
            return nil
        }
    }
}
