// Theme.swift — Thesis
// The look, in one place. The idea is an editor's blue pencil: the page is plain paper
// and ink, and everything Thesis says *about* the text (the mode, notes, what was added
// and what was cut) is drawn as an editor's mark in one of two pencils, blue for editing
// and red for cuts, plus a highlighter for selections.
//
// Prose is set in Charter (shipped with macOS); the interface uses the system font.

import AppKit
import SwiftUI

enum Theme {

    // MARK: - Appearance

    /// Settings ▸ Appearance: follow the Mac, or always light or dark.
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark

        static let key = "appearance"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return "Match the Mac"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }

        static var current: Appearance {
            UserDefaults.standard.string(forKey: key).flatMap(Appearance.init(rawValue:)) ?? .system
        }

        /// Applies to every Thesis window, including Settings and Progress.
        @MainActor
        func apply() {
            switch self {
            case .system: NSApp.appearance = nil
            case .light: NSApp.appearance = NSAppearance(named: .aqua)
            case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
            }
        }
    }

    // MARK: - Colour (each adapts to light and dark appearance)

    /// The page the text sits on.
    static let paper = dynamic(light: 0xFCFCFA, dark: 0x1F2321)
    /// A slightly deeper surface beside the page: the Evolution panel, the status line.
    static let margin = dynamic(light: 0xF3F4F1, dark: 0x262B29)
    /// Prose.
    static let ink = dynamic(light: 0x1E2522, dark: 0xE4E8E4)
    /// Secondary text and quiet marks (the margin rule while writing).
    static let graphite = dynamic(light: 0x69716C, dark: 0x9AA29D)
    /// Hairlines between areas.
    static let rule = dynamic(light: 0xE2E5E1, dark: 0x343A37)
    /// Editing marks: Normal mode, notes, words added, links.
    static let bluePencil = dynamic(light: 0x2B59C3, dark: 0x8DADF2)
    /// Cuts: words cut, darlings, deleting.
    static let redPencil = dynamic(light: 0xBF2E45, dark: 0xF08497)
    /// The Visual-mode selection, and searches.
    static let highlighter = dynamic(light: 0xF7E38A, dark: 0x6E5F1C)
    /// The margin rule in Visual mode (the highlighter's edge, dark enough to see).
    static let highlighterEdge = dynamic(light: 0xC9A619, dark: 0xD8BE52)

    // MARK: - Type

    /// Charter for prose, falling back to the system serif.
    static func prose(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        let name = bold ? (italic ? "Charter-BoldItalic" : "Charter-Bold") : (italic ? "Charter-Italic" : "Charter-Roman")
        if let font = NSFont(name: name, size: size) { return font }
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    /// The size the editor sets prose at.
    static let proseSize: CGFloat = 17
    /// Leading between lines of prose (≈1.55 line height at 17 pt Charter).
    static let proseLineSpacing: CGFloat = 6
    /// Space after a paragraph.
    static let proseParagraphSpacing: CGFloat = 9
    /// The widest the text column gets, so lines stay around 65–70 characters.
    static let measure: CGFloat = 600

    // MARK: - Helpers

    private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}

extension Color {
    static let paper = Color(nsColor: Theme.paper)
    static let margin = Color(nsColor: Theme.margin)
    static let ink = Color(nsColor: Theme.ink)
    static let graphite = Color(nsColor: Theme.graphite)
    static let rule = Color(nsColor: Theme.rule)
    static let bluePencil = Color(nsColor: Theme.bluePencil)
    static let redPencil = Color(nsColor: Theme.redPencil)
    static let highlighter = Color(nsColor: Theme.highlighter)
    static let highlighterEdge = Color(nsColor: Theme.highlighterEdge)
}

extension Font {
    /// Charter, for titles and figures that belong to the writing rather than the interface.
    static func prose(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Charter", size: size).weight(weight)
    }
}
