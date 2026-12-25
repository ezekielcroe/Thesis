// Tutorial.swift — Thesis
// The written tutorial, for Help ▸ Tutorial. Its text is Tutorial.md, one file for the app and
// for GitHub, so what only GitHub needs is taken out here.

import Foundation

struct Tutorial {
    /// A `##` heading and what is under it, up to the next.
    struct Section: Identifiable, Equatable {
        /// As in the text: “4. Moving around: Normal mode”.
        let title: String
        /// What links to it use: “4-moving-around-normal-mode”.
        let anchor: String
        var id: String { anchor }
    }

    /// The text to show: ordinary Markdown, where a paragraph can run over several lines.
    let markdown: String
    let sections: [Section]

    /// The copy inside the app.
    static let shared: Tutorial? = Bundle.main.url(forResource: "Tutorial", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .map { Tutorial(source: $0) }

    init(source: String) {
        var shown: [String] = [], sections: [Section] = []
        var isInContents = false
        for line in source.components(separatedBy: "\n") {
            // The window lists the sections beside the text, and its headings need no rules.
            if line == "**Contents**" { isInContents = true }
            if line == "---" { isInContents = false; continue }
            if isInContents { continue }
            shown.append(line)
            if line.hasPrefix("## ") {
                let title = String(line.dropFirst(3))
                sections.append(Section(title: title, anchor: MarkdownSource.anchor(forHeading: title)))
            }
        }
        markdown = shown.joined(separator: "\n")
        self.sections = sections
    }
}
