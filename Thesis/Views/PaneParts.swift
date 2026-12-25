// PaneParts.swift — Thesis
// What the side pane's two faces, History and Statistics, share.

import SwiftUI

/// The name of the pane, with its controls at the far end.
struct PaneHeader<Controls: View>: View {
    let title: String
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.ui(.body, weight: .semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            controls
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
    }
}

/// A symbol in a header, big enough to click.
struct PaneIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
    }
}

extension View {
    /// The menu in a header that chooses what the pane shows.
    func paneMenu() -> some View {
        pickerStyle(.menu).buttonStyle(.borderless).labelsHidden().fixedSize()
    }

    /// A menu in a header that is only a symbol.
    func paneIconMenu() -> some View {
        menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
}

/// The tint of the sentence the keys act on, behind the row the page is showing.
struct RowTint: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 6).fill(isOn ? Color(nsColor: Theme.unit) : .clear)
    }
}
