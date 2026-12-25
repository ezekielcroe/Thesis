// Timeline.swift — Thesis
// What has happened to a document, newest first: its snapshots, the text cut from it, and the
// notes that are finished with. HistoryPanel.swift shows it.

import Foundation

/// What the History panel shows.
enum HistoryFilter: String, CaseIterable, Identifiable {
    case everything, versions, darlings, notes

    var id: String { rawValue }

    var title: String { rawValue.capitalized }
}

enum TimelineRow: Identifiable, Equatable {
    case named(Snapshot)
    /// Automatic snapshots with no named one between them, newest first.
    case automatic([Snapshot])
    case darling(Darling)
    case note(Note)

    var id: String {
        switch self {
        case .named(let snapshot): return snapshot.id.uuidString
        // By its oldest, so the row stays the same one as more are taken.
        case .automatic(let run): return "automatic-" + (run.last?.id.uuidString ?? "")
        case .darling(let darling): return darling.id.uuidString
        case .note(let note): return note.id.uuidString
        }
    }

    /// When it happened: for a run, when the newest was taken.
    var date: Date {
        switch self {
        case .named(let snapshot): return snapshot.timestamp
        case .automatic(let run): return run.first?.timestamp ?? .distantPast
        case .darling(let darling): return darling.cutAt
        case .note(let note): return note.updatedAt
        }
    }

    /// What was cut on the way to a snapshot is below it, though files keep both to the second.
    fileprivate var isSnapshot: Bool {
        switch self {
        case .named, .automatic: return true
        case .darling, .note: return false
        }
    }
}

enum Timeline {
    static func rows(for document: Document, showing filter: HistoryFilter = .everything) -> [TimelineRow] {
        switch filter {
        case .everything:
            // Open notes are beside the text.
            let finished = document.notes.filter { $0.resolved || $0.isDetached }
            return newestFirst(snapshotRows(document.snapshots)
                               + document.darlingsOutOfText.reversed().map(TimelineRow.darling)
                               + finished.reversed().map(TimelineRow.note))
        case .versions:
            return snapshotRows(document.snapshots)
        case .darlings:
            return newestFirst(document.darlingsOutOfText.reversed().map(TimelineRow.darling))
        case .notes:
            // What there is still to do comes first, in the order of the text.
            let open = document.notes.filter { !$0.resolved }.sorted { $0.location < $1.location }
            return open.map(TimelineRow.note)
                + newestFirst(document.notes.filter(\.resolved).reversed().map(TimelineRow.note))
        }
    }

    private static func snapshotRows(_ snapshots: [Snapshot]) -> [TimelineRow] {
        var rows: [TimelineRow] = []
        var run: [Snapshot] = []
        for snapshot in snapshots.reversed() {
            if snapshot.isAutomatic {
                run.append(snapshot)
            } else {
                if !run.isEmpty { rows.append(.automatic(run)); run = [] }
                rows.append(.named(snapshot))
            }
        }
        if !run.isEmpty { rows.append(.automatic(run)) }
        return rows
    }

    /// Rows of the same moment keep the order they were given in, after any snapshot.
    private static func newestFirst(_ rows: [TimelineRow]) -> [TimelineRow] {
        rows.enumerated().sorted { a, b in
            if a.element.date != b.element.date { return a.element.date > b.element.date }
            if a.element.isSnapshot != b.element.isSnapshot { return a.element.isSnapshot }
            return a.offset < b.offset
        }.map(\.element)
    }
}
