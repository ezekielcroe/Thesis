// EditorView.swift — Thesis
// One document: its title, the page (Draft, Changes or Preview), the status line, and the side
// pane (History or Statistics).

import SwiftUI
import Combine

struct EditorView: View {
    @ObservedObject var document: Document
    @EnvironmentObject private var documentManager: DocumentManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @StateObject private var engine: EditorEngine
    @AppStorage(PaneLayout.showPanelKey) private var wantsHistory = false
    /// Statistics takes History's place while it is open.
    @AppStorage(PaneLayout.showStatisticsKey) private var wantsStatistics = false
    @AppStorage(MarkdownSettings.styleEditorKey) private var markdownStyling = true
    /// The face, size and margins (Settings), kept current from the defaults so a change
    /// reaches whichever view of the page is showing.
    @State private var pageStyle = Theme.PageStyle.current
    @State private var historyFilter: HistoryFilter = .everything
    /// The page the writer asked for: the keyboard and the status line follow it at once.
    @State private var pageView: PageView = .text
    /// The snapshot the writer chose to compare the text with; nil for the last named one.
    @State private var chosenSnapshot: Snapshot.ID?
    /// How far the Changes page has faded in over the draft; nil when it isn't there.
    @State private var changesOpacity: Double?
    /// The preview's sheet, over whatever else is on the page (see turnPage).
    @State private var sheet: PaperState?
    @State private var turning: Task<Void, Never>?
    /// How far a sheet has to travel to be off the page.
    @State private var pageWidth: CGFloat = 1000
    /// Where the writer was reading in the view they left; the next view opens there.
    @State private var readingPosition: ReadingPosition?
    /// The text views on the sheets, so the reading position can be taken from them.
    @State private var sheetTextViews = SheetTextViews()
    /// The hints for a waiting verb: set only after a pause (see Theme.Motion).
    @State private var verbHint: VerbHint?
    /// The list of commands, likewise.
    @State private var hasWaitedForCommand = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// False when the window is too narrow for the side pane (see PaneLayout).
    let panelFits: Bool
    /// The same, readable at any time: a closure made before the window narrowed has the old
    /// `panelFits`.
    @State private var hasRoom = true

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
                // Changes and Preview, so undo history, the cursor and the mode survive
                // switching back and forth.
                VStack(spacing: 0) {
                    PageTitle(document: document,
                              family: proseStyle.family,
                              margin: pageStyle.margin,
                              isEditing: documentManager.renaming == .title(document.id),
                              onBegin: { documentManager.requestName(for: document) },
                              onCommit: { name in
                                  documentManager.commitRename(.title(document.id), to: name)
                                  // Clicking a margin entry or pressing ⌘S also ends the
                                  // renaming, and takes the keyboard.
                                  if engine.margin.edit == nil, [nil, .elsewhere].contains(engine.saveStrip) {
                                      engine.focusEditor()
                                  }
                              },
                              onCancel: {
                                  documentManager.cancelRename()
                                  engine.focusEditor()
                              })
                    EditorTextView(document: document, engine: engine, markdownStyling: markdownStyling,
                                   proseStyle: proseStyle, margin: pageStyle.margin)
                }
                // Changes sets its text where the draft's is, so only the marks appear.
                if let changesOpacity {
                    ChangesView(document: document, base: comparedSnapshot,
                                precomputed: comparedSnapshot?.id == document.latestNamedSnapshot?.id
                                    ? engine.knownChanges : nil,
                                proseStyle: proseStyle, margin: pageStyle.margin,
                                markdownStyling: markdownStyling,
                                startAt: readingPosition,
                                onAppear: { sheetTextViews.register($0, as: .changes) },
                                onArrive: { hasArrived(.changes) },
                                onClose: { show(.text) },
                                onSaveSnapshot: { onDraft { engine.openSaveStrip() } })
                        // A new face or size sets the page afresh.
                        .id(proseStyle)
                        .opacity(changesOpacity)
                        .allowsHitTesting(pageView == .changes)
                }
                // Preview is the printed page, with its own title: a sheet laid over the whole
                // page, running head and all (see turnPage).
                if let sheet {
                    PaperSheet(inkLoaded: sheet.inkLoaded, inked: sheet.inked) {
                        MarkdownPreview(title: document.title, markdown: document.content,
                                        proseStyle: proseStyle, margin: pageStyle.margin,
                                        startAt: readingPosition,
                                        onAppear: { sheetTextViews.register($0, as: .preview) },
                                        onArrive: { hasArrived(.preview) },
                                        onClose: { show(.text) })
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
            if let keyboard = engine.saveStrip {
                SaveStrip(
                    document: document,
                    wantsKeyboard: keyboard == .wanted,
                    isWide: pageWidth >= SaveStrip.wideWidth,
                    window: { (engine.buffer as? NSView)?.window },
                    onKeyboard: { isInStrip in
                        engine.saveStripKeyboard(isInStrip: isInStrip)
                        if isInStrip { (engine.buffer as? ModalTextView)?.releaseHeldKeys() }
                    },
                    onSave: { name in
                        focusPage()
                        engine.saveSnapshot(name: name)
                    },
                    onClose: {
                        focusPage()
                        engine.closeSaveStrip()
                    }
                )
            }
            if isTypingCommand, hasWaitedForCommand, !engine.suggestions.list.isEmpty {
                CommandList(suggestions: engine.suggestions.list, chosen: engine.chosenSuggestion,
                            onChoose: { engine.choose($0) })
            }
            StatusBar(
                pageView: pageView,
                mode: engine.mode,
                pending: engine.pending,
                hint: verbHint,
                message: engine.message,
                stats: engine.stats,
                changes: ChangeStatus(of: document, since: pageView == .changes ? comparedSnapshot : nil),
                marginEdit: engine.margin.edit,
                isChangeOpen: engine.margin.opened != nil,
                saving: engine.saveStrip == .inStrip
                    ? SaveStatus(statement: document.changeStatement, changes: engine.explainedChanges,
                                 onReview: { onDraft { engine.reviewChanges() } })
                    : nil,
                openNotes: document.notes.filter { !$0.resolved }.count,
                searchMatchCount: engine.searchMatchCount,
                hasSuggestions: !engine.suggestions.list.isEmpty,
                onShowStatistics: { toggleStatistics() },
                onShowNotes: { showHistory(.notes) }
            )
        }
        .background(Color.page)
        .frame(minWidth: PaneLayout.editorWidth)
        // Hints for a verb wait for a pause, so typing `ds` fluently never flashes them.
        // Finishing or cancelling the verb takes them away at once.
        .task(id: engine.pendingOperator) {
            verbHint = nil
            guard engine.pendingOperator != nil else { return }
            try? await Task.sleep(for: Theme.Motion.hintDelay)
            if !Task.isCancelled { verbHint = engine.verbHint }
        }
        .task(id: isTypingCommand) {
            hasWaitedForCommand = false
            guard isTypingCommand else { return }
            try? await Task.sleep(for: Theme.Motion.hintDelay)
            if !Task.isCancelled { hasWaitedForCommand = true }
        }
        .inspector(isPresented: Binding(get: { shownPane != nil }, set: { if !$0 { paneClosed() } })) {
            Group {
                if wantsStatistics {
                    StatisticsPane(document: document, focus: engine.statistics,
                                   isOverHistory: wantsHistory, actions: statisticsActions)
                } else {
                    HistoryPanel(
                        document: document,
                        filter: $historyFilter,
                        compared: pageView == .changes ? comparedSnapshot?.id : nil,
                        actions: historyActions
                    )
                }
            }
            .inspectorColumnWidth(min: PaneLayout.panelWidth, ideal: 300, max: 440)
        }
        .onChange(of: panelFits, initial: true) { hasRoom = $1 }
        .onAppear { document.anchorOldReasons() }
        .task { await document.placeOldSavedReasons() }
        .onDisappear { turning?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)) { _ in
            let now = Theme.PageStyle.current
            if now != pageStyle { pageStyle = now }
        }
        .navigationTitle(document.title.isEmpty ? "Untitled" : document.title)
        .toolbar {
            EditorToolbar(document: document,
                          changes: Binding(get: { pageView == .changes }, set: { show($0 ? .changes : .text) }),
                          preview: Binding(get: { pageView == .preview }, set: { show($0 ? .preview : .text) }),
                          history: Binding(get: { shownPane == .history }, set: { _ in toggleHistory() }),
                          statistics: Binding(get: { shownPane == .statistics }, set: { _ in toggleStatistics() }),
                          onShowProgress: openProgress)
        }
        // @Published notifies *before* storing the new value, so each request is cleared
        // on the next turn; clearing it inside the handler would be overwritten.
        .onReceive(engine.$panelRequest.compactMap { $0 }) { filter in
            showHistory(filter)
            DispatchQueue.main.async { engine.panelRequest = nil }
        }
        .onReceive(engine.$request.compactMap { $0 }) { command in
            DispatchQueue.main.async {
                engine.request = nil
                bringUp(command)
            }
        }
        .onReceive(documentManager.menu.requests) { command in
            if comeForward() { perform(command) }
        }
        .onChange(of: showing, initial: true) { documentManager.menu.showing = $1 }
        .onReceive(engine.$pageViewRequest.compactMap { $0 }) { requested in
            DispatchQueue.main.async {
                engine.pageViewRequest = nil
                show(requested)
            }
        }
        .onReceive(engine.$compareRequest.compactMap { $0 }) { snapshot in
            DispatchQueue.main.async {
                engine.compareRequest = nil
                compare(with: snapshot)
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
        .onDisappear {
            engine.margin.finish()
            engine.flushSnapshots()
        }
    }

    /// Something done in the draft from elsewhere, such as the panel. The draft comes back
    /// first, and takes the keyboard before the margin or the save strip does.
    private func onDraft(_ action: @escaping () -> Void) {
        guard pageView != .text else { return action() }
        show(.text)
        DispatchQueue.main.async(execute: action)
    }

    /// The keyboard goes back to whatever the page is showing.
    private func focusPage() {
        if pageView == .text { engine.focusEditor() } else { sheetTextViews.focus(pageView) }
    }

    /// The keyboard goes to a page as it arrives, unless the writer has moved on.
    private func hasArrived(_ view: PageView) {
        if pageView == view { sheetTextViews.focus(view) }
    }

    private var isTypingCommand: Bool {
        if case .command = engine.mode { return pageView == .text }
        return false
    }

    // MARK: Commands

    private var showing: EditorMenu.Showing {
        EditorMenu.Showing(page: pageView, isHistoryShown: shownPane == .history,
                           isStatisticsShown: shownPane == .statistics)
    }

    /// With several windows, only the front one does what the menu asks. If that one has no text
    /// in it, such as Progress, the page comes to the front.
    private func comeForward() -> Bool {
        guard let window = (engine.buffer as? NSView)?.window, let front = NSApp.mainWindow, front !== window else { return true }
        guard front.contentView?.contains(ModalTextView.self) != true else { return false }
        window.makeKeyAndOrderFront(nil)
        return true
    }

    /// From the menu bar. What is showing is hidden again.
    private func perform(_ command: Command) {
        switch command {
        case .save: engine.openSaveStrip()
        case .review: onDraft { engine.reviewChanges() }
        case .changes: toggle(.changes)
        case .preview: toggle(.preview)
        case .draft: show(.text)
        case .history: toggleHistory()
        case .darlings: showHistory(.darlings)
        case .notes: showHistory(.notes)
        case .statistics: toggleStatistics()
        case .find, .findNext, .findPrevious, .nextChange, .previousChange, .explain, .nextNote, .previousNote, .addNote:
            onDraft { engine.press(command) }
        case .rename: onDraft { bringUp(command) }
        case .progress, .settings, .keys, .export: bringUp(command)
        }
    }

    /// What is outside the text: panes, windows and the title.
    private func bringUp(_ command: Command) {
        switch command {
        case .statistics: setPane(.statistics)
        case .progress: openProgress()
        case .rename: documentManager.requestName(for: document)
        case .settings: openSettings()
        case .keys: openWindow(id: KeysWindow.windowID)
        default: break
        }
    }

    private func openProgress() {
        openWindow(id: ProgressWindow.windowID, value: documentManager.progressScope(for: document))
    }

    private var historyActions: HistoryActions {
        HistoryActions(
            compare: { compare(with: $0) },
            stopComparing: { show(.text) },
            restore: { snapshot in onDraft { engine.restore(snapshot) } },
            review: { onDraft { engine.reviewChanges() } },
            saveSnapshot: { engine.openSaveStrip() },
            putInRegister: { text in onDraft { engine.putInRegister(text) } },
            exportLog: { format in Exporter.exportEvolutionLog(document, as: format) },
            jump: { range in onDraft { engine.jump(to: range) } },
            addNote: { onDraft { engine.noteCurrentParagraph() } },
            editNote: { id in onDraft { engine.editNote(id) } },
            showKeys: { bringUp(.keys) }
        )
    }

    /// The keyboard stays in the text, so the writer can work on what they chose, and on the next.
    private var statisticsActions: StatisticsActions {
        StatisticsActions(
            jump: { range in
                onDraft {
                    engine.jump(to: range)
                    engine.focusEditor()
                }
            },
            findWord: { word in
                onDraft {
                    engine.findWord(word)
                    engine.focusEditor()
                }
            },
            say: { engine.say($0) },
            close: { toggleStatistics() }
        )
    }

    // MARK: The side pane

    private enum SidePane {
        case history, statistics
    }

    /// The pane on screen: wanted, and the window has room for it. A window too narrow for it
    /// hides it without forgetting it was wanted.
    private var shownPane: SidePane? {
        guard panelFits else { return nil }
        return wantsStatistics ? .statistics : wantsHistory ? .history : nil
    }

    private func showHistory(_ filter: HistoryFilter) {
        historyFilter = filter
        setPane(.history)
    }

    private func toggleHistory() {
        setPane(shownPane == .history ? nil : .history)
    }

    /// Closing Statistics goes back to History, if that was open. With text selected, it opens on
    /// the selection, and only closes once that is what it shows.
    private func toggleStatistics() {
        let isOnSelection = engine.mode != .visual || engine.statistics.scope == .passage
        if shownPane == .statistics, isOnSelection {
            setPane(wantsHistory ? .history : nil)
        } else {
            engine.openStatistics()
        }
    }

    /// The system says the pane has closed: the writer dragged it shut, or the window took its
    /// room. It can say so before this view has heard about the window, so that is looked at
    /// a moment later. A pane that lost its room is still wanted.
    private func paneClosed() {
        DispatchQueue.main.async { if hasRoom { setPane(nil) } }
    }

    /// Asking for a pane in a window too narrow for it widens the window (see PaneLayout).
    private func setPane(_ pane: SidePane?) {
        guard pane != shownPane else { return }
        let change = {
            wantsStatistics = pane == .statistics
            // Statistics lies over History, which stays wanted beneath it.
            if pane != .statistics { wantsHistory = pane == .history }
        }
        // It slides in and out, and changes from one to the other in place.
        if pane == nil || shownPane == nil {
            withAnimation(Theme.Motion.pane(reduceMotion), change)
        } else {
            change()
        }
        guard pane != nil else { return }
        DispatchQueue.main.async {
            if !PaneLayout.makeRoom() { engine.say("There is no room for this beside the text. Make the window wider to see it.") }
        }
    }

    // MARK: Switching the page

    /// What the Changes page compares the text with.
    private var comparedSnapshot: Snapshot? {
        chosenSnapshot.flatMap { id in document.snapshots.first { $0.id == id } } ?? document.latestNamedSnapshot
    }

    private func compare(with snapshot: Snapshot) {
        chosenSnapshot = snapshot.id
        open(.changes)
    }

    /// Changes shown this way is since the last named snapshot.
    private func show(_ view: PageView) {
        if view == .changes { chosenSnapshot = nil }
        open(view)
    }

    private func toggle(_ view: PageView) {
        show(pageView == view ? .text : view)
    }

    /// Switches the page. Leaving the draft drops selections and pending keys; coming back
    /// gives the keyboard back to it. What is on screen follows on its own (turnPage).
    private func open(_ view: PageView) {
        guard view != pageView else { return }
        // Where the writer is reading now; the view they are going to opens there.
        let position = pageView == .text
            ? (engine.buffer as? NSTextView)?.readingPosition()
            : sheetTextViews.readingPosition(in: pageView)
        if let position { readingPosition = position }
        // The draft is under the others the whole time: put it there straight away, ready for
        // when they go.
        if view == .text, let position { (engine.buffer as? NSTextView)?.scroll(to: position) }
        if pageView == .text {
            engine.prepareToBeCovered()
            // Keys wait for the new page rather than reaching the text it is covering.
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
        pageView = view
        turning?.cancel()
        turning = Task { await turnPage(to: view) }
        if view == .text { DispatchQueue.main.async { engine.focusEditor() } }
    }

    /// Changes fades in place; Preview is a sheet of paper that comes and goes over the page
    /// (Theme.Motion). Every step is an explicit opacity or position, so each one animates, the
    /// text views included. A newer switch takes over from wherever this one had got to.
    private func turnPage(to view: PageView) async {
        let motion = Theme.Motion.self
        switch view {
        case .preview:
            guard await laySheet() else { return }
            withoutAnimation { changesOpacity = nil }   // covered now
        case .changes where sheet == nil:
            withoutAnimation { changesOpacity = changesOpacity ?? 0 }
            guard await pause(motion.frame) else { return }     // laid out first
            withAnimation(.easeOut(duration: motion.fade)) { changesOpacity = 1 }
        case .changes:
            withoutAnimation { changesOpacity = 1 }     // under the sheet, before it goes
            await liftSheet()
        case .text where sheet == nil:
            guard changesOpacity != nil else { return }
            withAnimation(.easeIn(duration: motion.fade)) { changesOpacity = 0 }
            guard await pause(motion.fade) else { return }
            withoutAnimation { changesOpacity = nil }
        case .text:
            withoutAnimation { changesOpacity = nil }
            await liftSheet()
        }
    }

    /// A blank sheet slides over the page, and its text inks in once it is still. Under Reduce
    /// Motion the sheet fades in whole. False if another switch took over.
    private func laySheet() async -> Bool {
        let motion = Theme.Motion.self
        let reduce = reduceMotion
        if sheet?.down != true {
            withoutAnimation { sheet = PaperState(inkLoaded: reduce, inked: reduce) }
            guard await pause(motion.frame) else { return false }   // laid out off the page first
            let duration = reduce ? motion.fade : motion.slideIn
            withAnimation(.easeOut(duration: duration)) { sheet?.down = true }
            guard await pause(duration) else { return false }
        }
        guard !reduce else { return true }
        withoutAnimation { sheet?.inkLoaded = true }    // set, still invisible
        guard await pause(motion.frame) else { return false }
        withAnimation(.easeOut(duration: motion.inkIn)) { sheet?.inked = true }
        return true
    }

    /// The sheet's text fades and the sheet slides off, or all of it fades under Reduce Motion.
    private func liftSheet() async {
        let motion = Theme.Motion.self
        let reduce = reduceMotion
        if !reduce, sheet?.inked == true {
            withAnimation(.easeIn(duration: motion.inkOut)) { sheet?.inked = false }
            guard await pause(motion.inkOut) else { return }
        }
        let duration = reduce ? motion.fade : motion.slideOut
        withAnimation(reduce ? .easeIn(duration: duration) : .easeInOut(duration: duration)) { sheet?.down = false }
        guard await pause(duration) else { return }
        withoutAnimation { sheet = nil }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

// MARK: - Paper

/// Where the preview's sheet is in its journey onto the page and off again.
private struct PaperState {
    /// On the page (false: off to the trailing side, or faded under Reduce Motion).
    var down = false
    /// Its text is set (still invisible until inked).
    var inkLoaded = false
    var inked = false
}

/// A sheet laid over the page: blank paper first, then its text inked in. Only the paper
/// casts a shadow, so the shadow shows on the sheet's edge while it slides and is clipped
/// away once the sheet is down.
private struct PaperSheet<Content: View>: View {
    let inkLoaded: Bool
    let inked: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Color.page.shadow(color: .black.opacity(0.14), radius: 10, x: -3, y: 0)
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
            .help("Rename (\(Command.rename.hint))")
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
/// the top. Draft and Changes both use it, so their heads sit in exactly the same place.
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

private extension NSView {
    func contains(_ type: NSView.Type) -> Bool {
        isKind(of: type) || subviews.contains { $0.contains(type) }
    }
}

extension View {
    func runningHead(margin: Double) -> some View { modifier(RunningHeadFrame(margin: margin)) }
}

// MARK: - Status line

/// Whether the text has changed since the last named snapshot, or the one it is being compared
/// with, and when that was saved: Changes since “Second draft”, 5 days ago.
struct ChangeStatus: Equatable {
    let statement: String
    /// nil without a named snapshot. Left out where there is no room for it.
    var when: String?

    var full: String { when.map { "\(statement), \($0)" } ?? statement }
}

extension ChangeStatus {
    init(of document: Document, since chosen: Snapshot? = nil, now: Date = Date()) {
        guard let snapshot = chosen ?? document.latestNamedSnapshot else {
            self.init(statement: "No version saved yet")
            return
        }
        let statement = snapshot.statement(isChanged: document.isChanged(since: snapshot))
        // An automatic one is called by its date.
        guard !snapshot.isAutomatic else {
            self.init(statement: statement)
            return
        }
        let ago = RelativeDateTimeFormatter()
        ago.dateTimeStyle = .named
        self.init(statement: statement,
                  when: now.timeIntervalSince(snapshot.timestamp) < 60
                      ? "just now" : ago.localizedString(for: snapshot.timestamp, relativeTo: now))
    }
}

struct StatusBar: View {
    var pageView: PageView = .text
    let mode: EditorMode
    let pending: PendingKey
    /// What a waiting verb could take, once it has waited long enough to need saying.
    var hint: VerbHint?
    let message: String?
    let stats: TextStats
    let changes: ChangeStatus
    /// The margin entry being written, which has the keyboard.
    var marginEdit: Margin.Edit?
    /// A change is open in the margin, with the keyboard still in the text.
    var isChangeOpen = false
    /// Set while the save strip has the keyboard.
    var saving: SaveStatus?
    let openNotes: Int
    let searchMatchCount: Int
    /// Something fits the command being typed.
    var hasSuggestions = true
    var onShowStatistics: (() -> Void)?
    var onShowNotes: (() -> Void)?

    var body: some View {
        HStack(spacing: 16) {
            modeLabel
            if let saving {
                SaveHints(status: saving)
            } else if let marginEdit, pageView == .text {
                MarginHints(isReason: marginEdit.isReason)
            } else if case .command = mode, pageView == .text {
                CommandHints(hasSuggestions: hasSuggestions)
            } else if let hint, pageView == .text {
                VerbHints(hint: hint)
            } else if pageView == .changes, message == nil {
                ComparisonHints(changes: changes)
            } else if isChangeOpen, mode == .normal, pending == .none, message == nil, pageView == .text {
                ChangeHints()
            } else {
                documentStatus
            }
        }
        .font(.ui(.secondary))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.page)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    @ViewBuilder private var documentStatus: some View {
        if let message = message {
            Text(message).lineLimit(1)
        } else {
            ViewThatFits(in: .horizontal) {
                Text(changes.full)
                Text(changes.statement)
            }
            .foregroundColor(.secondary)
            .lineLimit(1)
            .help(changes.full)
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
        .help("\(stats.paragraphs) paragraphs, \(stats.sentences) sentences. Click for statistics (\(Command.statistics.hint)).")
    }

    /// The mode's name, after a small copy of the caret's shape: a block in Normal and
    /// Visual mode, a bar while writing.
    private var modeLabel: some View {
        HStack(spacing: 8) {
            if pageView == .text || saving != nil {
                let isTyping = mode == .insert || marginEdit != nil || saving != nil
                RoundedRectangle(cornerRadius: 1)
                    .fill(isTyping ? Color.accentColor : Color.accentColor.opacity(0.45))
                    .frame(width: isTyping ? 2 : 8, height: 12)
                    .accessibilityHidden(true)
            }
            switch mode {
            case _ where saving != nil:
                Text("Save").fontWeight(.medium)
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
        case .changes: return "Comparing"
        case .text: break
        }
        if let marginEdit { return marginEdit.isReason ? "Reason" : "Note" }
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

/// A key and what it does, in the status line.
struct KeyHint: View {
    let key: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(key).font(.system(size: Theme.TextSize.secondary.rawValue, weight: .semibold, design: .monospaced))
            Text(label).foregroundColor(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// While writing in the margin. The rest are in the entry's own tooltips.
struct MarginHints: View {
    let isReason: Bool

    var body: some View {
        HStack(spacing: 16) {
            KeyHint(key: "return", label: "finish")
            KeyHint(key: "⌥return", label: "new line")
            KeyHint(key: "tab", label: isReason ? "next change" : "next note")
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

/// While a change is open and the keyboard is still in the text.
struct ChangeHints: View {
    var body: some View {
        HStack(spacing: 16) {
            KeyHint(key: "return", label: "say why")
            KeyHint(key: ">", label: "next")
            KeyHint(key: "<", label: "previous")
            KeyHint(key: "esc", label: "close")
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

/// After a verb (d, c, y, m), in the status line: the objects it can take and how much each
/// would be here. A narrow window leaves the amounts out and sets the rest closer.
struct VerbHints: View {
    let hint: VerbHint

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(amounts: true)
            row(amounts: false)
        }
        .lineLimit(1)
    }

    func row(amounts: Bool) -> some View {
        HStack(spacing: amounts ? 16 : 8) {
            ForEach(hint.objects, id: \.key) { object in
                KeyHint(key: String(object.key), label: object.kind.rawValue + (amounts ? amount(object) : ""))
            }
            Spacer(minLength: 0)
            KeyHint(key: "esc", label: "cancel")
        }
    }

    /// A word is always one word, and an empty page has nothing to measure.
    private func amount(_ object: VerbHint.Object) -> String {
        guard object.kind != .word, object.words > 0 else { return "" }
        return object.words == 1 ? ", 1 word" : ", \(object.words.formatted()) words"
    }
}

/// On the Changes page: what the text is compared with, how each sort of change is marked, and
/// the way back, as far as there is room.
struct ComparisonHints: View {
    let changes: ChangeStatus

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(changes.full, withKey: true)
            row(changes.full, withKey: false)
            row(changes.statement, withKey: false)
        }
        .lineLimit(1)
    }

    private func row(_ statement: String, withKey: Bool) -> some View {
        HStack(spacing: 16) {
            Text(statement).foregroundColor(.secondary).help(changes.full)
            Spacer(minLength: 0)
            if withKey {
                Text("New").underline(color: .added)
                Text("Cut").strikethrough(color: .cut).foregroundColor(.secondary)
                Text("Moved").underline(true, pattern: .dash, color: .secondary)
            }
            KeyHint(key: "esc", label: "draft")
        }
    }
}
