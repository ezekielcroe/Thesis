# Thesis: a tutorial

Thesis is a writing app for the Mac that treats prose as **ideas, not characters**. You move by
sentence and paragraph, act on whole clauses and sentences, and the app keeps a record of how
your text changed and why, without getting in the way while you write.

This tutorial goes from your first document to revising, reviewing history, formatting with
Markdown, analysing your prose and exporting it. Each part builds on the last, but you can
jump to any section. A full key reference is at the end.

If you would sooner learn at the keyboard, choose **Help ▸ Practice** in the app. It adds a document
called "Practice" to your library: eight short lessons that you follow by editing the page they are on.
Nothing you do there touches your other writing.

**Contents**

1. [The idea in one minute](#1-the-idea-in-one-minute)
2. [Your first document](#2-your-first-document)
3. [Writing: Insert mode](#3-writing-insert-mode)
4. [Moving around: Normal mode](#4-moving-around-normal-mode)
5. [Editing whole units](#5-editing-whole-units)
6. [Selecting passages: Visual mode](#6-selecting-passages-visual-mode)
7. [Search and the command line](#7-search-and-the-command-line)
8. [Versions: keeping track of what changed](#8-versions-keeping-track-of-what-changed)
9. [Reviewing your changes and saying why](#9-reviewing-your-changes-and-saying-why)
10. [History: versions, darlings and notes](#10-history-versions-darlings-and-notes)
11. [Formatting with Markdown](#11-formatting-with-markdown)
12. [Statistics: analysing your prose](#12-statistics-analysing-your-prose)
13. [Progress: your writing pace](#13-progress-your-writing-pace)
14. [Opening, exporting and backing up](#14-opening-exporting-and-backing-up)
15. [A revision session, start to finish](#15-a-revision-session-start-to-finish)
16. [Settings](#16-settings)
17. [Troubleshooting and questions](#17-troubleshooting-and-questions)
18. [Key reference](#18-key-reference)

---

## 1. The idea in one minute

Most editors make you think in characters: click here, drag to there, press delete. Thesis lets
you think in the units you actually write in: **words, clauses, sentences and paragraphs**.

Thesis has three modes:

| Mode       | What it's for                                                                             | Caret                                   |
| ---------- | ----------------------------------------------------------------------------------------- | --------------------------------------- |
| **Insert** | Writing. Ordinary typing, exactly like any Mac text editor.                               | a thin bar                              |
| **Normal** | Moving and editing by unit: "next sentence", "delete this clause", "move this paragraph". | a block over the character              |
| **Visual** | Selecting whole sentences or paragraphs to act on together.                               | a block, with the selection highlighted |

As in Vim, the caret's shape tells you the mode, right where you're looking. The status line
names it too.

You switch between them on purpose. Writing, navigating and revising then feel distinct, and a
single keystroke in Normal mode can do what would take a careful mouse drag elsewhere.

Under the hood, Thesis keeps **versions** of your text and works out what changed between
them (sentences added, cut, reworded, rewritten or moved). You can attach a reason to any change
whenever you like. Over time, that builds a record of how your thinking developed.

If you've used Vim, much of this will feel familiar, but you don't need to know Vim at all.

---

## 2. Your first document

Press **⌘N** (or the **+** at the top of the sidebar). The title at the top of the page is ready
for a name: type one and press Return. Rename it any time the same way, in place: click the title,
press **⇧⌘R**, or right-click the document in the sidebar and choose **Rename**. Esc keeps the old
name.

The window has four parts:

- **Sidebar (left).** Your documents, with their word counts. A **dot** means the document
  has changed since the last version you saved. Use the arrow keys to move between documents.
- **Toolbar (top).** **Changes** and **Preview**, which show the page in another way until you
  click them again. At the far right, **History**, and a **More** menu (**…**) with Statistics,
  Progress and Export.
- **Page (middle).** The title runs along the top of the page (click it to rename), and the
  text sits in a column of comfortable width. In Normal mode, marks in the left margin show what
  changed since your last version (see [section 9](#9-reviewing-your-changes-and-saying-why)),
  and the right margin holds your [notes](#notes) and reasons beside the text they are about.
- **Status line (bottom).** The mode on the left (Normal, Insert, Visual, or what you're
  typing on the command line), then messages, or whether the text has changed since your last
  version and when you saved it (the time is left out of a narrow window), and on the right how
  many words there are. Click that to open Statistics.

A new, empty document opens in **Insert** mode, so you can start typing straight away. A
document that already has text opens in **Normal** mode.

**Saving is automatic.** Every change is saved a second after you stop typing, and again when
you switch documents or quit. There is no "Save" to remember. (⌘S does something else, covered in
[section 9](#9-reviewing-your-changes-and-saying-why).)

---

## 3. Writing: Insert mode

In Insert mode Thesis is an ordinary text editor. Type, use the arrow keys, click with the mouse,
select and delete. Undo is **⌘Z**. Smart quotes, dashes and spell-check work as usual, except that code isn't checked for spelling.

When you've finished a stretch of writing, press **ESC**. The caret becomes a block and you're in
Normal mode.

> **One line is one paragraph.** Press Return once to start a new paragraph. Long lines wrap
> on screen, so there's no need to break them yourself. Blank lines between paragraphs are
> optional. Everything in Thesis (moving by paragraph, statistics, exports) follows this rule.

### Ways into Insert mode

From Normal mode, each of these keys puts you into Insert mode at a useful place:

| Key | Starts typing…                                                           |
| --- | ------------------------------------------------------------------------ |
| `i` | at the cursor                                                            |
| `I` | at the start of the current sentence                                     |
| `a` | in a **new sentence after** the current one (the space is added for you) |
| `A` | at the end of the current paragraph                                      |
| `o` | in a **new paragraph below**                                             |
| `O` | in a new paragraph above                                                 |

If you press `a`, `o` or `O` and then ESC without typing anything, the space or line break that
was added is taken away again.

**Try it.** Type a few sentences, press ESC, then press `a` and type another sentence. It lands
after the sentence the cursor was in, correctly spaced.

---

## 4. Moving around: Normal mode

In Normal mode, letter keys move and act instead of typing. The movement keys come in pairs:
one goes back, the other goes forward.

| Keys       | Move to the previous / next…                                         |
| ---------- | -------------------------------------------------------------------- |
| `h` / `l`  | **sentence**                                                         |
| `H` / `L`  | **clause** (the parts between commas, semicolons, colons and dashes) |
| `k` / `j`  | **paragraph**                                                        |
| `b` / `w`  | **word**                                                             |
| `K` / `J`  | displayed line (follows wrapped lines, like the arrow keys)          |
| `gg` / `G` | top / bottom of the document                                         |
| `[` / `]`  | note (see [section 10](#notes))                                      |

The arrow keys, Home/End and Page Up/Down still work, and so does clicking.

The sentence you're in has a pale tint. That is what `ds`, `cs`, `ys` and `ms` act on (see
[section 5](#5-editing-whole-units)), so you can see what a key will take before you press it. The
tint goes away while you write.

Sentences are the main unit, so they get the easiest keys: `h` and `l`, under your right
hand. `h` goes to the start of the sentence you're in; press it again for the previous one.

**Try it.** In a paragraph of a few sentences, press `l` repeatedly and watch the cursor hop from
sentence to sentence. Press `j` to jump to the next paragraph, and `gg` to return to the top.

---

## 5. Editing whole units

Editing in Normal mode works like a short sentence: a **verb** followed by an **object**.

| Verb | Means                                                          |
| ---- | -------------------------------------------------------------- |
| `d`  | **delete** it (it's kept in the *register*, ready to put back) |
| `c`  | **change** it: delete it and start typing in its place         |
| `y`  | **yank** (copy) it into the register                           |
| `m`  | **mark** it with a note                                        |

| Object | Unit      |
| ------ | --------- |
| `w`    | word      |
| `c`    | clause    |
| `s`    | sentence  |
| `p`    | paragraph |

So `ds` deletes the sentence the cursor is in, `cc` changes the clause, `yp` copies the
paragraph, and `ms` starts a note on the sentence, in the right margin. If you pause after a verb, the status line lists
the objects and how many words each would take here; press ESC to cancel.

Deleting tidies the spacing for you. Deleting a sentence takes the space after it (or before it,
at the end of a paragraph). Deleting the only sentence in a paragraph removes the paragraph.

### Putting text back: moving sentences and paragraphs

`p` **puts** the register back as a whole unit, **after** the current one; `P` puts it
**before**. A sentence goes after the current sentence; a paragraph goes after the current
paragraph. The spacing is added for you.

That's how you **move** text: cut it, go somewhere else, put it.

- `ds` → move with `l`/`h` → `p`: move a sentence.
- `dp` → move with `j`/`k` → `p`: move a paragraph.

### More editing keys

| Key      | Does                                                                                               |
| -------- | -------------------------------------------------------------------------------------------------- |
| `D`      | delete from the cursor to the end of the sentence                                                  |
| `C`      | change from the cursor to the end of the sentence                                                  |
| `x`      | delete one character (for typos)                                                                   |
| `.`      | **repeat** the last change. After `cs` + typing, `.` replaces another sentence with the same text. |
| `u`      | undo                                                                                               |
| `Ctrl-r` | redo                                                                                               |

> Undoing a `c` change takes two presses of `u`: one undoes what you typed, the next restores the
> text you replaced.

**Try it.** Put the cursor in a sentence you don't like and press `cs`. The sentence disappears
and you're typing in its place. Write the new sentence and press ESC.

---

## 6. Selecting passages: Visual mode

Press `v` in Normal mode. The current **sentence** is highlighted. Now move:

- `l` / `h` extends the selection sentence by sentence;
- `j` / `k` switches to whole **paragraphs**;
- `w` / `b` switches to **words**.

The selection always covers whole units of whatever you last moved by. When it covers what you
want, press a verb: `d` (or `x`) to delete, `c` to change, `y` to yank, `m` to note it. Press `v`
or ESC to cancel.

Visual mode is also how you **analyse just one passage**. Select it, then press **⇧⌘I** or
type `:stats` for statistics on the selection alone (see [section 12](#12-statistics-analysing-your-prose)).

---

## 7. Search and the command line

### Search

Press `/`, type what you're looking for, and press Return. The search ignores capitals. As you
type, the nearest match is highlighted and the status line shows how many there are. Then:

- `n` jumps to the next match, and `N` to the previous one. Both wrap around the document.
- In any mode, **⌘F** starts a search, and **⌘G** and **⇧⌘G** go to the next and previous match.
- ESC cancels the search.

### The command line

Press `:` and wait a moment. The commands are listed above the status line, each with what it does
and its shortcut. Type the start of a name to narrow the list: `:st` leaves `:stats`. Then:

- **Return** runs the command that is highlighted.
- **↑** and **↓** highlight another one, and a click runs one.
- **Tab** fills in the highlighted name so you can add to it, such as a name after `:save`.
- **ESC** cancels, and Backspace edits.

If you type quickly the list stays out of the way, so `:w` and Return work as they do in Vim. After
`:export ` you are offered the formats, and after `:changes ` the names of your versions. If you
don't know a command's name, try a word that describes it: `:rhythm` finds `:stats`. When the only
matches come from descriptions, nothing is highlighted until you choose one with the arrows.

`:` also works on a selection. Select a passage with `v`, then type `:stats` for statistics about
that passage.

| Command                                         | Does                                                                         |
| ----------------------------------------------- | ---------------------------------------------------------------------------- |
| `:save`, or `:w`                                | open the strip for saving a version (same as ⌘S)                             |
| `:save First draft`                             | save a version called "First draft" straight away                            |
| `:review`                                       | open the first change that has no reason yet                                 |
| `:changes`                                      | mark what has changed since your last version                                |
| `:changes first`                                | the same, since the version whose name starts with or contains "first"       |
| `:preview`                                      | show the formatted preview                                                   |
| `:stats`                                        | open Statistics, about the selection if there is one                         |
| `:history`, `:darlings`, `:notes`               | open History, showing everything, only darlings or only notes                |
| `:progress`                                     | open the Progress window for this project                                    |
| `:rename New title`                             | rename the document (`:rename` alone puts the title ready to edit)           |
| `:export txt`, `md`, `pdf`, `docx` or `archive` | export the document (see [section 14](#14-opening-exporting-and-backing-up)) |
| `:export log md`, `log pdf` or `log docx`       | export the evolution log                                                     |
| `:settings`                                     | open Settings                                                                |
| `:help`                                         | open the list of keys and commands                                           |

### The menu bar

Every command is in the menu bar too, with its shortcut or, if you rest the pointer on it, its key:

- **File** has Rename Document, Save Version and Export.
- **Edit** has Find, Find Next and Find Previous.
- **View** has Changes, Preview, History, Darlings, Notes, Statistics and Progress.
- **Revise** has Review Changes, the steps from one change or note to the next, and Add Note to
  Paragraph.
- **Help ▸ Keys and Commands** (**⌘?**) lists every key in a window of its own. You can leave it open
  beside your text while you try them.

The menus work in every mode, and while Changes or Preview is showing.

---

## 8. Versions: keeping track of what changed

A **version** is your text as it was at a moment in time, saved under a name you give it: "First
draft", "After supervisor's comments", "Tightened the argument". You save one with **⌘S** or `:w`.
The versions you save are kept forever.

Between those, Thesis quietly keeps **automatic versions** while you work. When it does that is your
choice, in **Settings ▸ Versions** (⌘,):

- *When I pause writing*: after a set number of seconds without typing (30 by default).
- *At regular intervals while I write*: every few minutes (10 by default), but only if something has
  changed.
- *Never*: only the versions you save yourself.

With the first two options, an automatic version is also kept when you switch documents or quit.

Automatic versions are thinned out over time, so they don't pile up. The latest 50 are kept, and
older ones are reduced to one per day. Nothing you've written is lost in the process; see
[Darlings](#darlings).

Thesis never records your individual keystrokes. It compares versions to work out what changed
between them.

### How changes are described

Between two versions, Thesis matches up sentences and describes each difference in one of five
ways:

| Change        | Meaning                                                                        |
| ------------- | ------------------------------------------------------------------------------ |
| **Added**     | new sentences with no counterpart before                                       |
| **Cut**       | sentences that are gone, with nothing like them in their place                 |
| **Reworded**  | the same sentence with its wording adjusted (most words shared)                |
| **Rewritten** | a substantially different sentence in the same spot (some words may be shared) |
| **Moved**     | the same sentence, now somewhere else                                          |

Thesis works these out by itself; you never have to declare your intent while editing. Several
sentences added or moved together count as one change, so "added a paragraph" appears once,
not five times. Changes in spacing alone are ignored. Words like "the" and "of" don't make two
sentences alike, so a sentence you cut isn't paired with an unrelated one you added nearby.

Wherever Thesis says a document has changed, it compares your text with the last version *you
saved*. The sidebar's dot, the status line, the marks beside the text, Changes and the **Now** card
all use that one comparison, so an automatic version never clears the dot. A document without a
saved version has nothing to compare with yet, and shows no dot.

---

## 9. Reviewing your changes and saying why

This is the heart of Thesis. You write freely, and when you're ready, you look back at what you
did and record why.

### Seeing changes as you work: margin marks and Changes

In Normal mode, the left margin marks every place the text differs from your last version:

| Mark              | Means                            |
| ----------------- | -------------------------------- |
| a solid green bar | new text                         |
| a solid grey bar  | a sentence reworded or rewritten |
| an outlined bar   | text moved here                  |
| a small red wedge | something was cut here           |

The marks hide while you write in Insert mode and come back when you press ESC.

Press **`>`** and **`<`** to open the next and previous change, or click a mark. The new words are
underlined on the page, and the right margin shows what was taken out and why, if you've said.
The keyboard stays in the text, so you can press `>` again and again to look through them all.

To see all of them at once, show **Changes** (**⇧⌘D**, the first button in the toolbar, or
`:changes`). Your text stays where it is and is marked: what hasn't changed is faded, new words are
in full ink and underlined, moved text has a dashed underline, and cut words are struck through
where they used to be. The status line says which version the text is compared with. Changes is
read-only; ESC or ⇧⌘D goes back to the text.

Changes starts from the last version you saved. To compare with an earlier one, type part of its name
after `:changes`, or choose it in [History](#10-history-versions-darlings-and-notes).

Without a saved version there's nothing to compare with, so there are no marks and Changes offers
to save one.

### Saying why

With a change open, press **Return**, type the reason, and press Return again: "cut the anecdote, it
buried the point", "reviewer asked for a definition". Explain as many or as few as you like. While
you're writing one, **Tab** goes straight to the next change, so you can explain them in a row.
Return also works on a changed sentence you haven't opened. ESC closes the change, and so does
moving to another sentence. You edit and delete a reason the way you do a [note](#notes).

**`:review`** opens the first change that has no reason yet. So does **Review Changes**, in
History and in the **Revise** menu.

A reason stays with its sentence while you go on editing: reword the sentence again, undo, or cut
it and put it elsewhere, and the reason is still there. Once you save a version, its reasons
are kept with it in the history and next to anything you cut. If you undid a change before saving,
its reason is kept with the version too, marked **Since Undone**.

### Saving a version

Press **⌘S** (or type `:w`, or choose **File ▸ Save Version…**). A strip opens under the page with
two fields: the version's **name** (today's date is filled in, ready to be typed over) and **what
changed in your thinking**, which you can leave empty. Return goes from the first to the second and
then saves; **⌘Return** saves from either. In the second, ⌥Return starts a new line.

Your text stays where it is above the strip. You can click into it to scroll, edit or step through
changes, and ⌘S takes you back to the strip. The status line says how many changes there are and
how many you've explained; click that to open the first one you haven't.

ESC closes the strip. What you typed is kept with the document, even if you quit, and is there the
next time you press ⌘S. If you save with `:w Second draft` instead, the thinking you had written
goes with that version.

---

## 10. History: versions, darlings and notes

Press **⌘E** (or click **History** in the toolbar) to open History on the right. It is one timeline,
newest first, of your versions, the text you cut on the way to each, and the notes you have
finished with. The menu at the top shows only **Versions**, **Darlings** or **Notes**.

### Versions

- **Now** at the top summarises your changes since the last version you saved. **Review Changes**
  opens the first one you haven't explained. Until you have saved a version, there is a button to
  save one instead.
- Each **version** you saved shows its name, date and note, and a summary like "3 added, 2 reworded,
  1 cut". Expand **the summary** to see each change and its reason.
- Runs of **automatic versions** are folded into one row; expand it to see them.
- **Compare with Now**, on any version, automatic or yours, shows on the page what has changed since
  then. You can go from one to another and keep your place in the text. **Back to Draft** or ESC
  stops comparing.
- **Restore This Version** appears on the one you are comparing with, so you see what would change
  before you do it. It puts that version's text back in the editor. Thesis keeps an automatic
  version of your current text first, and `u` undoes the restore.

<a id="darlings"></a>

### Darlings

"Kill your darlings" is old writing advice: cut the lines you love if they don't serve the work.
Thesis makes that easier, because nothing you cut is ever thrown away.

With each version, automatic or yours, every sentence that was **cut** or **rewritten** since the one
before is kept in History, along with the date and, for rewrites, what replaced it. If you gave
the change a reason, that's shown too. To see only these, choose **Darlings** in the menu at the top,
or type `:darlings`.

- **Put in Register** loads it into the register, so press `p` in the editor to put it back where
  you want it.
- **Copy** puts it on the clipboard.

> Darlings are collected with each version. With automatic versions set to *Never*, text you add and
> then cut between two versions you save never reaches Darlings.

<a id="notes"></a>

### Notes

Notes are comments attached to your text. They sit in the right margin, level with the words they
are about, and you write them there while the text stays where it is.

- In Normal mode, press `m` followed by an object: `mw`, `mc`, `ms` or `mp` starts a note on a word,
  clause, sentence or paragraph. In Visual mode, `m` notes the selection. Type the note and press
  Return.
- To edit a note, put the cursor on its sentence and press Return, or click the note.
- Text with an open note gets a dotted underline.
- `]` and `[` jump to the next and previous note in the text.

While you are writing in the margin:

| Key           | Does                                             |
| ------------- | ------------------------------------------------ |
| Return or ESC | finish, and go back to the text                  |
| ⌥Return       | start a new line in the note                     |
| Tab, ⇧Tab     | go to the next or previous note                  |
| ⌘1, ⌘2, ⌘3    | make it a **Note**, a **Question** or a **To do** |
| ⌘R            | resolve the note                                 |
| ⇧⌘⌫           | delete it, after asking                          |

A note is saved as you type. A new note you leave empty is dropped, and an old one you empty gets
its text back.

The margin hides while you write in Insert mode and comes back when you press ESC. When the window
is too narrow to hold notes beside the text, each one shrinks to a small icon there, and opens
under its paragraph when you press Return on its sentence or click the icon.

A resolved note leaves the margin and takes its place in History, by the time you resolved it. To
list every note, open ones first, choose **Notes** in the menu at the top of History, type `:notes`,
or click the number of open notes in the status line. There you can **Edit** or **Resolve** an open
note. On a resolved one, **Go to Text** finds its words and **Reopen** puts it back in the margin.
Either can be deleted.

Notes stay attached to their words as you edit around them. If you delete the annotated text
entirely, the note is kept in History and marked **"text removed"**. If the text comes back (through
undo or `p`), the note reattaches.

---

## 11. Formatting with Markdown

Thesis uses **Markdown** for formatting: plain-text marks that indicate structure and emphasis.

| You type                           | You get                                                 |
| ---------------------------------- | ------------------------------------------------------- |
| `# Heading`                        | a heading (`##` and `###` for smaller levels)           |
| `**bold**`                         | **bold**                                                |
| `*italic*` or `_italic_`           | *italic*                                                |
| `~~struck~~`                       | ~~struck through~~                                      |
| `` `code` ``                       | `code`                                                  |
| `- item` or `1. item`              | bulleted or numbered lists (indent with spaces to nest) |
| `> quoted`                         | a block quote                                           |
| `[text](https://example.com)`      | a link                                                  |
| a line of ` ``` ` before and after | a code block                                            |
| `---` on its own line              | a horizontal rule                                       |

**While you write**, Thesis formats the text in place: headings are larger, bold is bold, and so
on. The Markdown characters stay visible but faint, so what you see is exactly what's in your
text. To turn this off, go to **Settings ▸ Format Markdown while writing**.

**To see the finished result**, show **Preview** (**⇧⌘P**, the second button in the toolbar, or
`:preview`). The formatted document, with its title, covers the editor. In the preview:

- `j`/`k` or the arrow keys scroll, space pages down (shift-space pages up), and `gg`/`G` go to
  the top and bottom.
- Links can be clicked.
- **ESC** takes you back to your text, with the cursor and undo history just as you left them.

> In standard Markdown, consecutive lines join into one paragraph. Thesis keeps its own rule (one
> line, one paragraph), and the preview, PDFs and `.md` exports follow it. List items, table rows
> and code blocks stay together as you'd expect.

---

## 12. Statistics: analysing your prose

Press **⇧⌘I**, choose **Show Statistics** from the toolbar's **More** menu (**…**), type `:stats`,
or click the word total in the status line. Statistics opens beside the text, in the place where
History shows. Close it with ⇧⌘I or its **✕**; if History was open, it comes back.

It stays open while you work. Choose any sentence, run or word in it to go there, and the keyboard
is in the text, ready to edit. The sentence you are in is tinted in the lists as it is on the page,
and the figures follow your changes when you pause.

### Choosing what to analyse

The menu at the top sets the **scope**:

- **Document**: everything.
- **Paragraph**: the paragraph the cursor is in. It changes as you move.
- **Selection**: the passage you last selected in Visual mode. Select it with `v`, then press ⇧⌘I
  to see it. The figures stay with that passage while you move about and edit in it. If a selection
  starts or ends mid-sentence, it's widened to whole sentences.

The totals include everything in scope. All other figures cover **prose only**: headings, code
blocks, tables and horizontal rules are left out, so a `## Method` heading doesn't count as a
two-word sentence.

### What you'll see

**Totals.** Words, sentences, paragraphs, characters (with and without spaces), and reading time
(at 238 words a minute).

**Lengths.** For words per sentence, words per paragraph and sentences per paragraph:

| Figure                      | Tells you                                                                                   |
| --------------------------- | ------------------------------------------------------------------------------------------- |
| **Mean**                    | the average                                                                                 |
| **Min**, **Max**, **Range** | the shortest, the longest, and the gap between them                                         |
| **Q1**, **Median**, **Q3**  | a quarter are shorter than Q1, half shorter than the median, three-quarters shorter than Q3 |
| **IQR**                     | Q3 − Q1: how spread out the typical half of your sentences is                               |
| **SD**                      | standard deviation: overall variety in length                                               |

The small **box plot** draws the same figures. The line spans min to max, the box spans Q1 to Q3,
the stroke is the median, and the dot is the mean. A narrow box means very uniform sentences. A
mean well above the median means a few very long sentences are pulling the average up.

Quartiles are interpolated (the same method as Excel's QUARTILE.INC), so they can fall between
whole numbers, e.g. 12.5.

**Sentence lengths (histogram).** How many sentences fall into each band: 1–5 words, 6–10, and
so on up to 41+. Good prose usually has a spread. A single tall bar suggests a monotonous rhythm.

**Runs of similar-length sentences.** Three or more sentences in a row whose lengths are all
within 2 words of each other, such as `14 · 15 · 13 · 14 words`. These are the passages that
sound flat when read aloud. Click one to go to it.

**Most-used words.** Your most frequent words, with common words like "the", "and" and "was" left
out. Words writers often overuse ("just", "really", "very", "actually") are kept on purpose.
Click a word to find it in the text, then press `n`/`N` to step through every place you used it.

**Sentence openers.** How often each first word starts a sentence, as a share of all
sentences. Streaks come first, such as "4 in a row start with “I”"; click one to jump to it.

**Longest sentences.** The five longest, with their lengths. Click one to go straight to it,
usually to split it.

### Copying the numbers out

The table button at the top of Statistics copies the figures in the current scope as a table:

- **All Statistics**: every section above.
- **Summary**: the totals and the lengths table, the usual choice for a report.
- **Sentence Lengths**: one row per sentence (number, paragraph, words, text), as raw data for your
  own charts.
- **Save All as CSV…**: everything as a file.

Paste into **Word** or **Pages** to get real tables. Paste into **Excel** or **Numbers** to get
one value per cell, ready for formulas and charts. Numbers follow your Mac's regional format.

> The common-word list is English. Words aren't reduced to their root, so "write", "writes" and
> "writing" are counted separately.

---

## 13. Progress: your writing pace

Statistics describe the text. **Progress** describes the work: how much you are writing, how much
of it is revision, and when you will reach the next milestone at the pace you actually keep.

Open it with `:progress`, or **Show Progress** in the View menu or the toolbar's **More** menu, or right-click a project (or a
document) in the sidebar ▸ **Progress…**. Each project gets its own window covering all its
documents; a document that isn't in a project gets one of its own.

### Where the numbers come from

You don't log anything. Every version, automatic or yours, is compared with the one before, sentence
by sentence. That records:

- **words added**: new sentences, plus the new words of reworded and rewritten ones;
- **words cut**: removed sentences, plus the words that rewording and rewriting replaced;
- what kind of change it was: new, cut, reworded, rewritten or **moved** (moving text counts as
  neither writing nor cutting);
- when that stretch of writing began.

A word count only goes up when you add more than you cut, so a good day of revision can look like
nothing happened. Recording added and cut separately shows the editing too. Because Thesis
knows sentences, it can also tell rewording from rewriting from moving, which a line-based tool
like Git can't.

Importing a file, or restoring an old version, changes the length without counting as writing.
Documents written before Progress existed get their history worked out from their versions the
first time you open the window (older automatic versions are kept one per day, so very old
history is by day rather than by session).

### What the window shows

Pick **Last 7 days**, **Last 30 days** or **All time**:

- **Words added, words cut, net.**
- **Revision ratio**: words cut for every word added. 42% means for every 100 words you wrote, you
  cut 42. There is no right number: it is high while revising and low while drafting.
- **Kind of work**: Drafting, Line editing, Rewriting, Restructuring or Cutting, whichever kind of
  change touched most of the words (or "Drafting and revising" when none dominates).
- **Writing days, sessions and words per hour.** A session is writing with no gap of more than 30
  minutes. Words per hour is rough: it comes from the times of your versions, not from
  every pause.
- **Two charts**: words added and cut each day, and the length over time against your target.
- **Where the work went**: in a project, how much each chapter or section got.
- **Versions** you saved in the period. Naming them after what you worked on ("Tightened the
  method section") makes it easy to see later where your attention went.

### Milestones and finish dates

Click **Set Milestone…** and give a name ("First draft"), a target word count and, if you have
one, a deadline. Thesis then works out when you are likely to get there from your **net words per
writing day** and **how many days a week you write**, using both your last 14 writing days and your
whole history. That is why the finish is shown as a range rather than a single date.

With a deadline, it also tells you whether you are on track, at risk (the deadline falls inside the
range) or behind, and the net words per writing day that would get you there. While you are
cutting more than you add, there is no finish date to project. That is normal during revision.

---

## 14. Opening, exporting and backing up

### Opening files from other apps

Choose **File ▸ Open…** (⌘O), drag files onto the sidebar, or right-click a file in Finder and
choose **Open With ▸ Thesis**. You can open several files at once.

| You open                                                           | You get                                                                                          |
| ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------ |
| **Plain text (.txt)**                                              | a new document with the text as it is                                                            |
| **Markdown (.md)**                                                 | a new document; a leading `# Title` line becomes the document's title                            |
| **Word (.docx, .doc)**, **RTF**, **OpenDocument (.odt)**, **HTML** | a new document, with headings, bold, italic, strikethrough, links and lists turned into Markdown |
| **Thesis Archive (.thesis)**                                       | the archived documents, with their full history (see below)                                      |

Each imported document starts with a version called **"Imported"**, so its evolution log
begins with the original.

When an imported text file uses blank lines between paragraphs, lines broken mid-paragraph are
joined back up, so each paragraph is one line, as Thesis expects. Lists, quotes and code blocks keep
their shape. Files with one paragraph per line are left as they are.

> Tables, images, footnotes, comments and tracked changes in Word files aren't carried over,
> though their text is kept where possible. **Pages** files can't be read directly: in Pages, choose
> **File ▸ Export To ▸ Word…**, then open the Word file.

### Exporting your current text

Choose **File ▸ Export**, **Export** in the toolbar's **More** menu, **Export** in the sidebar's
right-click menu, or a `:export` command:

| Format                | Contains                                                                                            |
| --------------------- | --------------------------------------------------------------------------------------------------- |
| **Plain text (.txt)** | your text exactly as written, including any Markdown marks                                          |
| **Markdown (.md)**    | the title as a heading, then your text, set up so other Markdown apps show the same paragraphs      |
| **PDF**               | the formatted document (as in the preview), on pages with margins, black on white even in dark mode |
| **Word (.docx)**      | the same formatted document, ready for a supervisor or editor to comment on                         |

### The evolution log as a document

Your history can be exported as a document of its own, to share with a
supervisor, keep with your submission, or archive. Choose **Export ▸ Evolution Log** in the File
menu or the More menu, the share button at the top of History, or `:export log` (add `pdf` or
`docx` for those formats; Markdown is the default).

The log contains:

- **Summary**: a table of the versions you saved, with dates, lengths in words and how much changed in each.
- **Timeline**: each of those versions with your note, then each change since the one before. Reworded
  sentences show the words that changed, cut text is struck through, and your **reasons** appear
  under the changes you explained. Changes since the last one come at the end.
- **Darlings**: everything you cut or rewrote away, with dates, replacements and reasons.
- **Notes**: open and resolved.

It comes as **Markdown**, **PDF** or **Word**. The PDF and Word files are formatted like the
preview.

### Archives: backups with full history

A **Thesis Archive (.thesis)** contains *everything* about a document: the text, every version,
your reasons, darlings and notes.

- **Export ▸ Thesis Archive** (or `:export archive`) saves one document.
- **File ▸ Back Up All Documents…** saves all of them in one dated file. It's worth doing now and
  then and keeping the file somewhere safe.
- **To restore**, double-click a `.thesis` file in Finder, drag it onto Thesis in the Dock or onto
  the sidebar, or use **File ▸ Open…**.

If an imported document is already in your library, you can choose:

- **Keep Both**: the imported copy is added with "(archived)" after its title.
- **Replace**: your current copy is replaced by the archived one.
- **Skip**: nothing changes.

**Open…** also accepts Thesis's own `documents.json` file (see
[section 17](#17-troubleshooting-and-questions)), so any copy of your data can be brought back.

---

## 15. A revision session, start to finish

Here's how the pieces fit together on a real revision. Say you have a draft essay and a
version from yesterday called "First draft".

1. **Read through in Normal mode.** Use `j` to go paragraph by paragraph and `l` to go sentence by
   sentence. Press `ms` on anything to come back to, and choose *To do*.
2. **Check the mechanics.** Press ⇧⌘I. The longest sentence is 52 words; click it to jump there.
3. **Split it.** Press `cs`, type it again as two sentences, and press ESC.
4. **Fix the rhythm.** Statistics is still open beside the text, and a run of four 14-word sentences is flagged. Click it,
   then shorten one sentence with `C` and combine two others.
5. **Cut what isn't working.** An anecdote in paragraph three doesn't earn its place, so put the
   cursor in it and press `dp`. It's safe: it will be in Darlings.
6. **Reorder.** The conclusion's second paragraph belongs earlier. Use `dp`, go there with `k`,
   then press `P` to put it before that paragraph.
7. **Work through your notes.** Press `]` to visit each to-do, then Return to open it and ⌘R to
   resolve it.
8. **Review and record.** Press `gg`, then `>` to step through what changed: a rewritten sentence, a
   moved paragraph and a cut paragraph. At the cut, press Return and write "anecdote was charming but
   off-topic". Then press ⌘S, name the version "Second draft" and save.
9. **Check the result.** Click Preview (or `:preview`) to read the formatted page, then ESC to return.
10. **Share or back up.** Export a PDF or Word file for a reader, export the evolution log for your
    supervisor, and back up all documents as an archive.

A month later, History shows how the essay changed, draft by draft, and the anecdote is still there
among the darlings, with your reason for cutting it.

---

## 16. Settings

Open **Thesis ▸ Settings…** (⌘,).

- **Appearance**: *Match the Mac*, *Light* or *Dark*. Also in **View ▸ Appearance**.
- **Automatic versions**: *When I pause writing* (with how many seconds), *At regular intervals
  while I write* (with how many minutes), or *Never*. See
  [section 8](#8-versions-keeping-track-of-what-changed).
- **Format Markdown while writing**: on or off. The preview and PDFs are always formatted.

Whether the Library, History and Statistics are shown is remembered between sessions. When the
window is too narrow for everything, the Library steps aside first, then the pane on the right, so
the text always has room; they come back when you widen the window. Hide the Library yourself
with **⌃⌘S** to write with nothing but the text.

---

## 17. Troubleshooting and questions

**Where are my documents stored?**
All documents are stored together in one file, `documents.json`, which is saved automatically.
In a sandboxed build (the default) it's in
`~/Library/Containers/<the app's bundle identifier>/Data/Library/Application Support/Thesis/`,
and otherwise in `~/Library/Application Support/Thesis/`. You don't need to touch it; use
**Back Up All Documents…** for backups.

**I deleted a document by mistake.**
Deleted documents go to **Recently Deleted** at the bottom of the sidebar, with their whole
history, for 30 days. Double-click one, or right-click ▸ **Restore**, to put it back where it was.

**Thesis says changes aren't being saved.**
Saving to disk failed (for example, the disk is full). Your text is still open in Thesis, and it
keeps trying after every change; the banner at the top of the sidebar disappears once a save
works. Until then, use **File ▸ Back Up All Documents…** to keep a copy somewhere else.

**Thesis said it couldn't open my documents.**
If the file can't be read, Thesis doesn't overwrite it. It saves a copy called
`documents-unreadable-<date>.json` next to the original and tells you where it is. You can bring
that copy back in with **File ▸ Open…**.

**Export says it can't show a save panel.**
The app needs permission to write the files you choose. In Xcode, go to **Signing & Capabilities ▸
App Sandbox ▸ File Access ▸ User Selected File** and set it to **Read/Write**.

**Double-clicking a .thesis file doesn't open Thesis.**
Run Thesis once so macOS registers it. If Finder still offers another app, right-click the file
and choose **Open With ▸ Thesis**.

**A key does nothing.**
Check the mode in the status line. Letter keys type in Insert mode and act in Normal mode. After
a verb (`d`, `c`, `y`, `m`), Thesis waits for an object (`w`, `c`, `s`, `p`); press ESC to cancel.

**Why is undo two steps after `c`?**
The change is recorded as two edits: removing the old text, then your typing. Press `u` twice.

**Does it work in languages other than English?**
Sentence and word detection use Apple's language tools and work for many languages. The
common-word filter in Statistics is English only.

---

## 18. Key reference

### Modes

| Key                     | From                                 | Does                                                                                                 |
| ----------------------- | ------------------------------------ | ---------------------------------------------------------------------------------------------------- |
| ESC                     | Insert, Visual, command line, search | back to Normal                                                                                       |
| `i` `I` `a` `A` `o` `O` | Normal                               | Insert at cursor / sentence start / new sentence after / paragraph end / new paragraph below / above |
| `v`                     | Normal                               | Visual (selects the current sentence)                                                                |
| `:`                     | Normal, Visual                       | command line                                                                                         |
| `/`                     | Normal                               | search                                                                                               |

### Moving (Normal and Visual)

| Keys     | Previous / next |
| -------- | --------------- |
| `h` `l`  | sentence        |
| `H` `L`  | clause          |
| `k` `j`  | paragraph       |
| `b` `w`  | word            |
| `K` `J`  | displayed line  |
| `gg` `G` | top / bottom    |
| `[` `]`  | note            |
| `<` `>`  | change          |
| `N` `n`  | search match    |

### Editing (Normal)

| Keys                              | Does                                                              |
| --------------------------------- | ----------------------------------------------------------------- |
| `d` `c` `y` `m` + `w` `c` `s` `p` | delete / change / yank / note a word, clause, sentence, paragraph |
| `p` `P`                           | put the register after / before the current unit                  |
| `D` `C`                           | delete / change to end of sentence                                |
| `x`                               | delete a character                                                |
| `.`                               | repeat the last change                                            |
| `u`, `Ctrl-r`                     | undo, redo                                                        |
| Return                            | say why the open change was made, or edit this sentence's note or reason |

### In Visual mode

| Keys                      | Does                                     |
| ------------------------- | ---------------------------------------- |
| motions                   | extend the selection by whole units      |
| `d` or `x`, `c`, `y`, `m` | delete, change, yank, note the selection |
| `v`, ESC                  | leave Visual mode                        |

### In a note or reason

| Keys           | Does                                 |
| -------------- | ------------------------------------ |
| Return or ESC  | finish                               |
| ⌥Return        | new line                             |
| Tab, ⇧Tab      | next / previous note, or change      |
| ⌘1, ⌘2, ⌘3     | make it a note, a question or a to do |
| ⌘R, ⇧⌘⌫        | resolve, delete                      |

### In the save strip

| Keys           | Does                                 |
| -------------- | ------------------------------------ |
| Return         | next field, then save                |
| ⌘Return        | save                                 |
| ⌥Return        | new line in your thinking            |
| ESC            | close and keep what you typed        |

### On the command line

| Keys   | Does                         |
| ------ | ---------------------------- |
| ↑ ↓    | highlight another command    |
| Tab    | fill in the highlighted name |
| Return | run the highlighted command  |
| ESC    | cancel                       |

### Shortcuts

| Shortcut | Does                                                           |
| -------- | -------------------------------------------------------------- |
| ⌘N       | new document                                                   |
| ⌘O       | open a .thesis archive, or import text, Markdown or Word files |
| ⇧⌘R      | rename document                                                |
| ⌘S       | save a version                                                 |
| ⌘F       | find                                                           |
| ⌘G, ⇧⌘G  | next / previous match                                          |
| ⌘E       | show / hide History                                            |
| ⌃⌘S      | show / hide the Library                                        |
| ⇧⌘D      | show / hide Changes                                            |
| ⇧⌘P      | show / hide Preview                                            |
| ⇧⌘I      | show / hide Statistics                                         |
| ⌘Z, ⇧⌘Z  | undo, redo (in any mode)                                       |
| ⌘,       | settings                                                       |
| ⌘?       | keys and commands                                              |

### Commands

`:save [name]` (or `:w`) · `:review` · `:changes [name]` · `:preview` · `:stats` · `:history` ·
`:darlings` · `:notes` · `:progress` · `:rename [title]` · `:export txt|md|pdf|docx|archive` ·
`:export log [md|pdf|docx]` · `:settings` · `:help` · `:text`

---

*For how Thesis is built (its data model, the change classifier, and the design decisions
behind them), see [DESIGN.md](DESIGN.md).*
