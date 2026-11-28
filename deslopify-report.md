# Deslopify report: Thesis

## Summary

Thesis is a native macOS writing app (SwiftUI shell, AppKit `NSTextView` editor) for
long-form academic and fiction writing. It has Vim-style modal editing over prose units
(word / clause / sentence / paragraph), automatic and named snapshots, sentence-level
change tracking with reasons ("why"), a Darlings archive of cut text, anchored notes,
Markdown styling/preview, statistics, and import/export (txt, md, pdf, docx, .thesis).

**Overall state: healthier than most vibe-coded projects.** The code is small (~7,000
lines of Swift), well commented, split along sensible seams (pure `Core/` logic, an
`EditorEngine` that is testable without AppKit, thin views), and it already has 121
passing tests. There are no duplicate components, no mock data, no fake "Saved!"
handlers and no third-party dependencies. The problems are mostly about **things
going wrong quietly** (failed saves, irreversible deletes) and **performance once a
document gets long**, which matters for a thesis-length piece of work.

**Scope and assumptions (from intake)**

- Single user (the owner) for now; intended for academic and fiction work; the owner is
  comfortable with Vim.
- Critical flows: writing & saving, modal editing, snapshots & history, import / export.
- Mode: **Clean and fix**, on branch `deslopify/2026-11-28`.
- The on-disk format may change (no real data to keep compatible), though the existing
  readers for older formats are left in place unless agreed otherwise.

**Repository health warning.** The git repository has missing objects in its *older*
history (`git fsck` reports a missing commit `3f42117…` and several missing blobs).
Every file in the current commit is intact, and `origin/Overhaul1` on GitHub matches
local `Overhaul1`, so nothing current is at risk. The likely cause is that the repo
lives in iCloud Drive (`Mobile Documents/com~apple~CloudDocs`), which syncs `.git`
internals file-by-file and is known to corrupt repositories. Recommendation: keep the
working copy outside iCloud (e.g. `~/Developer/Thesis`) and rely on GitHub for backup.

## How to run and verify

```bash
# Build and run all tests (from the project root)
xcodebuild test -project Thesis.xcodeproj -scheme Thesis -destination 'platform=macOS'
```

Or open `Thesis.xcodeproj` in Xcode and press ⌘U (tests) / ⌘R (run).

## Inventory

| | |
|---|---|
| Stack | Swift 5 mode, SwiftUI + AppKit, Xcode 27.2, default actor isolation = MainActor, approachable concurrency on |
| Targets | `Thesis` (app, deployment 15.6, sandboxed, hardened runtime, user-selected files read/write) and `ThesisTests` (deployment **27.2**) |
| Dependencies | None (Foundation, NaturalLanguage, CryptoKit, AppKit) |
| Entry point | `ThesisApp.swift` (+ `AppDelegate` for files opened from Finder) |
| Screens | Sidebar library (`ContentView`), editor (`EditorView`), Evolution panel (`HistoryPanel`), sheets: review, note, help, statistics; Settings window |
| Storage | One JSON file: `~/Library/Containers/…/Application Support/Thesis/documents.json`, holding every document with its full snapshot history, rewritten on a 1-second debounce after any change |
| External services | None |
| Settings | `UserDefaults`: snapshot trigger / pause / interval, Markdown styling, Evolution panel visibility |

**Baseline checks**

- Build: succeeds. One warning in app code (`EditorEngine.swift:672`, a Swift 6
  actor-isolation warning) and ~25 of the same kind in tests.
- Tests: 121 passed, 0 failed.
- Secrets: none found (no keys, tokens or `.env` files).
- Linting / dead-code tools: none configured; no SwiftLint/Periphery on this machine.
  Manual review found no unused types or functions of note (see below).

## Slop signatures found

| Pattern | Where | Notes |
|---|---|---|
| Errors that disappear | `DocumentManager.saveDocuments()` | A failed save is only `print`ed. The writer is never told their work isn't being saved. |
| Destructive action with no confirmation or undo | Sidebar ▸ right-click ▸ Delete | Deletes the document **and its whole history** instantly. |
| Stale documentation | `README.md` | Describes files that no longer exist (`ModalEditor.swift`, `StatusBar.swift`, `UndoSystem.swift`…) and the old key map (h/l = clause). `TUTORIAL.md` and the in-app help are current. |
| Leftover artefacts in the repo | `FullProjectSource.txt` (stale 4,500-line source dump), `mergecode.py` (the script that makes it), root-level `ThesisIcon*.png` (29 MB, duplicates of the asset catalogue), `Thesis_Comprehensive_Specification.docx` | Awaiting your decision before removal. |
| Per-user Xcode files tracked | `Thesis.xcodeproj/xcuserdata/**` | Two users' scheme state committed; there's no `.gitignore`. |
| Folder name case mismatch | git tracks `Thesis/VIews/`, disk has `Thesis/Views/` | Harmless on a Mac, but GitHub and any case-sensitive checkout show `VIews`. |
| Inconsistent deployment targets | project 26.2, app 15.6, tests 27.2 | Tests can only run on macOS 27. |

## Changes made

All on branch `deslopify/2026-11-28` (9 commits on top of `Overhaul1`), nothing pushed.
The full test suite was run after every commit and passes each time.

| Commit | Kind | What changed |
|---|---|---|
| `463dc5f` | Safety net | Tests for the library on disk. `DocumentManager` takes its storage folder; **test runs no longer load, snapshot and rewrite your real library** (they used to, because the tests run inside the app). The `ThesisTest` folder now belongs to the test target (before, every new test file broke the app build). |
| `c4ec596` | Cleanup (behaviour-preserving) | Removed the readers for old save formats, as agreed: drafts, annotations, `currentContent`, `comment`, `anchorPosition`, the six old note categories, bare document lists. Removed two unused helpers. Build is now warning-free. |
| `cc81e7a` | Cleanup | `.gitignore`; per-user Xcode files untracked (still on disk); git's `VIews` folder name fixed to `Views`; test deployment target 27.2 → 15.6; README rewritten for the current app. |
| `8f4f333` | Bug fix | **Recently Deleted.** Deleting moves a document (with its history) to a sidebar section; Restore, Delete Permanently, Empty Recently Deleted; auto-removed after 30 days. Deleting the open document opens its neighbour. |
| `8c582fe` | Bug fix | **Failed saves are visible**: one alert when saving starts failing, and a sidebar banner with the reason and Try Again until a save succeeds. |
| `c7f98b5` | Bug fix (performance) | **Typing lag with the Evolution panel open.** Its "Now" summary is worked out after a pause, off the main thread. Sentence normalising has a fast path, halving the cost of every comparison (including each automatic snapshot). |
| `4e3bc74` | Bug fix | ⌘V after `:` or `/` pastes into that line, not into the document. |
| `f1ecbd8` | Bug fix | `D` no longer leaves a double space, and `.` repeats it. |
| `4ef815f` | Developer aid | Launch with `-ThesisLibraryFolder Demo` to use a throwaway library (handy for trying changes and taking screenshots without touching real work). |

**Change of plan on storage.** We agreed a "quick fix" for saving. Before doing it I
measured with an 83,000-word document with 57 snapshots: encoding the whole 30 MB library
took ~7 ms and writing it ~10–17 ms. Saving is not a bottleneck, so I left the save path
alone. The real lag was the per-keystroke diff in the Evolution panel (~0.4 s), which is
what got fixed instead.

## Bugs found

| Severity | What happens | Where | Status |
|----------|--------------|-------|--------|
| High | Deleting a document was instant and permanent, history included. | Sidebar ▸ Delete | **Fixed** (Recently Deleted) |
| High | A failed save was only logged; the writer kept working while nothing reached disk. | `DocumentManager.saveDocuments` | **Fixed** |
| High | Running the unit tests opened the real library, and on quit took snapshots of every document and rewrote it. | test host / `DocumentManager.shared` | **Fixed** |
| Medium | With the Evolution panel open, every keystroke re-ran a full-document comparison on the main thread (~0.4 s at thesis length). | `HistoryPanel` | **Fixed** |
| Medium | New test files were added to the app target and broke the build. | Xcode project | **Fixed** |
| Low | ⌘V in the command or search line pasted into the document. | `ModalTextView.keyDown` | **Fixed** |
| Low | `D` left a double space; `.` didn't repeat `D`. | `EditorEngine` | **Fixed** |
| Low | Opening the Review sheet, exporting the evolution log, and each automatic snapshot still compare the whole document on the main thread: ~50 ms per snapshot, up to ~0.4 s for Review on very long, heavily changed documents. | `Document.takeSnapshot`, `ReviewSheet` | Not fixed: rare and brief; see Remaining cleanup |
| Low | HTML import uses the system HTML reader, which may fetch images or styles referenced by the file. | `RichTextImporter` | Not fixed: you only import your own files |

## Questions for you

1. **Naming an unchanged snapshot twice.** `:w Draft 2` straight after `:w Draft 1`, with no
   edits in between, creates a second named snapshot with identical text (the History tab
   shows two cards, the second with no changes). Intended as "another checkpoint label", or
   should it rename/refuse? I'd suggest renaming the latest named snapshot when nothing has
   changed.
2. **Recently Deleted confirmations.** As you chose, Delete Permanently and Empty Recently
   Deleted act straight away. Finder and Notes ask first for these; it's a one-line change
   if you'd like that.
3. **Where the repo lives.** Old history is already damaged by iCloud syncing `.git`. Move
   the working copy out of iCloud Drive (e.g. `~/Developer/Thesis`) and rely on GitHub?

## Tests added

18 tests added, 121 → 138 in total (one obsolete legacy-format test removed). Run with ⌘U or the command above.

- `DocumentManagerTests`: save/load round trip, empty start, unreadable file kept as a backup,
  failed save reported and cleared, import conflicts (keep both / replace / skip), Recently
  Deleted (delete, neighbour selection, relaunch, restore with history, restore when its
  project is gone, 30-day purge, delete permanently/empty, importing a copy of a deleted
  document), removing groups, reordering.
- `SnapshotPruningTests`: thinning of automatic snapshots to one per day; named ones kept.
- `ProseDiffTests.testNormalizeCollapsesEveryKindOfWhitespace`: the fast path matches the original on tabs, CR/LF, non-breaking and ideographic spaces, emoji.
- `EditorEngineTests`: pasting into the command/search line; `D` spacing and repeat.

Not covered: the AppKit layer (key routing in `ModalTextView`, sheets, the sidebar UI).
There's no UI-test target; worth adding one for the critical flows if the UI is reworked.

## Remaining cleanup

| Item | Why it wasn't done | Effort |
|---|---|---|
| Move the snapshot-time comparison off the main thread | `takeSnapshot` mutates the document; needs care to keep darlings correct. ~50 ms per snapshot today. | Medium |
| One file per document instead of one `documents.json` | Not needed at current sizes (measured above). Worth revisiting if the library grows to many long documents with long histories. | Large |
| UI tests for the critical flows | No UI-test target exists yet. | Medium |
| Left in the repo at your request | `FullProjectSource.txt`, `mergecode.py`, root icon PNGs (29 MB), spec `.docx` | — |

## Added after the deslopify pass: Progress

Commit `8289a77`: writing velocity, agreed in discussion. Every snapshot records words added and cut,
the kind of change, the length and when that stretch of writing began, in a log that is never
thinned. A Progress window per project shows added/cut/net, revision ratio, kind of work,
sessions and rough words per hour, two charts, where the work went, named snapshots, and a
milestone with a finish-date range and on-track status. 15 tests in `ProgressTests.swift`
(153 in total). Not yet seen running: the window still needs a look by eye, and its styling
is left for the frontend-design pass.

Known limits: deleting a document takes its history out of the project's figures; undoing a
Restore with `u` counts the undo as writing; the log grows by one small entry per snapshot
(roughly a few MB a year of heavy use), which could be compacted to daily totals for old
entries if it ever matters.

## UX/UI recommendations

Reviewed from the code. I couldn't screenshot the running app: there's no desktop-control
tool in this session, and shell screenshots are blocked by macOS permissions. These feed directly into the
frontend-design pass. Ordered by impact on writing, the core flow.

| # | Issue | Where | Effect on you | Suggestion | Effort |
|---|---|---|---|---|---|
| 1 | Text runs the full width of the editor; no maximum line length. | `EditorTextView` (inset 32 pt) | At a typical window width, lines run to 140+ characters, well past the ~65–75 that long-form reading is comfortable at. | Centre a text column with a max measure (~70 ch), adjustable in Settings. | Small |
| 2 | Mode shown by a 2 pt coloured border around the whole editor, in five saturated system colours (blue/green/orange/purple/teal). | `EditorView` `.border(engine.mode.color…)` | A constant coloured frame around your prose, changing colour every time you press ESC or `i`. Loud for a writing app. | Keep the status-bar pill, drop or soften the border (e.g. a hairline that only appears in Visual), use one restrained palette. | Small |
| 3 | No keyboard way to switch documents or move in the sidebar. Rows are tap gestures, not a selectable `List`. | `DocumentSidebar` | You leave the keyboard to change chapter. VoiceOver doesn't see rows as selectable. | `List(selection:)` for arrow-key navigation, plus a quick-open (`:e name` / ⌘P-style finder). | Medium |
| 4 | A custom header strip duplicates the window's title bar (title + Statistics / Preview / Export / Evolution). | `EditorView.header` | Two bars of chrome above the text; less room for writing. | Native toolbar with the document title, icon buttons with tooltips and shortcuts. | Medium |
| 5 | Very small type throughout the side UI: 9–11 pt labels, 10 pt "Restore" / "Delete" links. | `HistoryPanel`, `StatusBar`, sidebar | Hard to read and hit; looks cramped next to 16 pt prose. | A small type scale (e.g. 11 / 13 / 16) and proper buttons for actions. | Small |
| 6 | Each sidebar row shows "No named snapshot" when there isn't one. | `DocumentListItem` | Repeated grey noise in the library list. | Show word count or nothing in that slot. | Small |
| 7 | Deleting a note is one click with no undo. | Evolution ▸ Notes ▸ Delete | A misclick loses the note. | Undo via the status message, or confirm. | Small |
| 8 | Status bar counts read "12 ¶   48 S   950 W". | `StatusBar` | Cryptic at a glance. | "950 words · 48 sentences", details in the Statistics sheet. | Small |
| 9 | Empty state is a 64 pt cursor glyph + "No Document Selected". | `EmptyStateView` | Generic first impression. | A quiet, typographic start screen: New document, Open/import, recent documents. | Small |

Small fixes 5–8 could go in as one batch. Items 1–4 shape the look and feel, so they're
best decided in the frontend-design pass.
