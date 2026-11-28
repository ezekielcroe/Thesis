// Velocity.swift — Thesis
// Writing velocity from the activity log (Model/Activity.swift): words added and cut per
// day, how much of the work is revision, what kind of revision, sessions and a rough
// words-per-hour, and when a milestone will be reached at the pace so far.
//
// Everything here is plain arithmetic on values, independent of the UI, and takes the
// calendar and "now" as parameters so it can be tested with fixed dates.

import Foundation

nonisolated enum Velocity {

    /// A gap longer than this between two stretches of writing starts a new session.
    static let sessionGap: TimeInterval = 30 * 60

    // MARK: - Days

    struct Day: Identifiable, Equatable, Sendable {
        let date: Date              // start of the day
        var added = 0
        var cut = 0
        var byKind = ChangeWords()
        var id: Date { date }
        var net: Int { added - cut }
    }

    /// One entry per day with writing (baselines excluded), oldest first.
    static func days(_ entries: [ActivityEntry], calendar: Calendar) -> [Day] {
        var byDay: [Date: Day] = [:]
        for entry in entries where !entry.isBaseline {
            let day = calendar.startOfDay(for: entry.date)
            var d = byDay[day] ?? Day(date: day)
            d.added += entry.wordsAdded
            d.cut += entry.wordsCut
            d.byKind = d.byKind + entry.byKind
            byDay[day] = d
        }
        return byDay.values.filter { $0.byKind.total > 0 || $0.added + $0.cut > 0 }.sorted { $0.date < $1.date }
    }

    /// The combined length of several documents at the end of each day on which any of
    /// them has an entry (baselines included), oldest first.
    static func totals(_ documents: [[ActivityEntry]], calendar: Calendar) -> [(date: Date, words: Int)] {
        let sorted = documents.map { $0.sorted { $0.date < $1.date } }
        let days = Set(sorted.flatMap { $0.map { calendar.startOfDay(for: $0.date) } }).sorted()
        var next = Array(repeating: 0, count: sorted.count)
        var latest = Array(repeating: 0, count: sorted.count)
        var result: [(date: Date, words: Int)] = []
        for day in days {
            guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            for i in sorted.indices {
                while next[i] < sorted[i].count, sorted[i][next[i]].date < end {
                    latest[i] = sorted[i][next[i]].totalWords
                    next[i] += 1
                }
            }
            result.append((day, latest.reduce(0, +)))
        }
        return result
    }

    // MARK: - Sessions

    struct Session: Equatable, Sendable {
        var start: Date
        var end: Date
        var added: Int
        var cut: Int
        var duration: TimeInterval { end.timeIntervalSince(start) }
    }

    /// Stretches of writing, worked out from snapshot times: each entry covers the time
    /// from the first edit after the previous snapshot to its own snapshot, and entries
    /// less than `sessionGap` apart belong to one session.
    static func sessions(_ entries: [ActivityEntry]) -> [Session] {
        var result: [Session] = []
        for entry in entries.filter({ !$0.isBaseline }).sorted(by: { $0.date < $1.date }) {
            let start = min(entry.startedAt ?? entry.date, entry.date)
            if var current = result.last, start.timeIntervalSince(current.end) <= sessionGap {
                current.start = min(current.start, start)
                current.end = max(current.end, entry.date)
                current.added += entry.wordsAdded
                current.cut += entry.wordsCut
                result[result.count - 1] = current
            } else {
                result.append(Session(start: start, end: entry.date, added: entry.wordsAdded, cut: entry.wordsCut))
            }
        }
        return result
    }

    /// Words added per hour over sessions whose length is known (at least a minute), or
    /// nil if there's under a quarter of an hour of them. Rough: snapshot times show when
    /// writing happened, not every pause within it.
    static func wordsPerHour(_ sessions: [Session]) -> Double? {
        let timed = sessions.filter { $0.duration >= 60 }
        let hours = timed.map(\.duration).reduce(0, +) / 3600
        guard hours >= 0.25 else { return nil }
        return Double(timed.map(\.added).reduce(0, +)) / hours
    }

    // MARK: - What kind of work

    enum Phase: String, Sendable {
        case idle, drafting, lineEditing, rewriting, restructuring, cutting, mixed

        var title: String {
            switch self {
            case .idle: return "No writing yet"
            case .drafting: return "Drafting"
            case .lineEditing: return "Line editing"
            case .rewriting: return "Rewriting"
            case .restructuring: return "Restructuring"
            case .cutting: return "Cutting"
            case .mixed: return "Drafting and revising"
            }
        }

        var detail: String {
            switch self {
            case .idle: return "Nothing written in this period."
            case .drafting: return "Mostly new sentences."
            case .lineEditing: return "Mostly adjusting the wording of sentences."
            case .rewriting: return "Mostly replacing sentences with new ones."
            case .restructuring: return "Mostly moving sentences and paragraphs."
            case .cutting: return "Mostly taking sentences out."
            case .mixed: return "No single kind of change dominates."
            }
        }
    }

    /// The kind of change that touched the most words, if it touched at least 45% of them.
    static func phase(_ kinds: ChangeWords) -> Phase {
        guard kinds.total > 0 else { return .idle }
        let candidates: [(Phase, Int)] = [(.drafting, kinds.added), (.lineEditing, kinds.reworded),
                                          (.rewriting, kinds.rewritten), (.restructuring, kinds.moved),
                                          (.cutting, kinds.cut)]
        let top = candidates.max { $0.1 < $1.1 }!
        return Double(top.1) / Double(kinds.total) >= 0.45 ? top.0 : .mixed
    }

    // MARK: - A period

    struct Summary: Equatable, Sendable {
        var added = 0
        var cut = 0
        var byKind = ChangeWords()
        var writingDays = 0
        var sessions: [Session] = []
        var wordsPerHour: Double?

        var net: Int { added - cut }
        /// Words cut for every word added (0.42: for every 100 words written, 42 were cut).
        var revisionRatio: Double? { added > 0 ? Double(cut) / Double(added) : nil }
        var phase: Phase { Velocity.phase(byKind) }
    }

    /// Everything from `since` on (nil: all time).
    static func summary(_ entries: [ActivityEntry], since: Date?, calendar: Calendar) -> Summary {
        let inPeriod = since.map { start in entries.filter { $0.date >= start } } ?? entries
        let days = self.days(inPeriod, calendar: calendar)
        var summary = Summary()
        for day in days {
            summary.added += day.added
            summary.cut += day.cut
            summary.byKind = summary.byKind + day.byKind
        }
        summary.writingDays = days.count
        summary.sessions = sessions(inPeriod)
        summary.wordsPerHour = wordsPerHour(summary.sessions)
        return summary
    }

    // MARK: - Pace and projection

    struct Pace: Equatable, Sendable {
        /// Net words (added minus cut) on an average writing day.
        let netPerWritingDay: Double
        /// How many days a week there is any writing.
        let writingDaysPerWeek: Double
        let writingDays: Int
    }

    /// Pace over the last `writingDays` writing days (nil: all of them), counting the
    /// calendar from the first of those days to today (at least a week).
    static func pace(_ days: [Day], lastWritingDays: Int? = nil, now: Date, calendar: Calendar) -> Pace? {
        let considered = lastWritingDays.map { Array(days.suffix($0)) } ?? days
        guard let first = considered.first else { return nil }
        let today = calendar.startOfDay(for: now)
        let span = (calendar.dateComponents([.day], from: first.date, to: today).day ?? 0) + 1
        let net = considered.map(\.net).reduce(0, +)
        return Pace(netPerWritingDay: Double(net) / Double(considered.count),
                    writingDaysPerWeek: Double(considered.count) * 7 / Double(max(7, span)),
                    writingDays: considered.count)
    }

    struct Projection: Equatable, Sendable {
        enum Status: Equatable, Sendable {
            case reached            // the target is met
            case projected          // a finish date, no deadline
            case onTrack            // every projection is before the deadline
            case atRisk             // some projections are after it
            case behind             // every projection is after it
            case pastDeadline       // the deadline has gone and the target isn't met
            case noForwardPace      // the text isn't growing (e.g. a cutting phase)
            case noHistory          // nothing written yet to work from
        }
        let remainingWords: Int
        /// Earliest and latest likely finish, from the different paces.
        let finish: ClosedRange<Date>?
        /// Net words a writing day needed to meet the deadline, at the usual days a week.
        let neededPerWritingDay: Int?
        let status: Status
    }

    /// When `milestone` will be reached at each of `paces` (typically recent and all-time).
    static func projection(currentWords: Int, milestone: Milestone, paces: [Pace],
                           now: Date, calendar: Calendar) -> Projection {
        let remaining = max(0, milestone.targetWords - currentWords)
        let today = calendar.startOfDay(for: now)
        guard remaining > 0 else {
            return Projection(remainingWords: 0, finish: nil, neededPerWritingDay: nil, status: .reached)
        }

        let dates = paces.compactMap { pace -> Date? in
            guard pace.netPerWritingDay > 0, pace.writingDaysPerWeek > 0 else { return nil }
            let writingDays = Double(remaining) / pace.netPerWritingDay
            let calendarDays = writingDays * 7 / pace.writingDaysPerWeek
            return calendar.date(byAdding: .day, value: Int(calendarDays.rounded(.up)), to: today)
        }
        let finish = dates.min().flatMap { low in dates.max().map { low...$0 } }

        var needed: Int?
        var daysLeft: Int?
        if let deadline = milestone.deadline {
            let left = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: deadline)).day ?? 0
            daysLeft = left
            if left > 0 {
                let perWeek = paces.first.map { max(1, $0.writingDaysPerWeek) } ?? 7
                let writingDaysLeft = max(1, Double(left) * perWeek / 7)
                needed = Int((Double(remaining) / writingDaysLeft).rounded(.up))
            }
        }

        let status: Projection.Status
        if let left = daysLeft, left <= 0 {
            status = .pastDeadline
        } else if let finish = finish {
            if let deadline = milestone.deadline.map({ calendar.startOfDay(for: $0) }) {
                status = finish.upperBound <= deadline ? .onTrack : (finish.lowerBound <= deadline ? .atRisk : .behind)
            } else {
                status = .projected
            }
        } else {
            status = paces.isEmpty ? .noHistory : .noForwardPace
        }
        return Projection(remainingWords: remaining, finish: finish, neededPerWritingDay: needed, status: status)
    }
}
