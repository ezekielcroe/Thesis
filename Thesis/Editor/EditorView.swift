// EditorView.swift — Thesis
// One document: title, the modal editor, the status bar, and the Evolution panel.

import SwiftUI
import Combine

struct EditorView: View {
    @ObservedObject var document: Document
    @EnvironmentObject private var documentManager: DocumentManager
    @Environment(\.openWindow) private var openWindow
    @StateObject private var engine: EditorEngine
    @AppStorage(PaneLayout.showPanelKey) private var showingPanel = false
    @AppStorage(MarkdownSettings.styleEditorKey) private var markdownStyling = true
    @State private var panelTab: PanelTab = .history
    @State private var showingPreview = false
    /// False when the window is too narrow for the Evolution panel (see PaneLayout).
    let panelFits: Bool

    init(document: Document, panelFits: Bool = true) {
        self.document = document
        self.panelFits = panelFits
        _engine = StateObject(wrappedValue: EditorEngine(document: document))
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                pageTitle
                ZStack(alignment: .topTrailing) {
                    // The editor stays alive under the preview, so undo history,
                    // the cursor and the mode survive switching back and forth.
                    EditorTextView(document: document, engine: engine, markdownStyling: markdownStyling)
                    if let op = engine.pendingOperator, !showingPreview {
                        OperatorHelp(op: op).padding(16)
                    }
                    if showingPreview {
                        MarkdownPreview(title: document.title, markdown: document.content,
                                        onClose: { togglePreview() })
                    }
                }
                StatusBar(
                    isPreviewing: showingPreview,
                    mode: engine.mode,
                    pending: engine.pending,
                    message: engine.message,
                    stats: engine.stats,
                    snapshotInfo: snapshotInfo,
                    hasUnsnapshottedChanges: document.hasUnsnapshottedChanges,
                    openNotes: document.notes.filter { !$0.resolved }.count,
                    searchMatchCount: engine.searchMatchCount,
                    onShowStatistics: { engine.openStatistics() },
                    onShowNotes: {
                        panelTab = .notes
                        showingPanel = true
                        DispatchQueue.main.async { PaneLayout.makeRoom() }
                    }
                )
            }
            .background(Color.paper)
            .frame(minWidth: 480)

            if showingPanel && panelFits {
                HistoryPanel(
                    document: document,
                    tab: $panelTab,
                    onJump: { engine.jump(to: $0) },
                    onRestore: { engine.restore($0) },
                    onReview: { engine.openReview() },
                    onPutInRegister: { engine.putInRegister($0) },
                    onExportLog: { format in Exporter.exportEvolutionLog(document, as: format) },
                    onClose: { showingPanel = false }
                )
                .frame(minWidth: PaneLayout.panelWidth, idealWidth: 340, maxWidth: 440)
            }
        }
        .navigationTitle(document.title.isEmpty ? "Untitled" : document.title)
        .toolbar { toolbarItems }
        .sheet(item: $engine.activeSheet) { sheet in
            switch sheet {
            case .review:
                ReviewSheet(document: document) { name, note in
                    engine.saveSnapshot(name: name, note: note)
                }
            case .note(let range, let anchor):
                NoteSheet(anchorText: anchor) { text, category in
                    document.addNote(text, category: category, range: range)
                }
            case .help:
                HelpSheet()
            case .statistics(let context):
                StatisticsSheet(
                    title: document.title,
                    context: context,
                    onJump: { range in DispatchQueue.main.async { engine.jump(to: range) } },
                    onFindWord: { word in DispatchQueue.main.async { engine.findWord(word) } }
                )
            }
        }
        // @Published notifies *before* storing the new value, so each request is cleared
        // on the next turn; clearing it inside the handler would be overwritten.
        .onReceive(engine.$panelRequest.compactMap { $0 }) { tab in
            panelTab = tab
            showingPanel = true
            DispatchQueue.main.async {
                engine.panelRequest = nil
                PaneLayout.makeRoom()
            }
        }
        .onReceive(engine.$renameRequested.filter { $0 }) { _ in
            DispatchQueue.main.async {
                engine.renameRequested = false
                documentManager.requestName(for: document)
            }
        }
        .onReceive(engine.$progressRequested.filter { $0 }) { _ in
            DispatchQueue.main.async {
                engine.progressRequested = false
                openProgress()
            }
        }
        .onReceive(engine.$previewRequested.filter { $0 }) { _ in
            DispatchQueue.main.async {
                engine.previewRequested = false
                togglePreview()
            }
        }
        .onReceive(engine.$exportRequest.compactMap { $0 }) { request in
            // Also lets the key event finish before the modal save panel takes over.
            DispatchQueue.main.async {
                engine.exportRequest = nil
                switch request {
                case .document(let format): Exporter.export(document, as: format)
                case .log(let format): Exporter.exportEvolutionLog(document, as: format)
                }
            }
        }
        .onDisappear { engine.flushSnapshots() }
    }

    /// The title as a running head, lined up with the text column, quiet enough not to
    /// compete with the document's own headings. Click to rename.
    private var pageTitle: some View {
        Button {
            documentManager.requestName(for: document)
        } label: {
            Text(document.title.isEmpty ? "Untitled" : document.title)
                .font(.custom("Charter", size: 15).italic())
                .foregroundColor(.graphite)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: Theme.measure - 10, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Rename (⇧⌘R or :rename)")
        .padding(.horizontal, 69)
        .padding(.top, 22)
        .padding(.bottom, 0)
        .frame(maxWidth: .infinity)
        .opacity(showingPreview ? 0 : 1)
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        // Trailing end of the toolbar, where Mac apps keep their actions.
        ToolbarItemGroup(placement: .automatic) {
            Button {
                engine.openStatistics()
            } label: {
                Label("Statistics", systemImage: "chart.bar.xaxis")
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .help("Statistics: sentence lengths, rhythm and repeated words (⇧⌘I or :stats)")

            Button {
                openProgress()
            } label: {
                Label("Progress", systemImage: "chart.line.uptrend.xyaxis")
            }
            .help("Progress: your pace and milestone for this project (:progress)")

            Button {
                togglePreview()
            } label: {
                Label(showingPreview ? "Edit" : "Preview", systemImage: showingPreview ? "pencil.line" : "eye")
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .help(showingPreview ? "Back to the text (Esc or ⇧⌘P)" : "Show the formatted document (⇧⌘P or :preview)")

            Menu {
                ForEach(ExportFormat.allCases) { format in
                    Button(format.menuTitle) { Exporter.export(document, as: format) }
                }
                Divider()
                ForEach(EvolutionLogFormat.allCases) { format in
                    Button(format.menuTitle) { Exporter.exportEvolutionLog(document, as: format) }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export this document or its evolution log")

            Button {
                showingPanel.toggle()
                if showingPanel { DispatchQueue.main.async { PaneLayout.makeRoom() } }
            } label: {
                Label("Evolution", systemImage: "sidebar.right")
            }
            .keyboardShortcut("e", modifiers: [.command])
            .help(showingPanel ? "Hide the Evolution panel (⌘E)" : "Show history, darlings and notes (⌘E)")
        }
    }

    private func openProgress() {
        openWindow(id: ProgressWindow.windowID, value: documentManager.progressScope(for: document))
    }

    private func togglePreview() {
        if showingPreview {
            showingPreview = false
            DispatchQueue.main.async { engine.focusEditor() }
        } else {
            engine.prepareForPreview()
            showingPreview = true
        }
    }

    private var snapshotInfo: String {
        guard let latest = document.latestSnapshot else { return "No snapshots yet" }
        let when = latest.timestamp.formatted(.relative(presentation: .named))
        if let named = document.latestNamedSnapshot, named.id == latest.id {
            return "Saved “\(named.name ?? "")” \(when)"
        }
        return "Snapshot \(when)"
    }
}

// MARK: - Operator help

/// After a verb (d, c, y, m): the objects it can take.
struct OperatorHelp: View {
    let op: Operator
    private static let objects: [(key: String, name: String)] = [
        ("w", "word"), ("c", "clause"), ("s", "sentence"), ("p", "paragraph"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(op.displayName)…")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.ink)
            ForEach(Self.objects, id: \.key) { item in
                HStack(spacing: 10) {
                    Text(item.key)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(.bluePencil)
                        .frame(width: 12)
                    Text(item.name).font(.system(size: 12)).foregroundColor(.graphite)
                }
            }
            Text("Esc to cancel")
                .font(.system(size: 11))
                .foregroundColor(.graphite)
                .padding(.top, 2)
        }
        .padding(12)
        .background(Color.paper)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.rule))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }
}

// MARK: - Mode colours

extension EditorMode {
    /// The margin rule beside the paragraph being worked on: quiet graphite while
    /// writing, blue pencil while editing, the highlighter's edge while selecting.
    var ruleColor: NSColor {
        switch self {
        case .insert: return Theme.graphite.withAlphaComponent(0.4)
        case .normal: return Theme.bluePencil
        case .visual: return Theme.highlighterEdge
        case .command, .search: return Theme.graphite
        }
    }

    var caretColor: NSColor {
        switch self {
        case .insert: return Theme.ink
        case .normal: return Theme.bluePencil
        case .visual: return Theme.highlighterEdge
        case .command, .search: return Theme.graphite
        }
    }

    var color: Color { Color(nsColor: ruleColor) }
}

// MARK: - Status line

struct StatusBar: View {
    var isPreviewing = false
    let mode: EditorMode
    let pending: PendingKey
    let message: String?
    let stats: TextStats
    let snapshotInfo: String
    let hasUnsnapshottedChanges: Bool
    let openNotes: Int
    let searchMatchCount: Int
    var onShowStatistics: (() -> Void)?
    var onShowNotes: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            modeMark
            if let message = message {
                Text(message).foregroundColor(.ink).lineLimit(1)
            } else {
                HStack(spacing: 6) {
                    if hasUnsnapshottedChanges {
                        Circle().fill(Color.bluePencil).frame(width: 5, height: 5)
                            .help("Changes since the last snapshot")
                    }
                    Text(snapshotInfo).foregroundColor(.graphite).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if openNotes > 0 {
                Button { onShowNotes?() } label: {
                    Text(openNotes == 1 ? "1 open note" : "\(openNotes) open notes")
                }
                .buttonStyle(.plain)
                .foregroundColor(.bluePencil)
                .help("Show notes")
            }
            Button { onShowStatistics?() } label: {
                Text("\(stats.words.formatted()) words")
            }
            .buttonStyle(.plain)
            .foregroundColor(.graphite)
            .help("\(stats.paragraphs) paragraphs, \(stats.sentences) sentences. Click for statistics (⇧⌘I).")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.paper)
        .overlay(alignment: .top) { Rectangle().fill(Color.rule).frame(height: 1) }
    }

    /// A short rule in the mode's colour (the same mark as in the margin), then its name.
    private var modeMark: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(isPreviewing ? Color.graphite : mode.color)
                .frame(width: 3, height: 13)
            switch mode {
            case .command(let text) where !isPreviewing:
                Text(":" + text)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.ink)
            case .search(let query) where !isPreviewing:
                Text("/" + query)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.ink)
                if !query.isEmpty {
                    Text(searchMatchCount == 1 ? "1 match" : "\(searchMatchCount) matches")
                        .foregroundColor(.graphite)
                }
            default:
                Text(modeName)
                    .fontWeight(.medium)
                    .foregroundColor(.ink)
            }
        }
    }

    private var modeName: String {
        if isPreviewing { return "Preview" }
        switch pending {
        case .op(let op): return "\(op.displayName)…"
        case .g: return "g…"
        case .none:
            switch mode {
            case .normal: return "Normal"
            case .insert: return "Insert"
            case .visual: return "Visual"
            case .command: return "Command"
            case .search: return "Search"
            }
        }
    }
}
