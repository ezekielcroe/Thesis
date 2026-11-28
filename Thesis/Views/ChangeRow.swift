// ChangeRow.swift — Thesis
// Shows one ProseChange: what kind it is and the text, with rewordings inline.

import SwiftUI

extension ChangeKind {
    var color: Color {
        switch self {
        case .added, .reworded: return .bluePencil
        case .cut, .rewritten: return .redPencil
        case .moved: return .graphite
        }
    }
}

struct ChangeRow: View {
    let change: ProseChange
    var reason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(change.kind.displayName, systemImage: change.kind.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(change.kind.color)
            content(for: change)
                .font(.prose(14))
                .foregroundColor(.ink)
                .lineSpacing(2)
                .lineLimit(8)
                .textSelection(.enabled)
            if let reason = reason, !reason.isEmpty {
                Text("Why: \(reason)")
                    .font(.system(size: 12).italic())
                    .foregroundColor(.graphite)
            }
        }
    }

    private func content(for change: ProseChange) -> Text {
        switch change.kind {
        case .added:
            return Text(change.after ?? "")
        case .cut:
            return Text(change.before ?? "").strikethrough(color: .redPencil).foregroundColor(.graphite)
        case .moved:
            return Text(change.after ?? "")
        case .reworded:
            return inlineDiff(change.wordDiff)
        case .rewritten:
            return Text(change.before ?? "").strikethrough(color: .redPencil).foregroundColor(.graphite)
                + Text("\n")
                + Text(change.after ?? "")
        }
    }

    private func inlineDiff(_ parts: [WordDiffPart]) -> Text {
        parts.reduce(Text("")) { result, part in
            switch part.kind {
            case .same: return result + Text(part.text)
            case .removed: return result + Text(part.text).strikethrough(color: .redPencil).foregroundColor(.redPencil)
            case .added: return result + Text(part.text).foregroundColor(.bluePencil)
            }
        }
    }
}
