# Thesis: UX overhaul proposal

24 December 2026. Agreed the same day. All ten parts are built, and so is the change of wording in decision 2. The notes under Progress were written part by part, so the earlier ones still say "snapshot".
Open [overhaul-mockup.html](overhaul-mockup.html) beside this; it has six states you can switch between.

## Summary

The November redesign settled the look: native chrome, one accent, Charter on the page. The interaction underneath stayed the same, and most of the problems below come from there. Your changes, and your thinking about them, are spread over a gutter, a panel, a separate page and a sheet, and none of these sits beside the words it describes.

The proposal is one page with two margins. The left margin shows what changed. The right margin holds why, next to the sentence it is about.

## How I checked

I read the UI code and ran a separate copy of the app on a demo library at 480, 700, 900 and 1240 pt wide. I read the VectorLab skills against `.ux-profile.md`, using its Mac translations. Mouse input was blocked, so clicks, focus order, VoiceOver and live motion were read from code only.

## What gets in the way

### 1. One set of changes, shown in four places

| Where | Shows | Can't |
|---|---|---|
| Margin marks | where a change is | be clicked, or say what it was |
| Evolution ▸ Now | totals by kind | list the changes |
| Trace | old and new wording | edit, or take a reason |
| Review sheet | everything, with a "Why" field each | stay open while you read or edit |

Explaining one change means opening a sheet that covers the text, finding the change among cards, and closing the sheet to see it in place.

### 2. Reasons come loose

A reason is stored under a hash of the old and new wording (`ProseDiff.fingerprint`). I reworded a sentence, then changed one more word: the hash changed, so a reason written after the first edit no longer shows. Reasons can only be written in the Review sheet, at the end, which hides the problem today.

### 3. Notes and thinking are hard to return to

- A saved note can't be edited. `Document.updateNote` exists and nothing calls it.
- Adding a note opens a sheet over the text; reading it back means opening a panel and choosing the third tab.
- "What changed in your thinking" is lost if you close Review without saving. Only the reasons are kept.

### 4. The keys act on sentences, the screen shows a letter

`h`, `l`, `ds` and `cs` work on whole units, but Normal mode shows a one-letter block. You find out what `ds` takes after it is gone. Help for a pending verb appears in the page's top-right corner, away from the cursor.

### 5. "Changed" has two meanings

The sidebar dot and the status line compare with the latest snapshot of any kind. The marks, Trace, Review and Now compare with the latest *named* one. The status line can say "Snapshot 5 days ago" while the marks answer a different question.

### 6. The app is hard to learn from inside

- Help is one sheet of 54 rows.
- The command line offers no suggestions as you type.
- Review, Trace, Preview, Statistics and Evolution are missing from the menu bar, where Mac users look for shortcuts.
- ⌘S is handled by the text view alone, so it does nothing in Trace or Preview.
- Three toolbar icons (Draft, Trace, Preview) have no visible label, and the Trace mark is not a familiar one.
- The names add up: snapshot, named snapshot, Trace, Evolution, darling, register, shelf. The tutorial says "Text" where the app says "Draft".

### 7. Smaller faults

- Statistics closes each time you click a result, so working through five long sentences means opening it five times.
- Switching to Trace or Preview takes 0.80 s, and 0.66 s back. The motion skill's ceiling is 0.30 s.
- A cut paragraph can be labelled "Rewritten" against an unrelated new sentence, because words like "the" and "of" are enough to pair them. The same pairing sets a darling's "Became" line.
- At 900 pt wide the page opened scrolled down 32 pt, leaving the title tight against the heading. I haven't traced the cause.

## What stays

The modal grammar, the sentence diff, darlings, undoable restore, the library, in-place renaming, the named delete confirmations, the type and the native chrome. The window also behaves well at 480 pt.

## The new shape

| State | On screen |
|---|---|
| **Write** (Insert) | The text and a bar caret. Marks and margin fade out. |
| **Revise** (Normal) | The current sentence is tinted. `>` and `<` step through changes; the margin beside each one shows the old wording and a "Why" field. The text never moves. |
| **After a verb** | The status line lists the objects and how much each would take. |
| **Command line** | `:` lists matching commands with their shortcuts. |
| **Save a version** (⌘S) | A strip under the page with two fields. The page stays usable above it. |
| **Look back** | One timeline of versions and darlings. Choosing a version shows, on the page, what changed since then. |

On a page too narrow for the margin, entries become marks at the text's right edge, and the focused one opens just below its paragraph.

### Where today's surfaces go

| Today | Becomes |
|---|---|
| Review sheet | the margin (reasons) and the save strip (name, thinking) |
| Trace page | a Changes toggle on the page, against any version |
| Evolution panel, three tabs | the History timeline; notes move to the margin |
| Add Note sheet | a margin entry, editable in place |
| Help sheet | command suggestions, menu bar items, and a shorter key list |
| Statistics sheet | a side pane that stays open while you work through it |
| Progress window | unchanged, opened from the menu |

## The parts

Each part can be built, tested and used by itself. "Needs" shows how they link.

| # | Part | Needs | Done when |
|---|---|---|---|
| 1 | **Anchored reasons.** Attach a reason to its sentence, using the range tracking notes already have. Move old reasons across where their change still exists; keep the rest with their version. | – | a reason survives further edits, undo and moving the sentence; old libraries open with nothing lost |
| 2 | **One meaning of "changed".** Measure everything against the last version. | – | dot, status line, marks and History agree |
| 3 | **Unit tint and verb hints.** Tint the current sentence; move verb help to the status line. | – | you can see what `ds` will take before pressing `s` |
| 4 | **Command suggestions and menus.** One command list feeds the command line, the menu bar and help. | – | every action is in the menu bar, and ⌘S works in every view |
| 5 | **Fairer pairing.** Ignore function words when matching sentences. | – | the demo's cut paragraph reads as "Cut" |
| 6 | **The margin.** Notes and reasons beside their text, editable in place. | 1 | adding or editing a note opens no sheet, and the text doesn't move |
| 7 | **Change stepping.** `>` / `<` or a click on a mark opens that change in the margin. | 1, 6 | every change can be explained from the keyboard without leaving the page |
| 8 | **Save strip.** Replaces the Review sheet and keeps a draft of both fields. | 7 | ⌘S to a saved version leaves the text visible throughout |
| 9 | **History.** One timeline; Trace becomes the Changes toggle, switching within 0.15 s. | 2, 6 | any version can be compared on the page and restored |
| 10 | **Toolbar and Statistics pane.** Labelled Changes, Preview and History; the rest in a menu. | 9 | clicking a long sentence keeps the list open |

Parts 1 to 5 stand alone.

### Progress

- **Part 1, built.** While a change is open, its reason follows the sentence (`Thesis/Model/Reason.swift`). Saving a named snapshot keeps the reason with that snapshot, and it is matched to its change by place and wording. Files from earlier versions of the app open with every reason in place; reasons for open changes start following their sentences when the document is opened. A reason whose change was undone is kept with the snapshot, marked "Since Undone". Earlier versions of the app can still open the file, but won't show reasons written from now on, and drop them if they save it.
- **Part 2, built.** The sidebar dot, the status line, the marks, Trace, the save strip and the Now card all compare the text with the last named snapshot (`Document.isChanged`), and say so in the same words. More or less space between words is not a change. A document without a named snapshot has nothing to compare with: it shows no dot, the status line says so, and the Now card offers to save one. The status line no longer says when an automatic snapshot was taken; those times are in the Evolution panel. `ProseDiff.hasChanges` answers yes or no in a millisecond or two, so the dot keeps up with typing in a long document.
- **Part 3, built.** The tint uses the same lookup as `ds`, so the two can't disagree. The hints replace the box in the page's corner. The block caret now takes the height of the text it is on; it used to take the height of the document's first line.
- **Part 4, built.** `Thesis/Editor/Command.swift` is the one list; the command line, the menu bar, the tooltips and the key reference are made from it. Typing `:` lists the commands above the status line after 0.4 s, so `:w` typed quickly doesn't flash it (`CommandSuggestions.swift`, `Thesis/Views/CommandList.swift`). Return runs the highlighted one, the arrows choose, and Tab fills in. `:export` offers the formats and `:changes` the snapshot names. Every command is in the menu bar (`Thesis/Views/Menus.swift`), including a new Revise menu for changes and notes, and Find with its usual shortcuts. ⌘S and the others work in the draft, Changes and Preview. The help sheet is now a window, Help ▸ Keys and Commands, that can stay open while the keys are tried (`KeysWindow.swift`). `:` also works on a selection, so `:stats` can be about it. Return now runs the highlighted command, where before the name or its short form had to be typed in full.
- **Part 5, built.** Two sentences are paired only if enough of their words other than "the", "of" and the like are shared, or if one replaces the other at the same place in its paragraph (`Thesis/Core/ProseDiff.swift`). The demo's cut paragraph reads as "Cut". A cut is also placed where the sentence was, below whatever the sentence before it became. Older snapshots are compared by the new rule too, so a change once labelled "Rewritten" may now show as a cut and an addition; its reason stays with it.
- **Part 6, built.** Notes and reasons are written in the right margin, and the Add Note sheet is gone (`Thesis/Editor/Margin.swift`, `MarginHost.swift`, `Thesis/Views/MarginView.swift`, `MarginField.swift`). Return opens the entry on the current sentence. The Notes tab stays until part 9, for resolved notes and notes whose text was removed.
- **Part 7, built.** `>`, `<` or a click on a mark opens a change: its new words are underlined on the page, and its entry shows what was taken out and the reason (`Thesis/Core/ChangeWording.swift`, `Thesis/Editor/ChangeMarkView.swift`). The keyboard stays in the text until Return, so the changes can be looked through before any is explained; the mockup had it in the field at once. Tab goes from one reason to the next change, explained or not. Two changes in the same spot are now separate steps; `>` used to pass over the second. The open entry sits level with its text, and the others make room.
- **Part 8, built.** ⌘S opens a strip under the page and the Review sheet is gone (`Thesis/Views/SaveStrip.swift`). What is typed in either field is saved with the document until the snapshot is (`SnapshotDraft` in `Thesis/Model/Snapshot.swift`), and `:w name` takes the kept thinking with it. The strip stays open while the text is edited or changes are explained. Return goes from the name to the thinking, then saves; ⌘Return saves from either. `:review` and the panel's button now open the first change without a reason. ⌘S is a File menu item, so it also works in Trace and Preview, which was part of part 4. Two differences from the Review sheet: before the first named snapshot there is no list of changes to explain, and the changes are seen one at a time beside the text, or together in Trace.
- **Part 9, built.** The panel's three tabs are one timeline (`Thesis/Model/Timeline.swift`, `Thesis/Views/HistoryPanel.swift`, `HistoryRows.swift`), with a menu that shows only snapshots, darlings or notes; `:darlings` and `:notes` open it that way. Finished notes, and notes whose text was removed, take their place in it. Trace is now Changes (`Thesis/Views/ChangesView.swift`): it fades in place in 0.15 s, and ⇧⌘D, the toolbar or `:changes` shows and hides it. Any snapshot, automatic ones included, can be compared with the text from History or with `:changes name`; Restore appears once it is being compared. Preview now takes 0.30 s to arrive and 0.26 s to leave. `:changes` used to do what `:review` does, and ⇧⌘P used to step through the three pages; it now shows and hides Preview. What a restore cuts is no longer left among the darlings when the restore is undone. The toolbar has two plain toggles for now; their labels are part 10.
- **Part 10, built.** The toolbar has Changes and Preview over the page and History at the far end, by name (`Thesis/Editor/EditorToolbar.swift`); Statistics, Progress and Export are in a More menu. Statistics is a pane beside the text (`Thesis/Views/StatisticsPane.swift`, `StatisticsFigures.swift`). It takes History's place and gives it back when closed. Choosing a sentence, a run or a word goes to it and leaves the list open, with the keyboard in the text; the sentence at the cursor is tinted in the lists. The figures follow the text after a short pause, and a selection stays on its passage through edits (`Thesis/Editor/StatisticsFocus.swift`). Gaps are on the 4/8 grid. The page used to scroll when the window or a pane changed its width, and opened a little scrolled down at some sizes; it now keeps its place (`Thesis/Editor/HeldPlace.swift`). The panes now give way at once when the window narrows, as the Library already did.
- **The wording, changed.** The app, the exported log and the tutorial say "version" for the ones the writer saves and "automatic version" for the rest. In Settings the choice "Only when I save one" is now "Never", under "Automatic versions". Every button that opens the strip for saving one now says "Save Version…". `:snap` and `:snapshot` still save, and `:version` does too. The code and the files keep the name `Snapshot`, so libraries saved earlier open as before; `ThesisTest/WordingTests.swift` checks the menus, commands, messages, settings and exported log for the older word.

## Decisions

All four were agreed as suggested, and `.ux-profile.md` now has them.

1. **The margin** shows always in Normal mode and never in Insert.
2. **"Version"** for the snapshots you name, "automatic versions" for the rest. "Darlings" stays.
3. **The paper-sliding animation** goes for Changes. It may stay for Preview at 0.30 s or less.
4. **Order:** part 1, then part 3.

## Appendix: skill by skill

| Skill | Result | Why |
|---|---|---|
| surfaces | fail | long multi-step Review in a sheet; short Add Note in a sheet |
| keyboard | fail | ⌘S dead in Trace and Preview; marks can't be opened by any key |
| icon-buttons | fail | ambiguous view icons without labels |
| defaults | fail | Review's "thinking" text is lost on Close |
| motion | fail | 0.80 s and 0.66 s page switches |
| forms | fail | Add Note validates on save rather than on leaving the field |
| spacing | fail | Statistics uses 1, 6, 10 and 28 pt gaps, off the 4/8 grid |
| page-patterns | pass with a note | split pane holds; Statistics is an analytics page inside a sheet |
| viewports | pass | text-only layout holds at 480 pt |
| typography, colour-palette, anti-slop | pass | from captures, light appearance, plus one dark view of the main window |
| labels, verbs, errors, empty-states, loaders | pass | from code |
| reduced-motion, transitions | pass | from code; not watched live |
