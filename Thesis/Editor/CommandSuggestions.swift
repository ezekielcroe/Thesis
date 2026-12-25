// CommandSuggestions.swift — Thesis
// What a half-typed command could be. No views: the list is drawn by CommandList.swift, and the
// engine runs the one that is chosen.

import Foundation

struct CommandSuggestion: Equatable, Identifiable {
    /// What the command line says once it is taken.
    let line: String
    /// What could be typed after that.
    var argument: String?
    let detail: String
    var shortcut: String?
    /// It can't run as it is: Return fills it in, for the rest to be chosen.
    var needsMore = false

    var id: String { line }
}

struct CommandSuggestions: Equatable {
    var list: [CommandSuggestion] = []
    /// Return runs the first one. False if nothing has been typed, or it only turned up in a
    /// description: then the writer has to choose it.
    var isFirstChosen = false

    init() {}

    init(for line: String, snapshots: [Snapshot]) {
        let (word, argument) = Self.parts(line)
        let commands = Self.commands(for: word)
        guard let argument, let command = commands.first else {
            list = commands.map { Self.row($0) }
            if !word.isEmpty {
                isFirstChosen = !commands.isEmpty
                list += Self.described(by: word).filter { !commands.contains($0) }.map { Self.row($0) }
            }
            return
        }
        switch command {
        case .export:
            list = Self.exports(for: argument)
        case .changes:
            list = Self.snapshots(called: argument, in: snapshots).map {
                CommandSuggestion(line: "changes \($0.name ?? "")",
                                  detail: "Saved " + $0.timestamp.formatted(date: .abbreviated, time: .omitted))
            }
            if list.isEmpty, argument.isEmpty { list = [Self.row(command)] }
        case .save where !argument.isEmpty:
            list = [CommandSuggestion(line: "save \(argument)", detail: "Save a version named “\(argument)”")]
        case .rename where !argument.isEmpty:
            list = [CommandSuggestion(line: "rename \(argument)", detail: "Rename the document to “\(argument)”")]
        default:
            list = [Self.row(command)]
        }
        isFirstChosen = !list.isEmpty
    }

    // MARK: Finding commands

    /// The command's name, and what follows it; nil until a space has been typed.
    static func parts(_ line: String) -> (word: String, argument: String?) {
        let line = line.drop { $0 == " " }
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        return (parts.first.map { $0.lowercased() } ?? "",
                parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : nil)
    }

    /// The commands `word` names or begins to name, likeliest first; all of them for no word.
    static func commands(for word: String) -> [Command] {
        guard !word.isEmpty else { return Command.listed }
        let exact = Command.allCases.filter { $0.details.names.contains(word) }
        let byName = Command.listed.filter { $0.details.names[0].hasPrefix(word) }
        let byOtherName = Command.listed.filter { $0.details.names.contains { $0.hasPrefix(word) } }
        return (exact + byName + byOtherName).withoutRepeats()
    }

    /// Commands with a word in their description that starts with `word`.
    private static func described(by word: String) -> [Command] {
        guard word.count >= 3 else { return [] }
        return Command.listed.filter {
            $0.details.summary.lowercased().split { !$0.isLetter }.contains { $0.hasPrefix(word) }
        }
    }

    /// Named snapshots called `name`, or that start with it, or have it in their name; the newest
    /// first of each. Of two with the same name, the newest.
    static func snapshots(called name: String, in snapshots: [Snapshot]) -> [Snapshot] {
        var names = Set<String>()
        let named = snapshots.reversed().filter { snapshot in
            guard !snapshot.isAutomatic, let name = snapshot.name else { return false }
            return names.insert(name.lowercased()).inserted
        }
        guard !name.isEmpty else { return named }
        func called(_ matches: (String) -> Bool) -> [Snapshot] { named.filter { matches($0.name ?? "") } }
        let ids = (called { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
            + called { $0.range(of: name, options: [.caseInsensitive, .anchored]) != nil }
            + called { $0.localizedCaseInsensitiveContains(name) }).map(\.id).withoutRepeats()
        return ids.compactMap { id in named.first { $0.id == id } }
    }

    // MARK: Rows

    private static func row(_ command: Command) -> CommandSuggestion {
        let details = command.details
        var needsMore = false
        if case .required = details.argument { needsMore = true }
        return CommandSuggestion(line: details.names[0], argument: details.argument.label, detail: details.summary,
                                 shortcut: details.shortcut?.symbols, needsMore: needsMore)
    }

    private static func exports(for argument: String) -> [CommandSuggestion] {
        let typed = argument.lowercased()
        let documents = ExportFormat.allCases.filter {
            typed.isEmpty || $0.commandName.hasPrefix(typed) || ExportFormat(command: typed) == $0
        }.map { CommandSuggestion(line: "export \($0.commandName)", detail: $0.menuTitle.withoutEllipsis) }
        let logs = EvolutionLogFormat.allCases.filter { "log \($0.rawValue)".hasPrefix(typed) }
            .map { CommandSuggestion(line: "export log \($0.rawValue)", detail: $0.menuTitle.withoutEllipsis) }
        return documents + logs
    }
}

private extension Array where Element: Hashable {
    func withoutRepeats() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

private extension String {
    var withoutEllipsis: String { hasSuffix("…") ? String(dropLast()) : self }
}
