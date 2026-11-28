// ReviewSheet.swift — Thesis
// "What did I change, and why?" Lists the changes since the last named snapshot,
// lets the writer note a reason against any of them, and saves a named snapshot.
// Opened with ⌘S, :w, or :review.

import SwiftUI

struct ReviewSheet: View {
    @ObservedObject var document: Document
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var changes: [ProseChange] = []
    @State private var name = ""
    @State private var note = ""
    @State private var nameError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Changes").font(.ui(.body, weight: .semibold))
            Text(sinceLabel).font(.ui(.secondary)).foregroundColor(.secondary)

            if changes.isEmpty {
                Text("Nothing has changed since then.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                            VStack(alignment: .leading, spacing: 8) {
                                ChangeRow(change: change)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Why (optional)").font(.ui(.meta)).foregroundColor(.secondary)
                                    TextField("", text: reasonBinding(for: change.fingerprint))
                                        .textFieldStyle(.roundedBorder)
                                        .font(.ui(.secondary))
                                        .accessibilityLabel("Why")
                                }
                            }
                            .padding(12)
                            .background(Color.pane)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.hairline))
                        }
                    }
                }
                .frame(minHeight: 200, maxHeight: 420)
            }

            Divider()

            Text("Save as a named snapshot").font(.ui(.body, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Name").font(.ui(.secondary)).foregroundColor(.secondary)
                TextField("", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Name")
                    .onChange(of: name) { _, new in
                        if nameError != nil, !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { nameError = nil }
                    }
                if let nameError {
                    Text(nameError).font(.ui(.secondary)).foregroundColor(Color(nsColor: .systemRed))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("What changed in your thinking (optional)").font(.ui(.secondary)).foregroundColor(.secondary)
                TextField("", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .accessibilityLabel("What changed in your thinking")
            }

            HStack {
                Text("Reasons are kept even if you close without saving.")
                    .font(.ui(.meta)).foregroundColor(.secondary)
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Snapshot") {
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        nameError = "Give the snapshot a name, such as “Second draft”."
                        return
                    }
                    onSave(name, note)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 580)
        .onAppear {
            changes = document.changesSinceLastNamedSnapshot()
            if name.isEmpty { name = Date().formatted(date: .abbreviated, time: .shortened) }
        }
    }

    private var sinceLabel: String {
        guard let named = document.latestNamedSnapshot else { return "Since you started" }
        return "Since “\(named.name ?? "")”, \(named.timestamp.formatted(date: .abbreviated, time: .shortened))"
    }

    private func reasonBinding(for fingerprint: String) -> Binding<String> {
        Binding(
            get: { document.reason(for: fingerprint) ?? "" },
            set: { document.setReason($0, for: fingerprint) }
        )
    }
}
