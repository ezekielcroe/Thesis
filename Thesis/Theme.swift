// Theme.swift — Thesis
// The look, in one place (see .ux-profile.md at the project root).
//
// Apple Native chrome with an editorial page: the interface uses the system font, colours
// and controls; the page sets prose in Charter. One accent, the writer's own macOS accent
// colour, means "you can act here" and nothing else. Green and red are data colours, used
// only where changes are shown, and always paired with a shape (underline, strikethrough,
// a mark's form) so colour is never the only signal.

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

    // MARK: - Colour (system semantic colours: they follow light, dark and the accent setting)

    /// The page the text sits on (L0).
    static let page = NSColor.textBackgroundColor
    /// Side panes: the Evolution panel and the like (L1). One neutral step from the page,
    /// derived from the system's own text background and label colour, so it follows light
    /// and dark. (The system window background is too close to white to read as a step.)
    static let pane = NSColor(name: nil) { appearance in
        var result = NSColor.textBackgroundColor
        appearance.performAsCurrentDrawingAppearance {
            let page = NSColor.textBackgroundColor.usingColorSpace(.sRGB) ?? .white
            let ink = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
            result = page.blended(withFraction: 0.05, of: ink) ?? page
        }
        return result
    }
    /// Hairlines between areas and rows.
    static let hairline = NSColor.separatorColor
    /// The only interactive colour: buttons, links, selection, focus, the caret.
    static let accent = NSColor.controlAccentColor
    /// Data colour: text added since the last named snapshot. Always with an underline or a
    /// mark's shape.
    static let added = NSColor.systemGreen
    /// Data colour: text cut. Always with a strikethrough or a mark's shape.
    static let cut = NSColor.systemRed
    /// The Trace view's page: a slightly cooler, darker sheet, so a comparison never passes
    /// for the editable text.
    static let tracePage = dynamic(light: 0xF2F3F5, dark: 0x26292C)
    /// Unchanged text in the Trace view: faded "under the paper" as far as legibility allows,
    /// still above 4.5:1 against `tracePage` (about 4.6:1 light, 4.9:1 dark).
    static let traceFaded = dynamic(light: 0x6A6E72, dark: 0x919599)

    // MARK: - Type

    /// Interface sizes in points (the profile's translation of VectorLab's scale). Nothing
    /// in the interface is smaller than `meta`.
    enum TextSize: CGFloat {
        case meta = 11, secondary = 12, body = 13, subheading = 15, title = 20, display = 26
    }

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
    static let proseParagraphSpacing: CGFloat = 8
    /// The widest the text column gets, so lines stay around 65–75 characters.
    static let measure: CGFloat = 600
    /// Space left of the text column, where change marks sit.
    static let gutter: CGFloat = 64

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
    static let page = Color(nsColor: Theme.page)
    static let pane = Color(nsColor: Theme.pane)
    static let hairline = Color(nsColor: Theme.hairline)
    static let added = Color(nsColor: Theme.added)
    static let cut = Color(nsColor: Theme.cut)
    static let tracePage = Color(nsColor: Theme.tracePage)
}

extension Font {
    /// Interface text on the profile's scale.
    static func ui(_ size: Theme.TextSize, weight: Font.Weight = .regular) -> Font {
        .system(size: size.rawValue, weight: weight)
    }

    /// Charter, for prose and for titles that belong to the writing rather than the interface.
    static func prose(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Charter", size: size).weight(weight)
    }
}
