//! notebook_state: what the model holds of the notebook: the notes, the
//! one being written and the quick note, and what is still to be written
//! to disk (tui/notebook.ol). The notes about a symbol or a topic are
//! read from them for the charts, Topics and Saved.

use core.notes { Note, in_order, title_of, moment_of_note, link_parts, notes_about }
use tui.note_lines { NoteLine, Typed }

/// What a note can be about: the link kept with it, a story's page, and
/// what it is called.
share type LinkTarget = { link: String, url: String, name: String }

/// A note being written: which one, its title and text as typed, where
/// the keys go (`title` or `body`), the text's lines on the screen and
/// the first one shown, the cell ↑ and ↓ keep to, the title its file is
/// named by, what it could be linked to, the note it starts as until
/// there is a word in it, and the texts ctrl+z puts back.
share type NoteEditor = {
    id: String,
    title: Map,
    body: Typed,
    part: String,
    lines: [NoteLine],
    top: Int,
    goal: Int | (),
    named: String,
    target: LinkTarget | (),
    start: Note | (),
    before: [Typed],
    undone: [Typed],
    last_op: String,
}

/// The notebook in the model: every note in its order, the one open in
/// the Notebook, the quick note over the screen, the notes not yet
/// written (by id, with those deleted), the ones to name again, whether a
/// task has the files, and whether the folder is to be looked at.
share type Notebook = {
    notes: [Note],
    editor: NoteEditor | (),
    quick: NoteEditor | (),
    unsaved: [String],
    renamed: [String],
    is_busy: Bool,
    is_waiting: Bool,
    wants_look: Bool,
    is_quitting: Bool,
    made: Int,
    problem: String,
}

/// The notebook as ohmen starts.
share fn new_notebook(notes: [Note]) -> Notebook =
    { notes: in_order(notes), editor: (), quick: (), unsaved: [], renamed: [], is_busy: false, is_waiting: false, wants_look: true, is_quitting: false, made: 0, problem: "" }

/// The notes about each thing of one kind (`symbol`, `topic`) by its
/// name, the newest moment first, as the charts and Topics show them.
share fn notes_by_name(notes: [Note], kind: String) -> Map<String, [Map]> =
    fold(filter(notes, (note) => link_parts(note.link)[0] == kind), #{}, (all, note) => {
        let name = link_parts(note.link)[1]
        let mention = { time: moment_of_note(note), price: note.price, words: title_of(note), text: note.body, id: note.id }
        map_set(all, name, col.sort_by((all[name] ?? []) + [mention], (each) => 0 - each.time))
    })

/// How many notes are about each story, by the story's id.
share fn noted_items(notes: [Note]) -> Map<String, Int> = fold(notes, #{}, (all, note) => {
    let (kind, name) = link_parts(note.link)
    if kind == "item" => map_set(all, name, (all[name] ?? 0) + 1) else => all
})

/// The notes about the story with this id, the newest first.
share fn notes_on_item(notes: [Note], item_id: String) -> [Note] = notes_about(notes, "item:" + item_id)
