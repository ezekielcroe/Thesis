// EditorEngine.swift — Thesis
// The modal editing grammar. Platform-independent: it edits text only through
// `TextBuffer`, so it can be tested without AppKit.
//
// Three ways of being in the text:
//   NORMAL — move and act on units of prose (words, clauses, sentences, paragraphs)
//   INSERT — write. Ordinary typing: arrows, mouse, backspace all work. ESC to leave.
//   VISUAL — select whole units by moving, then act on the selection
// plus the `:` command line and `/` search.

import Foundation
import Combine

enum EditorMode: Equatable {
    case normal
    case insert
    case visual
    case command(String)
    case search(String)

    var displayName: String {
        switch self {
        case .normal: return "NORMAL"
        case .insert: return "INSERT"
        case .visual: return "VISUAL"
        case .command: return "COMMAND"
        case .search: return "SEARCH"
        }
    }
}

enum Operator: Character, CaseIterable {
    case delete = "d", change = "c", yank = "y", note = "m"

    var displayName: String {
        switch self {
        case .delete: return "Delete"
        case .change: return "Change"
        case .yank: return "Yank"
        case .note: return "Note"
        }
    }
}

enum PendingKey: Equatable {
    case none
    case g
    case op(Operator)
}

enum KeyInput: Equatable {
    case char(Character)
    case escape
    case enter
    case backspace
    case tab
    case up
    case down
    case ctrl(Character)
}

/// While a verb waits for its object: the objects it can take, and how much each is at the
/// cursor.
struct VerbHint: Equatable {
    struct Object: Equatable {
        let key: Character
        let kind: UnitKind
        let words: Int
    }
    let op: Operator
    let objects: [Object]
}

struct Register: Equatable {
    var text: String
    var kind: UnitKind
}

enum ExportRequest: Equatable {
    case document(ExportFormat)
    case log(EvolutionLogFormat)
}

/// Where the keyboard is while the save strip is open.
enum SaveStripKeyboard {
    /// The strip has been asked to take it, and will in a moment.
    case wanted
    case inStrip
    /// In the text or anywhere else; the strip stays open.
    case elsewhere
}

/// How many changes there are since the last named snapshot, and how many have a reason.
struct ExplainedChanges: Equatable {
    let total: Int
    let explained: Int

    var title: String {
        if total == 1 { return explained == 1 ? "1 Change, Explained" : "1 Change, Not Explained" }
        let said = explained == 0 ? "None" : explained == total ? "All" : "\(explained)"
        return "\(total) Changes, \(said) Explained"
    }
}

/// What the page shows: the editable text, the text with what has changed since a snapshot
/// marked on it, or the formatted preview.
enum PageView {
    case text, changes, preview
}

final class EditorEngine: ObservableObject {
    let document: Document
    private(set) weak var buffer: TextBuffer?
    let snapshots: SnapshotScheduler
    /// Notes and reasons beside the text.
    let margin: Margin
    private var marginChanges: AnyCancellable?

    @Published private(set) var mode: EditorMode {
        didSet { if mode != oldValue { refreshUnit() } }
    }
    @Published private(set) var pending: PendingKey = .none
    @Published private(set) var message: String?
    @Published private(set) var stats = TextStats.zero
    @Published private(set) var searchMatchCount = 0
    /// What the command being typed could be, and the one that Return would run.
    @Published private(set) var suggestions = CommandSuggestions()
    @Published private(set) var chosenSuggestion: Int?
    /// What was selected when `:` was pressed in Visual mode.
    private var commandPassage: NSRange?
    /// Set by a command that opens something outside the text: the view does it.
    @Published var request: Command?
    /// What Statistics is about; it follows the cursor.
    let statistics = StatisticsFocus()
    /// The strip under the page for saving a named snapshot; nil while it is closed.
    @Published private(set) var saveStrip: SaveStripKeyboard?
    /// Set by `:history`, `:darlings` and `:notes`; the view opens the History panel.
    @Published var panelRequest: HistoryFilter?
    /// Set by `:export <format>` or `:export log [format]`; the view shows the save panel.
    @Published var exportRequest: ExportRequest?
    /// Set by `:preview`, `:changes` and `:text`; the view switches to that page view.
    @Published var pageViewRequest: PageView?
    /// Set by `:changes` with a name; the view compares the text with that snapshot.
    @Published var compareRequest: Snapshot?

    var register: Register?

    private enum Repeatable {
        case operate(Operator, UnitKind, insertedText: String?)
        case deleteCharacter
        case deleteToEndOfSentence
    }
    private var lastRepeatable: Repeatable?
    private var changeStart: Int?             // where typing began after `c`, so `.` can replay it
    private var helperInsertion: NSRange?     // space/line break added by a/o/O, removed if nothing is typed
    private var lengthAtInsertEntry = 0
    private var visualAnchor = 0
    /// Set while Visual mode holds a mouse selection rather than whole units.
    private var visualFreeRange: NSRange?
    private var visualKind: UnitKind = .sentence
    private var lastSearch = ""
    /// Set when searching from Statistics: match "the" but not "there".
    private var lastSearchWholeWord = false
    private var cachedUnits: TextUnits?
    private var statsTimer: Timer?
    /// Changes since the last named snapshot, as margin marks.
    private(set) var changeMarks: [ChangeMark] = []
    /// The comparison the marks came from, and what it compared, so the Changes page can
    /// reuse it instead of working it out again.
    private var changes: (list: [ProseChange], text: String, baseline: UUID)?
    private var changesTask: Task<Void, Never>?

    init(document: Document) {
        self.document = document
        self.mode = document.content.isEmpty ? .insert : .normal
        self.snapshots = SnapshotScheduler(document: document)
        self.margin = Margin(document: document)
        // Views watch the engine alone.
        marginChanges = margin.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    var pendingOperator: Operator? {
        if case .op(let op) = pending { return op }
        return nil
    }

    var verbHint: VerbHint? {
        guard let op = pendingOperator else { return nil }
        let u = units, position = cursor
        return VerbHint(op: op, objects: Self.objects.map { object in
            let taken = u.unit(object.kind, at: position)?.text ?? ""
            return .init(key: object.key, kind: object.kind, words: TextUnits(taken).words.count)
        })
    }

    // MARK: - Hooks from the view

    /// Called from `makeNSView`, i.e. while SwiftUI is updating views. Nothing @Published
    /// may change synchronously here, so the first stats count waits for the next turn.
    func attach(_ buffer: TextBuffer) {
        self.buffer = buffer
        DispatchQueue.main.async { [weak self] in
            self?.refreshStats()
            self?.refreshChanges()
            self?.refreshUnit()
        }
    }

    func textDidChange() {
        cachedUnits = nil
        refreshUnit()
        snapshots.textDidChange()
        scheduleStats()
        // Marks aren't shown while writing; they are worked out again on leaving Insert.
        if mode != .insert { refreshChanges(after: .milliseconds(150)) }
    }

    /// Works out the change marks against the last named snapshot, off the main thread
    /// (a long document takes a noticeable fraction of a second). No named snapshot: no marks.
    func refreshChanges(after delay: Duration = .zero) {
        changesTask?.cancel()
        guard let baseline = document.latestNamedSnapshot?.content else {
            changeMarks = []
            buffer?.showChanges([])
            margin.closeChange()
            return
        }
        let current = text
        changesTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            let (changes, marks) = await Task.detached(priority: .userInitiated) {
                let changes = ProseDiff.changes(from: baseline, to: current)
                return (changes, ChangeMarks.marks(for: changes))
            }.value
            guard !Task.isCancelled, let self, self.text == current,
                  let named = self.document.latestNamedSnapshot, named.content == baseline else { return }
            self.take(changes, marks: marks, comparing: current, with: named.id)
        }
    }

    private func take(_ list: [ProseChange], marks: [ChangeMark], comparing current: String, with baseline: UUID) {
        changes = (list, current, baseline)
        changeMarks = marks
        margin.compared(with: list)
        closeChangeIfLeft()
        buffer?.showChanges(marks)
        if saveStrip != nil { objectWillChange.send() }     // it says how many there are
    }

    /// The changes since the last named snapshot, compared here and now if the text has been
    /// edited since the last comparison.
    private func currentChanges() -> [ProseChange] {
        if let knownChanges { return knownChanges }
        guard let named = document.latestNamedSnapshot else { return [] }
        let current = text
        let list = ProseDiff.changes(from: named.content, to: current)
        take(list, marks: ChangeMarks.marks(for: list), comparing: current, with: named.id)
        return list
    }

    /// The changes since the last named snapshot, if the latest comparison is still
    /// current; nil if they have to be worked out.
    var knownChanges: [ProseChange]? {
        guard let changes, let named = document.latestNamedSnapshot,
              changes.baseline == named.id, changes.text == document.content else { return nil }
        return changes.list
    }

    func selectionDidChange() {
        if mode == .visual { updateVisualHighlight() }
        refreshUnit()
        closeChangeIfLeft()
    }

    /// Tints the sentence at the cursor, found the same way `ds` finds it. Not while writing,
    /// and not in Visual mode, which highlights what it has selected. Statistics follows along.
    private func refreshUnit() {
        switch mode {
        case .insert:
            buffer?.showUnit(nil)
        case .visual:
            buffer?.showUnit(nil)
            statistics.selected(visualRange)
        case .normal, .command, .search:
            let sentence = units.unit(.sentence, at: cursor)?.range
            buffer?.showUnit(sentence)
            statistics.cursorMoved(sentence: sentence, paragraph: units.unit(.paragraph, at: cursor)?.range)
        }
    }

    func flushSnapshots() {
        snapshots.flush()
    }

    // MARK: - Actions from the UI

    /// Opens Statistics, about the selection if there is one.
    func openStatistics() {
        openStatistics(about: mode == .visual ? visualRange : nil)
    }

    private func openStatistics(about passage: NSRange?) {
        if let passage {
            statistics.selected(passage)
            statistics.scope = .passage
        }
        request = .statistics
    }

    /// Something in the menu bar that is a key in Normal mode.
    func press(_ command: Command) {
        // A selection is what gets the note.
        if command == .addNote, mode == .visual { return handle(.char("m")) }
        leaveTransientModes()
        margin.finish()
        message = nil
        switch command {
        // These two give the keyboard to the margin.
        case .addNote: noteCurrentParagraph()
        case .explain: openMarginEntryAtCursor()
        default:
            focusEditor()
            if let key = command.details.key?.first { handleNormal(.char(key)) }
        }
    }

    /// Shows a line in the status line, for something done elsewhere on the screen.
    func say(_ text: String) {
        message = text
    }

    /// Before Changes or Preview covers the editor: finish typing, drop selections, pending
    /// keys and the last message.
    func prepareToBeCovered() {
        margin.finish()
        leaveTransientModes()
        buffer?.setHighlight(nil)
        message = nil
    }

    /// The writer is back in the draft: give the keyboard to the text.
    func focusEditor() {
        buffer?.focus()
    }

    func jump(to range: NSRange) {
        leaveTransientModes()
        cursor = min(range.location, text.utf16Length)
        buffer?.flash(range)
        buffer?.revealCursor()
    }

    /// Replaces the text with a snapshot as a single undoable edit, after capturing the
    /// current text as a safety snapshot (whatever the snapshot setting).
    func restore(_ snapshot: Snapshot) {
        leaveTransientModes()
        document.takeSnapshot()
        replace(NSRange(location: 0, length: text.utf16Length), with: snapshot.content, cursorAfter: 0)
        // Mark the restored text as a baseline, so Progress doesn't count it as writing.
        document.takeSnapshot(baseline: true)
        refreshChanges()
        message = "Restored \(snapshot.reference). Press u to undo."
    }

    // MARK: - Saving a named snapshot

    /// ⌘S and `:w`: opens the strip under the page, or gives it the keyboard back.
    func openSaveStrip() {
        guard saveStrip != .inStrip else { return }
        closeCommandLine()
        if isTypingInLine { mode = .normal }
        pending = .none
        message = nil
        // A name that was cleared is suggested again.
        if saveStrip == nil, let name = document.snapshotDraft.name,
           name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.snapshotDraft.name = nil
        }
        saveStrip = .wanted
        if knownChanges == nil { refreshChanges() }
    }

    /// The keyboard came to the strip, or left it.
    func saveStripKeyboard(isInStrip: Bool) {
        guard saveStrip != nil else { return }
        saveStrip = isInStrip ? .inStrip : .elsewhere
    }

    func closeSaveStrip() {
        saveStrip = nil
        if !document.snapshotDraft.isEmpty { message = "Not saved yet. What you typed is kept: ⌘S opens it again." }
    }

    /// Saves the text under a name, with what the writer has written about their thinking.
    func saveSnapshot(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let thinking = document.snapshotDraft.thinking.trimmingCharacters(in: .whitespacesAndNewlines)
        margin.finish()
        guard document.takeSnapshot(name: name, note: thinking) != nil else { return }
        document.snapshotDraft = SnapshotDraft()
        saveStrip = nil
        message = "Saved version “\(name)”" + (thinking.isEmpty ? "" : ", with your thinking")
        refreshChanges()
    }

    /// The changes since the last named snapshot and how many are explained; nil if there is
    /// no named snapshot, or until the text has been compared with it.
    var explainedChanges: ExplainedChanges? {
        guard let list = knownChanges else { return nil }
        let explained = document.openReasons(for: list).filter { !($0 ?? "").isEmpty }.count
        return ExplainedChanges(total: list.count, explained: explained)
    }

    /// `:review`: opens the first change that has no reason yet, or else the first one, with
    /// the keyboard in the text.
    func reviewChanges() {
        leaveTransientModes()
        margin.finish()
        guard let list = changesToShow() else { return }
        let reasons = document.openReasons(for: list)
        show(reasons.firstIndex { ($0 ?? "").isEmpty } ?? 0, of: list)
        focusEditor()
    }

    /// Starts a note on the paragraph at the cursor (from History, when there are none).
    func noteCurrentParagraph() {
        leaveTransientModes()
        guard let paragraph = units.unit(.paragraph, at: cursor) else {
            message = "Write something first, then add a note to it."
            return
        }
        margin.beginNote(on: paragraph.range, words: paragraph.text)
    }

    // MARK: - The margin

    var marginEntries: [MarginEntry] { margin.entries(changes: knownChanges) }

    /// Opens an entry for writing, with the cursor in the text it is about, so the tint
    /// shows which that is.
    func openMarginEntry(_ entry: MarginEntry) {
        leaveTransientModes()
        // A reason is written beside what its change replaced.
        if case .reason(let change) = entry.kind {
            let list = currentChanges()
            if let index = list.firstIndex(of: change) {
                explain(index, of: list)
                return
            }
        }
        moveCursor(into: entry.range)
        margin.begin(entry)
    }

    /// Leaves the cursor where it is if it is already in the sentence.
    private func moveCursor(into range: NSRange) {
        if let sentence = units.unit(.sentence, at: cursor)?.range, range.concerns(sentence) { return }
        cursor = range.location
    }

    /// From History.
    func editNote(_ id: UUID) {
        guard let entry = marginEntries.first(where: { $0.id == id }) else { return }
        openMarginEntry(entry)
        buffer?.revealCursor()
    }

    /// Return: the open change, or the entry at the cursor, or else one on its sentence. A
    /// changed sentence with neither gets its first reason.
    private func openMarginEntryAtCursor() {
        let list = currentChanges()
        if let opened = margin.opened {
            explain(opened.index, of: list)
            return
        }
        let entries = marginEntries, position = cursor
        let sentence = units.unit(.sentence, at: position)?.range
        if let entry = entries.last(where: { NSLocationInRange(position, $0.range) })
            ?? entries.first(where: { entry in sentence.map(entry.isAbout) ?? false }) {
            openMarginEntry(entry)
        } else if let index = list.firstIndex(where: { change in sentence.map(change.range.concerns) ?? false }) {
            explain(index, of: list)
        } else {
            message = "No note on this sentence. Press m then s to add one."
        }
    }

    /// Tab and ⇧Tab while writing in the margin: from a note to the next note, or from a
    /// reason to the next change, explained or not.
    func stepMargin(forward: Bool) {
        guard let edit = margin.edit else { return }
        let step = forward ? 1 : -1
        if edit.isReason {
            let list = currentChanges()
            guard let opened = margin.opened, list.indices.contains(opened.index + step) else { return }
            explain(opened.index + step, of: list)
        } else {
            let notes = marginEntries.filter { !$0.isReason }
            guard let index = notes.firstIndex(where: { $0.id == edit.id }),
                  notes.indices.contains(index + step) else { return }
            openMarginEntry(notes[index + step])
        }
    }

    /// Done writing in the margin: the keyboard goes back to the text.
    func leaveMargin() {
        margin.finish()
        focusEditor()
    }

    func resolveMarginNote() {
        margin.resolve()
        focusEditor()
        message = "Note resolved. It is in History now (⌘E)."
    }

    func deleteMarginEntry() {
        margin.delete()
        focusEditor()
    }

    // MARK: - The open change

    /// The changes since the last named snapshot, or nil and a message saying why there are none.
    private func changesToShow() -> [ProseChange]? {
        guard let named = document.latestNamedSnapshot else {
            message = "No saved version to compare with yet. Save one with ⌘S."
            return nil
        }
        let list = currentChanges()
        guard !list.isEmpty else {
            message = named.statement(isChanged: false)
            return nil
        }
        return list
    }

    /// Opens a change with the keyboard still in the text.
    private func show(_ index: Int, of list: [ProseChange]) {
        cursor = list[index].location
        margin.open(index, of: list)
        buffer?.revealCursor()
    }

    /// `>` and `<`: the next change after the open one, or else after the cursor.
    private func stepChange(forward: Bool) {
        guard let list = changesToShow() else { return }
        let position = cursor
        let next: Int?
        if let opened = margin.opened {
            next = opened.index + (forward ? 1 : -1)
        } else {
            next = forward ? list.firstIndex { $0.location >= position } : list.lastIndex { $0.location < position }
        }
        guard let next, list.indices.contains(next) else {
            message = forward ? "No more changes below" : "No more changes above"
            return
        }
        show(next, of: list)
    }

    /// A click on a change's mark opens it, or closes it if it is open.
    func toggleChange(_ mark: ChangeMark) {
        leaveTransientModes()
        margin.finish()
        let list = currentChanges()
        guard let index = ChangeMarks.marks(for: list).firstIndex(of: mark) else { return }
        if margin.opened?.index == index {
            margin.closeChange()
        } else {
            moveCursor(into: list[index].range)
            margin.open(index, of: list)
        }
    }

    /// Opens a change with the keyboard in its reason.
    private func explain(_ index: Int, of list: [ProseChange]) {
        if margin.opened?.index != index {
            moveCursor(into: list[index].range)
            margin.open(index, of: list)
            buffer?.revealCursor()
        }
        if let entry = marginEntries.first(where: { $0.detail != nil }) { margin.begin(entry) }
    }

    /// An open change closes when the cursor goes to a sentence it isn't about.
    private func closeChangeIfLeft() {
        // Between an edit and the next comparison, where the changes are isn't known.
        guard mode == .normal, let change = margin.opened?.change, knownChanges != nil else { return }
        if let sentence = units.unit(.sentence, at: cursor)?.range, change.range.concerns(sentence) { return }
        if cursor != change.location { margin.closeChange() }
    }

    func putInRegister(_ text: String) {
        register = Register(text: text, kind: .sentence)
        message = "In the register — press p to put it back"
    }

    // MARK: - Key dispatch

    func handle(_ key: KeyInput) {
        message = nil
        margin.finish()
        switch mode {
        case .insert:
            if key == .escape { exitInsert() }
        case .normal:
            handleNormal(key)
        case .visual:
            handleVisual(key)
        case .command(let current):
            handleCommandLine(key, current)
        case .search(let current):
            handleSearchLine(key, current)
        }
    }

    private func handleNormal(_ key: KeyInput) {
        switch pending {
        case .op(let op):
            pending = .none
            guard case .char(let c) = key, let kind = Self.object(for: c) else { return }
            operate(op, on: kind)
            return
        case .g:
            pending = .none
            if key == .char("g") { cursor = 0; afterMotion(kind: nil) }
            return
        case .none:
            break
        }

        switch key {
        case .escape:
            buffer?.setHighlight(nil)
            margin.closeChange()
        case .enter:
            openMarginEntryAtCursor()
        case .ctrl("r"):
            redo()
        case .char(let c):
            if performMotion(c) { return }
            normalCommand(c)
        default:
            break
        }
    }

    private func normalCommand(_ c: Character) {
        switch c {
        case "d", "c", "y", "m":
            if let op = Operator(rawValue: c) { pending = .op(op) }
        case "D": deleteToEndOfSentence(thenInsert: false)
        case "C": deleteToEndOfSentence(thenInsert: true)
        case "x": deleteCharacter()
        case "i": enterInsert(at: cursor)
        case "I": enterInsert(at: units.unit(.sentence, at: cursor)?.location ?? cursor)
        case "a": appendAfterSentence()
        case "A": enterInsert(at: units.unit(.paragraph, at: cursor)?.end ?? text.utf16Length)
        case "o": openParagraph(below: true)
        case "O": openParagraph(below: false)
        case "p": put(after: true)
        case "P": put(after: false)
        case "u": undo()
        case ".": repeatLast()
        case "v": enterVisual()
        case ":": openCommandLine()
        case "/": mode = .search("")
        default: break
        }
    }

    /// What a verb can act on, and the key for each, smallest first.
    static let objects: [(key: Character, kind: UnitKind)] = [
        ("w", .word), ("c", .clause), ("s", .sentence), ("p", .paragraph),
    ]

    static func object(for c: Character) -> UnitKind? {
        objects.first { $0.key == c }?.kind
    }

    // MARK: - Motions

    /// Returns true if `c` is a motion key (whether or not there was anywhere to go).
    private func performMotion(_ c: Character) -> Bool {
        let u = units, position = cursor
        var target: Int?
        var kind: UnitKind?
        switch c {
        case "l": kind = .sentence; target = u.nextStart(.sentence, after: position)
        case "h": kind = .sentence; target = u.previousStart(.sentence, before: position)
        case "L": kind = .clause; target = u.nextStart(.clause, after: position)
        case "H": kind = .clause; target = u.previousStart(.clause, before: position)
        case "j": kind = .paragraph; target = u.nextStart(.paragraph, after: position)
        case "k": kind = .paragraph; target = u.previousStart(.paragraph, before: position)
        case "w": kind = .word; target = u.nextStart(.word, after: position)
        case "b": kind = .word; target = u.previousStart(.word, before: position)
        case "J", "K":
            buffer?.moveVisualLine(down: c == "J")
            afterMotion(kind: nil)
            return true
        case "G": target = text.utf16Length
        case "g": pending = .g; return true
        case "]": target = noteStart(forward: true)
        case "[": target = noteStart(forward: false)
        case "n": target = searchMatch(forward: true)
        case "N": target = searchMatch(forward: false)
        case ">", "<":
            // In Visual mode these extend the selection to the change instead.
            guard mode == .visual else { stepChange(forward: c == ">"); return true }
            target = ChangeMarks.jump(from: position, forward: c == ">", in: changeMarks)
            if target == nil { message = c == ">" ? "No more changes below" : "No more changes above" }
        default: return false
        }
        if let target = target { cursor = target }
        afterMotion(kind: kind)
        return true
    }

    private func afterMotion(kind: UnitKind?) {
        if mode == .visual {
            if let kind = kind { visualKind = kind }
            updateVisualHighlight()
        }
        buffer?.revealCursor()
    }

    private func noteStart(forward: Bool) -> Int? {
        let starts = document.notes.filter { !$0.resolved && !$0.isDetached }.map(\.location).sorted()
        let position = cursor
        let target = forward ? starts.first(where: { $0 > position }) : starts.last(where: { $0 < position })
        if target == nil { message = forward ? "No more notes below" : "No more notes above" }
        return target
    }

    // MARK: - Operators

    private func operate(_ op: Operator, on kind: UnitKind, insertedText: String? = nil) {
        guard let unit = units.unit(kind, at: cursor) else { return }
        apply(op, to: unit.range, text: unit.text, kind: kind, insertedText: insertedText)
    }

    /// - Parameter exact: delete precisely `range` (a mouse selection that doesn't sit on
    ///   unit boundaries) instead of also tidying the spacing around a whole unit.
    private func apply(_ op: Operator, to range: NSRange, text unitText: String, kind: UnitKind,
                       insertedText: String? = nil, exact: Bool = false) {
        switch op {
        case .delete:
            register = Register(text: unitText, kind: kind)
            document.recordCut(unitText)
            let removal = exact ? range : units.deletionRange(for: range, kind: kind)
            replace(removal, with: "", cursorAfter: removal.location)
            lastRepeatable = .operate(.delete, kind, insertedText: nil)

        case .change:
            register = Register(text: unitText, kind: kind)
            document.recordCut(unitText)
            if let replacement = insertedText {
                replace(range, with: replacement, cursorAfter: range.location + replacement.utf16Length)
                lastRepeatable = .operate(.change, kind, insertedText: replacement)
            } else {
                replace(range, with: "", cursorAfter: range.location)
                lastRepeatable = .operate(.change, kind, insertedText: nil)
                enterInsert(at: range.location)
                changeStart = range.location
            }

        case .yank:
            register = Register(text: unitText, kind: kind)
            buffer?.flash(range)
            message = "Yanked \(kind.rawValue)"

        case .note:
            margin.beginNote(on: range, words: unitText)
        }
    }

    private func deleteToEndOfSentence(thenInsert: Bool) {
        guard let rest = units.restOfSentence(from: cursor) else { return }
        register = Register(text: substring(rest), kind: .clause)
        document.recordCut(substring(rest))
        if thenInsert {
            replace(rest, with: "", cursorAfter: rest.location)
            enterInsert(at: rest.location)
            return
        }
        // When the cut starts after a space (or at the start of a line), take the spaces
        // after it too, so "One two. Three." with D on "two" leaves "One Three.", not
        // "One  Three.". Mid-word ("tw|o") the following space is what keeps words apart.
        let ns = text as NSString
        var removal = rest
        let startsAfterSpace = rest.location == 0
            || CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(ns.character(at: rest.location - 1)) ?? " ")
        if startsAfterSpace {
            var end = NSMaxRange(rest)
            while end < ns.length, let scalar = Unicode.Scalar(ns.character(at: end)),
                  CharacterSet.whitespaces.contains(scalar) { end += 1 }
            removal.length = end - rest.location
        }
        replace(removal, with: "", cursorAfter: removal.location)
        lastRepeatable = .deleteToEndOfSentence
    }

    private func deleteCharacter() {
        let ns = text as NSString
        guard cursor < ns.length else { return }
        let range = ns.rangeOfComposedCharacterSequence(at: cursor)
        replace(range, with: "", cursorAfter: range.location)
        lastRepeatable = .deleteCharacter
    }

    /// Puts the register back as a whole unit: a sentence goes after (or before) the
    /// current sentence, a paragraph after the current paragraph, with spacing added.
    private func put(after: Bool) {
        guard let reg = register, !reg.text.isEmpty else { message = "Nothing yanked yet"; return }
        let u = units
        let location: Int, insertion: String, start: Int
        if let anchor = u.unit(reg.kind, at: cursor) {
            let separator = reg.kind == .paragraph ? u.paragraphSeparator : " "
            if after {
                location = anchor.end
                insertion = separator + reg.text
                start = location + separator.utf16Length
            } else {
                location = anchor.location
                insertion = reg.text + separator
                start = location
            }
        } else {
            location = cursor
            insertion = reg.text
            start = location
        }
        replace(NSRange(location: location, length: 0), with: insertion, cursorAfter: start)
        buffer?.flash(NSRange(location: start, length: reg.text.utf16Length))
    }

    private func repeatLast() {
        switch lastRepeatable {
        case .operate(let op, let kind, let inserted)?:
            operate(op, on: kind, insertedText: inserted)
        case .deleteCharacter?:
            deleteCharacter()
        case .deleteToEndOfSentence?:
            deleteToEndOfSentence(thenInsert: false)
        case nil:
            break
        }
    }

    private func undo() {
        buffer?.undoEdit()
        cachedUnits = nil
    }

    private func redo() {
        buffer?.redoEdit()
        cachedUnits = nil
    }

    // MARK: - Insert

    private func enterInsert(at position: Int, helper: NSRange? = nil) {
        buffer?.setHighlight(nil)
        cursor = position
        helperInsertion = helper
        lengthAtInsertEntry = text.utf16Length
        mode = .insert
    }

    private func exitInsert() {
        buffer?.endTyping()
        if text.utf16Length == lengthAtInsertEntry, let helper = helperInsertion {
            replace(helper, with: "", cursorAfter: helper.location)
        }
        if let start = changeStart, case .operate(let op, let kind, _)? = lastRepeatable {
            let end = cursor
            let typed = end > start ? substring(NSRange(location: start, length: end - start)) : nil
            lastRepeatable = .operate(op, kind, insertedText: typed)
        }
        changeStart = nil
        helperInsertion = nil
        mode = .normal
        refreshChanges()
    }

    /// `a`: start a new sentence after the current one.
    private func appendAfterSentence() {
        guard let sentence = units.unit(.sentence, at: cursor) else {
            enterInsert(at: text.utf16Length)
            return
        }
        let space = NSRange(location: sentence.end, length: 1)
        replace(NSRange(location: sentence.end, length: 0), with: " ", cursorAfter: sentence.end + 1)
        enterInsert(at: sentence.end + 1, helper: space)
    }

    /// `o` / `O`: start a new paragraph below or above the current one.
    private func openParagraph(below: Bool) {
        let u = units
        guard let paragraph = u.unit(.paragraph, at: cursor) else {
            enterInsert(at: text.utf16Length)
            return
        }
        let separator = u.paragraphSeparator
        let length = separator.utf16Length
        if below {
            replace(NSRange(location: paragraph.end, length: 0), with: separator)
            enterInsert(at: paragraph.end + length, helper: NSRange(location: paragraph.end, length: length))
        } else {
            replace(NSRange(location: paragraph.location, length: 0), with: separator)
            enterInsert(at: paragraph.location, helper: NSRange(location: paragraph.location, length: length))
        }
    }

    // MARK: - Visual

    private func enterVisual() {
        visualFreeRange = nil
        visualAnchor = cursor
        visualKind = .sentence
        mode = .visual
        updateVisualHighlight()
    }

    private func exitVisual() {
        visualFreeRange = nil
        mode = .normal
        buffer?.setHighlight(nil)
        // Drop any mouse selection, leaving the cursor at its start.
        if let selection = buffer?.cursorRange, selection.length > 0 { cursor = selection.location }
    }

    /// The user selected text with the mouse, shift-arrows or Select All outside Insert
    /// mode. A selection enters Visual mode holding exactly that text; a plain click
    /// (empty selection) while in Visual mode cancels it.
    func userSelected(_ range: NSRange) {
        guard mode == .normal || mode == .visual else { return }
        if range.length > 0 {
            pending = .none
            visualFreeRange = range
            visualAnchor = range.location
            visualKind = .sentence
            mode = .visual
            updateVisualHighlight()
        } else if mode == .visual {
            exitVisual()
        }
    }

    /// A motion key after a mouse selection: carry on from it, snapping to whole units.
    private func adoptFreeSelection() {
        guard let free = visualFreeRange else { return }
        visualFreeRange = nil
        visualAnchor = free.location
        cursor = max(free.location, NSMaxRange(free) - 1)
    }

    /// How a mouse selection is treated when acted on: as paragraphs if it holds a whole
    /// paragraph, as sentences if it holds a whole sentence, otherwise as words. `aligned`
    /// says it starts and ends exactly on units of that kind, so deleting it can tidy the
    /// spacing the way `ds` or `dw` would; anything else is deleted exactly as selected.
    private func describeFreeSelection(_ range: NSRange) -> (kind: UnitKind, aligned: Bool) {
        let u = units
        let start = range.location, end = NSMaxRange(range)
        func holdsWhole(_ kind: UnitKind) -> Bool {
            u.units(kind).contains { $0.location >= start && $0.end <= end }
        }
        let kind: UnitKind = holdsWhole(.paragraph) ? .paragraph : (holdsWhole(.sentence) ? .sentence : .word)
        let all = u.units(kind)
        let aligned = all.contains { $0.location == start } && all.contains { $0.end == end }
        return (kind, aligned)
    }

    private static let motionKeys: Set<Character> = ["h", "l", "H", "L", "j", "k", "w", "b", "J", "K", "G", "g", "[", "]", "n", "N", "<", ">"]

    /// The mouse selection if there is one; otherwise whole units of the most recent
    /// motion's kind, from the anchor to the cursor.
    private var visualRange: NSRange? {
        if let free = visualFreeRange {
            let length = text.utf16Length
            let location = min(free.location, length)
            return NSRange(location: location, length: min(free.length, length - location))
        }
        let u = units
        let low = min(visualAnchor, cursor), high = max(visualAnchor, cursor)
        guard let first = u.unit(visualKind, at: low), let last = u.unit(visualKind, at: high) else { return nil }
        let start = min(first.location, last.location)
        let end = max(first.end, last.end)
        return NSRange(location: start, length: end - start)
    }

    private func updateVisualHighlight() {
        buffer?.setHighlight(visualRange)
    }

    private func handleVisual(_ key: KeyInput) {
        if pending == .g {
            pending = .none
            if key == .char("g") { cursor = 0; afterMotion(kind: nil) }
            return
        }
        switch key {
        case .escape:
            exitVisual()
        case .char(":"):
            let passage = visualRange
            exitVisual()
            openCommandLine(about: passage)
        case .char(let c):
            if c == "v" { exitVisual(); return }
            let op: Operator? = (c == "x") ? .delete : Operator(rawValue: c)
            if let op = op {
                guard let range = visualRange else { exitVisual(); return }
                var kind = visualKind
                var exact = false
                if visualFreeRange != nil {
                    let description = describeFreeSelection(range)
                    kind = description.kind
                    exact = !description.aligned
                }
                let selected = substring(range)
                exitVisual()
                cursor = range.location
                apply(op, to: range, text: selected, kind: kind, exact: exact)
                return
            }
            if visualFreeRange != nil, Self.motionKeys.contains(c) { adoptFreeSelection() }
            _ = performMotion(c)
        default:
            break
        }
    }

    // MARK: - Command line

    /// `:` opens it. What is selected in Visual mode stays marked, for a command about it.
    private func openCommandLine(about passage: NSRange? = nil) {
        commandPassage = passage
        type(command: "")
        if let passage { buffer?.setHighlight(passage) }
    }

    private func closeCommandLine() {
        guard case .command = mode else { return }
        mode = .normal
        if commandPassage != nil { buffer?.setHighlight(nil) }
        commandPassage = nil
        suggestions = CommandSuggestions()
        chosenSuggestion = nil
    }

    private func type(command line: String) {
        suggestions = CommandSuggestions(for: line, snapshots: document.snapshots)
        chosenSuggestion = suggestions.isFirstChosen ? 0 : nil
        mode = .command(line)
    }

    private func handleCommandLine(_ key: KeyInput, _ current: String) {
        let list = suggestions.list
        switch key {
        case .escape: closeCommandLine()
        case .backspace:
            if current.isEmpty { closeCommandLine() } else { type(command: String(current.dropLast())) }
        case .char(let c): type(command: current + String(c))
        case .down where !list.isEmpty:
            chosenSuggestion = min((chosenSuggestion ?? -1) + 1, list.count - 1)
        case .up where !list.isEmpty:
            chosenSuggestion = max((chosenSuggestion ?? list.count) - 1, 0)
        case .tab:
            guard let suggestion = list.indices.contains(chosenSuggestion ?? 0) ? list[chosenSuggestion ?? 0] : nil else { return }
            fillIn(suggestion)
        case .enter:
            if let chosenSuggestion { choose(chosenSuggestion) } else { runLine(current) }
        case .up, .down, .ctrl: break
        }
    }

    /// Return, or a click in the list.
    func choose(_ index: Int) {
        guard suggestions.list.indices.contains(index) else { return }
        let suggestion = suggestions.list[index]
        if suggestion.needsMore { fillIn(suggestion) } else { runLine(suggestion.line) }
    }

    private func fillIn(_ suggestion: CommandSuggestion) {
        type(command: suggestion.line + (suggestion.argument == nil ? "" : " "))
    }

    private func runLine(_ line: String) {
        let passage = commandPassage
        closeCommandLine()
        run(command: line, about: passage)
    }

    func run(command line: String, about passage: NSRange? = nil) {
        let (word, typed) = CommandSuggestions.parts(line)
        guard !word.isEmpty else { return }
        guard let command = CommandSuggestions.commands(for: word).first else {
            message = "No command is called :\(word). Type : to see them all."
            return
        }
        let argument = typed.flatMap { $0.isEmpty ? nil : $0 }
        switch command {
        case .save:
            if let argument { saveSnapshot(name: argument) } else { openSaveStrip() }
        case .review: reviewChanges()
        case .changes: showChanges(since: argument)
        case .preview: pageViewRequest = .preview
        case .draft: pageViewRequest = .text
        case .history: panelRequest = .everything
        case .darlings: panelRequest = .darlings
        case .notes: panelRequest = .notes
        case .statistics: openStatistics(about: passage)
        case .rename:
            if let argument {
                document.title = argument
                message = "Renamed to “\(argument)”"
            } else {
                request = command
            }
        case .export: export(as: argument ?? "")
        case .progress, .settings, .keys: request = command
        case .find, .findNext, .findPrevious, .nextChange, .previousChange, .explain, .nextNote, .previousNote, .addNote:
            press(command)
        }
    }

    private func export(as argument: String) {
        let words = argument.split(separator: " ").map(String.init)
        if words.first?.lowercased() == "log" {
            if let format = EvolutionLogFormat(command: words.count > 1 ? words[1] : "") {
                exportRequest = .log(format)
                return
            }
        } else if let format = words.first.flatMap({ ExportFormat(command: $0) }) {
            exportRequest = .document(format)
            return
        }
        message = "Type :export and a space to see the formats."
    }

    /// `:changes` marks what has changed since the last named snapshot; with a name, or the start
    /// or any part of one, since that snapshot.
    private func showChanges(since name: String?) {
        guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            pageViewRequest = .changes
            return
        }
        guard let snapshot = CommandSuggestions.snapshots(called: name, in: document.snapshots).first else {
            message = "No version is called “\(name)”. :history lists them."
            return
        }
        compareRequest = snapshot
    }

    /// True while typing after `:` or `/`.
    var isTypingInLine: Bool {
        switch mode {
        case .command, .search: return true
        default: return false
        }
    }

    /// ⌘V while typing a command or search: the clipboard goes into that line (as one
    /// line), not into the document behind it.
    func pasteIntoLine(_ pasted: String) {
        let line = pasted.components(separatedBy: .newlines).joined(separator: " ")
        switch mode {
        case .command(let current):
            type(command: current + line)
        case .search(let current):
            mode = .search(current + line)
            previewSearch(current + line)
        default:
            break
        }
    }

    // MARK: - Search

    private func handleSearchLine(_ key: KeyInput, _ current: String) {
        switch key {
        case .escape:
            mode = .normal
            buffer?.setHighlight(nil)
        case .enter:
            mode = .normal
            buffer?.setHighlight(nil)
            guard !current.isEmpty else { return }
            lastSearch = current
            lastSearchWholeWord = false
            let matches = searchMatches(current)
            let position = cursor
            if let match = matches.first(where: { $0.location >= position }) ?? matches.first {
                cursor = match.location
                buffer?.flash(match)
                buffer?.revealCursor()
            } else {
                message = "Not found: \(current)"
            }
        case .backspace:
            if current.isEmpty {
                mode = .normal
                buffer?.setHighlight(nil)
            } else {
                let query = String(current.dropLast())
                mode = .search(query)
                previewSearch(query)
            }
        case .char(let c):
            let query = current + String(c)
            mode = .search(query)
            previewSearch(query)
        case .tab, .up, .down, .ctrl:
            break
        }
    }

    private func previewSearch(_ query: String) {
        let matches = searchMatches(query)
        searchMatchCount = matches.count
        let position = cursor
        buffer?.setSearchHighlight(matches.first(where: { $0.location >= position }) ?? matches.first)
    }

    private func searchMatches(_ query: String, wholeWord: Bool = false) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let ns = text as NSString
        var matches: [NSRange] = []
        var start = 0
        func isWordCharacter(at index: Int) -> Bool {
            guard index >= 0, index < ns.length, let scalar = Unicode.Scalar(ns.character(at: index)) else { return false }
            return CharacterSet.alphanumerics.contains(scalar)
        }
        while start < ns.length {
            let found = ns.range(of: query, options: .caseInsensitive,
                                 range: NSRange(location: start, length: ns.length - start))
            if found.location == NSNotFound { break }
            if !wholeWord || (!isWordCharacter(at: found.location - 1) && !isWordCharacter(at: NSMaxRange(found))) {
                matches.append(found)
            }
            start = found.location + max(found.length, 1)
        }
        return matches
    }

    /// Jumps to the next whole-word occurrence of `word`; n / N then step through the rest.
    func findWord(_ word: String) {
        leaveTransientModes()
        lastSearch = word
        lastSearchWholeWord = true
        let total = searchMatches(word, wholeWord: true).count
        if let target = searchMatch(forward: true) {
            cursor = target
            buffer?.revealCursor()
            message = "“\(word)”: \(total) \(total == 1 ? "match" : "matches") — n / N for next / previous"
        }
    }

    private func searchMatch(forward: Bool) -> Int? {
        let matches = searchMatches(lastSearch, wholeWord: lastSearchWholeWord)
        guard !matches.isEmpty else {
            message = lastSearch.isEmpty ? "No search yet — press / to search" : "Not found: \(lastSearch)"
            return nil
        }
        let position = cursor
        let match = forward
            ? (matches.first(where: { $0.location > position }) ?? matches[0])
            : (matches.last(where: { $0.location < position }) ?? matches[matches.count - 1])
        buffer?.flash(match)
        return match.location
    }

    // MARK: - Helpers

    private var text: String { buffer?.bufferText ?? "" }

    private var cursor: Int {
        get { buffer?.cursorRange.location ?? 0 }
        set { buffer?.cursorRange = NSRange(location: max(0, min(newValue, text.utf16Length)), length: 0) }
    }

    private var units: TextUnits {
        let current = text
        if let cached = cachedUnits, cached.text == current { return cached }
        let fresh = TextUnits(current)
        cachedUnits = fresh
        return fresh
    }

    private func substring(_ range: NSRange) -> String {
        (text as NSString).substring(with: range)
    }

    private func replace(_ range: NSRange, with replacement: String, cursorAfter: Int? = nil) {
        guard let buffer = buffer else { return }
        buffer.replaceText(in: range, with: replacement)
        cachedUnits = nil
        if let position = cursorAfter { cursor = position }
    }

    private func leaveTransientModes() {
        switch mode {
        case .insert: exitInsert()
        case .visual: exitVisual()
        case .command: closeCommandLine()
        case .search: mode = .normal
        case .normal: break
        }
        pending = .none
    }

    private func scheduleStats() {
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.refreshStats()
        }
    }

    private func refreshStats() {
        stats = units.stats
    }
}
