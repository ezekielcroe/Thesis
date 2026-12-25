// Document.swift — Thesis
// A piece of writing: its current text, its snapshot history, the darlings cut from
// it, notes on it, and the writer's reasons for changes.

import Foundation
import Combine

final class Document: ObservableObject, Identifiable, Codable, Equatable {
    private(set) var id: UUID
    @Published var title: String
    /// The text right now. While editing, the text view is the source of truth and
    /// writes every change here.
    @Published var content: String {
        didSet { if firstEditSinceSnapshot == nil { firstEditSinceSnapshot = Date() } }
    }
    /// Oldest first.
    @Published private(set) var snapshots: [Snapshot]
    /// Oldest first.
    @Published private(set) var darlings: [Darling]
    @Published var notes: [Note]
    /// Why changes were made: open reasons, which follow their sentences, and those saved with
    /// a named snapshot (see Reason.swift).
    @Published private(set) var reasons: [Reason]
    /// How older files kept reasons: by `ProseChange.fingerprint`. Never added to, and kept so
    /// that earlier versions of the app still show them.
    private let filedReasons: [String: String]
    /// Reasons in `filedReasons` still to be brought across: those of open changes, and those
    /// saved with named snapshots.
    private var hasUnanchoredReasons = false
    private var hasOldSavedReasons = false
    /// What has been typed for the next named snapshot, kept until it is saved.
    @Published var snapshotDraft = SnapshotDraft()
    @Published var lastModified: Date
    /// The shelf or project this document is in (see Library.swift); nil at the top level.
    @Published var groupID: UUID?
    /// When it was moved to Recently Deleted; nil for a document in the library.
    @Published var deletedAt: Date?
    /// Words added and cut at each snapshot (Activity.swift), oldest first. nil for a file
    /// saved before this was recorded, until Progress rebuilds it from the snapshots.
    @Published private(set) var activity: [ActivityEntry]?
    /// The target for a document that isn't in a project (projects keep their own).
    @Published var milestone: Milestone?
    /// When the text first changed after the latest snapshot: the start of the stretch of
    /// writing the next snapshot records. Not saved.
    private var firstEditSinceSnapshot: Date?

    /// Snapshots never change, so diffs between two of them can be cached for good.
    private var diffCache: [String: [ProseChange]] = [:]

    /// Automatic snapshots beyond this many are thinned to one per day. Named ones are never pruned.
    static let recentAutomaticSnapshotsKept = 50

    init(title: String = "Untitled") {
        id = UUID()
        self.title = title
        content = ""
        snapshots = []
        darlings = []
        notes = []
        reasons = []
        filedReasons = [:]
        lastModified = Date()
        activity = []
    }

    static func == (lhs: Document, rhs: Document) -> Bool { lhs.id == rhs.id }

    /// Gives an imported copy its own identity, so it can sit alongside the original.
    func assignNewIdentity() {
        id = UUID()
    }

    // MARK: - Snapshots

    var latestNamedSnapshot: Snapshot? { snapshots.last(where: { !$0.isAutomatic }) }

    /// Whether the text has changed since the last named snapshot. The one meaning of
    /// "changed" in the app: the marks, Changes and History say what the changes are, by the same
    /// comparison, and the sidebar's dot and the status line say whether there are any. More or
    /// less space between words isn't a change. Without a named snapshot there is nothing to
    /// have changed since.
    var isChanged: Bool {
        guard let named = latestNamedSnapshot else { return false }
        if let last = lastComparison, last.with == named.id, last.content == content { return last.found }
        let found = ProseDiff.hasChanges(from: named.content, to: content)
        lastComparison = (content, named.id, found)
        return found
    }

    /// What `isChanged` last found, as it is asked for many times between edits.
    private var lastComparison: (content: String, with: UUID, found: Bool)?

    /// The same, for any snapshot the writer chooses to compare the text with.
    func isChanged(since snapshot: Snapshot) -> Bool {
        snapshot.id == latestNamedSnapshot?.id ? isChanged : ProseDiff.hasChanges(from: snapshot.content, to: content)
    }

    /// `isChanged` in words, or nil without a named snapshot.
    var changeStatement: String? { latestNamedSnapshot?.statement(isChanged: isChanged) }

    /// Captures the current text. Automatic snapshots (no name) are skipped when nothing
    /// changed; naming an unchanged automatic snapshot promotes it instead of duplicating it.
    /// - Parameter baseline: the change since the last snapshot isn't writing (the text of
    ///   an import, or a restored version), so Progress counts its length but not its words.
    @discardableResult
    func takeSnapshot(name: String? = nil, note: String = "", baseline: Bool = false) -> Snapshot? {
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let snapshotName: String? = trimmedName.isEmpty ? nil : trimmedName

        // First, even if no snapshot results: settle cuts captured since the last one.
        let confirmed = reconcilePendingDarlings()

        if let latest = snapshots.last, latest.content == content {
            firstEditSinceSnapshot = nil
            guard snapshotName != nil else { return nil }
            if latest.isAutomatic {
                snapshots[snapshots.count - 1].name = snapshotName
                snapshots[snapshots.count - 1].note = note
                settleReasons(with: snapshots[snapshots.count - 1])
                lastModified = Date()
                return snapshots.last
            }
        }
        if snapshots.isEmpty && content.isEmpty && snapshotName == nil { return nil }

        let previous = snapshots.last?.content ?? ""
        let changes = ProseDiff.changes(from: previous, to: content)
        // What restoring a snapshot cut may come straight back with u.
        collectDarlings(from: previous, changes: changes, at: Date(), justConfirmed: confirmed, pending: baseline)
        let snapshot = Snapshot(content: content, name: snapshotName, note: note)
        if activity != nil {
            activity?.append(ActivityLog.entry(changes: changes, date: snapshot.timestamp,
                                               startedAt: firstEditSinceSnapshot,
                                               totalWords: TextUnits(content).words.count,
                                               isBaseline: baseline))
            NotificationCenter.default.post(name: .documentActivityDidChange, object: self)
        }
        firstEditSinceSnapshot = nil
        snapshots.append(snapshot)
        if !snapshot.isAutomatic { settleReasons(with: snapshot) }
        pruneAutomaticSnapshots()
        lastModified = Date()
        return snapshot
    }

    /// The snapshots as plain values, for rebuilding activity off the main thread.
    var snapshotTexts: [ActivityLog.SnapshotText] {
        snapshots.map { ActivityLog.SnapshotText(date: $0.timestamp, content: $0.content, name: $0.name) }
    }

    /// Installs activity rebuilt (by `ActivityLog.rebuild`) from the snapshots up to and
    /// including `lastSnapshotID`, adding entries for any snapshot taken since.
    func setRebuiltActivity(_ entries: [ActivityEntry], through lastSnapshotID: UUID?) {
        guard activity == nil else { return }
        var all = entries
        if let id = lastSnapshotID, let index = snapshots.firstIndex(where: { $0.id == id }) {
            var previous = snapshotTexts[index]
            for snapshot in snapshotTexts.dropFirst(index + 1) {
                all.append(ActivityLog.entry(from: previous, to: snapshot))
                previous = snapshot
            }
        }
        activity = all
        NotificationCenter.default.post(name: .documentActivityDidChange, object: self)
    }

    func namedSnapshot(before snapshot: Snapshot) -> Snapshot? {
        guard let index = snapshots.firstIndex(where: { $0.id == snapshot.id }) else { return nil }
        return snapshots[..<index].last(where: { !$0.isAutomatic })
    }

    /// Changes between two snapshots (`older == nil` means from an empty document).
    func changes(from older: Snapshot?, to newer: Snapshot) -> [ProseChange] {
        let key = "\(older?.id.uuidString ?? "start")>\(newer.id.uuidString)"
        if let cached = diffCache[key] { return cached }
        let result = ProseDiff.changes(from: older?.content ?? "", to: newer.content)
        diffCache[key] = result
        return result
    }

    /// What the writer has changed since their last named checkpoint.
    func changesSinceLastNamedSnapshot() -> [ProseChange] {
        ProseDiff.changes(from: latestNamedSnapshot?.content ?? "", to: content)
    }

    private func pruneAutomaticSnapshots() {
        let automatic = snapshots.indices.filter { snapshots[$0].isAutomatic }
        guard automatic.count > Self.recentAutomaticSnapshotsKept else { return }
        let older = automatic.dropLast(Self.recentAutomaticSnapshotsKept)
        var lastOfDay: [DateComponents: Int] = [:]
        let calendar = Calendar.current
        for i in older {
            lastOfDay[calendar.dateComponents([.year, .month, .day], from: snapshots[i].timestamp)] = i
        }
        let keep = Set(lastOfDay.values)
        let remove = Set(older.filter { !keep.contains($0) })
        guard !remove.isEmpty else { return }
        // Darlings were already collected when each snapshot was taken, so nothing is lost.
        snapshots = snapshots.enumerated().filter { !remove.contains($0.offset) }.map(\.element)
    }

    // MARK: - Darlings

    /// A deliberate cut shorter than this isn't worth keeping (a word or two).
    static let minimumDarlingWords = 3

    /// Called the moment text is cut on purpose (d, c, ⌘X; not backspacing while typing).
    /// The cut is kept straight away, so text written and cut between two snapshots isn't
    /// lost, and is confirmed or dropped at the next snapshot (see `reconcilePendingDarlings`).
    func recordCut(_ text: String) {
        let key = ProseDiff.normalize(text)
        guard ProseDiff.words(key).count >= Self.minimumDarlingWords else { return }
        guard !darlings.contains(where: { ProseDiff.normalize($0.text) == key }) else { return }
        darlings.append(Darling(text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                replacedBy: nil,
                                fingerprint: ProseDiff.fingerprint(kind: .cut, before: text, after: nil),
                                pending: true))
    }

    /// The darlings, without cuts whose text is back in the document. Those are only dropped at
    /// the next snapshot, as the writer may yet cut them again.
    var darlingsOutOfText: [Darling] {
        guard darlings.contains(where: \.isPending) else { return darlings }
        let text = content as NSString
        return darlings.filter { !$0.isPending || text.range(of: $0.text, options: .literal).location == NSNotFound }
    }

    /// Before a snapshot: a pending cut whose text is in the document again was a move
    /// (cut, then put elsewhere) or was undone, so it isn't a darling. The rest are kept.
    /// Returns the ids of those kept, so the snapshot comparison can enrich them.
    private func reconcilePendingDarlings() -> Set<UUID> {
        guard darlings.contains(where: \.isPending) else { return [] }
        let current = ProseDiff.normalize(content)
        var confirmed = Set<UUID>()
        var kept: [Darling] = []
        for var darling in darlings {
            if darling.isPending {
                if current.contains(ProseDiff.normalize(darling.text)) { continue }
                darling.pending = nil
                confirmed.insert(darling.id)
            }
            kept.append(darling)
        }
        darlings = kept
        return confirmed
    }

    /// Adds what the comparison of two snapshots shows was cut or rewritten away.
    /// - Parameter justConfirmed: cuts captured on the spot since the last snapshot. When
    ///   the comparison finds the same text, the existing entry is kept (no duplicate) and
    ///   gains what only the comparison knows: what replaced it, and the change's fingerprint
    ///   (which older files filed its reason under).
    /// - Parameter changes: the comparison of `old` with the new text.
    /// - Parameter pending: confirm or drop them at the next snapshot.
    private func collectDarlings(from old: String, changes: [ProseChange], at date: Date,
                                 justConfirmed: Set<UUID> = [], pending: Bool = false) {
        guard !old.isEmpty else { return }
        var known = darlings.map { ProseDiff.normalize($0.text) }
        let confirmedKeys = darlings.filter { justConfirmed.contains($0.id) }.map { ProseDiff.normalize($0.text) }
        for change in changes {
            guard let lost = change.lostText else { continue }
            let key = ProseDiff.normalize(lost)
            guard !key.isEmpty else { continue }
            if let index = known.firstIndex(of: key) {
                let existing = darlings[index]
                if justConfirmed.contains(existing.id) {
                    darlings[index] = Darling(text: existing.text,
                                              replacedBy: change.kind == .rewritten ? change.after : nil,
                                              fingerprint: change.fingerprint,
                                              cutAt: existing.cutAt, id: existing.id)
                }
                continue
            }
            // Part of a passage that was cut as one piece since the last snapshot.
            if confirmedKeys.contains(where: { $0.contains(key) }) { continue }
            known.append(key)
            darlings.append(Darling(text: lost,
                                    replacedBy: change.kind == .rewritten ? change.after : nil,
                                    fingerprint: change.fingerprint,
                                    cutAt: date, pending: pending ? true : nil))
        }
    }

    // MARK: - Reasons

    private var openReasons: [Reason] { reasons.filter(\.isOpen) }

    /// The reason for each of `changes`, which are the changes since the last named snapshot
    /// (nil where there is none).
    func openReasons(for changes: [ProseChange]) -> [String?] {
        if hasUnanchoredReasons { return oldReasons(for: changes, since: latestNamedSnapshot, in: content) }
        let placed = ReasonPlacement.place(openReasons, on: changes)
        return changes.indices.map { placed[$0].flatMap { ReasonPlacement.joined($0) } }
    }

    /// Gives `change`, one of the `changes` since the last named snapshot, a reason. Blank
    /// text removes the one it has.
    func setReason(_ text: String, for change: ProseChange, among changes: [ProseChange]) {
        guard let index = changes.firstIndex(of: change) else { return }
        anchorOldReasons()
        let current = (ReasonPlacement.place(openReasons, on: changes)[index] ?? []).map(\.id)
        var updated = reasons
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.removeAll { current.contains($0.id) }
        } else if let i = updated.firstIndex(where: { $0.id == current.first }) {
            // Shown as one, so edited into one.
            updated[i].text = text
            updated[i].attach(to: change)
            updated.removeAll { current.dropFirst().contains($0.id) }
        } else {
            updated.append(Reason(text: text, for: change))
        }
        if updated != reasons { reasons = updated }
    }

    /// Gives `change`, which has none, a reason: the first words written in the margin.
    func addReason(_ text: String, for change: ProseChange, id: UUID) {
        anchorOldReasons()
        reasons.append(Reason(text: text, for: change, id: id))
    }

    /// Changes what a reason says, where it is written beside its text. Several shown as one
    /// become one.
    func rewriteReasons(_ ids: [UUID], as text: String) {
        guard let i = reasons.firstIndex(where: { $0.id == ids.first }) else { return }
        var updated = reasons
        updated[i].text = text
        updated.removeAll { ids.dropFirst().contains($0.id) }
        if ReasonPlacement.joined(reasons.filter { ids.contains($0.id) }) != text { reasons = updated }
    }

    func removeReasons(_ ids: [UUID]) {
        guard reasons.contains(where: { ids.contains($0.id) }) else { return }
        reasons.removeAll { ids.contains($0.id) }
    }

    /// The changes a named snapshot settled, with the reason for each, and the reasons whose
    /// changes had been undone by the time it was saved.
    struct SettledChanges {
        var changes: [ProseChange]
        var reasons: [String?]
        var undone: [Reason]
    }

    func settledChanges(in snapshot: Snapshot) -> SettledChanges {
        let previous = namedSnapshot(before: snapshot)
        let changes = changes(from: previous, to: snapshot)
        let saved = reasons.filter { $0.savedWith == snapshot.id }
        let placed = ReasonPlacement.place(saved, on: changes)
        let placedIDs = Set(placed.values.joined().map(\.id))
        var texts = changes.indices.map { placed[$0].flatMap { ReasonPlacement.joined($0) } }
        if hasOldSavedReasons {
            let old = oldReasons(for: changes, since: previous, in: snapshot.content)
            texts = zip(texts, old).map { $0 ?? $1 }
        }
        return SettledChanges(changes: changes, reasons: texts, undone: saved.filter { !placedIDs.contains($0.id) })
    }

    /// Why a darling was cut, as last given.
    func reason(for darling: Darling) -> String? {
        let explaining = reasons.filter { Self.explains($0, darling) }
        guard let last = explaining.first(where: \.isOpen) ?? explaining.last else {
            return filedReasons[darling.fingerprint]
        }
        return ReasonPlacement.joined(explaining.filter { $0.savedWith == last.savedWith })
    }

    private static func explains(_ reason: Reason, _ darling: Darling) -> Bool {
        guard let before = reason.before.map(ProseDiff.normalize) else { return false }
        let lost = ProseDiff.normalize(darling.text)
        return before == lost || ReasonPlacement.isPart(before, lost)
    }

    /// A named snapshot settles its changes, so their reasons stop following the text.
    private func settleReasons(with snapshot: Snapshot) {
        guard reasons.contains(where: \.isOpen) else { return }
        reasons = reasons.map { reason in
            var settled = reason
            if settled.isOpen { settled.savedWith = snapshot.id }
            return settled
        }
    }

    // MARK: Reasons in older files

    /// The reasons of open changes start following their sentences. Called when a document is
    /// opened, before it can be edited; the comparison it needs is made once per document.
    func anchorOldReasons() {
        guard hasUnanchoredReasons else { return }
        hasUnanchoredReasons = false
        let changes = ProseDiff.changes(from: latestNamedSnapshot?.content ?? "", to: content, pairing: .everyWord)
        let anchored = changes.compactMap { change in
            filedReasons[change.fingerprint].map { Reason(text: $0, for: change) }
        }
        if !anchored.isEmpty { reasons += anchored }
    }

    /// Saved reasons get their wording back, worked out off the main thread: it compares every
    /// pair of named snapshots, once per document. Until then they show as they were filed.
    func placeOldSavedReasons() async {
        guard hasOldSavedReasons else { return }
        let filed = filedReasons, versions = namedVersions
        let placed = await Task.detached(priority: .utility) { Reason.saved(filed: filed, versions: versions) }.value
        guard hasOldSavedReasons else { return }
        hasOldSavedReasons = false
        reasons = placed + reasons
    }

    private var namedVersions: [(id: UUID, content: String)] {
        snapshots.filter { !$0.isAutomatic }.map { ($0.id, $0.content) }
    }

    /// The reasons for `changes` straight from an older file, for a document that hasn't been
    /// opened since (its evolution log can be exported from the Library).
    private func oldReasons(for changes: [ProseChange], since older: Snapshot?, in text: String) -> [String?] {
        let filed = filedReasons
        let then = ProseDiff.changes(from: older?.content ?? "", to: text, pairing: .everyWord)
        let old = then.compactMap { change in filed[change.fingerprint].map { Reason(text: $0, for: change) } }
        let placed = ReasonPlacement.place(old, on: changes)
        return changes.indices.map { placed[$0].flatMap { ReasonPlacement.joined($0) } }
    }

    // MARK: - Notes

    func addNote(_ text: String, category: NoteCategory, range: NSRange, id: UUID = UUID()) {
        let ns = content as NSString
        let safe = NSRange(location: min(range.location, ns.length),
                           length: min(range.length, ns.length - min(range.location, ns.length)))
        notes.append(Note(text: text, category: category, range: safe, anchorText: ns.substring(with: safe), id: id))
    }

    func updateNote(_ id: UUID, text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }), notes[i].text != text else { return }
        notes[i].text = text
        notes[i].updatedAt = Date()
    }

    func setCategory(_ id: UUID, _ category: NoteCategory) {
        guard let i = notes.firstIndex(where: { $0.id == id }), notes[i].category != category else { return }
        notes[i].category = category
        notes[i].updatedAt = Date()
    }

    func setResolved(_ id: UUID, _ resolved: Bool) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].resolved = resolved
        notes[i].updatedAt = Date()
    }

    func deleteNote(_ id: UUID) {
        guard notes.contains(where: { $0.id == id }) else { return }
        notes.removeAll { $0.id == id }
    }

    /// Called for every edit to the text (typing, commands, undo, restore), in the
    /// coordinates before the edit, to keep notes and open reasons on their words.
    func applyEdit(location: Int, removed: Int, inserted: Int, newText: String) {
        guard !notes.isEmpty || !reasons.isEmpty else { return }
        let ns = newText as NSString

        var movedNotes = notes
        for i in movedNotes.indices {
            movedNotes[i].range = NoteAnchor.follow(movedNotes[i].range, words: movedNotes[i].anchorText,
                                                    editLocation: location, removed: removed,
                                                    inserted: inserted, in: ns)
        }
        if movedNotes != notes { notes = movedNotes }

        var movedReasons = reasons
        for i in movedReasons.indices where movedReasons[i].isOpen {
            movedReasons[i].follow(editLocation: location, removed: removed, inserted: inserted, in: ns)
        }
        if movedReasons != reasons { reasons = movedReasons }
    }

    /// A note or reason pointing past the end of the text (a hand-edited or damaged file) is
    /// detached rather than left pointing nowhere.
    private func detachOutOfRangeSpans() {
        let length = content.utf16Length
        func inside(_ range: NSRange) -> NSRange {
            range.location <= length && range.length <= length - range.location
                ? range : NSRange(location: min(range.location, length), length: 0)
        }
        for i in notes.indices { notes[i].range = inside(notes[i].range) }
        for i in reasons.indices where reasons[i].isOpen { reasons[i].range = inside(reasons[i].range) }
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case id, title, content, snapshots, darlings, notes, lastModified, groupID, deletedAt
        case activity, milestone
        // The older name and shape stay as they were, so earlier versions of the app can
        // still open the file.
        case filedReasons = "reasons", reasons = "anchoredReasons", savedReasonsPlaced
        case snapshotDraft
    }

    required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled"
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        let storedSnapshots = try c.decodeIfPresent([Snapshot].self, forKey: .snapshots) ?? []
        snapshots = storedSnapshots.sorted { $0.timestamp < $1.timestamp }
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        filedReasons = try c.decodeIfPresent([String: String].self, forKey: .filedReasons) ?? [:]
        let anchored = try c.decodeIfPresent([Reason].self, forKey: .reasons)
        reasons = anchored ?? []
        lastModified = try c.decodeIfPresent(Date.self, forKey: .lastModified) ?? Date()
        groupID = try c.decodeIfPresent(UUID.self, forKey: .groupID)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        darlings = try c.decodeIfPresent([Darling].self, forKey: .darlings) ?? []
        activity = try c.decodeIfPresent([ActivityEntry].self, forKey: .activity)
        milestone = try c.decodeIfPresent(Milestone.self, forKey: .milestone)
        snapshotDraft = try c.decodeIfPresent(SnapshotDraft.self, forKey: .snapshotDraft) ?? SnapshotDraft()
        hasUnanchoredReasons = anchored == nil && !filedReasons.isEmpty
        let placed = try c.decodeIfPresent(Bool.self, forKey: .savedReasonsPlaced) ?? false
        hasOldSavedReasons = !placed && !filedReasons.isEmpty
        detachOutOfRangeSpans()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(content, forKey: .content)
        try c.encode(snapshots, forKey: .snapshots)
        try c.encode(darlings, forKey: .darlings)
        try c.encode(notes, forKey: .notes)
        try c.encode(filedReasons, forKey: .filedReasons)
        // Left out until the old reasons are brought across: the whole library is saved
        // together, so a document can be written many times before it is next opened.
        if !hasUnanchoredReasons { try c.encode(reasons, forKey: .reasons) }
        if !hasOldSavedReasons { try c.encode(true, forKey: .savedReasonsPlaced) }
        try c.encode(lastModified, forKey: .lastModified)
        try c.encodeIfPresent(groupID, forKey: .groupID)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try c.encodeIfPresent(activity, forKey: .activity)
        try c.encodeIfPresent(milestone, forKey: .milestone)
        if !snapshotDraft.isEmpty { try c.encode(snapshotDraft, forKey: .snapshotDraft) }
    }
}
