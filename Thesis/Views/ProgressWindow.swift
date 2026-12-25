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
                ScrollView {
                    content(title: title)
                        .padding(.horizontal, 48)
                        .padding(.vertical, 40)
                        .frame(maxWidth: .infinity)
                }
                .background(Color.page)
                .navigationTitle("Progress: \(title)")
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
        VStack(alignment: .leading, spacing: 40) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.prose(Theme.TextSize.display.rawValue)).foregroundColor(.primary)
                if let report {
                    let count = manager.documents(in: scope).count
                    Text("\(count == 1 ? "One document" : "\(count) documents"), \(report.currentWords.formatted()) words")
                        .font(.ui(.body))
                        .foregroundColor(.secondary)
                }
                if documentsBeingRead > 0 {
                    Text("Working out past progress from your versions…")
                        .font(.ui(.body))
                        .foregroundColor(.secondary)
                }
            }

            if let report {
                milestoneSection(report)
                if report.hasActivity {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Period", selection: $period) {
                            ForEach(ProgressPeriod.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 340)
                        Text(Self.periodSentence(report.summary, period: period))
                            .font(.prose(Theme.TextSize.title.rawValue))
                            .foregroundColor(.primary)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                        figures(report.summary)
                    }
                    dailyChart(report)
                    totalsChart(report)
                    if report.documents.count > 1 { focus(report) }
                    checkpoints(report)
                    explanation
                } else if documentsBeingRead == 0 {
                    Text("Nothing written here yet. Each version, automatic or yours, records the words you add and cut; once you've written for a while, your pace appears here.")
                        .font(.prose(Theme.proseSize))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
    }

    /// The period's work as one plain sentence.
    static func periodSentence(_ s: Velocity.Summary, period: ProgressPeriod) -> String {
        let when: String
        switch period {
        case .week: when = "In the last 7 days"
        case .month: when = "In the last 30 days"
        case .all: when = "So far"
        }
        guard s.added + s.cut > 0 else { return "\(when) you haven't changed the text." }
        let net = s.net >= 0 ? "a net gain of \(s.net.formatted())" : "a net loss of \((-s.net).formatted())"
        return "\(when) you wrote \(s.added.formatted()) words and cut \(s.cut.formatted()), \(net), over \(s.writingDays == 1 ? "one writing day" : "\(s.writingDays) writing days")."
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.prose(Theme.TextSize.title.rawValue)).foregroundColor(.primary)
    }

    // MARK: Milestone

    @ViewBuilder
    private func milestoneSection(_ report: ProgressReport) -> some View {
        let milestone = manager.milestone(for: scope)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle(milestone?.name ?? "No milestone yet")
                Spacer()
                Button(milestone == nil ? "Set Milestone…" : "Edit Milestone…") { editingMilestone = true }
            }
            if let milestone, let projection = report.projection {
                let fraction = min(1, Double(report.currentWords) / Double(max(1, milestone.targetWords)))
                ProgressView(value: fraction)
                    .accessibilityLabel("\(Int((fraction * 100).rounded())) percent of the target")
                Text("\(report.currentWords.formatted()) of \(milestone.targetWords.formatted()) words\(milestone.deadline.map { ", due \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "")")
                    .font(.ui(.body).monospacedDigit())
                    .foregroundColor(.secondary)
                Text(Self.projectionText(projection, milestone: milestone, recent: report.recentPace))
                    .font(.prose(Theme.proseSize))
                    .foregroundColor(.primary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Give this work a target word count, and a deadline if it has one, to see when you're likely to reach it at the pace you actually keep.")
                    .font(.prose(Theme.proseSize))
                    .foregroundColor(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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

    /// A ledger: label, figure, and what the figure means.
    private func figures(_ s: Velocity.Summary) -> some View {
        VStack(spacing: 0) {
            ledgerRow("Revision ratio", s.revisionRatio.map { "\(Int(($0 * 100).rounded()))%" } ?? "None",
                      s.revisionRatio.map { "You cut \(Int(($0 * 100).rounded())) words for every 100 you wrote." })
            ledgerRow("Kind of work", s.phase.title, s.phase.detail)
            ledgerRow("Sessions", "\(s.sessions.count)", typicalSession(s.sessions))
            ledgerRow("Words per hour", s.wordsPerHour.map { Int($0.rounded()).formatted() } ?? "Not enough timed writing",
                      "Rough: worked out from the times of your versions.")
        }
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private func ledgerRow(_ label: String, _ value: String, _ note: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .font(.ui(.body))
                .foregroundColor(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.prose(Theme.proseSize))
                .foregroundColor(.primary)
                .frame(width: 150, alignment: .leading)
            Text(note ?? "")
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private func typicalSession(_ sessions: [Velocity.Session]) -> String? {
        let lengths = sessions.map(\.duration).filter { $0 >= 60 }.sorted()
        guard !lengths.isEmpty else { return nil }
        let median = lengths[lengths.count / 2]
        return "Usually about \(Duration.seconds(median).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))"
    }

    // MARK: Charts

    private func dailyChart(_ report: ProgressReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Each day")
            Text("Words written above the line, words cut below it.")
                .font(.ui(.secondary)).foregroundColor(.secondary)
            Chart {
                ForEach(report.days) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Words", day.added))
                        .foregroundStyle(by: .value("Change", "Written"))
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Words", -day.cut))
                        .foregroundStyle(by: .value("Change", "Cut"))
                }
                RuleMark(y: .value("Zero", 0)).foregroundStyle(Color.hairline)
            }
            .chartForegroundStyleScale(["Written": Color.added.opacity(0.8), "Cut": Color.cut.opacity(0.7)])
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    AxisValueLabel { if let v = value.as(Int.self) { Text(abs(v).formatted()) } }
                }
            }
            .frame(height: 200)
        }
    }

    private func totalsChart(_ report: ProgressReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Length over time")
            Chart {
                ForEach(report.totals) { point in
                    LineMark(x: .value("Day", point.date, unit: .day), y: .value("Words", point.words))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(Color.primary)
                }
                if let target = manager.milestone(for: scope)?.targetWords {
                    RuleMark(y: .value("Target", target))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text("Target, \(target.formatted()) words").font(.ui(.meta)).foregroundColor(.secondary)
                        }
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    AxisValueLabel()
                }
            }
            .frame(height: 180)
        }
    }

    // MARK: Focus and checkpoints

    private func focus(_ report: ProgressReport) -> some View {
        let largest = max(1, report.documents.map { $0.added + $0.cut }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Where the work went")
            ForEach(report.documents.sorted { $0.added + $0.cut > $1.added + $1.cut }) { doc in
                HStack(spacing: 16) {
                    Text(doc.title)
                        .font(.prose(Theme.TextSize.subheading.rawValue))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .frame(width: 220, alignment: .leading)
                    GeometryReader { geo in
                        let width = geo.size.width * CGFloat(doc.added + doc.cut) / CGFloat(largest)
                        HStack(spacing: 1) {
                            Rectangle().fill(Color.added)
                                .frame(width: width * CGFloat(doc.added) / CGFloat(max(1, doc.added + doc.cut)))
                            Rectangle().fill(Color.cut)
                        }
                        .frame(width: max(0, width))
                    }
                    .frame(height: 6)
                    Text("\(doc.added.formatted()) written, \(doc.cut.formatted()) cut")
                        .font(.ui(.secondary).monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 170, alignment: .trailing)
                }
            }
        }
    }

    @ViewBuilder
    private func checkpoints(_ report: ProgressReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Versions")
            if report.checkpoints.isEmpty {
                Text("None in this period. Naming a version after what you worked on (⌘S or :w) shows later where your attention went.")
                    .font(.ui(.body)).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(report.checkpoints.prefix(30)) { checkpoint in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(checkpoint.date.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.ui(.secondary).monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 56, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(checkpoint.name).font(.prose(Theme.TextSize.subheading.rawValue)).foregroundColor(.primary)
                        if !checkpoint.note.isEmpty {
                            Text(checkpoint.note).font(.ui(.secondary)).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    if report.documents.count > 1 {
                        Text(checkpoint.document).font(.ui(.secondary)).foregroundColor(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }

    private var explanation: some View {
        Text("""
        How this is worked out: each version, automatic or yours, is compared with the one before, sentence by sentence. \
        Words written include the new words of reworded and rewritten sentences; words cut include the ones \
        they replaced; moving text counts as neither. Imports and restored versions set the length without \
        counting as writing. A session is writing with no gap longer than 30 minutes. Pace uses your last \
        \(ProgressReport.recentWritingDays) writing days and your whole history, which is why the finish is a range.
        """)
        .font(.ui(.meta))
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
    @State private var targetError: String?
    @FocusState private var targetFocused: Bool
    @State private var targetTouched = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(milestone == nil ? "Set Milestone" : "Edit Milestone").font(.ui(.body, weight: .semibold))
            Form {
                TextField("Name", text: $name, prompt: Text("First draft"))
                TextField("Target words", value: $target, format: .number, prompt: Text("80,000"))
                    .focused($targetFocused)
                    .onChange(of: targetFocused) { _, focused in
                        // Checked when leaving the field, not while typing.
                        if focused { targetTouched = true } else if targetTouched { validate() }
                    }
                    .onChange(of: target) { _, new in if targetError != nil, new > 0 { targetError = nil } }
                if let targetError {
                    Text(targetError).font(.ui(.secondary)).foregroundColor(Color(nsColor: .systemRed))
                }
                Toggle("Deadline", isOn: $hasDeadline)
                if hasDeadline {
                    DatePicker("Date", selection: $deadline, in: Date()..., displayedComponents: .date)
                }
            }
            Text("The text is \(currentWords.formatted()) words now.")
                .font(.ui(.meta)).foregroundColor(.secondary)
            HStack {
                if let milestone {
                    Button("Remove Milestone…", role: .destructive) {
                        if Confirmation.destructive("Remove the milestone “\(milestone.name)”?",
                                                    message: "Its target and deadline will be cleared. Your writing and its history aren't affected.",
                                                    confirm: "Remove Milestone") {
                            onSave(nil)
                            dismiss()
                        }
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Milestone") {
                    guard validate() else { targetFocused = true; return }
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(Milestone(name: trimmed.isEmpty ? "First draft" : trimmed, targetWords: target,
                                     deadline: hasDeadline ? deadline : nil))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
        .onAppear {
            name = milestone?.name ?? ""
            target = milestone?.targetWords ?? 0
            hasDeadline = milestone?.deadline != nil
            deadline = milestone?.deadline ?? Calendar.current.date(byAdding: .month, value: 3, to: Date()) ?? Date()
        }
    }

    @discardableResult
    private func validate() -> Bool {
        guard target > 0 else {
            targetError = "Enter a target above zero, such as 80,000."
            return false
        }
        targetError = nil
        return true
    }
}
