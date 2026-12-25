// Practice.swift — Thesis
// Help ▸ Practice: a document that teaches the keys by being edited, as `vimtutor` does. It is
// an ordinary document, with a version, two changes and a question already in it, so that its
// later lessons have something to show. PracticeTests follows every step in it.

import Foundation

enum Practice {
    static let title = "Practice"

    /// A new copy, ready for the first lesson.
    static func document() -> Document {
        let document = Document(title: title)
        // Baselines, as none of it is the writer's own work for Progress to add up.
        document.content = text.replacingOccurrences(of: revised, with: firstDraft)
        document.takeSnapshot(name: "First draft", baseline: true)
        document.content = text
        document.takeSnapshot(baseline: true)

        let changes = document.changesSinceLastNamedSnapshot()
        if let cut = changes.first(where: { $0.kind == .cut }) {
            document.setReason("If a good deal could be said, say it.", for: cut, among: changes)
        }
        document.addNote("Which two opinions? Ask on Saturday’s boat.", category: .question,
                         range: (text as NSString).range(of: questioned))
        return document
    }

    /// Whether nothing has been tried in it yet. A writer who asks for Practice again is shown
    /// this one, and otherwise gets a new copy.
    static func isUnused(_ document: Document) -> Bool {
        document.title == title && document.content == text && document.snapshots.count == 2
            && document.notes.count == 1 && document.notes.allSatisfy { !$0.resolved }
            && document.reasons.count == 1
    }

    /// Lesson 6's paragraph, as it was in “First draft” and as it is now: a sentence has been
    /// cut and another shortened.
    static let firstDraft = "The harbour light was switched off in 1987. It is a subject on which a good deal could be said. My neighbour still sets her clock by it at nine each night."
    static let revised = "The harbour light was switched off in 1987. My neighbour still sets her clock by it."
    /// The sentence in lesson 5 with a question in the margin.
    static let questioned = "The island has one road and two opinions about it."

    /// One line is one paragraph, as everywhere in Thesis.
    static let text = """
    # Learn Thesis by editing this page
    This is an ordinary document of your own. Change anything you like: your other writing is safe, and Help ▸ Practice gives you a fresh copy.
    Numbered lines say what to do. The plain paragraph under them is the one to try it on.
    Press `j` to come down the page, one paragraph at a time.
    ## 1. Move
    1. You are in Normal mode, as the bottom of the window says. Letters are commands here: they move you around and act on the text.
    2. Press `j` until you reach the paragraph about the ferry. Press `k` to go back up.
    3. Press `l` to go from sentence to sentence, and `h` to go back. The tint shows the sentence you are in.
    4. `w` and `b` do the same by word. The arrow keys and the mouse work too.
    The ferry leaves at six. In winter that means boarding in the dark, with the deck lights on. Most of the passengers know each other by sight. Nobody talks until the harbour wall is behind us.
    ## 2. Write
    1. The paragraph below stops too soon. Go to its last sentence with `j` and `l`.
    2. Press `a`. You are now in Insert mode, just after that sentence, and letters type as they do anywhere else.
    3. Write a sentence about the cup, then press `esc` to return to Normal mode.
    4. Two more ways in, for later: `i` types where the cursor is, and `o` starts a new paragraph below.
    The man who sells the tea keeps a tin cup for each of the regulars. Mine is blue.
    ## 3. Cut and move
    1. A key that acts is followed by how much to act on. The key `d` is delete and `s` is a sentence, so `ds` cuts the tinted sentence.
    2. The first sentence below belongs at the end. Go to it and press `ds`.
    3. Press `l` until you are in the last sentence, then `p` to put back what you cut, after it.
    4. One sentence in the middle says nothing. Go back to it with `h` and press `ds`. Thesis keeps what you cut, and lesson 7 shows where.
    5. If something goes wrong, `u` undoes it.
    By the time we dock, the tea is cold and everyone is awake. The engine starts with a cough. It is what it is. Then the gulls arrive.
    ## 4. Change
    1. `c` cuts and lets you type in the same place. With `w` for a word, `cw` changes one word.
    2. Go to the first “utilised” with `w`. Press `cw`, type “used”, and press `esc`.
    3. Go to the second “utilised” and press `.`, which makes the same change again.
    4. The last sentence takes too long to say very little. Go to it, press `cs`, write it your way, and press `esc`.
    5. `p` is a paragraph, so `dp` and `cp` work on all of it.
    The top deck is utilised by people who smoke. The cabin is utilised by people who sleep. It should perhaps be noted at this point that I am, as a general rule, somebody who tends to sit in the cabin.
    ## 5. Leave a note
    1. The paragraph below has a question beside it, in the right margin. Press `]` to go to its sentence.
    2. Press `return` to open the question. Press `⌘R` to resolve it, and it leaves the margin.
    3. Now write one yourself. Go to another sentence, press `ms`, type your note, and press `return`.
    The island has one road and two opinions about it. The shop opens when the shopkeeper wakes up. There are eleven pupils in the school.
    ## 6. Look back
    1. The marks in the left margin show where this page differs from the last version saved. That one is called “First draft”, and was saved before you began.
    2. Press `>` to open the next change. The right margin shows what was there before, and why it went.
    3. Press `>` again. Nobody has said why this one was made. Press `return`, give a reason, and press `return` again.
    4. Keep pressing `<` to go back up the page, through the changes you made yourself.
    5. Press `⇧⌘D` to see them all marked on the page, and `esc` to come back.
    The harbour light was switched off in 1987. My neighbour still sets her clock by it.
    ## 7. Save a version
    1. Your text saves itself as you type. A version is a stage you name, so that you can compare with it later.
    2. Press `⌘S`, type a name such as “After practice”, and press `return`. The next field is for what changed in your thinking. Fill it in or leave it, and press `return`.
    3. The marks have gone, because the page is now compared with the version you just saved.
    4. Press `⌘E` for History. The sentences you cut are there, as darlings. Choose Put in Register on one, and `p` puts it back in the text.
    5. Under “First draft”, choose Compare with Now to see everything you have changed since. Press `esc` to come back.
    ## 8. Find the rest
    1. Press `:` and wait a moment for the list of commands. Type `st` and press `return` to open Statistics. Press `⇧⌘I` to close it.
    2. Press `v` to select a sentence, and move to select more. Then `:stats` is about that passage alone.
    3. Press `/`, type “ferry”, and press `return`. Press `n` for the next one.
    4. Press `⌘?` for a list of every key. It has its own window, so you can keep it beside your text.
    ## Your own page
    Press `⌘N` for a new document. When you have finished with this one, right-click it in the sidebar and choose Delete.
    """
}
