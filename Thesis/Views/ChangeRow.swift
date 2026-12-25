// ChangeRow.swift — Thesis
// Shows one ProseChange: what kind it is and the text, with rewordings inline.

import SwiftUI

struct ChangeRow: View {
    let change: ProseChange
    var reason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(change.kind.displayName, systemImage: change.kind.icon)
                .font(.ui(.meta, weight: .semibold))
                .foregroundColor(.secondary)
            content(for: change)
                .font(.prose(Theme.TextSize.subheading.rawValue))
                .lineSpacing(2)
                .lineLimit(8)
                .textSelection(.enabled)
            if let reason = reason, !reason.isEmpty { WhyLine(text: reason) }
        }
    }

    private func content(for change: ProseChange) -> Text {
        switch change.kind {
        // The same marks as the Changes page: new text underlined, cut text struck through,
        // moved text with a dashed underline.
        case .added:
            return Text(change.after ?? "").underline(color: .added)
        case .cut:
            return Text(change.before ?? "").strikethrough(color: .cut).foregroundColor(.secondary)
        case .moved:
            return Text(change.after ?? "").underline(true, pattern: .dash, color: .secondary)
        case .reworded:
            return Text(diff: change.wordDiff)
        case .rewritten:
            return Text(change.before ?? "").strikethrough(color: .cut).foregroundColor(.secondary)
                + Text("\n")
                + Text(change.after ?? "").underline(color: .added)
        }
    }

}

extension Text {
    /// A rewording with its words marked: old ones struck through, new ones underlined.
    init(diff parts: [WordDiffPart]) {
        self = parts.reduce(Text("")) { result, part in
            switch part.kind {
            case .same: return result + Text(part.text)
            case .removed: return result + Text(part.text).strikethrough(color: .cut).foregroundColor(.secondary)
            case .added: return result + Text(part.text).underline(color: .added)
            }
        }
    }
}

/// A reason whose change had been undone by the time its snapshot was saved: the words it
/// was about, and the reason.
struct UndoneChangeRow: View {
    let reason: Reason

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Since Undone", systemImage: "arrow.uturn.backward")
                .font(.ui(.meta, weight: .semibold))
                .foregroundColor(.secondary)
            Text(reason.quote)
                .font(.prose(Theme.TextSize.subheading.rawValue))
                .foregroundColor(.secondary)
                .lineSpacing(2)
                .lineLimit(8)
                .textSelection(.enabled)
            WhyLine(text: reason.text)
        }
    }
}

private struct WhyLine: View {
    let text: String

    var body: some View {
        Text("Why: \(text)")
            .font(.ui(.secondary).italic())
            .foregroundColor(.secondary)
    }
}
