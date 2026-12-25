// StatisticsFigures.swift — Thesis
// The figures in the Statistics pane: totals, then what can be worked through in the text (long
// sentences, runs of the same length, repeated words and openers), then how lengths are spread.

import SwiftUI

struct StatisticsFigures: View {
    let statistics: ProseStatistics
    /// The sentence at the cursor: results it is in are tinted.
    let sentence: NSRange?
    let actions: StatisticsActions

    private var s: ProseStatistics { statistics }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            totals
            if !s.longestSentences.isEmpty {
                Divider()
                longest
            }
            Divider()
            similarRuns
            Divider()
            mostUsedWords
            Divider()
            openers
            Divider()
            histogram
            Divider()
            lengths("Sentence length, in words", s.sentenceLength)
            lengths("Paragraph length, in words", s.paragraphLengthInWords)
            lengths("Paragraph length, in sentences", s.paragraphLengthInSentences)
            Divider()
            Text("Totals cover all the text. Everything else covers prose only: headings, code blocks and tables are left out. A selection is widened to whole sentences. Quartiles are interpolated, as in Excel’s QUARTILE.INC. Common words are left out in English only.")
                .font(.ui(.meta))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
    }

    // MARK: Totals

    private var totals: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                total("Words", s.words.formatted())
                total("Sentences", s.sentences.formatted())
            }
            GridRow {
                total("Paragraphs", s.paragraphs.formatted())
                total("Reading time", readingTime(s.readingMinutes))
            }
            GridRow {
                total("Characters", s.characters.formatted())
                total("Without spaces", s.charactersExcludingSpaces.formatted())
            }
        }
    }

    private func total(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.ui(.title, weight: .semibold)).monospacedDigit()
            Text(label).font(.ui(.meta)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func readingTime(_ minutes: Double) -> String {
        if minutes < 1 { return "< 1 min" }
        let m = Int(minutes.rounded())
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }

    // MARK: To work through

    private var longest: some View {
        section("Longest sentences") {
            rows {
                ForEach(Array(s.longestSentences.enumerated()), id: \.offset) { _, result in
                    place(result.range) {
                        Text("\(result.words)")
                            .font(.ui(.secondary, weight: .semibold))
                            .monospacedDigit()
                            .frame(width: 24, alignment: .leading)
                            .accessibilityLabel("\(result.words) words")
                        Text(result.text).font(.ui(.secondary)).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
            }
        }
    }

    private var similarRuns: some View {
        section("Runs of similar length",
                note: "\(ProseStatistics.minimumRunLength) or more in a row, each within \(ProseStatistics.runTolerance) words of the others. Try reading them aloud.") {
            if s.similarLengthRuns.isEmpty {
                none("None. Your sentence lengths vary.")
            } else {
                rows {
                    ForEach(Array(s.similarLengthRuns.prefix(12).enumerated()), id: \.offset) { _, run in
                        place(run.range) {
                            Text("\(run.lengths.count) sentences").font(.ui(.secondary)).fixedSize()
                            Text(run.lengths.map(String.init).joined(separator: " · ") + " words")
                                .font(.ui(.meta)).monospacedDigit().foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                }
                if s.similarLengthRuns.count > 12 { none("\(s.similarLengthRuns.count - 12) more") }
            }
        }
    }

    private var mostUsedWords: some View {
        section("Most-used words", note: "Choose one to find it, then press n or N to go through them. Common words are left out.") {
            if s.mostUsedWords.isEmpty {
                none("No word appears more than once.")
            } else {
                let most = s.mostUsedWords.first?.count ?? 1
                rows {
                    ForEach(s.mostUsedWords, id: \.word) { item in
                        word(item.word, shown: item.word) {
                            Bar(share: Double(item.count) / Double(most))
                            Text("\(item.count)").font(.ui(.meta)).monospacedDigit()
                                .foregroundColor(.secondary).frame(width: 28, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private var openers: some View {
        section("Sentence openers", note: "Words that start more than one sentence.") {
            if s.openers.isEmpty {
                none("Every sentence starts differently.")
            } else {
                rows {
                    ForEach(Array(s.openerStreaks.enumerated()), id: \.offset) { _, streak in
                        place(streak.range) {
                            Text("\(streak.count) in a row start with “\(streak.word.capitalized)”").font(.ui(.secondary))
                        }
                    }
                    ForEach(s.openers, id: \.word) { item in
                        word(item.word, shown: item.word.capitalized) {
                            Bar(share: Double(item.count) / Double(max(1, s.proseSentenceCount)))
                            Text(percent(item.count, of: s.proseSentenceCount)).font(.ui(.meta)).monospacedDigit()
                                .foregroundColor(.secondary).frame(width: 28, alignment: .trailing)
                        }
                        .help("\(item.count) of \(s.proseSentenceCount) sentences")
                    }
                }
            }
        }
    }

    private func percent(_ part: Int, of whole: Int) -> String {
        whole > 0 ? "\(Int((Double(part) / Double(whole) * 100).rounded()))%" : ""
    }

    // MARK: How lengths are spread

    private var histogram: some View {
        let most = max(1, s.sentenceLengthHistogram.map(\.count).max() ?? 1)
        return section("Sentence lengths", note: "How many sentences have this many words.") {
            if s.proseSentenceCount == 0 {
                none("No sentences.")
            } else {
                VStack(spacing: 4) {
                    ForEach(s.sentenceLengthHistogram, id: \.label) { bin in
                        HStack(spacing: 8) {
                            Text(bin.label).font(.ui(.meta)).monospacedDigit().frame(width: 40, alignment: .trailing)
                            Bar(share: Double(bin.count) / Double(most))
                            Text("\(bin.count)").font(.ui(.meta)).monospacedDigit()
                                .foregroundColor(.secondary).frame(width: 28, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(bin.label) words: \(bin.count) \(bin.count == 1 ? "sentence" : "sentences")")
                    }
                }
            }
        }
    }

    private func lengths(_ title: String, _ spread: Distribution?) -> some View {
        section(title) {
            if let d = spread {
                BoxPlot(distribution: d).frame(height: 16)
                Grid(horizontalSpacing: 0, verticalSpacing: 8) {
                    GridRow {
                        figure("Min", Double(d.min))
                        figure("Q1", d.q1, help: "A quarter are this long or shorter")
                        figure("Median", d.median)
                        figure("Q3", d.q3, help: "Three quarters are this long or shorter")
                        figure("Max", Double(d.max))
                    }
                    GridRow {
                        figure("Mean", d.mean)
                        figure("SD", d.standardDeviation, help: "Standard deviation: how far from the mean they usually are")
                        figure("IQR", d.interquartileRange, help: "Interquartile range: from Q1 to Q3")
                        figure("Range", Double(d.range), help: "From the shortest to the longest")
                    }
                }
            } else {
                none("Nothing to measure.")
            }
        }
    }

    private func figure(_ label: String, _ value: Double, help: String = "") -> some View {
        let rounded = (value * 10).rounded() / 10
        return VStack(spacing: 0) {
            Text(rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded))
                .font(.ui(.secondary, weight: label == "Median" ? .semibold : .regular)).monospacedDigit()
            Text(label).font(.ui(.meta)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .help(help)
        .accessibilityElement(children: .combine)
    }

    // MARK: Parts

    private func section(_ title: String, note: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.ui(.body, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if let note { none(note) }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func none(_ text: String) -> some View {
        Text(text).font(.ui(.meta)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// Rows line up with the headings; their tint reaches a little past them on both sides.
    private func rows(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content).padding(.horizontal, -4)
    }

    /// A row that goes to `range` in the text. It is tinted while the cursor is there.
    private func place(_ range: NSRange, @ViewBuilder content: () -> some View) -> some View {
        let isHere = sentence.map { NSIntersectionRange($0, range).length > 0 } ?? false
        return Button { actions.jump(range) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                content()
                Spacer(minLength: 0)
            }
            .row()
            .background { RowTint(isOn: isHere) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isHere ? .isSelected : [])
        .help("Go there")
    }

    private func word(_ word: String, shown: String, @ViewBuilder content: () -> some View) -> some View {
        Button { actions.findWord(word) } label: {
            HStack(spacing: 8) {
                Text(shown).font(.ui(.secondary)).lineLimit(1).frame(width: 96, alignment: .leading)
                content()
            }
            .row()
        }
        .buttonStyle(.plain)
        .help("Find “\(shown)”, then n or N for the next or previous one")
    }
}

private extension View {
    /// A row to click: 28 pt high at least, and all of it answers.
    func row() -> some View {
        padding(.horizontal, 4)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// How large something is next to the largest.
private struct Bar: View {
    let share: Double

    var body: some View {
        GeometryReader { space in
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.primary.opacity(0.45))
                .frame(width: share > 0 ? max(2, space.size.width * min(1, share)) : 0)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// Min–max whisker, Q1–Q3 box, median line and mean dot, scaled to this row's own range.
struct BoxPlot: View {
    let distribution: Distribution

    var body: some View {
        GeometryReader { geo in
            let d = distribution
            let low = Double(d.min), high = Double(max(d.max, d.min + 1))
            let x: (Double) -> CGFloat = { CGFloat(($0 - low) / (high - low)) * geo.size.width }
            let midY = geo.size.height / 2
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: x(Double(d.min)), y: midY))
                    p.addLine(to: CGPoint(x: x(Double(d.max)), y: midY))
                }
                .stroke(Color.secondary, lineWidth: 1)
                Rectangle()
                    .fill(Color.primary.opacity(0.1))
                    .overlay(Rectangle().stroke(Color.secondary, lineWidth: 1))
                    .frame(width: max(1, x(d.q3) - x(d.q1)), height: geo.size.height)
                    .offset(x: x(d.q1))
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2, height: geo.size.height)
                    .offset(x: x(d.median) - 1)
                Circle()
                    .fill(Color.primary)
                    .frame(width: 4, height: 4)
                    .offset(x: x(d.mean) - 2, y: midY - 2)
            }
        }
        .help("The line runs from the shortest to the longest. Half of them are in the box. The bar in it is the median and the dot is the mean.")
        .accessibilityHidden(true)      // the numbers under it say the same
    }
}
