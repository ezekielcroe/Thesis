// Command.swift — Thesis
// Everything the writer can ask for by name, in one list. The command line, the menu bar, the
// tooltips and the key reference are all made from it, so they can't disagree. Verbs and moves
// (d, c, j, …) are keys only, and are not in it.

import Foundation

enum Command: CaseIterable, Identifiable {
    // These have a name to type after `:`, and are listed there in this order.
    case save, review, changes, preview, statistics, history, darlings, notes, progress,
         rename, export, settings, keys, draft
    // These are a key in Normal mode.
    case find, findNext, findPrevious, nextChange, previousChange, explain, nextNote, previousNote, addNote

    var id: Self { self }

    /// A shortcut with ⌘ that works everywhere in the app.
    struct Shortcut: Equatable {
        let key: Character
        var shift = false

        var symbols: String { (shift ? "⇧⌘" : "⌘") + String(key).uppercased() }
    }

    /// What can follow the name.
    enum Argument: Equatable {
        case none
        case optional(String)
        case required(String)

        var label: String? {
            switch self {
            case .none: return nil
            case .optional(let label), .required(let label): return label
            }
        }
    }

    struct Details {
        /// In a menu. What can be shown and hidden is only named here: “Changes”.
        let title: String
        /// In the command line's list and the key reference.
        var summary = ""
        /// What to type after `:`. The first is the one shown; the others work too.
        var names: [String] = []
        var argument = Argument.none
        var shortcut: Shortcut?
        /// The key for it in Normal mode.
        var key: String?
    }

    var details: Details {
        switch self {
        case .save:
            return Details(title: "Save Version…", summary: "Save a version, with a name",
                           names: ["save", "w", "version", "snapshot", "snap"], argument: .optional("name"),
                           shortcut: Shortcut(key: "s"))
        case .review:
            return Details(title: "Review Changes", summary: "Open the first change without a reason",
                           names: ["review"])
        case .changes:
            return Details(title: "Changes", summary: "Mark what changed since a version",
                           names: ["changes", "diff", "trace", "t"], argument: .optional("version"),
                           shortcut: Shortcut(key: "d", shift: true))
        case .preview:
            return Details(title: "Preview", summary: "Show the formatted page",
                           names: ["preview", "p"], shortcut: Shortcut(key: "p", shift: true))
        case .draft:
            return Details(title: "Draft", summary: "Go back to the draft", names: ["text", "draft", "edit"])
        case .statistics:
            return Details(title: "Statistics", summary: "Lengths, rhythm and repeated words",
                           names: ["stats", "statistics"], shortcut: Shortcut(key: "i", shift: true))
        case .history:
            return Details(title: "History", summary: "Show versions, darlings and notes",
                           names: ["history", "log"], shortcut: Shortcut(key: "e"))
        case .darlings:
            return Details(title: "Show Darlings", summary: "Show only the text you cut, in History",
                           names: ["darlings", "cuts"])
        case .notes:
            return Details(title: "Show Notes", summary: "Show only notes, in History", names: ["notes"])
        case .progress:
            return Details(title: "Show Progress", summary: "Words added and cut, pace and milestones",
                           names: ["progress", "pace", "velocity"])
        case .rename:
            return Details(title: "Rename Document", summary: "Rename the document",
                           names: ["rename", "title"], argument: .optional("title"),
                           shortcut: Shortcut(key: "r", shift: true))
        case .export:
            return Details(title: "Export", summary: "Save a copy as text, PDF or Word",
                           names: ["export"], argument: .required("format"))
        case .settings:
            return Details(title: "Settings…", summary: "Type, margins and versions",
                           names: ["settings", "set", "preferences"], shortcut: Shortcut(key: ","))
        case .keys:
            return Details(title: "Keys and Commands", summary: "What every key does",
                           names: ["help", "h", "?", "keys"], shortcut: Shortcut(key: "?"))
        case .find:
            return Details(title: "Find…", shortcut: Shortcut(key: "f"), key: "/")
        case .findNext:
            return Details(title: "Find Next", shortcut: Shortcut(key: "g"), key: "n")
        case .findPrevious:
            return Details(title: "Find Previous", shortcut: Shortcut(key: "g", shift: true), key: "N")
        case .nextChange:
            return Details(title: "Next Change", key: ">")
        case .previousChange:
            return Details(title: "Previous Change", key: "<")
        case .explain:
            return Details(title: "Edit Reason or Note", key: "Return")
        case .nextNote:
            return Details(title: "Next Note", key: "]")
        case .previousNote:
            return Details(title: "Previous Note", key: "[")
        case .addNote:
            return Details(title: "Add Note to Paragraph", key: "mp")
        }
    }

    /// Offered on the command line. `:text` works, but the draft is where it is typed.
    static let listed = allCases.filter { !$0.details.names.isEmpty && $0 != .draft }

    /// How to ask for it without the mouse: “⇧⌘D or :changes”.
    var hint: String {
        [details.shortcut?.symbols, details.names.first.map { ":" + $0 }].compactMap { $0 }.joined(separator: " or ")
    }
}
