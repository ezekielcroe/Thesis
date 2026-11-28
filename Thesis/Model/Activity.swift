// Activity.swift — Thesis
// What each snapshot records about the writing that led up to it: words added and cut,
// what kind of change they were, and when that stretch of writing began. This is the
// raw material for Progress (Core/Velocity.swift).
//
// Snapshots themselves are thinned over time (Document.recentAutomaticSnapshotsKept);
// these entries are a few numbers each and are kept for good, so pace and sessions can
// still be worked out long after the snapshots that produced them are gone.

import Foundation

/// Words touched by each kind of change. Reworded sentences count only the words that
/// changed; rewritten ones count the words of both versions.
nonisolated struct ChangeWords: Codable, Equatable, Sendable {
    var added = 0
    var cut = 0
    var reworded = 0
    var rewritten = 0
    var moved = 0

    var total: Int { added + cut + reworded + rewritten + moved }

    static func + (a: ChangeWords, b: ChangeWords) -> ChangeWords {
        ChangeWords(added: a.added + b.added, cut: a.cut + b.cut, reworded: a.reworded + b.reworded,
                    rewritten: a.rewritten + b.rewritten, moved: a.moved + b.moved)
    }
}

nonisolated struct ActivityEntry: Codable, Equatable, Sendable {
    /// When the snapshot was taken.
    let date: Date
    /// When the text first changed after the previous snapshot. nil for entries rebuilt
    /// from old snapshots, where that wasn't recorded.
    let startedAt: Date?
    /// Words written, including the new words of reworded and rewritten sentences.
    let wordsAdded: Int
    /// Words taken out, including the old words of reworded and rewritten sentences.
    let wordsCut: Int
    /// The document's length after this snapshot.
    let totalWords: Int
    let byKind: ChangeWords
    /// Sets the word count without counting as writing: the text that came with an
    /// import, or an older version brought back by Restore.
    let isBaseline: Bool

    var netWords: Int { wordsAdded - wordsCut }
}

/// A target for a project (or a document of its own): "First draft, 80,000 words by 1 June".
nonisolated struct Milestone: Codable, Equatable, Sendable {
    var name: String
    var targetWords: Int
    var deadline: Date?
}

nonisolated enum ActivityLog {

    /// The text of a snapshot, as a plain value that can be worked on off the main thread.
    struct SnapshotText: Sendable {
        let date: Date
        let content: String
        let name: String?
    }

    static func entry(changes: [ProseChange], date: Date, startedAt: Date?,
                      totalWords: Int, isBaseline: Bool) -> ActivityEntry {
        var added = 0, cut = 0
        var kinds = ChangeWords()
        for change in changes {
            let before = ProseDiff.words(change.before ?? "").count
            let after = ProseDiff.words(change.after ?? "").count
            switch change.kind {
            case .added:
                added += after
                kinds.added += after
            case .cut:
                cut += before
                kinds.cut += before
            case .reworded:
                var gained = 0, lost = 0
                for part in change.wordDiff {
                    switch part.kind {
                    case .added: gained += ProseDiff.words(part.text).count
                    case .removed: lost += ProseDiff.words(part.text).count
                    case .same: break
                    }
                }
                added += gained
                cut += lost
                kinds.reworded += gained + lost
            case .rewritten:
                added += after
                cut += before
                kinds.rewritten += after + before
            case .moved:
                kinds.moved += after
            }
        }
        return ActivityEntry(date: date, startedAt: startedAt, wordsAdded: added, wordsCut: cut,
                             totalWords: totalWords, byKind: kinds, isBaseline: isBaseline)
    }

    /// The entry for going from `older` (nil: an empty document) to `newer`. A document's
    /// first snapshot is a baseline when it is the text an import brought in.
    static func entry(from older: SnapshotText?, to newer: SnapshotText) -> ActivityEntry {
        let changes = ProseDiff.changes(from: older?.content ?? "", to: newer.content)
        let isImport = older == nil && newer.name == Snapshot.importedName
        return entry(changes: changes, date: newer.date, startedAt: nil,
                     totalWords: TextUnits(newer.content).words.count, isBaseline: isImport)
    }

    /// Entries for a document's snapshots, for files saved before activity was recorded.
    /// Slow for long histories (a comparison per snapshot): run it off the main thread.
    static func rebuild(_ snapshots: [SnapshotText]) -> [ActivityEntry] {
        var entries: [ActivityEntry] = []
        var previous: SnapshotText?
        for snapshot in snapshots {
            entries.append(entry(from: previous, to: snapshot))
            previous = snapshot
        }
        return entries
    }
}

/// What a Progress window covers: a project (all its documents), or a document that
/// isn't in a project.
nonisolated enum ProgressScope: Codable, Hashable, Sendable {
    case project(UUID)
    case document(UUID)
}

extension Notification.Name {
    /// Posted (object: the Document) when a document's activity log changes.
    static let documentActivityDidChange = Notification.Name("documentActivityDidChange")
}
