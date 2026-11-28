// ProgressWindow.swift — Thesis
// Writing velocity for a project (or a document of its own): words added and cut, how
// much is revision and of what kind, sessions, and when the milestone will be reached.
// Opened with :progress, the Progress button above the editor, or right-click ▸ Progress….

import SwiftUI
import Charts

// MARK: - The report (worked out off the main thread)

nonisolated enum ProgressPeriod: String, CaseIterable, Identifiable, Sendable {
    case week, month, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        case .all: return "All time"
        }
    }

    func start(now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .week: return calendar.date(byAdding: .day, value: -6, to: today)
        case .month: return calendar.date(byAdding: .day, value: -29, to: today)
        case .all: return nil
        }
    }
}

nonisolated struct ProgressInput: Sendable {
    struct Doc: Sendable {
        let id: UUID
        let title: String
        let content: String
        let activity: [ActivityEntry]
        let checkpoints: [ProgressReport.Checkpoint]
    }
    let documents: [Doc]
    let milestone: Milestone?
    let period: ProgressPeriod
    let now: Date
}

nonisolated struct ProgressReport: Sendable {
    struct Checkpoint: Identifiable, Sendable {
        let id: UUID
        let date: Date
        let document: String
        let name: String
        let note: String
    }
    struct DocumentShare: Identifiable, Sendable {
        let id: UUID
        let title: String
        let added: Int
        let cut: Int
    }
    struct TotalPoint: Identifiable, Sendable {
        let date: Date
        let words: Int
        var id: Date { date }
    }

    var currentWords = 0
    var hasActivity = false
    var summary = Velocity.Summary()
    var days: [Velocity.Day] = []
    var totals: [TotalPoint] = []
    var recentPace: Velocity.Pace?
    var overallPace: Velocity.Pace?
    var projection: Velocity.Projection?
    var documents: [DocumentShare] = []
    var checkpoints: [Checkpoint] = []

    /// Recent pace is the last this many writing days.
    static let recentWritingDays = 14

    static func build(_ input: ProgressInput, calendar: Calendar) -> ProgressReport {
        var report = ProgressReport()
        let all = input.documents.flatMap(\.activity)
        let start = input.period.start(now: input.now, calendar: calendar)

        report.currentWords = input.documents.map { TextUnits($0.content).words.count }.reduce(0, +)
        report.hasActivity = all.contains { !$0.isBaseline }
        report.summary = Velocity.summary(all, since: start, calendar: calendar)
        report.days = Velocity.days(start.map { s in all.filter { $0.date >= s } } ?? all, calendar: calendar)
        report.totals = Velocity.totals(input.documents.map(\.activity), calendar: calendar)
            .map { TotalPoint(date: $0.date, words: $0.words) }

        let allDays = Velocity.days(all, calendar: calendar)
        report.recentPace = Velocity.pace(allDays, lastWritingDays: recentWritingDays, now: input.now, calendar: calendar)
        report.overallPace = Velocity.pace(allDays, now: input.now, calendar: calendar)
        if let milestone = input.milestone {
            let paces = [report.recentPace, report.overallPace].compactMap { $0 }
            report.projection = Velocity.projection(currentWords: report.currentWords, milestone: milestone,
                                                    paces: paces, now: input.now, calendar: calendar)
        }

        report.documents = input.documents.map { doc in
            let s = Velocity.summary(doc.activity, since: start, calendar: calendar)
            return DocumentShare(id: doc.id, title: doc.title, added: s.added, cut: s.cut)
        }
        report.checkpoints = input.documents.flatMap(\.checkpoints)
            .filter { start == nil || $0.date >= start! }
            .sorted { $0.date > $1.date }
        return report
    }
}

// MARK: - The window

struct ProgressWindow: View {
    static let windowID = "progress"
    let scope: ProgressScope
    @EnvironmentObject private var manager: DocumentManager
    @AppStorage("progress.period") private var period: ProgressPeriod = .month
    @State private var report: ProgressReport?
    @State private var revision = 0
    @State private var documentsBeingRead = 0
    @State private var editingMilestone = false

    private struct RefreshKey: Equatable {
        let scope: ProgressScope
        let period: ProgressPeriod
        let revision: Int
        let milestone: Milestone?
        let documentIDs: [UUID]
    }

    var body: some View {
        Group {
            if let title = manager.title(of: scope) {
                ScrollView { content(title: title).padding(24) }
                    .navigationTitle("Progress — \(title)")
            } else {
                Text("This project or document no longer exists.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle("Progress")
            }
        }
        .frame(minWidth: 640, minHeight: 520)
        .task(id: scope) { await readMissingHistory() }
        .task(id: RefreshKey(scope: scope, period: period, revision: revision,
                             milestone: manager.milestone(for: scope),
                             documentIDs: manager.documents(in: scope).map(\.id))) {
            await refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .documentActivityDidChange)) { note in
            guard let doc = note.object as? Document,
                  manager.documents(in: scope).contains(where: { $0 === doc }) else { return }
            revision += 1
        }
        .sheet(isPresented: $editingMilestone) {
            MilestoneSheet(milestone: manager.milestone(for: scope),
                           currentWords: report?.currentWords ?? 0) { manager.setMilestone($0, for: scope) }
        }
    }

    // MARK: Loading

    /// Documents saved before activity was recorded get it rebuilt from their snapshots.
    private func readMissingHistory() async {
        let missing = manager.documents(in: scope).filter { $0.activity == nil }
        documentsBeingRead = missing.count
        for doc in missing {
            let texts = doc.snapshotTexts
            let lastID = doc.snapshots.last?.id
            let entries = await Task.detached(priority: .userInitiated) { ActivityLog.rebuild(texts) }.value
            doc.setRebuiltActivity(entries, through: lastID)
            documentsBeingRead -= 1
        }
    }

    private func refresh() async {
        let docs = manager.documents(in: scope)
        let input = ProgressInput(
            documents: docs.map { doc in
                let title = doc.title.isEmpty ? "Untitled" : doc.title
                return ProgressInput.Doc(
                    id: doc.id, title: title, content: doc.content, activity: doc.activity ?? [],
                    checkpoints: doc.snapshots.filter { !$0.isAutomatic }.map {
                        ProgressReport.Checkpoint(id: $0.id, date: $0.timestamp, document: title,
                                                  name: $0.name ?? "", note: $0.note)
                    })
            },
            milestone: manager.milestone(for: scope), period: period, now: Date())
        let built = await Task.detached(priority: .userInitiated) {
            ProgressReport.build(input, calendar: .current)
        }.value
        if !Task.isCancelled { report = built }
    }

    // MARK: Layout

    @ViewBuilder
    private func content(title: String) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title.weight(.semibold))
                if let report {
                    let count = manager.documents(in: scope).count
                    Text("\(count) \(count == 1 ? "document" : "documents") · \(report.currentWords.formatted()) words")
                        .foregroundColor(.secondary)
                }
            }

            if documentsBeingRead > 0 {
                Label("Reading your snapshot history to work out past progress…", systemImage: "clock.arrow.circlepath")
                    .foregroundColor(.secondary)
            }

            if let report {
                milestoneSection(report)
                if report.hasActivity {
                    Picker("Period", selection: $period) {
                        ForEach(ProgressPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 360)
                    figures(report.summary)
                    dailyChart(report)
                    totalsChart(report)
                    if report.documents.count > 1 { focus(report) }
                    checkpoints(report)
                    explanation
                } else if documentsBeingRead == 0 {
                    Text("No writing recorded yet. Every snapshot records the words you add and cut; write for a while and your pace appears here.")
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    // MARK: Milestone

    @ViewBuilder
    private func milestoneSection(_ report: ProgressReport) -> some View {
        let milestone = manager.milestone(for: scope)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(milestone?.name ?? "Milestone").font(.headline)
                Spacer()
                Button(milestone == nil ? "Set Milestone…" : "Edit Milestone…") { editingMilestone = true }
            }
            if let milestone, let projection = report.projection {
                let fraction = min(1, Double(report.currentWords) / Double(max(1, milestone.targetWords)))
                ProgressView(value: fraction)
                Text("\(report.currentWords.formatted()) of \(milestone.targetWords.formatted()) words (\(Int((fraction * 100).rounded()))%)")
                    .font(.callout)
                Text(Self.projectionText(projection, milestone: milestone, recent: report.recentPace))
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Set a target word count, and a deadline if you have one, to see when you're likely to reach it at your pace so far.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    static func projectionText(_ p: Velocity.Projection, milestone: Milestone, recent: Velocity.Pace?) -> String {
        func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
        let deadline = milestone.deadline.map(day)
        var finish = ""
        if let range = p.finish {
            finish = range.lowerBound == range.upperBound
                ? "around \(day(range.lowerBound))"
                : "between \(day(range.lowerBound)) and \(day(range.upperBound))"
        }
        let pace = recent.map {
            " Recently you've averaged \(Int($0.netPerWritingDay.rounded()).formatted()) net words a writing day, writing \(String(format: "%.1f", $0.writingDaysPerWeek)) days a week."
        } ?? ""
        let needed = p.neededPerWritingDay.map { " To make it, aim for about \($0.formatted()) net words a writing day." } ?? ""
        let remaining = p.remainingWords.formatted()

        switch p.status {
        case .reached:
            return "Reached. The text is at or past the target."
        case .projected:
            return "\(remaining) words to go. At your pace you'd reach it \(finish).\(pace)"
        case .onTrack:
            return "\(remaining) words to go. At your pace you'd reach it \(finish), before your deadline of \(deadline ?? "").\(pace)"
        case .atRisk:
            return "\(remaining) words to go. At your pace you'd reach it \(finish); your deadline of \(deadline ?? "") falls in that range.\(needed)\(pace)"
        case .behind:
            return "\(remaining) words to go. At your pace you'd reach it \(finish), after your deadline of \(deadline ?? "").\(needed)\(pace)"
        case .pastDeadline:
            return "The deadline (\(deadline ?? "")) has passed with \(remaining) words to go. Edit the milestone to set a new one."
        case .noForwardPace:
            return "\(remaining) words to go. The text hasn't been growing lately (more cut than added), so there's no finish date to project. That's normal while revising."
        case .noHistory:
            return "\(remaining) words to go. Write for a few days and a projected finish date appears here."
        }
    }

    // MARK: Figures

    private func figures(_ s: Velocity.Summary) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .topLeading)],
                  alignment: .leading, spacing: 12) {
            figure("Words added", s.added.formatted())
            figure("Words cut", s.cut.formatted())
            figure("Net", (s.net > 0 ? "+" : "") + s.net.formatted())
            figure("Revision ratio",
                   s.revisionRatio.map { "\(Int(($0 * 100).rounded()))%" } ?? "—",
                   s.revisionRatio.map { "Cut \(Int(($0 * 100).rounded())) for every 100 written" })
            figure("Kind of work", s.phase.title, s.phase.detail)
            figure("Writing days", "\(s.writingDays)")
            figure("Sessions", "\(s.sessions.count)", typicalSession(s.sessions))
            figure("Words per hour", s.wordsPerHour.map { Int($0.rounded()).formatted() } ?? "—",
                   "Rough, from snapshot times")
        }
    }

    private func figure(_ label: String, _ value: String, _ detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title2.monospacedDigit())
            if let detail {
                Text(detail).font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private func typicalSession(_ sessions: [Velocity.Session]) -> String? {
        let lengths = sessions.map(\.duration).filter { $0 >= 60 }.sorted()
        guard !lengths.isEmpty else { return nil }
        let median = lengths[lengths.count / 2]
        return "Typically \(Duration.seconds(median).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))"
    }

    // MARK: Charts

    private func dailyChart(_ report: ProgressReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Words added and cut each day").font(.headline)
            Chart {
                ForEach(report.days) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Words", day.added))
                        .foregroundStyle(by: .value("Change", "Added"))
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Words", -day.cut))
                        .foregroundStyle(by: .value("Change", "Cut"))
                }
            }
            .chartForegroundStyleScale(["Added": Color.green.opacity(0.75), "Cut": Color.red.opacity(0.6)])
            .frame(height: 200)
        }
    }

    private func totalsChart(_ report: ProgressReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Length over time").font(.headline)
            Chart {
                ForEach(report.totals) { point in
                    LineMark(x: .value("Day", point.date, unit: .day), y: .value("Words", point.words))
                        .interpolationMethod(.stepEnd)
                }
                if let target = manager.milestone(for: scope)?.targetWords {
                    RuleMark(y: .value("Target", target))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text("Target").font(.caption).foregroundColor(.secondary)
                        }
                }
            }
            .frame(height: 180)
        }
    }

    // MARK: Focus and checkpoints

    private func focus(_ report: ProgressReport) -> some View {
        let largest = max(1, report.documents.map { $0.added + $0.cut }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Where the work went").font(.headline)
            ForEach(report.documents.sorted { $0.added + $0.cut > $1.added + $1.cut }) { doc in
                HStack(spacing: 12) {
                    Text(doc.title).lineLimit(1).frame(width: 200, alignment: .leading)
                    GeometryReader { geo in
                        let width = geo.size.width * CGFloat(doc.added + doc.cut) / CGFloat(largest)
                        HStack(spacing: 0) {
                            Rectangle().fill(Color.green.opacity(0.75))
                                .frame(width: width * CGFloat(doc.added) / CGFloat(max(1, doc.added + doc.cut)))
                            Rectangle().fill(Color.red.opacity(0.6))
                        }
                        .frame(width: width)
                    }
                    .frame(height: 10)
                    Text("+\(doc.added.formatted()) / −\(doc.cut.formatted())")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 120, alignment: .trailing)
                }
            }
        }
    }

    @ViewBuilder
    private func checkpoints(_ report: ProgressReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Named snapshots").font(.headline)
            if report.checkpoints.isEmpty {
                Text("None in this period. Naming a snapshot (⌘S or :w) with what you worked on makes it easy to see later where your attention went.")
                    .font(.callout).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(report.checkpoints.prefix(30)) { checkpoint in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(checkpoint.name).fontWeight(.medium)
                        if report.documents.count > 1 {
                            Text(checkpoint.document).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(checkpoint.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if !checkpoint.note.isEmpty {
                        Text(checkpoint.note).font(.callout).foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var explanation: some View {
        Text("""
        How this is worked out: every snapshot compares the text with the one before, sentence by sentence. \
        Words added include the new words of reworded and rewritten sentences; words cut include the ones \
        they replaced; moving text counts as neither. Imports and restored versions set the length without \
        counting as writing. A session is writing with no gap longer than 30 minutes. Pace uses your last \
        \(ProgressReport.recentWritingDays) writing days and your whole history, which is why the finish is a range.
        """)
        .font(.caption)
        .foregroundColor(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Milestone sheet

struct MilestoneSheet: View {
    let milestone: Milestone?
    let currentWords: Int
    let onSave: (Milestone?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = 0
    @State private var hasDeadline = false
    @State private var deadline = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(milestone == nil ? "Set a milestone" : "Edit milestone").font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text("First draft"))
                TextField("Target words", value: $target, format: .number)
                Toggle("Deadline", isOn: $hasDeadline)
                if hasDeadline {
                    DatePicker("Date", selection: $deadline, in: Date()..., displayedComponents: .date)
                }
            }
            Text("The text is \(currentWords.formatted()) words now.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                if milestone != nil {
                    Button("Remove Milestone", role: .destructive) { onSave(nil); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Milestone") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(Milestone(name: trimmed.isEmpty ? "First draft" : trimmed, targetWords: target,
                                     deadline: hasDeadline ? deadline : nil))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(target <= 0)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            name = milestone?.name ?? ""
            target = milestone?.targetWords ?? 0
            hasDeadline = milestone?.deadline != nil
            deadline = milestone?.deadline ?? Calendar.current.date(byAdding: .month, value: 3, to: Date()) ?? Date()
        }
    }
}
