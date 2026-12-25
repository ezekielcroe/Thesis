// HistoryRows.swift — Thesis
// One view for each kind of row in the History panel's timeline (see Timeline.swift).

import SwiftUI

extension [ProseChange] {
    /// How many there are of each kind: 2 added, 1 cut.
    var summary: String {
        let parts = ChangeKind.allCases.compactMap { kind -> String? in
            let n = filter { $0.kind == kind }.count
            return n > 0 ? "\(n) \(kind.rawValue)" : nil
        }
        return parts.isEmpty ? "No changes" : parts.joined(separator: ", ")
    }
}

// MARK: - Snapshots

struct NamedSnapshotRow: View {
    let document: Document
    let snapshot: Snapshot
    let isCompared: Bool
    @Binding var isExpanded: Bool
    let actions: HistoryActions

    var body: some View {
        let settled = document.settledChanges(in: snapshot)
        VStack(alignment: .leading, spacing: 8) {
            RowHead(icon: "flag", date: snapshot.timestamp) {
                Text(snapshot.name ?? "").font(.ui(.body, weight: .semibold))
            }
            if !snapshot.note.isEmpty {
                Text(snapshot.note)
                    .font(.ui(.secondary))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !settled.changes.isEmpty || !settled.undone.isEmpty {
                DisclosureGroup(isExpanded: $isExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(settled.changes.enumerated()), id: \.offset) { index, change in
                            ChangeRow(change: change, reason: settled.reasons[index])
                        }
                        ForEach(settled.undone) { UndoneChangeRow(reason: $0) }
                    }
                    .padding(.top, 4)
                } label: {
                    Text(settled.changes.summary).font(.ui(.secondary)).toggles($isExpanded)
                }
            }
            CompareActions(snapshot: snapshot, isCompared: isCompared, actions: actions)
        }
        .historyRow(isCompared: isCompared)
    }
}

/// Automatic snapshots are folded into one row: there are many, and few are gone back to.
struct AutomaticSnapshotsRow: View {
    let run: [Snapshot]
    let compared: Snapshot.ID?
    @Binding var isExpanded: Bool
    let actions: HistoryActions

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(run) { snapshot in
                    let isCompared = snapshot.id == compared
                    // Beside its date until it is chosen, then under it.
                    let layout = isCompared ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                            : AnyLayout(HStackLayout())
                    layout {
                        Text(snapshot.timestamp.formatted(date: .abbreviated, time: .shortened))
                            .font(.ui(.secondary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        CompareActions(snapshot: snapshot, isCompared: isCompared, actions: actions)
                    }
                    .padding(8)
                    .background { RowTint(isOn: isCompared) }
                }
            }
            .padding(.top, 4)
        } label: {
            Text(run.count == 1 ? "1 automatic version" : "\(run.count) automatic versions")
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
                .toggles($isExpanded)
        }
        .padding(12)
    }
}

private extension View {
    /// The whole label opens and closes its group, as the triangle alone is a small target.
    /// It is 28 pt high to click, and takes up only the height of its text.
    func toggles(_ isExpanded: Binding<Bool>) -> some View {
        frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.wrappedValue.toggle() }
            .padding(.vertical, -6)
    }
}

/// Choosing a snapshot shows, on the page, what has changed since; then it can be put back.
private struct CompareActions: View {
    let snapshot: Snapshot
    let isCompared: Bool
    let actions: HistoryActions

    var body: some View {
        Group {
            if isCompared {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The page shows what changed since then.").foregroundColor(.secondary)
                    HStack(spacing: 12) {
                        Button("Restore This Version") { actions.restore(snapshot) }
                            .help("Put this text back. Your text as it is now is kept as an automatic version first, and u undoes it.")
                        Button("Back to Draft", action: actions.stopComparing)
                            .help("Stop comparing (Esc)")
                    }
                }
            } else {
                Button("Compare with Now") { actions.compare(snapshot) }
                    .help("Show, on the page, what has changed since this version")
                    .accessibilityLabel("Compare \(snapshot.name ?? snapshot.reference) with now")
            }
        }
        .font(.ui(.secondary))
        .buttonStyle(.link)
    }
}

// MARK: - Darlings

struct DarlingRow: View {
    let darling: Darling
    let reason: String?
    let actions: HistoryActions

    /// Longer than about four lines of the panel.
    private var isLong: Bool { darling.text.count > 240 }
    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RowHead(icon: "scissors", tint: .cut, date: darling.cutAt) {
                HStack(spacing: 8) {
                    Text("Darling").font(.ui(.secondary, weight: .semibold)).foregroundColor(.secondary)
                    if darling.isPending {
                        Text("Just cut")
                            .font(.ui(.meta))
                            .foregroundColor(.secondary)
                            .help("Kept with the next version, unless the text is back in the document by then")
                    }
                }
            }
            Text(darling.text)
                .font(.prose(Theme.TextSize.subheading.rawValue))
                .lineSpacing(2)
                .lineLimit(isLong && !showsAll ? 4 : nil)
                .textSelection(.enabled)
            if let replacement = darling.replacedBy {
                Text("Became: \(replacement)")
                    .font(.ui(.secondary)).foregroundColor(.secondary).lineLimit(3)
            }
            if let reason {
                Text("Why: \(reason)").font(.ui(.secondary).italic()).foregroundColor(.secondary)
            }
            HStack(spacing: 12) {
                Button("Put in Register") { actions.putInRegister(darling.text) }
                    .help("Then press p in the text to put it back")
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(darling.text, forType: .string)
                }
                if isLong { Button(showsAll ? "Show Less" : "Show All") { showsAll.toggle() } }
            }
            .font(.ui(.secondary))
            .buttonStyle(.link)
        }
        .historyRow()
    }
}

// MARK: - Notes

struct NoteRow: View {
    let document: Document
    let note: Note
    let actions: HistoryActions

    private var title: String {
        if note.resolved { return "\(note.category.displayName), resolved" }
        return note.isDetached ? "\(note.category.displayName), text removed" : note.category.displayName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RowHead(icon: note.category.icon, date: note.updatedAt) {
                Text(title).font(.ui(.secondary, weight: .semibold)).foregroundColor(.secondary)
            }
            Text("“\(note.anchorText)”")
                .font(.prose(Theme.TextSize.body.rawValue).italic())
                .foregroundColor(.secondary)
                .lineLimit(2)
            Text(note.text)
                .font(.ui(.body))
                .foregroundColor(note.resolved ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if !note.isDetached {
                    if note.resolved {
                        Button("Go to Text") { actions.jump(note.range) }.help("Go to the text this note is about")
                    } else {
                        Button("Edit") { actions.editNote(note.id) }.help("Go to this note, beside its text")
                    }
                }
                Button(note.resolved ? "Reopen" : "Resolve") { document.setResolved(note.id, !note.resolved) }
                Button("Delete…", action: delete)
            }
            .font(.ui(.secondary))
            .buttonStyle(.link)
        }
        .historyRow()
    }

    private func delete() {
        let excerpt = note.text.count > 80 ? String(note.text.prefix(80)) + "…" : note.text
        if Confirmation.destructive("Delete this note?", message: "“\(excerpt)” will be deleted. This can't be undone.",
                                    confirm: "Delete Note") {
            document.deleteNote(note.id)
        }
    }
}

// MARK: - What rows share

/// What it is, and when: beside it where both fit whole, or else under it, so that a name is
/// not cut short to make room for its date.
private struct RowHead<Title: View>: View {
    let icon: String
    var tint: Color = .secondary
    let date: Date
    @ViewBuilder let title: Title

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .font(.ui(.meta))
                .foregroundColor(tint)
                .frame(width: 12)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.lineLimit(1)
                    Spacer(minLength: 0)
                    when
                }
                VStack(alignment: .leading, spacing: 2) {
                    title.lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    when
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var when: some View {
        Text(date.formatted(date: .abbreviated, time: .shortened))
            .font(.ui(.meta))
            .foregroundColor(.secondary)
            .lineLimit(1)
    }
}

private extension View {
    /// The space around a row, tinted while the page is compared with it.
    func historyRow(isCompared: Bool = false) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background { RowTint(isOn: isCompared) }
            .padding(4)
    }
}
