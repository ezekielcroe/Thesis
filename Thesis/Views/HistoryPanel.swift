// HistoryPanel.swift — Thesis
// The History panel: one timeline of the document's snapshots and the text cut from it, newest
// first, under a summary of what has changed now. Choosing a snapshot compares it with the text,
// on the page. The rows are in HistoryRows.swift, and their order in Timeline.swift.

import SwiftUI

/// What the panel's rows ask of the page.
struct HistoryActions {
    /// Shows, on the page, what has changed since a snapshot.
    let compare: (Snapshot) -> Void
    /// Goes back to the draft from a comparison.
    let stopComparing: () -> Void
    let restore: (Snapshot) -> Void
    let review: () -> Void
    let saveSnapshot: () -> Void
    let putInRegister: (String) -> Void
    let exportLog: (EvolutionLogFormat) -> Void
    let jump: (NSRange) -> Void
    let addNote: () -> Void
    let editNote: (UUID) -> Void
    let showKeys: () -> Void
}

struct HistoryPanel: View {
    @ObservedObject var document: Document
    @Binding var filter: HistoryFilter
    /// The snapshot the page is being compared with.
    let compared: Snapshot.ID?
    let actions: HistoryActions

    /// Which rows are open (named snapshots' changes, automatic snapshot runs).
    @State private var expanded: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                // A ZStack, so the old rows and the new ones overlap while they cross-fade
                // instead of stacking.
                ZStack(alignment: .top) {
                    LazyVStack(alignment: .leading, spacing: 0) { content }
                        .id(filter)
                        .transition(.opacity)
                }
            }
        }
        .background(Color.pane)
    }

    /// Hidden from the toolbar (⌘E), like any inspector, so there is no close button here.
    private var header: some View {
        PaneHeader(title: "History") {
            Picker("Show", selection: $filter.animation(.easeOut(duration: Theme.Motion.fade))) {
                ForEach(HistoryFilter.allCases) { Text($0.title).tag($0) }
            }
            .paneMenu()
            .help("Show everything, or only versions, darlings or notes")
            Menu {
                ForEach(EvolutionLogFormat.allCases) { format in
                    Button(format.menuTitle) { actions.exportLog(format) }
                }
            } label: {
                PaneIcon(systemName: "square.and.arrow.up")
            }
            .paneIconMenu()
            .accessibilityLabel("Export Evolution Log")
            .help("Export the evolution log as a document")
        }
    }

    @ViewBuilder private var content: some View {
        let rows = Timeline.rows(for: document, showing: filter)
        if filter == .everything || filter == .versions {
            NowCard(document: document, actions: actions)
            Divider().padding(.horizontal, 12)
        }
        if rows.isEmpty { emptyState }
        ForEach(rows) { row in
            Group {
                switch row {
                case .named(let snapshot):
                    NamedSnapshotRow(document: document, snapshot: snapshot, isCompared: snapshot.id == compared,
                                     isExpanded: expansion(row.id), actions: actions)
                case .automatic(let run):
                    AutomaticSnapshotsRow(run: run, compared: compared, isExpanded: expansion(row.id), actions: actions)
                case .darling(let darling):
                    DarlingRow(darling: darling, reason: document.reason(for: darling), actions: actions)
                case .note(let note):
                    NoteRow(document: document, note: note, actions: actions)
                }
            }
            Divider().padding(.horizontal, 12)
        }
    }

    /// Opens and closes a row with a short ease-out (none under Reduce Motion).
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

    /// What belongs here, why it's worth having, and the action that starts it.
    @ViewBuilder private var emptyState: some View {
        switch filter {
        case .everything, .versions:
            emptyState("No versions yet",
                       "Automatic versions are kept as you write (see Settings). One you save and name marks a stage worth coming back to.",
                       action: ("Save Version…", actions.saveSnapshot))
        case .darlings:
            emptyState("No darlings yet",
                       "Text you cut (d, c or ⌘X) appears here straight away, so nothing you wrote is lost. Sentences removed any other way are added with the next version.",
                       action: ("Show the Keys", actions.showKeys))
        case .notes:
            emptyState("No notes yet",
                       "Notes stay attached to the words they're about as you edit. In Normal mode, m then w, c, s or p notes a word, clause, sentence or paragraph.",
                       action: ("Add a Note to This Paragraph", actions.addNote))
        }
    }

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
        .padding(12)
    }
}

// MARK: - Now

/// What has changed since the last named snapshot.
private struct NowCard: View {
    @ObservedObject var document: Document
    let actions: HistoryActions

    /// nil until first worked out.
    @State private var changes: [ProseChange]?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Now").font(.ui(.body, weight: .semibold))
                Spacer()
                if document.isChanged {
                    Button("Review Changes", action: actions.review)
                        .help("Open the first change without a reason, beside the text (:review)")
                } else if document.latestNamedSnapshot == nil, !document.snapshots.isEmpty {
                    // With no snapshots at all, the button is below.
                    Button("Save Version…", action: actions.saveSnapshot)
                        .help("Name the text as it is now, to see what changes from here (⌘S)")
                }
            }
            .buttonStyle(.link)
            .font(.ui(.secondary))
            Text(summary)
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .task(id: Key(content: document.content, base: document.latestNamedSnapshot?.id)) { await compare() }
    }

    private struct Key: Equatable {
        let content: String
        let base: UUID?
    }

    /// Comparing a long document with its last named snapshot takes a noticeable fraction of a
    /// second, too slow to redo on every keystroke. So it is done after a short pause in typing,
    /// off the main thread.
    private func compare() async {
        guard let old = document.latestNamedSnapshot?.content else { return }
        if changes != nil { try? await Task.sleep(for: .milliseconds(600)) }
        guard !Task.isCancelled else { return }
        let new = document.content
        let found = await Task.detached(priority: .utility) { ProseDiff.changes(from: old, to: new) }.value
        if !Task.isCancelled { changes = found }
    }

    private var summary: String {
        guard let named = document.latestNamedSnapshot else { return "No saved version to compare with yet." }
        // Whether there are any is known at once; what they are follows.
        guard document.isChanged else { return named.statement(isChanged: false) }
        guard let changes, !changes.isEmpty else { return "Comparing with \(named.reference)…" }
        return "\(changes.summary) since \(named.reference)"
    }
}
