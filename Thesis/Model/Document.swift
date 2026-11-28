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
    /// Why a change was made, keyed by `ProseChange.fingerprint`.
    @Published private(set) var reasons: [String: String]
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
        reasons = [:]
        lastModified = Date()
        activity = []
    }

    static func == (lhs: Document, rhs: Document) -> Bool { lhs.id == rhs.id }

    /// Gives an imported copy its own identity, so it can sit alongside the original.
    func assignNewIdentity() {
        id = UUID()
    }

    // MARK: - Snapshots

    var latestSnapshot: Snapshot? { snapshots.last }
    var latestNamedSnapshot: Snapshot? { snapshots.last(where: { !$0.isAutomatic }) }
    var hasUnsnapshottedChanges: Bool { content != (latestSnapshot?.content ?? "") }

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
                lastModified = Date()
                return snapshots.last
            }
        }
        if snapshots.isEmpty && content.isEmpty && snapshotName == nil { return nil }

        let previous = snapshots.last?.content ?? ""
        let changes = ProseDiff.changes(from: previous, to: content)
        collectDarlings(from: previous, changes: changes, at: Date(), justConfirmed: confirmed)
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
    ///   gains what only the comparison knows: what replaced it, and the change's fingerprint,
    ///   which is what a reason given in the review sheet is filed under.
    /// - Parameter changes: the comparison of `old` with the new text.
    private func collectDarlings(from old: String, changes: [ProseChange], at date: Date,
                                 justConfirmed: Set<UUID> = []) {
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
                                    cutAt: date))
        }
    }

    // MARK: - Reasons

    func reason(for fingerprint: String) -> String? { reasons[fingerprint] }

    func setReason(_ text: String, for fingerprint: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            reasons[fingerprint] = nil
        } else {
            reasons[fingerprint] = text
        }
    }

    // MARK: - Notes

    func addNote(_ text: String, category: NoteCategory, range: NSRange) {
        let ns = content as NSString
        let safe = NSRange(location: min(range.location, ns.length),
                           length: min(range.length, ns.length - min(range.location, ns.length)))
        notes.append(Note(text: text, category: category, range: safe, anchorText: ns.substring(with: safe)))
    }

    func updateNote(_ id: UUID, text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].text = text
        notes[i].updatedAt = Date()
    }

    func setResolved(_ id: UUID, _ resolved: Bool) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].resolved = resolved
        notes[i].updatedAt = Date()
    }

    func deleteNote(_ id: UUID) {
        notes.removeAll { $0.id == id }
    }

    /// Called for every edit to the text (typing, commands, undo, restore), in the
    /// coordinates before the edit, to keep notes attached to their words.
    func applyEdit(location: Int, removed: Int, inserted: Int, newText: String) {
        guard !notes.isEmpty else { return }
        let ns = newText as NSString
        let oldLength = ns.length - inserted + removed

        // Whole text replaced (restoring a snapshot): find each note's words again.
        if location == 0 && removed == oldLength && removed > 0 {
            var updated = notes
            for i in updated.indices {
                updated[i].range = NoteAnchor.find(updated[i].anchorText, in: ns, near: updated[i].location)
                    ?? NSRange(location: min(updated[i].location, ns.length), length: 0)
            }
            if updated != notes { notes = updated }
            return
        }

        var updated = notes
        for i in updated.indices {
            var range = NoteAnchor.adjust(updated[i].range, editLocation: location, removed: removed, inserted: inserted)
            // Detached notes reattach if their words come back (undo, put).
            if range.length == 0 && inserted > 0 && !updated[i].anchorText.isEmpty {
                let window = updated[i].anchorText.utf16Length
                let start = max(0, location - window)
                let end = min(ns.length, location + inserted + window)
                let found = ns.range(of: updated[i].anchorText, options: [],
                                     range: NSRange(location: start, length: end - start))
                if found.location != NSNotFound { range = found }
            }
            updated[i].range = range
        }
        if updated != notes { notes = updated }
    }

    /// A note pointing past the end of the text (a hand-edited or damaged file) is
    /// detached rather than left pointing nowhere.
    private func detachOutOfRangeNotes() {
        let length = content.utf16Length
        for i in notes.indices where NSMaxRange(notes[i].range) > length {
            notes[i].range = NSRange(location: min(notes[i].location, length), length: 0)
        }
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case id, title, content, snapshots, darlings, notes, reasons, lastModified, groupID, deletedAt
        case activity, milestone
    }

    required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled"
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        let storedSnapshots = try c.decodeIfPresent([Snapshot].self, forKey: .snapshots) ?? []
        snapshots = storedSnapshots.sorted { $0.timestamp < $1.timestamp }
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        reasons = try c.decodeIfPresent([String: String].self, forKey: .reasons) ?? [:]
        lastModified = try c.decodeIfPresent(Date.self, forKey: .lastModified) ?? Date()
        groupID = try c.decodeIfPresent(UUID.self, forKey: .groupID)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        darlings = try c.decodeIfPresent([Darling].self, forKey: .darlings) ?? []
        activity = try c.decodeIfPresent([ActivityEntry].self, forKey: .activity)
        milestone = try c.decodeIfPresent(Milestone.self, forKey: .milestone)
        detachOutOfRangeNotes()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(content, forKey: .content)
        try c.encode(snapshots, forKey: .snapshots)
        try c.encode(darlings, forKey: .darlings)
        try c.encode(notes, forKey: .notes)
        try c.encode(reasons, forKey: .reasons)
        try c.encode(lastModified, forKey: .lastModified)
        try c.encodeIfPresent(groupID, forKey: .groupID)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try c.encodeIfPresent(activity, forKey: .activity)
        try c.encodeIfPresent(milestone, forKey: .milestone)
    }
}
