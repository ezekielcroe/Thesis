// Sheets.swift — Thesis
// Settings, and the Appearance menu.

import SwiftUI

// MARK: - Appearance menu

/// View ▸ Appearance: Match the Mac, Light or Dark.
struct AppearanceMenu: View {
    @AppStorage(Theme.Appearance.key) private var appearance: Theme.Appearance = .system

    var body: some View {
        Picker("Appearance", selection: $appearance) {
            ForEach(Theme.Appearance.allCases) { Text($0.title).tag($0) }
        }
        .onChange(of: appearance) { _, new in new.apply() }
    }
}

// MARK: - Settings

/// Thesis ▸ Settings (⌘,): a standard Mac settings window. Tabs in the toolbar, each a
/// grouped form (labels on the left, controls on the right, a short note under a group
/// where a choice needs explaining). The window takes each tab's height.
struct SettingsView: View {
    enum Tab: Hashable { case general, writing, versions }
    @State private var tab: Tab = .general

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(Tab.general)
            WritingSettings()
                .tabItem { Label("Writing", systemImage: "textformat") }
                .tag(Tab.writing)
            SnapshotSettingsPane()
                .tabItem { Label("Versions", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.versions)
        }
        .frame(width: SettingsView.width)
    }

    static let width: CGFloat = 520
}

/// One tab's form, sized to its content.
private struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form(content: content)
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @AppStorage(Theme.Appearance.key) private var appearance: Theme.Appearance = .system

    var body: some View {
        SettingsForm {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Theme.Appearance.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: appearance) { _, new in new.apply() }
            } footer: {
                Text("Applies to every Thesis window. Match the Mac follows System Settings ▸ Appearance.")
                    .settingsNote()
            }
        }
    }
}

struct WritingSettings: View {
    @AppStorage(Theme.ProseStyle.familyKey) private var proseFamily: Theme.ProseStyle.Family = .charter
    @AppStorage(Theme.ProseStyle.sizeKey) private var proseSize = Theme.ProseStyle.defaultSize
    @AppStorage(Theme.Margins.key) private var pageMargin = Theme.Margins.defaultValue
    @AppStorage(MarkdownSettings.styleEditorKey) private var markdownStyling = true

    private var isStandard: Bool {
        proseFamily == .charter && proseSize == Theme.ProseStyle.defaultSize
            && pageMargin == Theme.Margins.defaultValue && markdownStyling
    }

    var body: some View {
        SettingsForm {
            Section {
                Picker("Font", selection: $proseFamily) {
                    ForEach(Theme.ProseStyle.Family.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Size") {
                    HStack(spacing: 8) {
                        Text("\(proseSize) pt").monospacedDigit()
                        Stepper("Size", value: $proseSize, in: Theme.ProseStyle.sizes).labelsHidden()
                    }
                }
                Text("The quick brown fox jumps over the lazy dog, and the draft reads like this.")
                    .font(proseFamily.swiftUIFont(size: CGFloat(proseSize)))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Sample text in \(proseFamily.title), \(proseSize) points")
            } header: {
                Text("Type")
            } footer: {
                Text("Draft, Changes and Preview all use these. Exports use the same face at 12 pt.")
                    .settingsNote()
            }

            Section {
                LabeledContent("Margins") {
                    HStack(spacing: 8) {
                        Slider(value: $pageMargin, in: Theme.Margins.range, step: 0.02) {
                            Text("Margins")
                        } minimumValueLabel: {
                            Text("Narrow")
                        } maximumValueLabel: {
                            Text("Wide")
                        }
                        .labelsHidden()
                        .frame(width: 220)
                        Text("\(Int((pageMargin * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            } footer: {
                Text("The space either side of the text, measured from the window's edges, or from the Library and History panes when they're open.")
                    .settingsNote()
            }

            Section {
                Toggle("Format Markdown while writing", isOn: $markdownStyling)
            } footer: {
                VStack(alignment: .trailing, spacing: 16) {
                    Text("Headings, emphasis, code, quotes and lists are shown formatted in Draft and Changes, with the Markdown characters kept faint. Preview and exports always show the formatted page.")
                        .settingsNote()
                    Button("Restore Defaults") {
                        proseFamily = .charter
                        proseSize = Theme.ProseStyle.defaultSize
                        pageMargin = Theme.Margins.defaultValue
                        markdownStyling = true
                    }
                    .disabled(isStandard)
                }
            }
        }
    }
}

struct SnapshotSettingsPane: View {
    @AppStorage(SnapshotSettings.triggerKey) private var trigger: SnapshotTrigger = .pause
    @AppStorage(SnapshotSettings.pauseKey) private var pauseSeconds = SnapshotSettings.defaultPauseSeconds
    @AppStorage(SnapshotSettings.intervalKey) private var intervalMinutes = SnapshotSettings.defaultIntervalMinutes

    var body: some View {
        SettingsForm {
            Section {
                Picker("Automatic versions", selection: $trigger) {
                    ForEach(SnapshotTrigger.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                switch trigger {
                case .pause:
                    LabeledContent("Pause length") {
                        HStack(spacing: 8) {
                            Text("\(pauseSeconds) seconds").monospacedDigit()
                            Stepper("Pause length", value: $pauseSeconds, in: 5...600, step: 5).labelsHidden()
                        }
                    }
                case .interval:
                    LabeledContent("Every") {
                        HStack(spacing: 8) {
                            Text(intervalMinutes == 1 ? "1 minute" : "\(intervalMinutes) minutes").monospacedDigit()
                            Stepper("Every", value: $intervalMinutes, in: 1...120).labelsHidden()
                        }
                    }
                case .manual:
                    EmptyView()
                }
            } footer: {
                Text(trigger.detail + " You can save a version yourself at any time (⌘S or :w).")
                    .settingsNote()
            }
        }
    }
}

private extension Text {
    /// A short explanation under a group of settings.
    func settingsNote() -> some View {
        self.font(.ui(.secondary))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
