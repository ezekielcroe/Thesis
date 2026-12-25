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
    /// Side panes: the History panel and the like (L1). One neutral step from the page,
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
    /// The sentence Normal-mode keys act on: a wash of the accent, paler than a selection and
    /// than the caret on top of it. Stronger when the Mac is set to increase contrast.
    static let unit = NSColor(name: nil) { appearance in
        let strength: CGFloat
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                           .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: strength = 0.18
        case .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua: strength = 0.3
        default: strength = 0.1
        }
        return accent.withAlphaComponent(strength)
    }
    /// Data colour: text added since the last named snapshot. Always with an underline or a
    /// mark's shape.
    static let added = NSColor.systemGreen
    /// Data colour: text cut. Always with a strikethrough or a mark's shape.
    static let cut = NSColor.systemRed
    /// The Changes page: slightly cooler and darker than the draft, so a comparison never passes
    /// for the editable text.
    static let changesPage = dynamic(light: 0xF2F3F5, dark: 0x26292C)
    /// Unchanged text on the Changes page: faded as far as legibility allows,
    /// still above 4.5:1 against `changesPage` (about 4.6:1 light, 4.9:1 dark).
    static let unchanged = dynamic(light: 0x6A6E72, dark: 0x919599)

    // MARK: - Type

    /// Interface sizes in points (the profile's translation of VectorLab's scale). Nothing
    /// in the interface is smaller than `meta`.
    enum TextSize: CGFloat {
        case meta = 11, secondary = 12, body = 13, subheading = 15, title = 20, display = 26
    }

    /// The writer's prose face (Settings ▸ Font), falling back to the system serif.
    static func prose(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        ProseStyle.current.family.font(size: size, bold: bold, italic: italic)
    }

    /// The size the editor sets prose at (Settings ▸ Size).
    static var proseSize: CGFloat { ProseStyle.current.size }
    /// Leading between lines of prose, tuned per face (≈1.55–1.6 line height).
    static var proseLineSpacing: CGFloat { ProseStyle.current.lineSpacing }
    /// Space after a paragraph.
    static var proseParagraphSpacing: CGFloat { ProseStyle.current.paragraphSpacing }
    /// Space left of the text column, where change marks sit: the narrowest a margin gets.
    static let gutter: CGFloat = 64

    // MARK: - Margins

    /// Settings ▸ Margins: the space either side of the text, as a share of the page's
    /// width. The page runs between the window's edges, or between the panes when the
    /// Library or the History panel is open, so the text stays centred in what is left.
    enum Margins {
        static let key = "pageMargin"
        static let defaultValue = 0.2
        static let range = 0.04...0.3
        /// However wide the margins, the text keeps at least this much room.
        static let minimumTextWidth: CGFloat = 320

        static var current: Double {
            let value = UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue
            return min(max(value, range.lowerBound), range.upperBound)
        }

        /// The margin either side of the text on a page `width` wide.
        static func side(forWidth width: CGFloat, share: Double = current) -> CGFloat {
            let wanted = max(gutter, (width * share).rounded())
            let roomy = max(gutter, ((width - minimumTextWidth) / 2).rounded())
            return min(wanted, roomy)
        }
    }

    /// The face, size and margins of the page, as Settings has them now. Every view of the
    /// page (Draft, Changes, Preview) is set from one of these.
    struct PageStyle: Equatable {
        var prose: ProseStyle
        var margin: Double

        static var current: PageStyle { PageStyle(prose: .current, margin: Margins.current) }
    }

    /// The face and size prose is set in: the same in Draft, Changes, Preview and exports, so
    /// switching between them never changes the type.
    struct ProseStyle: Hashable {
        var family: Family
        var size: CGFloat

        static let familyKey = "proseFamily"
        static let sizeKey = "proseSize"
        static let defaultSize = 17
        static let sizes = 13...24

        static var current: ProseStyle {
            let defaults = UserDefaults.standard
            let family = defaults.string(forKey: familyKey).flatMap(Family.init(rawValue:)) ?? .charter
            let size = defaults.object(forKey: sizeKey) as? Int ?? defaultSize
            return ProseStyle(family: family, size: CGFloat(min(max(size, sizes.lowerBound), sizes.upperBound)))
        }

        /// A curated set of text faces that ship with macOS, each with its own line height.
        enum Family: String, CaseIterable, Identifiable {
            case charter, newYork, iowan, georgia, palatino, sfPro

            var id: String { rawValue }

            var title: String {
                switch self {
                case .charter: return "Charter"
                case .newYork: return "New York"
                case .iowan: return "Iowan Old Style"
                case .georgia: return "Georgia"
                case .palatino: return "Palatino"
                case .sfPro: return "SF Pro"
                }
            }

            /// Line height as a multiple of the size. Faces with taller natural lines get less.
            var lineHeight: CGFloat {
                switch self {
                case .charter, .iowan, .palatino: return 1.6
                case .newYork, .georgia: return 1.55
                case .sfPro: return 1.5
                }
            }

            func font(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
                var traits: NSFontTraitMask = []
                if bold { traits.insert(.boldFontMask) }
                if italic { traits.insert(.italicFontMask) }
                switch self {
                case .newYork, .sfPro:
                    let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
                    var descriptor = base.fontDescriptor
                    if self == .newYork, let serif = descriptor.withDesign(.serif) { descriptor = serif }
                    if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
                    return NSFont(descriptor: descriptor, size: size) ?? base
                default:
                    let name: String
                    switch self {
                    case .iowan: name = "Iowan Old Style"
                    case .georgia: name = "Georgia"
                    case .palatino: name = "Palatino"
                    default: name = "Charter"
                    }
                    if let font = NSFontManager.shared.font(withFamily: name, traits: traits, weight: 5, size: size) {
                        return font
                    }
                    return Family.newYork.font(size: size, bold: bold, italic: italic)
                }
            }

            /// The face's name for SwiftUI text (titles that belong to the writing).
            func swiftUIFont(size: CGFloat) -> Font {
                switch self {
                case .newYork: return .system(size: size, design: .serif)
                case .sfPro: return .system(size: size)
                case .charter: return .custom("Charter", size: size)
                case .iowan: return .custom("Iowan Old Style", size: size)
                case .georgia: return .custom("Georgia", size: size)
                case .palatino: return .custom("Palatino", size: size)
                }
            }
        }

        private static var lineSpacingCache: [String: CGFloat] = [:]

        /// Leading that brings the face's natural line up to its line height.
        var lineSpacing: CGFloat {
            let key = "\(family.rawValue)-\(size)"
            if let cached = Self.lineSpacingCache[key] { return cached }
            let natural = NSLayoutManager().defaultLineHeight(for: family.font(size: size))
            let result = max(0, (size * family.lineHeight - natural).rounded())
            Self.lineSpacingCache[key] = result
            return result
        }

        var paragraphSpacing: CGFloat { (size * 8 / 17).rounded() }
    }

    // MARK: - Motion

    /// The app's motion, in one place. Only position and opacity move; arrivals ease out,
    /// departures ease in. Under Reduce Motion, things that would move only fade, and rows
    /// that would push others aside change instantly. Nothing takes longer than 300 ms.
    ///
    /// Changes marks the page in place, so it only fades in and out over the draft. Preview is a
    /// printed sheet: it slides in blank from the trailing edge, then its text inks in. Going
    /// back, the ink fades and the sheet slides off. The draft itself never moves.
    enum Motion {
        /// The preview's sheet sliding in over the page, blank.
        static let slideIn: Double = 0.18
        /// Its text inking in.
        static let inkIn: Double = 0.08
        /// Its text fading before the sheet leaves.
        static let inkOut: Double = 0.06
        /// The sheet sliding off, blank.
        static let slideOut: Double = 0.2
        /// One frame: time for a view to be laid out before it starts to move.
        static let frame: Double = 0.017
        /// Cross-fades: the Changes page, hints, confirmations.
        static let fade: Double = 0.15
        /// Rows opening and closing (disclosures, library groups).
        static let disclose: Double = 0.2

        /// How long a verb or `:` waits before what can follow it appears, so fluent typing never
        /// flashes it.
        static let hintDelay: Duration = .milliseconds(400)

        /// Rows opening or closing push the rows below them, so Reduce Motion makes it instant.
        static func disclosure(_ reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .easeOut(duration: disclose)
        }

        /// A side pane sliding in or out (the system's own slide, at our pace).
        static func pane(_ reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .easeInOut(duration: 0.25)
        }
    }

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

/// Makes a change with no animation, even inside an animated transaction.
@MainActor
func withoutAnimation(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
}

extension Color {
    static let page = Color(nsColor: Theme.page)
    static let pane = Color(nsColor: Theme.pane)
    static let hairline = Color(nsColor: Theme.hairline)
    static let added = Color(nsColor: Theme.added)
    static let cut = Color(nsColor: Theme.cut)
    static let changesPage = Color(nsColor: Theme.changesPage)
}

extension Font {
    /// Interface text on the profile's scale.
    static func ui(_ size: Theme.TextSize, weight: Font.Weight = .regular) -> Font {
        .system(size: size.rawValue, weight: weight)
    }

    /// The writer's prose face, for titles that belong to the writing rather than the interface.
    static func prose(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Theme.ProseStyle.current.family.swiftUIFont(size: size).weight(weight)
    }
}
