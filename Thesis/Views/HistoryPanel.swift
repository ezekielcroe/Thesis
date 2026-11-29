// HistoryPanel.swift — Thesis
// The Evolution panel: snapshot history with the changes and reasons between named
// snapshots, darlings (everything ever cut), and notes.

import SwiftUI

struct HistoryPanel: View {
    @ObservedObject var document: Document
    @Binding var tab: PanelTab
    let onJump: (NSRange) -> Void
    let onRestore: (Snapshot) -> Void
    let onReview: () -> Void
    let onPutInRegister: (String) -> Void
    let onExportLog: (EvolutionLogFormat) -> Void
    let onAddNote: () -> Void
    let onShowKeys: () -> Void

    /// Changes since the last named snapshot, for the "Now" card; nil until first worked out.
    @State private var workingChanges: [ProseChange]?
    /// Which disclosure rows are open (named snapshots' changes, automatic snapshot runs).
    @State private var expanded: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // Hidden from the toolbar (⌘E), like any inspector, so no close button here.
            Text("Evolution")
                .font(.ui(.body, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

            // Tabs cross-fade; sliding sideways in a narrow panel would fight the scrolling.
            Picker("", selection: $tab.animation(.easeOut(duration: Theme.Motion.fade))) {
                ForEach(PanelTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            Divider()

            ScrollView {
                // A ZStack, so the old tab and the new one overlap while they cross-fade
                // instead of stacking.
                ZStack(alignment: .top) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        switch tab {
                        case .history: historyTab
                        case .darlings: darlingsTab
                        case .notes: notesTab
                        }
                    }
                    .id(tab)
                    .transition(.opacity)
                }
            }
        }
        .background(Color.pane)
    }

    /// Opens and closes a disclosure row with a short ease-out (none under Reduce Motion).
    private func expansion(_ id: String) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { open in
                withAnimation(Theme.Motion.disclosure(reduceMotion)) {
                    if open { expanded.insert(id) } else { expanded.remove(id) }
                }
            }
        )
    }

    // MARK: - History

    private enum HistoryRow: Identifiable {
        case named(Snapshot)
        case automatic([Snapshot])

        var id: String {
            switch self {
            case .named(let s): return s.id.uuidString
            case .automatic(let run): return "auto-" + (run.first?.id.uuidString ?? "")
            }
        }
    }

    /// Newest first; consecutive automatic snapshots are folded into one row.
    private var rows: [HistoryRow] {
        var rows: [HistoryRow] = []
        var run: [Snapshot] = []
        for snapshot in document.snapshots.reversed() {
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

    @ViewBuilder private var historyTab: some View {
        workingCard
        Divider().padding(.horizontal, 12)
        if document.snapshots.isEmpty {
            emptyState("No snapshots yet",
                       "Snapshots are taken as you write (see Settings). A named one marks a stage worth coming back to.",
                       action: ("Save a Named Snapshot…", onReview))
        }
        ForEach(rows) { row in
            switch row {
            case .named(let snapshot): namedCard(snapshot)
            case .automatic(let run): automaticCard(run)
            }
            Divider().padding(.horizontal, 12)
        }
    }

    /// Comparing a long document with its last named snapshot takes a noticeable fraction
    /// of a second, too slow to redo on every keystroke. The card is updated after a short
    /// pause in typing, with the comparison done off the main thread.
    private var workingCard: some View {
        let changed = document.content != (document.latestNamedSnapshot?.content ?? "")
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Now").font(.ui(.body, weight: .semibold))
                Spacer()
                if changed {
                    Button("Review Changes…", action: onReview)
                        .buttonStyle(.link)
                        .font(.ui(.secondary))
                }
                Menu {
                    ForEach(EvolutionLogFormat.allCases) { format in
                        Button(format.menuTitle) { onExportLog(format) }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Export Evolution Log")
                .help("Export the evolution log as a document")
            }
            Text(workingSummary)
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
        }
        .padding(12)
        .task(id: WorkingKey(content: document.content, base: document.latestNamedSnapshot?.id)) {
            if workingChanges != nil {
                try? await Task.sleep(for: .milliseconds(600))   // wait for a pause in typing
            }
            let old = document.latestNamedSnapshot?.content ?? "", new = document.content
            let changes = await Task.detached(priority: .utility) {
                ProseDiff.changes(from: old, to: new)
            }.value
            if !Task.isCancelled { workingChanges = changes }
        }
    }

    private struct WorkingKey: Equatable {
        let content: String
        let base: UUID?
    }

    private var workingSummary: String {
        guard let changes = workingChanges else { return "Comparing with the last named snapshot…" }
        if changes.isEmpty { return "No changes since the last named snapshot." }
        let since = document.latestNamedSnapshot?.name.map { "“\($0)”" } ?? "you started"
        return "\(summary(changes)) since \(since)"
    }

    private func namedCard(_ snapshot: Snapshot) -> some View {
        let changes = document.changes(from: document.namedSnapshot(before: snapshot), to: snapshot)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "flag").font(.ui(.meta)).foregroundColor(.secondary)
                Text(snapshot.name ?? "").font(.ui(.body, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(snapshot.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.ui(.meta)).foregroundColor(.secondary)
            }
            if !snapshot.note.isEmpty {
                Text(snapshot.note).font(.ui(.secondary)).foregroundColor(.secondary)
            }
            if !changes.isEmpty {
                DisclosureGroup(isExpanded: expansion(snapshot.id.uuidString)) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                            ChangeRow(change: change, reason: document.reason(for: change.fingerprint))
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text(summary(changes)).font(.ui(.secondary))
                }
            }
            Button("Restore This Version") { onRestore(snapshot) }
                .font(.ui(.secondary))
                .buttonStyle(.link)
                .help("Bring this version back. The current text is kept as a snapshot first, and u undoes it.")
        }
        .padding(12)
    }

    private func automaticCard(_ run: [Snapshot]) -> some View {
        DisclosureGroup(isExpanded: expansion("auto-" + (run.first?.id.uuidString ?? ""))) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(run) { snapshot in
                    HStack {
                        Text(snapshot.timestamp.formatted(date: .abbreviated, time: .shortened))
                            .font(.ui(.secondary))
                        Spacer()
                        Button("Restore") { onRestore(snapshot) }
                            .font(.ui(.secondary))
                            .buttonStyle(.link)
                            .help("Bring this version back (u undoes it)")
                    }
                }
            }
        } label: {
            Text(run.count == 1 ? "1 automatic snapshot" : "\(run.count) automatic snapshots")
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
        }
        .padding(12)
    }

    private func summary(_ changes: [ProseChange]) -> String {
        let counts = ChangeKind.allCases.compactMap { kind -> String? in
            let n = changes.filter { $0.kind == kind }.count
            return n > 0 ? "\(n) \(kind.rawValue)" : nil
        }
        return counts.isEmpty ? "No changes" : counts.joined(separator: ", ")
    }

    // MARK: - Darlings

    @ViewBuilder private var darlingsTab: some View {
        if document.darlings.isEmpty {
            emptyState("No darlings yet",
                       "Text you cut (d, c or ⌘X) appears here straight away, so nothing you wrote is lost. Sentences removed any other way are added when a snapshot is taken.",
                       action: ("Show the Keys", onShowKeys))
        }
        ForEach(document.darlings.reversed()) { darling in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "scissors").font(.ui(.meta)).foregroundColor(.cut)
                        .accessibilityLabel("Cut")
                    Text(darling.cutAt.formatted(.relative(presentation: .named)))
                        .font(.ui(.meta)).foregroundColor(.secondary)
                    if darling.isPending {
                        Text("Just cut")
                            .font(.ui(.meta, weight: .medium))
                            .foregroundColor(.secondary)
                            .help("Kept at the next snapshot, unless the text is back in the document by then")
                    }
                    Spacer()
                }
                Text(darling.text).font(.prose(Theme.TextSize.subheading.rawValue)).lineSpacing(2).textSelection(.enabled)
                if let replacement = darling.replacedBy {
                    Text("Became: \(replacement)")
                        .font(.ui(.secondary)).foregroundColor(.secondary).lineLimit(3)
                }
                if let reason = document.reason(for: darling.fingerprint) {
                    Text("Why: \(reason)").font(.ui(.secondary).italic()).foregroundColor(.secondary)
                }
                HStack(spacing: 12) {
                    Button("Put in Register") { onPutInRegister(darling.text) }
                        .help("Then press p in the text to put it back")
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(darling.text, forType: .string)
                    }
                }
                .font(.ui(.secondary))
                .buttonStyle(.link)
            }
            .padding(12)
            Divider().padding(.horizontal, 12)
        }
    }

    // MARK: - Notes

    @ViewBuilder private var notesTab: some View {
        if document.notes.isEmpty {
            emptyState("No notes yet",
                       "Notes stay attached to the words they're about as you edit. In Normal mode, m then w, c, s or p notes a word, clause, sentence or paragraph.",
                       action: ("Add a Note to This Paragraph", onAddNote))
        }
        let open = document.notes.filter { !$0.resolved }.sorted { $0.location < $1.location }
        let resolved = document.notes.filter { $0.resolved }
        ForEach(open) { noteCard($0) }
        if !resolved.isEmpty {
            Text("Resolved")
                .font(.ui(.secondary, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            ForEach(resolved) { noteCard($0) }
        }
    }

    private func noteCard(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(note.category.displayName, systemImage: note.category.icon)
                    .font(.ui(.meta, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                if !note.isDetached {
                    Button { onJump(note.range) } label: {
                        Image(systemName: "arrow.right.to.line")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Go to the Text")
                    .help("Go to the text this note is about")
                }
            }
            Text(note.isDetached ? "(text removed) “\(note.anchorText)”" : "“\(note.anchorText)”")
                .font(.prose(Theme.TextSize.body.rawValue).italic())
                .foregroundColor(.secondary)
                .lineLimit(2)
            Text(note.text).font(.ui(.body)).foregroundColor(note.resolved ? .secondary : .primary)
            HStack(spacing: 12) {
                Button(note.resolved ? "Reopen" : "Resolve") { document.setResolved(note.id, !note.resolved) }
                Button("Delete…") {
                    let excerpt = note.text.count > 80 ? String(note.text.prefix(80)) + "…" : note.text
                    if Confirmation.destructive("Delete this note?", message: "“\(excerpt)” will be deleted. This can't be undone.",
                                                confirm: "Delete Note") {
                        document.deleteNote(note.id)
                    }
                }
            }
            .font(.ui(.secondary))
            .buttonStyle(.link)
        }
        .padding(12)
    }

    /// What belongs here, why it's worth having, and the action that starts it.
    private func emptyState(_ title: String, _ subtitle: String, action: (String, () -> Void)) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.ui(.body, weight: .semibold))
            Text(subtitle).font(.ui(.secondary)).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action.0, action: action.1)
                .controlSize(.small)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}
