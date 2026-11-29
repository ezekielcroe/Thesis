// EditorView.swift — Thesis
// One document: its title, the page (Draft, Trace or Preview), the status line, and the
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
    /// The face, size and margins (Settings), kept current from the defaults so a change
    /// reaches whichever view of the page is showing.
    @State private var pageStyle = Theme.PageStyle.current
    @State private var panelTab: PanelTab = .history
    /// The page the writer asked for: the keyboard and the status line follow it at once.
    @State private var pageView: PageView = .text
    /// The sheets laid over the draft, bottom first (see turnPage).
    @State private var sheets: [PaperState] = []
    @State private var turning: Task<Void, Never>?
    /// How far a sheet has to travel to be off the page.
    @State private var pageWidth: CGFloat = 1000
    /// Where the writer was reading in the view they left; the next view opens there.
    @State private var readingPosition: ReadingPosition?
    /// The text views on the sheets, so the reading position can be taken from them.
    @State private var sheetTextViews = SheetTextViews()
    /// The verb whose help is showing: set only after a pause (see Theme.Motion).
    @State private var operatorHelp: Operator?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// False when the window is too narrow for the Evolution panel (see PaneLayout).
    let panelFits: Bool

    init(document: Document, panelFits: Bool = true) {
        self.document = document
        self.panelFits = panelFits
        _engine = StateObject(wrappedValue: EditorEngine(document: document))
    }

    private var proseStyle: Theme.ProseStyle { pageStyle.prose }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // The draft: its running head, then the text. The editor stays alive under
                // Trace and Preview, so undo history, the cursor and the mode survive
                // switching back and forth.
                VStack(spacing: 0) {
                    PageTitle(document: document,
                              family: proseStyle.family,
                              margin: pageStyle.margin,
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
                    EditorTextView(document: document, engine: engine, markdownStyling: markdownStyling,
                                   proseStyle: proseStyle, margin: pageStyle.margin)
                        .overlay(alignment: .topTrailing) {
                            if let op = operatorHelp, pageView == .text {
                                OperatorHelp(op: op)
                                    .padding(16)
                                    .transition(.opacity.animation(.easeOut(duration: Theme.Motion.fade)))
                            }
                        }
                }
                // Trace and Preview are sheets laid over the whole page, running head and all
                // (see turnPage). Trace sets its text where the draft's is, so only the marks
                // appear; Preview is the printed page, with its own title.
                ForEach(sheets) { sheet in
                    PaperSheet(paper: sheet.view == .trace ? .tracePage : .page,
                               translucent: sheet.view == .trace,
                               inkLoaded: sheet.inkLoaded,
                               inked: sheet.inked) {
                        sheetContent(sheet.view)
                            // A new face or size sets the sheet afresh.
                            .id(proseStyle)
                    }
                    // Off the page to the trailing side until it slides down; under Reduce
                    // Motion it fades in place instead.
                    .offset(x: sheet.down || reduceMotion ? 0 : pageWidth + 24)
                    .opacity(reduceMotion && !sheet.down ? 0 : 1)
                }
            }
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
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
        // Help for a verb waits for a pause, so typing `ds` fluently never flashes it.
        // Finishing or cancelling the verb takes it away at once.
        .task(id: engine.pendingOperator) {
            operatorHelp = nil
            guard let op = engine.pendingOperator else { return }
            try? await Task.sleep(for: Theme.Motion.operatorHelpDelay)
            if !Task.isCancelled { operatorHelp = op }
        }
        .inspector(isPresented: panelPresented) {
            HistoryPanel(
                document: document,
                tab: $panelTab,
                onJump: { engine.jump(to: $0) },
                onRestore: { engine.restore($0) },
                onReview: { engine.openReview() },
                onPutInRegister: { engine.putInRegister($0) },
                onExportLog: { format in Exporter.exportEvolutionLog(document, as: format) },
                onAddNote: { engine.noteCurrentParagraph() },
                onShowKeys: { engine.showHelp() }
            )
            .inspectorColumnWidth(min: PaneLayout.panelWidth, ideal: 300, max: 440)
        }
        .onDisappear { turning?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)) { _ in
            let now = Theme.PageStyle.current
            if now != pageStyle { pageStyle = now }
        }
        .navigationTitle(document.title.isEmpty ? "Untitled" : document.title)
        .toolbar { toolbarItems }
        // ⇧⌘P steps Draft → Trace → Preview (a toolbar control can't carry its own shortcut).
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
            .help("Show the Draft, Trace (what changed since the last named snapshot), or the formatted Preview (⇧⌘P steps through them)")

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
                setPanel(!panelShown)
            } label: {
                Label(panelShown ? "Hide Evolution" : "Show Evolution", systemImage: "sidebar.right")
            }
            .keyboardShortcut("e", modifiers: [.command])
            .help(panelShown ? "Hide the Evolution panel (⌘E)" : "Show history, darlings and notes (⌘E)")
        }
    }

    private func openProgress() {
        openWindow(id: ProgressWindow.windowID, value: documentManager.progressScope(for: document))
    }

    private func showPanel(_ tab: PanelTab) {
        panelTab = tab
        setPanel(true)
    }

    /// Whether the Evolution panel is on screen: wanted, and the window has room for it.
    private var panelShown: Bool { showingPanel && panelFits }

    /// The Evolution panel is the system inspector, so it slides in and out. A window too
    /// narrow for it hides it without forgetting it was wanted.
    private var panelPresented: Binding<Bool> {
        Binding(get: { panelShown }, set: { setPanel($0) })
    }

    /// Shows or hides the Evolution panel. Asking for it in a window too narrow for it
    /// widens the window (see PaneLayout).
    private func setPanel(_ show: Bool) {
        guard show != panelShown else { return }
        if show != showingPanel {
            withAnimation(Theme.Motion.pane(reduceMotion)) { showingPanel = show }
        }
        if show { DispatchQueue.main.async { PaneLayout.makeRoom() } }
    }

    @ViewBuilder private func sheetContent(_ sheet: PageView) -> some View {
        switch sheet {
        case .text:
            EmptyView()
        case .preview:
            MarkdownPreview(title: document.title, markdown: document.content,
                            proseStyle: proseStyle, margin: pageStyle.margin,
                            startAt: readingPosition,
                            onAppear: { sheetTextViews.register($0, as: .preview) },
                            onClose: { show(.text) })
        case .trace:
            TraceView(document: document, precomputed: engine.traceChanges,
                      proseStyle: proseStyle, margin: pageStyle.margin,
                      markdownStyling: markdownStyling,
                      startAt: readingPosition,
                      onAppear: { sheetTextViews.register($0, as: .trace) },
                      onClose: { show(.text) },
                      onSaveSnapshot: { show(.text); engine.openReview() })
        }
    }

    /// Switches the page. Leaving the text drops selections and pending keys; coming back
    /// gives the keyboard back to it. The paper follows on its own (turnPage).
    private func show(_ view: PageView) {
        guard view != pageView else { return }
        // Where the writer is reading now; the view they are going to opens there.
        let position = pageView == .text
            ? (engine.buffer as? NSTextView)?.readingPosition()
            : sheetTextViews.readingPosition(in: pageView)
        if let position { readingPosition = position }
        // The draft is under the sheets the whole time: put it there straight away, ready
        // for when the sheet lifts off.
        if view == .text, let position { (engine.buffer as? NSTextView)?.scroll(to: position) }
        if pageView == .text {
            engine.prepareForPreview()
            // Keys wait for the sheet rather than reaching the text it is covering.
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
        pageView = view
        turning?.cancel()
        turning = Task { await turnPage(to: view) }
        if view == .text { DispatchQueue.main.async { engine.focusEditor() } }
    }

    /// Paper, then print (Theme.Motion). Every step is an explicit opacity or position, so
    /// each one animates, the text views on the sheets included:
    /// 1. the ink on the top sheet fades;
    /// 2. back to the draft, the sheet slides off; otherwise a blank sheet slides over;
    /// 3. the new sheet's text is set while the sheet is blank and still, then inks in.
    /// Under Reduce Motion each sheet fades in or out whole. A newer switch takes over from
    /// wherever the paper is.
    private func turnPage(to view: PageView) async {
        let motion = Theme.Motion.self
        let reduce = reduceMotion

        if !reduce, let top = sheets.last, top.inked {
            withAnimation(.easeIn(duration: motion.inkOut)) { update(top.view) { $0.inked = false } }
            guard await pause(motion.inkOut) else { return }
        }

        if view == .text {
            let duration = reduce ? motion.fade : motion.slideOut
            withAnimation(reduce ? .easeIn(duration: duration) : .easeInOut(duration: duration)) {
                for index in sheets.indices { sheets[index].down = false }
            }
            guard await pause(duration) else { return }
            withoutAnimation { sheets.removeAll { !$0.down } }
            return
        }

        if sheets.last?.view != view || sheets.last?.down == false {
            withoutAnimation {
                sheets.removeAll { $0.view == view }
                sheets.append(PaperState(view: view, inkLoaded: reduce, inked: reduce))
            }
            guard await pause(motion.frame) else { return }   // laid out off the page first
            let duration = reduce ? motion.fade : motion.slideIn
            withAnimation(.easeOut(duration: duration)) { update(view) { $0.down = true } }
            guard await pause(reduce ? duration : duration + motion.settle) else { return }
            withoutAnimation { sheets.removeAll { $0.view != view } }   // covered now
        }
        guard !reduce else { return }

        withoutAnimation { update(view) { $0.inkLoaded = true } }   // set, still invisible
        guard await pause(motion.frame) else { return }
        withAnimation(.easeOut(duration: motion.inkIn)) { update(view) { $0.inked = true } }
    }

    private func update(_ view: PageView, _ change: (inout PaperState) -> Void) {
        if let index = sheets.firstIndex(where: { $0.view == view }) { change(&sheets[index]) }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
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

// MARK: - Paper

/// Where one sheet is in its journey onto the draft and off again.
private struct PaperState: Identifiable {
    let view: PageView
    /// On the page (false: off to the trailing side, or faded under Reduce Motion).
    var down = false
    /// Its text is set (still invisible until inked).
    var inkLoaded = false
    var inked = false

    var id: PageView { view }
}

/// A sheet laid over the draft: blank paper first, then its text inked in. Only the paper
/// casts a shadow, so the shadow shows on the sheet's edge while it slides and is clipped
/// away once the sheet is down.
private struct PaperSheet<Content: View>: View {
    let paper: Color
    /// Tracing paper: the draft under it shows through until its own text inks in.
    let translucent: Bool
    let inkLoaded: Bool
    let inked: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            paper
                .opacity(translucent ? Theme.Motion.tracingPaperOpacity : 1)
                .shadow(color: .black.opacity(0.14), radius: 10, x: -3, y: 0)
            if inkLoaded {
                content().opacity(inked ? 1 : 0)
            }
        }
    }
}

// MARK: - The title

/// The title as a running head, lined up with the text column, quiet enough not to
/// compete with the document's own headings. Click it (or ⇧⌘R, :rename) to rename it in
/// place: the field takes exactly the text's box, so nothing moves. Return saves, Esc
/// cancels.
struct PageTitle: View {
    @ObservedObject var document: Document
    let family: Theme.ProseStyle.Family
    /// The page's margin share (Settings ▸ Margins), so the title lines up with the text.
    let margin: Double
    let isEditing: Bool
    let onBegin: () -> Void
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    /// Follows the prose face (Settings ▸ Font).
    private var font: Font { family.swiftUIFont(size: Theme.TextSize.subheading.rawValue).italic() }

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
        .runningHead(margin: margin)
    }
}

/// The running head's place on the page: lined up with the text (the page's margin plus
/// the text's 5 pt line padding, an optical offset rather than a spacing step), 24 pt from
/// the top. Draft and Trace both use it, so their heads sit in exactly the same place.
private struct RunningHeadFrame: ViewModifier {
    let margin: Double
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Margins.side(forWidth: width, share: margin) + 5)
            .padding(.top, 24)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    func runningHead(margin: Double) -> some View { modifier(RunningHeadFrame(margin: margin)) }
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
