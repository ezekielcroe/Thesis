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
    let onClose: () -> Void

    /// Changes since the last named snapshot, for the "Now" card; nil until first worked out.
    @State private var workingChanges: [ProseChange]?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Evolution").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundColor(.graphite)
                }
                .buttonStyle(.borderless)
                .help("Hide the Evolution panel (⌘E)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Picker("", selection: $tab) {
                ForEach(PanelTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    switch tab {
                    case .history: historyTab
                    case .darlings: darlingsTab
                    case .notes: notesTab
                    }
                }
            }
        }
        .background(Color.margin)
        .overlay(alignment: .leading) { Rectangle().fill(Color.rule).frame(width: 1) }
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
                       "Snapshots are taken as you write (see Settings), or save one with ⌘S.")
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
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(changed ? Color.bluePencil : Color.rule).frame(width: 8, height: 8)
                Text("Now").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Review…", action: onReview)
                    .font(.system(size: 12))
                    .buttonStyle(.borderless)
                    .disabled(!changed)
                Menu {
                    ForEach(EvolutionLogFormat.allCases) { format in
                        Button(format.menuTitle) { onExportLog(format) }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Export the evolution log as a document")
            }
            Text(workingSummary)
                .font(.system(size: 12))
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
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "flag.fill").font(.system(size: 10)).foregroundColor(.bluePencil)
                Text(snapshot.name ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(snapshot.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11)).foregroundColor(.secondary)
            }
            if !snapshot.note.isEmpty {
                Text(snapshot.note).font(.system(size: 12)).foregroundColor(.secondary)
            }
            if !changes.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                            ChangeRow(change: change, reason: document.reason(for: change.fingerprint))
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text(summary(changes)).font(.system(size: 12))
                }
            }
            Button("Restore") { onRestore(snapshot) }
                .font(.system(size: 12))
                .buttonStyle(.borderless)
                .foregroundColor(.bluePencil)
                .help("Bring this version back (you can undo with u)")
        }
        .padding(12)
    }

    private func automaticCard(_ run: [Snapshot]) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(run) { snapshot in
                    HStack {
                        Text(snapshot.timestamp.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 12))
                        Spacer()
                        Button("Restore") { onRestore(snapshot) }
                            .font(.system(size: 11))
                            .buttonStyle(.borderless)
                    }
                }
            }
        } label: {
            Text(run.count == 1 ? "1 automatic snapshot" : "\(run.count) automatic snapshots")
                .font(.system(size: 12))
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
                       "Text you cut (d, c or ⌘X) appears here straight away; sentences removed any other way are added when a snapshot is taken.")
        }
        ForEach(document.darlings.reversed()) { darling in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "scissors").font(.system(size: 11)).foregroundColor(.redPencil)
                    Text(darling.cutAt.formatted(.relative(presentation: .named)))
                        .font(.system(size: 11)).foregroundColor(.secondary)
                    if darling.isPending {
                        Text("Just cut")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.redPencil)
                            .help("Kept at the next snapshot, unless the text is back in the document by then")
                    }
                    Spacer()
                }
                Text(darling.text).font(.prose(14)).foregroundColor(.ink).lineSpacing(2).textSelection(.enabled)
                if let replacement = darling.replacedBy {
                    Text("Became: \(replacement)")
                        .font(.system(size: 12)).foregroundColor(.secondary).lineLimit(3)
                }
                if let reason = document.reason(for: darling.fingerprint) {
                    Text("Why: \(reason)").font(.system(size: 12).italic()).foregroundColor(.secondary)
                }
                HStack(spacing: 10) {
                    Button("Put in register") { onPutInRegister(darling.text) }
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(darling.text, forType: .string)
                    }
                }
                .font(.system(size: 12))
                .buttonStyle(.borderless)
                .foregroundColor(.bluePencil)
            }
            .padding(12)
            Divider().padding(.horizontal, 12)
        }
    }

    // MARK: - Notes

    @ViewBuilder private var notesTab: some View {
        if document.notes.isEmpty {
            emptyState("No notes yet", "In Normal mode press m then w, c, s or p to note a word, clause, sentence or paragraph.")
        }
        let open = document.notes.filter { !$0.resolved }.sorted { $0.location < $1.location }
        let resolved = document.notes.filter { $0.resolved }
        ForEach(open) { noteCard($0) }
        if !resolved.isEmpty {
            Text("Resolved")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
            ForEach(resolved) { noteCard($0) }
        }
    }

    private func noteCard(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(note.category.displayName, systemImage: note.category.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(note.resolved ? .secondary : .bluePencil)
                Spacer()
                if !note.isDetached {
                    Button { onJump(note.range) } label: { Image(systemName: "location") }
                        .buttonStyle(.borderless)
                        .help("Go to the annotated text")
                }
            }
            Text(note.isDetached ? "(text removed) “\(note.anchorText)”" : "“\(note.anchorText)”")
                .font(.prose(13).italic())
                .foregroundColor(.secondary)
                .lineLimit(2)
            Text(note.text).font(.system(size: 13)).foregroundColor(.ink).opacity(note.resolved ? 0.5 : 1)
            HStack(spacing: 10) {
                Button(note.resolved ? "Reopen" : "Resolve") { document.setResolved(note.id, !note.resolved) }
                Button("Delete") { document.deleteNote(note.id) }.foregroundColor(.redPencil)
            }
            .font(.system(size: 11))
            .buttonStyle(.borderless)
        }
        .padding(12)
    }

    private func emptyState(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(.secondary)
            Text(subtitle).font(.system(size: 12)).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}
