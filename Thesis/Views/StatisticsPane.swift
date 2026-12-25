// StatisticsPane.swift — Thesis
// Statistics beside the text (:stats, ⇧⌘I, the toolbar's More menu, or the word total in the
// status line). It stays open while the writer works through it: choosing a result goes to it in
// the text, and the figures follow the text after a pause in typing. What it is about is in
// StatisticsFocus.swift, and the figures themselves in StatisticsFigures.swift.

import SwiftUI

/// What the pane asks of the page.
struct StatisticsActions {
    let jump: (NSRange) -> Void
    let findWord: (String) -> Void
    /// Shows a line in the status line.
    let say: (String) -> Void
    let close: () -> Void
}

struct StatisticsPane: View {
    @ObservedObject var document: Document
    @ObservedObject var focus: StatisticsFocus
    /// Closing it shows History again.
    let isOverHistory: Bool
    let actions: StatisticsActions

    @State private var statistics: ProseStatistics?
    /// What `statistics` were worked out from.
    @State private var source: Source?

    private struct Source: Equatable {
        let text: String
        let range: NSRange?
    }

    private var hasNoPassage: Bool { focus.scope == .passage && focus.passage == nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                if hasNoPassage {
                    noPassage
                } else if let statistics {
                    StatisticsFigures(statistics: statistics, sentence: focus.sentence, actions: actions)
                }
            }
        }
        .background(Color.pane)
        .task(id: Source(text: document.content, range: focus.range)) { await refresh() }
    }

    private var header: some View {
        PaneHeader(title: "Statistics") {
            Picker("Statistics for", selection: $focus.scope) {
                ForEach(StatisticsFocus.Scope.allCases) { Text($0.title).tag($0) }
            }
            .paneMenu()
            .help("Statistics for the whole document, the paragraph at the cursor, or the text you last selected in Visual mode")
            Menu {
                Button("Copy All Statistics") { copy(.all, "all statistics") }
                Button("Copy Summary") { copy(.summary, "the summary") }
                Button("Copy Sentence Lengths") { copy(.sentences, "the sentence lengths") }
                Divider()
                Button("Save All as CSV…") {
                    if let table = table(.all) { Exporter.saveCSV(table, documentTitle: document.title) }
                }
            } label: {
                PaneIcon(systemName: "tablecells")
            }
            .paneIconMenu()
            .disabled(statistics == nil || hasNoPassage)
            .accessibilityLabel("Copy as Table")
            .help("Copy as a table for Excel, Numbers, Word or Pages, or save as CSV")
            Button(action: actions.close) { PaneIcon(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel(isOverHistory ? "Back to History" : "Hide Statistics")
                .help(isOverHistory ? "Back to History (⇧⌘I)" : "Hide Statistics (⇧⌘I)")
        }
    }

    private var noPassage: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing selected yet").font(.ui(.body, weight: .semibold))
            Text("Press v in the text and select a passage to see figures for just that part. They stay with the passage while you work on it.")
                .font(.ui(.secondary))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    /// Works the figures out off the main thread. While the writer is typing it waits for a pause;
    /// the last figures stay until the new ones are ready.
    private func refresh() async {
        let wanted = Source(text: document.content, range: focus.range)
        guard wanted != source, !hasNoPassage else { return }
        if let source, source.text != wanted.text { try? await Task.sleep(for: .milliseconds(400)) }
        guard !Task.isCancelled else { return }
        let new = await Task.detached(priority: .userInitiated) {
            ProseStatistics(text: wanted.text, scope: wanted.range)
        }.value
        guard !Task.isCancelled else { return }
        statistics = new
        source = wanted
    }

    private func table(_ content: StatisticsTable.Content) -> StatisticsTable? {
        statistics.map {
            StatisticsTable(statistics: $0, documentTitle: document.title, scopeLabel: focus.scope.tableLabel, content: content)
        }
    }

    private func copy(_ content: StatisticsTable.Content, _ what: String) {
        guard let table = table(content) else { return }
        Exporter.copy(table)
        actions.say("Copied \(what). Paste into a spreadsheet or document.")
    }
}
