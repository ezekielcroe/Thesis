// DocumentExport.swift — Thesis
// What gets written when exporting: the current text as .txt / .md (PDF is drawn in
// Exporter.swift), and the .thesis archive, a complete backup of one or more
// documents that can be imported again.

import Foundation

enum ExportFormat: String, CaseIterable, Identifiable {
    case plainText = "txt"
    case markdown = "md"
    case pdf = "pdf"
    case word = "docx"
    case archive = "thesis"

    var id: String { rawValue }
    var fileExtension: String { rawValue }

    var menuTitle: String {
        switch self {
        case .plainText: return "Plain Text (.txt)…"
        case .markdown: return "Markdown (.md)…"
        case .pdf: return "PDF…"
        case .word: return "Word (.docx)…"
        case .archive: return "Thesis Archive with History (.thesis)…"
        }
    }

    /// What to type after `:export`.
    var commandName: String { self == .archive ? "archive" : rawValue }

    /// For `:export txt`, `:export md`, `:export pdf`, `:export archive`.
    init?(command: String) {
        switch command.lowercased() {
        case "txt", "text", "plain": self = .plainText
        case "md", "markdown": self = .markdown
        case "pdf": self = .pdf
        case "docx", "word": self = .word
        case "thesis", "archive", "backup": self = .archive
        default: return nil
        }
    }
}

enum DocumentExport {

    // MARK: - Latest work

    /// The text exactly as written.
    static func plainText(_ document: Document) -> String {
        let text = document.content
        return text.hasSuffix("\n") || text.isEmpty ? text : text + "\n"
    }

    /// The title as a heading, then the text as Markdown. Markdown is kept as written,
    /// with blank lines added where the editor's one-line-per-paragraph convention
    /// needs them (see MarkdownSource), so other apps show the same paragraphs.
    static func markdown(_ document: Document) -> String {
        let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var body = MarkdownSource.normalizedForRendering(document.content)
        while body.hasSuffix("\n") { body.removeLast() }
        while body.hasPrefix("\n") { body.removeFirst() }
        let heading = title.isEmpty ? "" : "# \(title)\n\n"
        return heading + body + "\n"
    }

    static func suggestedFileName(title: String, format: ExportFormat) -> String {
        "\(fileBaseName(title)).\(format.fileExtension)"
    }

    /// A title made safe to use as a file or folder name.
    static func fileBaseName(_ title: String) -> String {
        let cleaned = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|").union(.newlines))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled" : cleaned
    }

    // MARK: - Archive (full backup)

    enum ArchiveError: LocalizedError {
        case unrecognized

        var errorDescription: String? {
            "This file isn't a Thesis archive."
        }
    }

    private struct Archive: Codable {
        let format: String
        let version: Int
        let exportedAt: Date
        let documents: [Document]
        /// Shelves and projects (version 2 on; absent when archiving a single document).
        let groups: [LibraryGroup]?
        /// Documents in Recently Deleted (only in the app's own save file).
        let recentlyDeleted: [Document]?
    }

    /// What an archive holds.
    struct Contents {
        var documents: [Document]
        var groups: [LibraryGroup]
        var recentlyDeleted: [Document]
    }

    static let archiveFormat = "thesis-archive"

    /// Everything about the documents: text, snapshots, darlings, notes and reasons.
    /// With `groups`, the shelves and projects are kept too (a backup of the whole
    /// library, and the app's own save file).
    static func archiveData(_ documents: [Document], groups: [LibraryGroup]? = nil,
                            recentlyDeleted: [Document]? = nil) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Archive(format: archiveFormat, version: 2, exportedAt: Date(),
                                          documents: documents, groups: groups,
                                          recentlyDeleted: recentlyDeleted))
    }

    /// Reads a .thesis archive, or the app's own `documents.json` (the same format), with
    /// the shelves and projects it holds, if any.
    static func library(fromArchive data: Data) throws -> Contents {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let archive = try? decoder.decode(Archive.self, from: data), archive.format == archiveFormat else {
            throw ArchiveError.unrecognized
        }
        return Contents(documents: archive.documents, groups: archive.groups ?? [],
                        recentlyDeleted: archive.recentlyDeleted ?? [])
    }
}
