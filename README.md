# Thesis

A native macOS writing app for long-form work (theses, papers, novels) that treats prose
as ideas, not characters. You move and edit by word, clause, sentence and paragraph with
Vim-style modes, and Thesis keeps a record of how the text changed and why.

- **Modal editing**: Insert to write, Normal to move and act on whole units
  (`ds` deletes a sentence, `cp` rewrites a paragraph), Visual to select passages.
- **Snapshots**: taken automatically as you write (after a pause, on an interval, or only
  when you ask), plus named snapshots you save with ⌘S or `:w`.
- **Change tracking**: snapshots are compared sentence by sentence (added, cut,
  reworded, rewritten, moved), and you can attach a reason to any change.
- **Darlings**: everything you cut is kept and can be put back.
- **Notes** anchored to a word, clause, sentence or paragraph that stay attached as you edit.
- **Markdown** styling while writing, a formatted preview, and statistics on sentence
  length, rhythm, openers and repeated words.
- **Progress** per project: words added and cut, revision ratio, the kind of revision you're
  doing, sessions and words per hour, and when you'll reach a milestone at your actual pace.
  It's all worked out from snapshots, so there's nothing to log by hand.
- **Library** of shelves ▸ projects ▸ documents, with Recently Deleted.
- **Import** .txt, .md, Word, RTF, ODT and HTML. **Export** .txt, .md, PDF, Word, a
  `.thesis` archive with full history, and the evolution log as a document.

[TUTORIAL.md](TUTORIAL.md) walks through everything and has the full key reference.
In the app, `:help` shows a quick reference.

## Building

Open `Thesis.xcodeproj` in Xcode and press ⌘R. No packages or dependencies are needed,
only Apple frameworks (SwiftUI, AppKit, NaturalLanguage, CryptoKit).

Run the tests with ⌘U, or from the command line:

```bash
xcodebuild test -project Thesis.xcodeproj -scheme Thesis -destination 'platform=macOS'
```

Tests never touch your real library: when the app is hosting tests it stores documents
in a temporary folder.

## Where things live

| Folder | What's in it |
|---|---|
| `Thesis/Model` | `Document` (text, snapshots, darlings, notes, reasons), `Snapshot`, `Note`, `Library` (shelves and projects) |
| `Thesis/Core` | Pure logic with no UI: splitting text into units (`TextUnits`), the sentence diff (`ProseDiff`), statistics, Markdown handling, import and export formats |
| `Thesis/Editor` | `EditorEngine` (the modal grammar, testable without AppKit through `TextBuffer`), the `NSTextView` that holds the text, the editor screen and Markdown styling |
| `Thesis/Snapshots` | When automatic snapshots are taken |
| `Thesis/Views` | Evolution panel, review and note sheets, statistics, preview, import/export panels |
| `DocumentManager.swift` | Loading and saving the library |
| `ThesisTest` | Unit tests |

The whole library is stored as one JSON file,
`~/Library/Containers/GeekyZeke.Thesis/Data/Library/Application Support/Thesis/documents.json`,
in the same format as a `.thesis` backup. If that file can't be read, Thesis keeps a copy
beside it before saving anything.
