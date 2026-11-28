// EditorView.swift — Thesis
// One document: its title, the page (Text, Preview or Trace), the status line, and the
// Evolution panel.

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
    @State private var pageView: PageView = .text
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
                PageTitle(document: document,
                          isEditing: documentManager.renaming == .title(document.id),
                          onBegin: { documentManager.requestName(for: document) },
                          onCommit: { name in
                              documentManager.commitRename(.title(document.id), to: name)
                              engine.focusEditor()
                          },
                          onCancel: {
                              documentManager.cancelRename()
                              engine.focusEditor()
                          })
                    .opacity(pageView == .text ? 1 : 0)
                ZStack(alignment: .topTrailing) {
                    // The editor stays alive under Preview and Trace, so undo history,
                    // the cursor and the mode survive switching back and forth.
                    EditorTextView(document: document, engine: engine, markdownStyling: markdownStyling)
                    if let op = engine.pendingOperator, pageView == .text {
                        OperatorHelp(op: op).padding(16)
                    }
                    switch pageView {
                    case .text:
                        EmptyView()
                    case .preview:
                        MarkdownPreview(title: document.title, markdown: document.content,
                                        onClose: { show(.text) })
                    case .trace:
                        TraceView(document: document, onClose: { show(.text) },
                                  onSaveSnapshot: { show(.text); engine.openReview() })
                    }
                }
                StatusBar(
                    pageView: pageView,
                    mode: engine.mode,
                    pending: engine.pending,
                    message: engine.message,
                    stats: engine.stats,
                    snapshotInfo: snapshotInfo,
                    hasUnsnapshottedChanges: document.hasUnsnapshottedChanges,
                    openNotes: document.notes.filter { !$0.resolved }.count,
                    searchMatchCount: engine.searchMatchCount,
                    onShowStatistics: { engine.openStatistics() },
                    onShowNotes: { showPanel(.notes) }
                )
            }
            .background(Color.page)
            .frame(minWidth: PaneLayout.editorWidth)

            if showingPanel && panelFits {
                HistoryPanel(
                    document: document,
                    tab: $panelTab,
                    onJump: { engine.jump(to: $0) },
                    onRestore: { engine.restore($0) },
                    onReview: { engine.openReview() },
                    onPutInRegister: { engine.putInRegister($0) },
                    onExportLog: { format in Exporter.exportEvolutionLog(document, as: format) },
                    onAddNote: { engine.noteCurrentParagraph() },
                    onShowKeys: { engine.showHelp() },
                    onClose: { showingPanel = false }
                )
                .frame(minWidth: PaneLayout.panelWidth, idealWidth: 300, maxWidth: 440)
            }
        }
        .navigationTitle(document.title.isEmpty ? "Untitled" : document.title)
        .toolbar { toolbarItems }
        // ⇧⌘P steps Text → Preview → Trace (a toolbar control can't carry its own shortcut).
        .background(
            Button("Next Page View") { show(pageView.next) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .opacity(0)
                .accessibilityHidden(true)
        )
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
            showPanel(tab)
            DispatchQueue.main.async { engine.panelRequest = nil }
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
        .onReceive(engine.$pageViewRequest.compactMap { $0 }) { requested in
            DispatchQueue.main.async {
                engine.pageViewRequest = nil
                show(requested == pageView ? .text : requested)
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

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        // Trailing end of the toolbar, where Mac apps keep their actions.
        ToolbarItemGroup(placement: .automatic) {
            Picker("Page", selection: Binding(get: { pageView }, set: { show($0) })) {
                ForEach(PageView.allCases) { view in
                    Label(view.title, systemImage: view.icon).tag(view)
                }
            }
            .pickerStyle(.segmented)
            .help("Show the Text, the formatted Preview, or Trace: what changed since the last named snapshot (⇧⌘P steps through them)")

            Button {
                engine.openStatistics()
            } label: {
                Label("Show Statistics", systemImage: "chart.bar.xaxis")
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .help("Show statistics: sentence lengths, rhythm and repeated words (⇧⌘I or :stats)")

            Button {
                openProgress()
            } label: {
                Label("Show Progress", systemImage: "chart.line.uptrend.xyaxis")
            }
            .help("Show progress: your pace and milestone for this project (:progress)")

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
                Label(showingPanel ? "Hide Evolution" : "Show Evolution", systemImage: "sidebar.right")
            }
            .keyboardShortcut("e", modifiers: [.command])
            .help(showingPanel ? "Hide the Evolution panel (⌘E)" : "Show history, darlings and notes (⌘E)")
        }
    }

    private func openProgress() {
        openWindow(id: ProgressWindow.windowID, value: documentManager.progressScope(for: document))
    }

    private func showPanel(_ tab: PanelTab) {
        panelTab = tab
        showingPanel = true
        DispatchQueue.main.async { PaneLayout.makeRoom() }
    }

    /// Switches the page. Leaving the text drops selections and pending keys; coming back
    /// gives the keyboard back to it.
    private func show(_ view: PageView) {
        guard view != pageView else { return }
        if pageView == .text { engine.prepareForPreview() }
        pageView = view
        if view == .text { DispatchQueue.main.async { engine.focusEditor() } }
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

// MARK: - The title

/// The title as a running head, lined up with the text column, quiet enough not to
/// compete with the document's own headings. Click it (or ⇧⌘R, :rename) to rename it in
/// place: the field takes exactly the text's box, so nothing moves. Return saves, Esc
/// cancels.
struct PageTitle: View {
    @ObservedObject var document: Document
    let isEditing: Bool
    let onBegin: () -> Void
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    private var font: Font { .custom("Charter", size: Theme.TextSize.subheading.rawValue).italic() }

    var body: some View {
        ZStack(alignment: .leading) {
            Button(action: onBegin) {
                Text(document.title.isEmpty ? "Untitled" : document.title)
                    .font(font)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Rename (⇧⌘R or :rename)")
            .opacity(isEditing ? 0 : 1)

            if isEditing {
                TextField("Untitled", text: $draft)
                    .textFieldStyle(.plain)
                    .font(font)
                    .focused($focused)
                    .onSubmit { onCommit(draft) }
                    .onExitCommand(perform: onCancel)
                    .accessibilityLabel("Title")
                    .onAppear {
                        draft = document.title == "Untitled" ? "" : document.title
                        focused = true
                    }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused { onCommit(draft) }   // clicking away keeps what was typed
                    }
            }
        }
        .frame(maxWidth: Theme.measure - 10, alignment: .leading)
        // Lined up with the text: the editor's gutter plus its 5 pt line padding (an optical
        // offset, not a spacing step).
        .padding(.horizontal, Theme.gutter + 5)
        .padding(.top, 24)
        .frame(maxWidth: .infinity)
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
        VStack(alignment: .leading, spacing: 4) {
            Text("\(op.displayName)…")
                .font(.ui(.secondary, weight: .semibold))
            ForEach(Self.objects, id: \.key) { item in
                HStack(spacing: 8) {
                    Text(item.key)
                        .font(.system(size: Theme.TextSize.body.rawValue, weight: .semibold, design: .monospaced))
                        .frame(width: 12)
                    Text(item.name).font(.ui(.secondary)).foregroundColor(.secondary)
                }
            }
            Text("Esc to cancel")
                .font(.ui(.meta))
                .foregroundColor(.secondary)
                .padding(.top, 4)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.hairline))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }
}

// MARK: - Status line

struct StatusBar: View {
    var pageView: PageView = .text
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
        HStack(spacing: 16) {
            modeLabel
            if let message = message {
                Text(message).lineLimit(1)
            } else {
                Text(snapshotInfo + (hasUnsnapshottedChanges ? ", edited since" : ""))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if openNotes > 0 {
                Button(openNotes == 1 ? "1 Open Note" : "\(openNotes) Open Notes") { onShowNotes?() }
                    .buttonStyle(.link)
                    .help("Show notes")
            }
            Button { onShowStatistics?() } label: {
                Text("\(stats.words.formatted()) words")
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .help("\(stats.paragraphs) paragraphs, \(stats.sentences) sentences. Click for statistics (⇧⌘I).")
        }
        .font(.ui(.secondary))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.page)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    /// The mode's name, after a small copy of the caret's shape: a block in Normal and
    /// Visual mode, a bar while writing.
    private var modeLabel: some View {
        HStack(spacing: 8) {
            if pageView == .text {
                RoundedRectangle(cornerRadius: 1)
                    .fill(mode == .insert ? Color.accentColor : Color.accentColor.opacity(0.45))
                    .frame(width: mode == .insert ? 2 : 8, height: 12)
                    .accessibilityHidden(true)
            }
            switch mode {
            case .command(let text) where pageView == .text:
                Text(":" + text).font(.system(size: Theme.TextSize.secondary.rawValue, design: .monospaced))
            case .search(let query) where pageView == .text:
                Text("/" + query).font(.system(size: Theme.TextSize.secondary.rawValue, design: .monospaced))
                if !query.isEmpty {
                    Text(searchMatchCount == 1 ? "1 match" : "\(searchMatchCount) matches").foregroundColor(.secondary)
                }
            default:
                Text(modeName).fontWeight(.medium)
            }
        }
    }

    private var modeName: String {
        switch pageView {
        case .preview: return "Preview"
        case .trace: return "Trace"
        case .text: break
        }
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
