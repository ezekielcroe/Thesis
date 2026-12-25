// MarkdownRenderer.swift — Thesis
// Turns the document's Markdown into formatted text, for the preview and for PDF export.
// Uses Foundation's own CommonMark parser (AttributedString(markdown:)), so no packages
// are needed. Supported: headings, paragraphs, bold, italic, strikethrough, inline code,
// code blocks, block quotes, bulleted and numbered (nested) lists, links, horizontal
// rules and tables. Images show their description text.

import AppKit

enum MarkdownRenderer {

    struct Style {
        var textColor: NSColor
        var secondaryColor: NSColor
        var accentColor: NSColor
        var codeBackground: NSColor
        /// Under each row of a table.
        var ruleColor: NSColor
        var baseSize: CGFloat
        /// Above a heading, as a share of `baseSize`.
        var headingSpace: CGFloat = 0.6

        /// Follows light/dark mode.
        static var screen: Style { Style(textColor: NSColor.labelColor,
                                  secondaryColor: NSColor.secondaryLabelColor,
                                  accentColor: NSColor.linkColor,
                                  codeBackground: Theme.pane,
                                  ruleColor: Theme.hairline,
                                  baseSize: Theme.proseSize) }

        /// Black on white whatever the app's appearance, sized for paper.
        static let print = Style(textColor: .black,
                                 secondaryColor: NSColor(white: 0.35, alpha: 1),
                                 accentColor: NSColor(srgbRed: 0.1, green: 0.3, blue: 0.7, alpha: 1),
                                 codeBackground: NSColor(white: 0.93, alpha: 1),
                                 ruleColor: NSColor(white: 0.75, alpha: 1),
                                 baseSize: 12)
    }

    /// - Parameter eachLineIsAParagraph: Thesis's own rule, for the writer's text. The tutorial is
    ///   ordinary Markdown, where a paragraph can run over several lines.
    /// - Parameter drawsTables: Whether tables are drawn, or set as lines with tabs between the cells.
    static func render(title: String?, markdown: String, style: Style,
                       eachLineIsAParagraph: Bool = true, drawsTables: Bool = true) -> NSAttributedString {
        let result = NSMutableAttributedString()

        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            let titleStyle = NSMutableParagraphStyle()
            titleStyle.paragraphSpacing = style.baseSize * 1.2
            result.append(NSAttributedString(string: title, attributes: [
                .font: serif(size: style.baseSize * 1.8, bold: true),
                .foregroundColor: style.textColor,
                .paragraphStyle: titleStyle,
            ]))
        }

        let source = eachLineIsAParagraph ? MarkdownSource.normalizedForRendering(markdown) : markdown
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible,
            languageCode: nil
        )
        guard let parsed = try? AttributedString(markdown: source, options: options) else {
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(NSAttributedString(string: markdown, attributes: [
                .font: serif(size: style.baseSize, bold: false),
                .foregroundColor: style.textColor,
            ]))
            return result
        }

        var previousLeaf: Int?
        var previousListItem: Int?
        var table: Table?
        var previousCell: BlockInfo.Cell?
        var headings: [Int] = []

        for run in parsed.runs {
            var block = BlockInfo(run.presentationIntent)
            var text = String(parsed[run.range].characters)

            // Each block is a paragraph of its own, and so is each cell of a table that is drawn.
            if let leaf = block.leafIdentity, leaf != previousLeaf {
                let tabbedCell = drawsTables ? nil : block.cell
                let isInSameRow = tabbedCell != nil && tabbedCell?.row == previousCell?.row
                if previousLeaf != nil || result.length > 0, !isInSameRow {
                    // The line break that ends a cell belongs to the cell.
                    result.append(NSAttributedString(string: "\n", attributes: table?.attributes
                        ?? [.font: serif(size: style.baseSize, bold: false)]))
                }
                if let tabbedCell {
                    let tabs = tabbedCell.column - (isInSameRow ? previousCell?.column ?? 0 : 0)
                    result.append(NSAttributedString(string: String(repeating: "\t", count: tabs), attributes: [
                        .font: serif(size: style.baseSize, bold: false),
                        .paragraphStyle: paragraphStyle(for: block, style: style),
                    ]))
                } else if let cell = block.cell {
                    if table?.identity != cell.table {
                        table?.close(in: result)
                        table = Table(cell, style: style)
                    }
                    table?.move(to: cell, in: result)
                } else if let finished = table {
                    finished.close(in: result)
                    table = nil
                    block.followsTable = true
                }
                if block.headerLevel != nil { headings.append(result.length) }
                // First paragraph of a list item: put its bullet or number in front.
                if let item = block.listItem, item.identity != previousListItem {
                    let marker = block.isOrderedList ? "\(item.ordinal)." : "•"
                    result.append(NSAttributedString(string: marker + "\t", attributes: [
                        .font: serif(size: style.baseSize, bold: false),
                        .foregroundColor: style.secondaryColor,
                        .paragraphStyle: paragraphStyle(for: block, style: style),
                    ]))
                    previousListItem = item.identity
                }
                previousLeaf = leaf
                previousCell = block.cell
            }

            if block.isThematicBreak {
                text = "⁂"
            }
            if block.isCodeBlock, text.hasSuffix("\n") {
                text.removeLast()
            }

            var look = attributes(for: run, block: block, style: style)
            if let table { look[.paragraphStyle] = table.paragraphStyle }
            result.append(NSAttributedString(string: text, attributes: look))
        }
        if let table {
            if table.isMissingCells { result.append(NSAttributedString(string: "\n", attributes: table.attributes)) }
            table.close(in: result)
        }
        name(headings, in: result)
        return result
    }

    /// Marks each heading with what links to it use. A repeated one gets a number, as on GitHub.
    private static func name(_ headings: [Int], in result: NSMutableAttributedString) {
        let text = result.string as NSString
        var used: [String: Int] = [:]
        for start in headings {
            var end = 0
            text.getParagraphStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: start, length: 0))
            guard end > start else { continue }
            let range = NSRange(location: start, length: end - start)
            let anchor = MarkdownSource.anchor(forHeading: text.substring(with: range))
            let repeats = used[anchor, default: 0]
            used[anchor] = repeats + 1
            result.addAttribute(.headingAnchor, value: repeats == 0 ? anchor : "\(anchor)-\(repeats)", range: range)
        }
    }

    // MARK: - Tables

    /// A table being written, one cell after another. Markdown says nothing of an empty cell, so
    /// those are put in here.
    private final class Table {
        let identity: Int
        private let table = NSTextTable()
        private let alignments: [NSTextAlignment]
        private let style: Style
        private var row = 0, column = -1
        private var rowIdentity: Int
        private var cells: [(column: Int, start: Int, block: NSTextTableBlock)] = []
        /// Of the latest cell.
        private(set) var paragraphStyle = NSParagraphStyle.default

        init(_ cell: BlockInfo.Cell, style: Style) {
            identity = cell.table
            alignments = cell.alignments
            rowIdentity = cell.row
            self.style = style
            table.numberOfColumns = max(alignments.count, 1)
            table.collapsesBorders = true
            table.setContentWidth(100, type: .percentageValueType)
        }

        var isMissingCells: Bool { column < alignments.count - 1 }

        var attributes: [NSAttributedString.Key: Any] {
            [.font: serif(size: style.baseSize, bold: false), .paragraphStyle: paragraphStyle]
        }

        func move(to cell: BlockInfo.Cell, in result: NSMutableAttributedString) {
            if cell.row != rowIdentity {
                finish(in: result)
                rowIdentity = cell.row
                row += 1
                column = -1
            }
            while column < cell.column - 1 { addEmptyCell(in: result) }
            nextCell(at: result.length)
        }

        func close(in result: NSMutableAttributedString) {
            finish(in: result)
            narrowColumns(in: result)
        }

        /// Fills the row with empty cells.
        private func finish(in result: NSMutableAttributedString) {
            while isMissingCells { addEmptyCell(in: result) }
        }

        private func addEmptyCell(in result: NSMutableAttributedString) {
            nextCell(at: result.length)
            result.append(NSAttributedString(string: "\n", attributes: attributes))
        }

        /// Columns share the width equally unless told otherwise, which leaves a column of keys or
        /// numbers far from what it is about. A short one gets the width of its longest cell, and
        /// the others share the rest. If all are short, the last takes the rest.
        private func narrowColumns(in result: NSAttributedString) {
            var widths = [CGFloat](repeating: 0, count: table.numberOfColumns)
            for (index, cell) in cells.enumerated() where widths.indices.contains(cell.column) {
                let end = index + 1 < cells.count ? cells[index + 1].start : result.length
                let text = NSMutableAttributedString(attributedString: result.attributedSubstring(
                    from: NSRange(location: cell.start, length: end - cell.start)))
                // In its table it would measure as wide as the table.
                text.removeAttribute(.paragraphStyle, range: NSRange(location: 0, length: text.length))
                widths[cell.column] = max(widths[cell.column], text.size().width.rounded(.up))
            }
            var short = Set(widths.indices.filter { widths[$0] <= style.baseSize * 11 })
            if short.count == widths.count {
                guard alignments.last == .natural else { return }
                short.remove(widths.count - 1)
            }
            for cell in cells where short.contains(cell.column) {
                cell.block.setContentWidth(widths[cell.column] + 1, type: .absoluteValueType)
            }
        }

        private func nextCell(at start: Int) {
            column += 1
            let base = style.baseSize
            let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
            block.setWidth(base * 0.35, type: .absoluteValueType, for: .padding, edge: .minY)
            block.setWidth(base * 0.35, type: .absoluteValueType, for: .padding, edge: .maxY)
            block.setWidth(column == alignments.count - 1 ? 0 : base, type: .absoluteValueType, for: .padding, edge: .maxX)
            block.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
            block.setBorderColor(style.ruleColor)
            block.verticalAlignment = .topAlignment
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = base * 0.2
            // Code is set smaller, and has to share its row's baseline.
            paragraph.minimumLineHeight = Self.lineHeights.defaultLineHeight(for: serif(size: base, bold: true))
            paragraph.alignment = alignments.indices.contains(column) ? alignments[column] : .natural
            paragraph.textBlocks = [block]
            paragraphStyle = paragraph
            cells.append((column, start, block))
        }

        private static let lineHeights = NSLayoutManager()
    }

    // MARK: - Block structure

    /// What a run sits inside, worked out by kind rather than by position, so it doesn't
    /// depend on the order PresentationIntent lists its components in.
    private struct BlockInfo {
        var leafIdentity: Int?
        var headerLevel: Int?
        var isCodeBlock = false
        var isThematicBreak = false
        var isHeaderRow = false
        var cell: Cell?
        /// The first block after a table, which needs room above it.
        var followsTable = false
        var quoteDepth = 0
        var listDepth = 0
        var listItem: (identity: Int, ordinal: Int)?
        var isOrderedList = false
        var isCentered: Bool { isThematicBreak }

        /// Where a table's cell is.
        struct Cell {
            var table = 0, row = 0, column = 0
            var alignments: [NSTextAlignment] = []
        }

        init(_ intent: PresentationIntent?) {
            var innermostList: (identity: Int, ordered: Bool)?
            var cell = Cell()
            for component in intent?.components ?? [] {
                switch component.kind {
                case .paragraph:
                    leafIdentity = leafIdentity ?? component.identity
                case .header(let level):
                    leafIdentity = component.identity
                    headerLevel = level
                case .codeBlock:
                    leafIdentity = component.identity
                    isCodeBlock = true
                case .thematicBreak:
                    leafIdentity = component.identity
                    isThematicBreak = true
                case .tableCell(let column):
                    leafIdentity = component.identity
                    cell.column = column
                    self.cell = cell
                case .tableHeaderRow:
                    cell.row = component.identity
                    isHeaderRow = true
                case .tableRow:
                    cell.row = component.identity
                case .table(let columns):
                    cell.table = component.identity
                    cell.alignments = columns.map {
                        switch $0.alignment {
                        case .center: return .center
                        case .right: return .right
                        default: return .natural
                        }
                    }
                case .blockQuote:
                    quoteDepth += 1
                case .orderedList, .unorderedList:
                    listDepth += 1
                    let ordered: Bool
                    if case .orderedList = component.kind { ordered = true } else { ordered = false }
                    // Identities grow in document order, so the nested (innermost) list is the largest.
                    if innermostList == nil || component.identity > innermostList!.identity {
                        innermostList = (component.identity, ordered)
                    }
                case .listItem(let ordinal):
                    if listItem == nil || component.identity > listItem!.identity {
                        listItem = (component.identity, ordinal)
                    }
                default:
                    break
                }
            }
            isOrderedList = innermostList?.ordered ?? false
            // What the cell is in can be listed after it.
            if self.cell != nil { self.cell = cell }
        }
    }

    // MARK: - Attributes

    private static func attributes(for run: AttributedString.Runs.Run, block: BlockInfo,
                                   style: Style) -> [NSAttributedString.Key: Any] {
        var size = style.baseSize
        var bold = false
        if let level = block.headerLevel {
            size *= [1.6, 1.35, 1.18, 1.05, 1.0, 1.0][min(max(level, 1), 6) - 1]
            bold = true
        }
        if block.isHeaderRow { bold = true }

        let inline = run.inlinePresentationIntent ?? []
        var font: NSFont
        if block.isCodeBlock || inline.contains(.code) {
            font = NSFont.monospacedSystemFont(ofSize: size * 0.88, weight: bold ? .semibold : .regular)
        } else {
            font = serif(size: size, bold: bold || inline.contains(.stronglyEmphasized))
            if inline.contains(.emphasized) || block.quoteDepth > 0 {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
        }

        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: block.quoteDepth > 0 || block.isThematicBreak ? style.secondaryColor : style.textColor,
            .paragraphStyle: paragraphStyle(for: block, style: style),
        ]
        if block.isCodeBlock || inline.contains(.code) {
            attrs[.backgroundColor] = style.codeBackground
        }
        if inline.contains(.strikethrough) {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let link = run.link {
            attrs[.link] = link
            attrs[.foregroundColor] = style.accentColor
        }
        return attrs
    }

    private static func paragraphStyle(for block: BlockInfo, style: Style) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        let base = style.baseSize
        p.lineSpacing = base * 0.35
        p.paragraphSpacing = block.isCodeBlock ? base * 0.2 : base * 0.6
        if block.headerLevel != nil {
            p.paragraphSpacingBefore = base * style.headingSpace
        } else if block.followsTable {
            p.paragraphSpacingBefore = base * 0.8
        }
        if block.isCentered {
            p.alignment = .center
        }

        let indentStep = base * 1.5
        var indent = CGFloat(block.quoteDepth) * indentStep
        if block.listDepth > 0 {
            indent += CGFloat(block.listDepth - 1) * indentStep
            let textStart = indent + indentStep
            p.firstLineHeadIndent = indent
            p.headIndent = textStart
            p.tabStops = [NSTextTab(textAlignment: .left, location: textStart)]
        } else {
            p.firstLineHeadIndent = indent
            p.headIndent = indent
            if block.cell != nil {
                p.tabStops = (1...8).map { NSTextTab(textAlignment: .left, location: indent + CGFloat($0) * base * 9) }
            }
        }
        return p
    }

    static func serif(size: CGFloat, bold: Bool) -> NSFont {
        Theme.prose(size, bold: bold)
    }
}

extension NSAttributedString.Key {
    /// On a heading: what a link to it uses, without the #.
    static let headingAnchor = NSAttributedString.Key("ThesisHeadingAnchor")
}
