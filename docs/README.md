# Thesis

A native macOS writing app for long-form work (theses, papers, novels) that treats prose
as ideas, not characters. You move and edit by word, clause, sentence and paragraph with
Vim-style modes, and Thesis keeps a record of how the text changed and why.

- **Modal editing**: Insert to write, Normal to move and act on whole units
  (`ds` deletes a sentence, `cp` rewrites a paragraph), Visual to select passages.
- **Versions** you save and name with ⌘S or `:w`, in a strip under the page that keeps what you
  type until you save. Automatic versions are kept as you write as well (after a pause, on an
  interval, or never).
- **Change tracking**: versions are compared sentence by sentence (added, cut,
  reworded, rewritten, moved), and you can attach a reason to any change. A reason stays with
  its sentence as you go on editing. `>` and `<` open each change beside the text, with what it
  replaced and room for the reason.
- **Darlings**: everything you cut is kept and can be put back.
- **Notes** anchored to a word, clause, sentence or paragraph that stay attached as you edit.
  Notes and reasons sit in the right margin beside their text and are written there.
- **Markdown** styling while writing, a formatted preview, and statistics on sentence
  length, rhythm, openers and repeated words.
- **Progress** per project: words added and cut, revision ratio, the kind of revision you're
  doing, sessions and words per hour, and when you'll reach a milestone at your actual pace.
  It's all worked out from versions, so there's nothing to log by hand.
- **Library** of shelves ▸ projects ▸ documents, with Recently Deleted.
- **Import** .txt, .md, Word, RTF, ODT and HTML. **Export** .txt, .md, PDF, Word, a
  `.thesis` archive with full history, and the evolution log as a document.

[The tutorial](../Thesis/Tutorial.md) walks through everything and has the full key reference. The app
shows the same file in Help ▸ Tutorial. Help ▸ Practice adds a document of short lessons to the
library, and `:help` shows a quick reference.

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
| `Thesis/Model` | `Document` (text, versions, darlings, notes, reasons), `Snapshot`, `Note`, `Reason` (how a reason stays with its change), `Timeline` (what History lists, and in what order), `Library` (shelves and projects), `Practice` (the document of lessons in the Help menu) |
| `Thesis/Core` | Pure logic with no UI: splitting text into units (`TextUnits`), the sentence diff (`ProseDiff`) and what each change says beside the text (`ChangeWording`), statistics, Markdown handling, import and export formats, and the tutorial's list of sections (`Tutorial`) |
| `Thesis/Editor` | `EditorEngine` (the modal grammar, testable without AppKit through `TextBuffer`), the `NSTextView` that holds the text, the editor screen, Markdown styling, and the right margin: `Margin` (what is in it, which change is open and what is being written, no views) and `MarginHost` (puts it in the text view). `EditorToolbar` is the toolbar, `StatisticsFocus` what Statistics is about, and `HeldPlace` keeps the reader's place when the page changes size. `Command` is the one list of commands that the command line, the menu bar, the tooltips and the key reference are made from; `CommandSuggestions` is what is offered while one is typed, and `EditorMenu` carries a menu choice to the editor on screen. `ChangeMarkView` draws the left margin's marks and finds the one under a click |
| `Thesis/Snapshots` | When automatic versions are kept |
| `Thesis/Views` | History (`HistoryPanel`, `HistoryRows`), the page with its changes marked (`ChangesView`), the margin's entries (`MarginView`, `MarginField`), the strip for saving a version (`SaveStrip`), statistics beside the text (`StatisticsPane`, `StatisticsFigures`), the menu bar (`Menus`), the list above the command line (`CommandList`), the window of keys (`KeysWindow`), the tutorial's window (`TutorialWindow`), preview and the formatted text it shares with the tutorial, PDF and Word (`MarkdownPreview`, `MarkdownRenderer`), import/export panels |
| `Tutorial.md` | The written tutorial, which the app shows in Help ▸ Tutorial |
| `DocumentManager.swift` | Loading and saving the library |
| `ThesisTest` | Unit tests |

What the app calls a version is a `Snapshot` in the code and `snapshots` in the files, so that
libraries saved earlier still open. A version the writer saves has a name; an automatic one has none.
`WordingTests` checks that the older word stays out of the menus, messages, settings and exported log.

To add a command, give it a case in `Thesis/Editor/Command.swift` and place it in `Thesis/Views/Menus.swift`.
`CommandTests` fails if a command is missing from the menu bar or takes a shortcut already in use.

To change a lesson in Help ▸ Practice, edit the text in `Thesis/Model/Practice.swift` and the same step
in `PracticeTests`, which follows the lessons key by key and fails if one asks for something the editor
doesn't do.

To change the tutorial, edit `Thesis/Tutorial.md`. A `##` heading is a section in the window's list, and
the link to it in Contents, which only GitHub shows, has to match. `TutorialTests` fails if a link leads
nowhere.

The whole library is stored as one JSON file,
`~/Library/Containers/GeekyZeke.Thesis/Data/Library/Application Support/Thesis/documents.json`,
in the same format as a `.thesis` backup. If that file can't be read, Thesis keeps a copy
beside it before saving anything.
