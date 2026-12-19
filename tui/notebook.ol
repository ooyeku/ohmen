//! notebook: the notes and writing them. N (or the view's digit) opens
//! the Notebook, the list beside the note; ctrl+n opens a quick note over
//! whatever is on screen, and Esc there puts you back where you were; D
//! opens the day's note. Both write through one editor, and what is typed
//! is saved as it is typed.
//!
//! The notes on disk belong to one task at a time: what changed waits in
//! `unsaved`, and `settle` starts the next write, or the look at the
//! folder for what other programs changed, when the last has answered.
//! With no store (a test) nothing is written.

use heddle { task, after, focus, clipboard, input_state, input_edit, input_value }
use core.note_files { notes_folder, save_note, delete_note_file, sync_notes }
use core.notes { Note, new_note, in_order, with_note, note_with_id, is_blank, title_of, link_parts }
use core.times { day_number_to_date }
use tui.common { fetched_value, with_notice, with_undo }
use tui.model { Boot, Model, Message, home_key, selected_row, today_of, with_notebook_rows, chart_quote }
use tui.notebook_state { LinkTarget, NoteEditor, notes_by_name }
use tui.note_lines { note_lines, note_edited, moved_by_lines, place_of_cursor, cursor_at, text_selected }
use tui.plan { note_text_size, quick_text_size, scrolled_top }

// How long typing goes on before it is written.
let SAVE_AFTER_MS = 600
let MOST_TEXTS_KEPT = 200

// ── the notes ───────────────────────────────────────────────────────

/// `model` with these notes: their order, and what the charts and Topics
/// show of them.
share fn with_notes(model: Model, notes: [Note]) -> Model = {
    let symbol_notes = notes_by_name(notes, "symbol")
    let topic_notes = notes_by_name(notes, "topic")
    with_list({
        ...model,
        topic_notes: if topic_notes == model.topic_notes => model.topic_notes else => topic_notes,
        market: if symbol_notes == model.market.notes => model.market else => { ...model.market, notes: symbol_notes },
    }, notes)
}

// The Notebook's list alone: what a letter typed changes.
fn with_list(model: Model, notes: [Note]) -> Model = with_notebook_rows({ ...model, notebook: { ...model.notebook, notes: in_order(notes) } })

fn with_unsaved(model: Model, id: String) -> Model = { ...model, notebook: { ...model.notebook, unsaved: col.unique(model.notebook.unsaved + [id]) } }

// A note changed at once rather than as typed: a pin, a link.
fn change_at_once(boot: Boot, model: Model, note: Note, words: String) -> (Model, [Map]) = {
    let (noticed, effects) = with_notice(with_unsaved(with_notes(model, with_note(model.notebook.notes, note)), note.id), words)
    let (settled, save_effects) = settle(boot, noticed)
    (settled, effects + save_effects)
}

/// The note selected in the Notebook's list, or the one a page's
/// selection is on.
share fn selected_note_of(model: Model) -> Note | () = {
    let row = selected_row(model, if model.mode == "today" => "today" else => "notebook")
    if row == () || row.kind != "notebook_note" => () else => note_with_id(model.notebook.notes, row.id)
}

// ── the files ───────────────────────────────────────────────────────

/// The next thing the files need, when no task has them: a note written
/// or deleted, else a look at the folder.
share fn settle(boot: Boot, model: Model) -> (Model, [Map]) = {
    let book = model.notebook
    if boot.store == () => return ({ ...model, notebook: { ...book, unsaved: [], renamed: [], wants_look: false } }, [])
    if book.is_busy || book.is_quitting => return (model, [])
    let folder = notes_folder(model.config.notes_dir)
    let id = first(book.unsaved)
    if id != () => {
        let note = note_with_id(book.notes, id)
        let is_renamed = contains(book.renamed, id)
        let busy = { ...model, notebook: { ...book, is_busy: true, unsaved: skip(book.unsaved, 1), renamed: filter(book.renamed, (each) => each != id) } }
        return (busy, [task("note.saved", () => written(boot.store, folder, id, note, is_renamed))])
    }
    if !book.wants_look => return (model, [])
    ({ ...model, notebook: { ...book, is_busy: true, wants_look: false } }, [task("notes.read", () => { notes: sync_notes(boot.store, folder)? })])
}

// A note written, or deleted when it is no longer there: its id, and
// what the file now is, or why it could not be.
fn written(store: Any, folder: String, id: String, note: Note | (), is_renamed: Bool) -> Map = {
    let outcome = if note == () => delete_note_file(store, folder, new_note({ id: id })) else => save_note(store, folder, note, is_renamed)
    match outcome {
        Ok(saved) => { id: id, is_renamed: is_renamed, file: if note == () => () else => { file: saved.file, modified_ms: saved.modified_ms, size: saved.size }, problem: "" },
        Err(why) => { id: id, is_renamed: is_renamed, file: (), problem: show(why) },
    }
}

/// A write answered. One that failed waits for the next change or the
/// next tick.
share fn on_note_saved(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = match fetched_value(message, ["id"]) {
    Err(why) => with_notice({ ...model, notebook: { ...model.notebook, is_busy: false, problem: why } }, "Could not save a note: " + why),
    Ok(answer) => {
        let book = { ...model.notebook, is_busy: false, problem: answer.problem }
        if answer.problem != "" => {
            let waiting = { ...book, unsaved: col.unique(book.unsaved + [answer.id]), renamed: if answer.is_renamed => book.renamed + [answer.id] else => book.renamed, is_quitting: false }
            return with_notice({ ...model, notebook: waiting }, "Could not save the note: " + answer.problem)
        }
        // only where the file is: the words may have gone on since
        let notes = if answer.file == () => book.notes else => map(book.notes, (note) => if note.id == answer.id => { ...note, ...answer.file } else => note)
        settle(boot, { ...model, notebook: { ...book, notes: notes } })
    },
}

/// The folder was looked at: what other programs changed is taken in, but
/// for the notes with words of ours not yet written.
share fn on_notes_read(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let book = { ...model.notebook, is_busy: false }
    match fetched_value(message, ["notes"]) {
        Err(why) => {
            let told = book.problem == why
            let failed = { ...model, notebook: { ...book, problem: why } }
            if told => settle(boot, failed) else => {
                let (noticed, effects) = with_notice(failed, "Could not read the notes folder: " + why)
                let (settled, save_effects) = settle(boot, noticed)
                (settled, effects + save_effects)
            }
        },
        Ok(answer) => {
            let ours = filter(book.notes, (note) => contains(book.unsaved, note.id))
            let theirs = filter(answer.notes, (note) => !contains(book.unsaved, note.id))
            let read = { ...model, notebook: { ...book, problem: "" } }
            let same = in_order(theirs + ours) == book.notes
            settle(boot, if same => read else => with_editor_read(with_notes(read, theirs + ours)))
        },
    }
}

// The note open shows what its file now says; one that is gone closes.
fn with_editor_read(model: Model) -> Model = {
    let editor = model.notebook.editor
    if editor == () => return model
    let note = note_with_id(model.notebook.notes, editor.id)
    // a note just begun has no words, and is in no list yet
    if note == () => return if editor.named == "" && input_value(editor.title) == "" && editor.body.value == "" => model else => { ...model, notebook: { ...model.notebook, editor: () } }
    if note.body == editor.body.value && (note.title == input_value(editor.title) || title_of(note) == title_of({ ...note, title: input_value(editor.title) })) => return model
    let cursor = min(editor.body.cursor, str.length(note.body))
    { ...model, notebook: { ...model.notebook, editor: { ...editor, title: input_state(note.title), body: { value: note.body, cursor: cursor, anchor: () }, named: note.title, before: [], undone: [] } } }
}

/// The folder looked at again: as ohmen starts, when the terminal has the
/// focus again, when the folder changes and as the clock ticks.
share fn look_at_folder(boot: Boot, model: Model) -> (Model, [Map]) = settle(boot, { ...model, notebook: { ...model.notebook, wants_look: true } })

/// The pause after typing is over: what was typed is written.
share fn save_typed(boot: Boot, model: Model) -> (Model, [Map]) = settle(boot, { ...model, notebook: { ...model.notebook, is_waiting: false } })

/// q: everything typed written, then `last_write`. A task that has the
/// files is waited for (`is_quitting`).
share fn quit_with_notes(boot: Boot, model: Model, last_write: () -> Any) -> (Model, [Map]) = {
    let closed = with_quick_closed(with_editor_closed(model))
    let book = closed.notebook
    if book.is_busy => return ({ ...closed, notebook: { ...book, is_quitting: true } }, [])
    let folder = notes_folder(model.config.notes_dir)
    let waiting = map(book.unsaved, (id) => (id, note_with_id(book.notes, id), contains(book.renamed, id)))
    ({ ...closed, notebook: { ...book, is_quitting: false } }, [task("quit.saved", () => {
        let problems = filter(map(waiting, ((id, note, is_renamed)) => written(boot.store, folder, id, note, is_renamed).problem), (problem) => problem != "")
        last_write()
        { problem: first(problems) ?? "" }
    })])
}

/// Why a note could not be written at the end, the first time it is
/// told; `""` when nothing keeps ohmen open.
share fn problem_at_quit(model: Model, message: Message) -> String = {
    let problem = (message.result ?? { problem: "" }).problem ?? ""
    if problem == model.notebook.problem => "" else => problem
}

// ── opening ─────────────────────────────────────────────────────────

/// The Notebook: its list, on the note it was on.
share fn open_notebook(model: Model) -> (Model, [Map]) =
    ({ ...with_editor_closed(model), mode: "notebook", focus: "notebook", reader: (), command: (), filter: () }, [focus("panel:notebook")])

/// A note open in the Notebook, the keys in `part` of it.
share fn open_note(boot: Boot, model: Model, id: String, part: String = "body") -> (Model, [Map]) = {
    let note = note_with_id(model.notebook.notes, id)
    if note == () => return with_notice(model, "That note is gone")
    let opened = open_notebook({ ...model, selected: map_set(model.selected, "notebook", id), filters: if model.mode == "notebook" => model.filters else => map_set(model.filters, "notebook", "") })[0]
    let editor = { ...new_editor(note, part), target: link_target(model) ?? link_behind(model) }
    let (settled, effects) = settle(boot, with_notebook_rows(with_editor(opened, "editor", editor)))
    (settled, effects + [focus("note:" + part)])
}

fn new_editor(note: Note, part: String) -> NoteEditor = {
    id: note.id, title: input_state(note.title), body: { value: note.body, cursor: len(str.graphemes(note.body)), anchor: () }, part: part,
    lines: [], top: 0, goal: (), named: note.title, target: (), start: (), before: [], undone: [], last_op: "",
}

// A note not there yet: it is made by the first word in it.
fn begun(model: Model, fields: Map) -> (Model, Note) = {
    let made = model.notebook.made + 1
    let note = new_note({ id: `note:${os.pid()}:${model.now}:${made}`, created_at: model.now, edited_at: model.now, ...fields })
    ({ ...model, notebook: { ...model.notebook, made: made } }, note)
}

/// a in the Notebook: a new note, from its title.
share fn start_note(model: Model) -> (Model, [Map]) = {
    let (counted, note) = begun(open_notebook(model)[0], {})
    (with_editor(counted, "editor", { ...new_editor(note, "title"), target: link_behind(model) }), [focus("note:title")])
}

/// D: the note of the day, called by its date, made when there is none.
share fn open_day_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let date = day_number_to_date(today_of(model))
    let known = first(filter(model.notebook.notes, (note) => note.title == date))
    if known != () => return open_note(boot, model, known.id)
    let (counted, note) = begun(model, { title: date })
    open_note(boot, with_unsaved(with_notes(counted, with_note(counted.notebook.notes, note)), note.id), note.id)
}

/// ctrl+n: a quick note over what is on screen, with `title` in it
/// already. One open is kept and another begun.
share fn open_quick_note(boot: Boot, model: Model, title: String = "", about: Map = {}) -> (Model, [Map]) = {
    let (kept, save_effects) = if model.notebook.quick == () => (model, []) else => settle(boot, with_quick_closed(model))
    let (counted, note) = begun(kept, {})
    let target = if model.notebook.quick == () => link_target(model) else => model.notebook.quick.target
    let editor = { ...new_editor({ ...note, title: title }, if title == "" => "title" else => "body"), named: "", target: target, start: { ...note, ...about } }
    let placed = with_editor(counted, "quick", editor)
    let (opened, word_effects) = if title == "" => (placed, []) else => with_words(boot, placed, editor)
    (opened, save_effects + word_effects + [focus("quick:" + editor.part)])
}

/// n on a symbol's page or a topic: a quick note linked to it.
share fn open_linked_note(boot: Boot, model: Model, link: String, about: Int, price: Float = 0.0) -> (Model, [Map]) =
    open_quick_note(boot, model, "", { link: link, about: about, price: price })

// ── closing ─────────────────────────────────────────────────────────

/// Esc in a quick note: kept, and back where you were; `under` is what
/// had the focus.
share fn close_quick_note(boot: Boot, model: Model, under: String) -> (Model, [Map]) = {
    let quick = model.notebook.quick
    if quick == () => return (model, [])
    let is_kept = note_with_id(model.notebook.notes, quick.id) != ()
    let (settled, effects) = settle(boot, with_quick_closed(model))
    let (noticed, notice_effects) = if is_kept => with_notice(settled, "Note kept · N opens the Notebook") else => (settled, [])
    (noticed, effects + notice_effects + [focus(under)])
}

/// Esc in a note: back on the list.
share fn close_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let (settled, effects) = settle(boot, with_editor_closed(model))
    (settled, effects + [focus(home_key(settled))])
}

/// The Notebook's note closed, when another place is on screen.
share fn with_editor_left(model: Model) -> Model = if model.mode == "notebook" || model.notebook.editor == () => model else => with_editor_closed(model)

fn with_editor_closed(model: Model) -> Model = with_closed(model, "editor")
fn with_quick_closed(model: Model) -> Model = with_closed(model, "quick")

// An editor closed: the note's file is named by its title if that
// changed, and a note with nothing in it is dropped.
fn with_closed(model: Model, place: String) -> Model = {
    let editor = model.notebook[place]
    if editor == () => return model
    let closed = { ...model, notebook: map_set(model.notebook, place, ()) }
    let notes = closed.notebook.notes
    let note = note_with_id(notes, editor.id)
    if note == () => closed
    else if is_blank(note) => with_unsaved(with_notes(closed, filter(notes, (each) => each.id != note.id)), note.id)
    else if title_of(note) == editor.named => with_notes(closed, notes)
    else => {
        let kept = with_unsaved(with_notes(closed, notes), note.id)
        { ...kept, notebook: { ...kept.notebook, renamed: col.unique(kept.notebook.renamed + [note.id]) } }
    }
}

// ── writing ─────────────────────────────────────────────────────────

// The editor the keys go to: the quick note's while it is open.
fn place_written(model: Model) -> String = if model.notebook.quick != () => "quick" else => "editor"

/// The editor the keys go to, or `()`.
share fn editor_written(model: Model) -> NoteEditor | () = model.notebook[place_written(model)]

// `model` with an editor in its place, its lines laid out for the room
// there is and scrolled so the cursor shows.
fn with_editor(model: Model, place: String, editor: NoteEditor, is_scrolled: Bool = false) -> Model = {
    let (width, rows) = if place == "quick" => quick_text_size(model.size) else => note_text_size(model)
    let lines = note_lines(editor.body.value, width)
    let at = place_of_cursor(lines, editor.body.cursor)[0]
    let top = if is_scrolled => clamp(editor.top, 0, max(0, len(lines) - rows)) else => scrolled_top(editor.top, at, rows, len(lines))
    { ...model, notebook: map_set(model.notebook, place, { ...editor, lines: lines, top: top }) }
}

/// The editors laid out again for a window of another size.
share fn with_editors_fitted(model: Model) -> Model = fold(["editor", "quick"], model, (fitted, place) =>
    if fitted.notebook[place] == () => fitted else => with_editor(fitted, place, fitted.notebook[place]))

// What an editor holds, put into its note; the write waits for a pause.
fn with_words(boot: Boot, model: Model, editor: NoteEditor) -> (Model, [Map]) = {
    let known = note_with_id(model.notebook.notes, editor.id) ?? (editor.start ?? new_note({ id: editor.id, created_at: model.now }))
    let note = { ...known, title: input_value(editor.title), body: editor.body.value, edited_at: model.now }
    let is_new_blank = is_blank(note) && note_with_id(model.notebook.notes, editor.id) == ()
    if is_new_blank => return (model, [])
    let selected = if model.notebook.quick == () => map_set(model.selected, "notebook", editor.id) else => model.selected
    let changed = with_unsaved(with_list({ ...model, selected: selected }, with_note(model.notebook.notes, note)), note.id)
    if changed.notebook.is_waiting || boot.store == () => return (changed, [])
    ({ ...changed, notebook: { ...changed.notebook, is_waiting: true } }, [after(SAVE_AFTER_MS, { tag: "note.save" })])
}

/// A key in the title.
share fn edit_title(boot: Boot, model: Model, edit: Any) -> (Model, [Map]) = {
    let editor = editor_written(model)
    if editor == () => return (model, [])
    let changed = { ...editor, title: input_edit(editor.title, edit), part: "title" }
    let placed = with_editor(model, place_written(model), changed)
    if input_value(changed.title) == input_value(editor.title) => (placed, []) else => with_words(boot, placed, changed)
}

/// A key in the text: a letter typed or pasted (`insert`), or an edit by
/// its name. ↑ on the first line goes to the title.
share fn edit_body(boot: Boot, model: Model, op: String, text: String = "") -> (Model, [Map]) = {
    let editor = editor_written(model)
    if editor == () => return (model, [])
    if op == "undo" || op == "redo" => return step_texts(boot, model, editor, op)
    if op == "up" && place_of_cursor(editor.lines, editor.body.cursor)[0] == 0 => return go_to_part(model, "title")
    let (typed, goal) = if op == "page_up" || op == "page_down" => {
        let rows = (if model.notebook.quick != () => quick_text_size(model.size) else => note_text_size(model))[1]
        moved_by_lines(editor.body, editor.lines, editor.goal, if op == "page_up" => 1 - rows else => rows - 1)
    } else => note_edited(editor.body, editor.lines, editor.goal, op, text)
    let is_changed = typed.value != editor.body.value
    // a run of letters is one step back, a word at a time
    let is_run = op == editor.last_op && !(op == "insert" && (text == " " || str.length(text) > 1))
    let before = if !is_changed || is_run => editor.before else => skip(editor.before, max(0, len(editor.before) + 1 - MOST_TEXTS_KEPT)) + [editor.body]
    let changed = { ...editor, body: typed, goal: goal, part: "body", before: before, undone: if is_changed => [] else => editor.undone, last_op: op }
    let placed = with_editor(model, place_written(model), changed)
    if is_changed => with_words(boot, placed, changed) else => (placed, [])
}

// ctrl+z and ctrl+y: the text as it was, and as it was before that.
fn step_texts(boot: Boot, model: Model, editor: NoteEditor, op: String) -> (Model, [Map]) = {
    let from = if op == "undo" => editor.before else => editor.undone
    if len(from) == 0 => return with_notice(model, if op == "undo" => "Nothing to undo in this note" else => "Nothing to put back")
    let rest = take(from, len(from) - 1)
    let held = (if op == "undo" => editor.undone else => editor.before) + [editor.body]
    let changed = { ...editor, body: last(from), goal: (), before: if op == "undo" => rest else => held, undone: if op == "undo" => held else => rest, last_op: op }
    with_words(boot, with_editor(model, place_written(model), changed), changed)
}

/// The part the keys don't go to.
share fn other_part(model: Model) -> String = {
    let editor = editor_written(model)
    if editor != () && editor.part == "title" => "body" else => "title"
}

/// `model` without its quick note, to ask what is under it.
share fn with_no_quick(model: Model) -> Model = { ...model, notebook: { ...model.notebook, quick: () } }

/// Tab, and Enter in the title: the keys go to the title or the text.
share fn go_to_part(model: Model, part: String) -> (Model, [Map]) = {
    let place = place_written(model)
    let editor = model.notebook[place]
    if editor == () => return (model, [])
    (with_part(model, place, part), [focus((if place == "quick" => "quick:" else => "note:") + part)])
}

fn with_part(model: Model, place: String, part: String) -> Model = { ...model, notebook: map_set(model.notebook, place, { ...model.notebook[place], part: part, goal: () }) }

/// The focus moved to `key`: a click in the title, or Heddle's own Tab.
share fn on_note_focused(model: Model, key: String | ()) -> Model = {
    if key == () => return model
    let parts = str.split(key, ":")
    let place = if parts[0] == "quick" => "quick" else => "editor"
    let editor = model.notebook[place]
    if len(parts) != 2 || editor == () || !contains(["title", "body"], parts[1]) || editor.part == parts[1] => model else => with_part(model, place, parts[1])
}

/// A click in the text puts the cursor there; on the note beside the
/// list it opens it there. From a key it opens it at its end.
share fn click_note(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let (opened, effects) = if editor_written(model) != () => (model, []) else => {
        let note = selected_note_of(model)
        if note == () => start_note(model) else => open_note(boot, model, note.id)
    }
    let editor = editor_written(opened)
    if message.at == () || editor == () => return (opened, effects)
    let was_open = editor_written(model) != ()
    let top = if was_open => editor.top else => 0
    let cursor = cursor_at(editor.lines, top + message.at[1], message.at[0])
    let placed = with_editor(opened, place_written(opened), { ...editor, body: { ...editor.body, cursor: cursor, anchor: () }, top: top, part: "body", goal: (), last_op: "click" })
    (placed, effects + [focus((if place_written(opened) == "quick" => "quick:" else => "note:") + "body")])
}

/// The pointer dragged over the text: what it passes is selected.
share fn drag_note(model: Model, message: Message) -> (Model, [Map]) = {
    let editor = editor_written(model)
    if editor == () || message.at == () => return (model, [])
    let cursor = cursor_at(editor.lines, editor.top + message.at[1], message.at[0])
    (with_editor(model, place_written(model), { ...editor, body: { ...editor.body, cursor: cursor, anchor: editor.body.anchor ?? editor.body.cursor }, last_op: "drag" }), [])
}

/// The wheel over the text.
share fn scroll_note(model: Model, rows: Int) -> (Model, [Map]) = {
    let editor = editor_written(model)
    if editor == () => (model, []) else => (with_editor(model, place_written(model), { ...editor, top: editor.top + rows }, true), [])
}

// ── what is done to a note ──────────────────────────────────────────

/// The note the keys are on: the one written, else the one selected.
share fn note_in_hand(model: Model) -> Note | () = {
    let editor = editor_written(model)
    if editor == () => selected_note_of(model) else => note_with_id(model.notebook.notes, editor.id)
}

/// p: pinned to the top, or not any more.
share fn pin_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let note = selected_note_of(model)
    if note == () => (model, []) else => change_at_once(boot, model, { ...note, is_pinned: !note.is_pinned }, if note.is_pinned => "No longer pinned" else => "Pinned")
}

/// Delete the note with this id; u brings it back.
share fn delete_note_with_id(boot: Boot, model: Model, id: String) -> (Model, [Map]) = {
    let book = model.notebook
    let note = note_with_id(book.notes, id)
    if note == () => return (model, [])
    let remembered = with_undo(model, { kind: "note", before: note })
    let gone = with_notes(remembered, filter(book.notes, (each) => each.id != id))
    let (noticed, effects) = with_notice(with_unsaved(gone, id), `Deleted "${title_of(note)}" · u to undo`)
    let (settled, save_effects) = settle(boot, noticed)
    (settled, effects + save_effects)
}

/// u after a note was deleted: it is back as it was, in a file of its
/// own again.
share fn restore_note(boot: Boot, model: Model, note: Note) -> (Model, [Map]) =
    change_at_once(boot, { ...model, selected: map_set(model.selected, "notebook", note.id) }, { ...note, file: "", modified_ms: 0, size: 0 }, "Undone")

/// What is selected in the note being written, or `""`.
share fn text_in_selection(model: Model) -> String = {
    let editor = editor_written(model)
    if editor == () => "" else => text_selected(editor.body)
}

/// The web address on the line with the cursor, else the note's first;
/// `""` for none.
share fn url_in_hand(model: Model) -> String = {
    let editor = editor_written(model)
    let note = note_in_hand(model)
    let line = if editor == () => "" else => last(str.split(str.substring(editor.body.value, 0, editor.body.cursor), "\n")) + first(str.split(str.substring(editor.body.value, editor.body.cursor, str.length(editor.body.value)), "\n"))
    let found = (text) => first(unwrap_or(re.find_all(WEB_ADDRESS, text), []))
    found(line) ?? (if note == () => () else => found(note.body)) ?? ""
}

let WEB_ADDRESS = "https?://[^\\s<>\"')\\]]+"

/// y: the note's text on the clipboard; in a note, what is selected.
share fn copy_note(model: Model) -> (Model, [Map]) = {
    let selected = text_in_selection(model)
    let note = note_in_hand(model)
    let text = if selected != "" => selected else if note == () => "" else => note.title + "\n\n" + note.body
    if text == "" => (model, []) else => (model, [clipboard(text, "note.copied")])
}

// ── links ───────────────────────────────────────────────────────────

/// What is on screen that a note could be about: the story read, the
/// symbol's page, the topic, or the row selected; `()` for none.
share fn link_target(model: Model) -> LinkTarget | () = match model.mode {
    "reader" => story_target(model.items[model.reader.item_id] ?? model.reader.item),
    "detail" => symbol_target(model, model.detail_symbol),
    _ => {
        let row = if contains(["dashboard", "zoom", "today", "topics"], model.mode) => selected_row(model, model.focus) else => ()
        if row == () => (if model.mode == "topics" && model.topic_name != () => topic_target(model.topic_name) else => ())
        else if contains(["quote", "company", "alert"], row.kind) => symbol_target(model, row.id)
        else if row.kind == "filing" => symbol_target(model, row.text)
        else if row.kind == "topic" => topic_target(row.text)
        else if row.id != () && model.items[row.id] != () => story_target(model.items[row.id])
        else if model.mode == "topics" && model.topic_name != () => topic_target(model.topic_name)
        else => ()
    },
}

fn story_target(item: Any) -> LinkTarget | () = if item == () => () else => { link: "item:" + item.id, url: item.url, name: item.title }
fn topic_target(name: String) -> LinkTarget = { link: "topic:" + name, url: "", name: name }
fn symbol_target(model: Model, symbol: String) -> LinkTarget = {
    let quote = chart_quote(model, symbol, "1d")
    { link: "symbol:" + symbol, url: "", name: if quote == () => symbol else => symbol + ", " + quote.name }
}

// The last story, symbol or topic before the Notebook was opened.
fn link_behind(model: Model) -> LinkTarget | () = {
    let place = last(filter(model.history.back, (each) => contains(["reader", "detail"], each.view) || each.view == "topics" && str.starts_with(each.page ?? "", "topic:")))
    if place == () => () else => match place.view {
        "reader" => story_target(model.items[place.reader.item_id] ?? place.reader.item),
        "detail" => symbol_target(model, place.symbol),
        _ => topic_target(str.substring(place.page, 6, str.length(place.page))),
    }
}

/// What a note is about, as the screen says it, or `""`.
share fn link_words(model: Model, note: Note) -> String = {
    let (kind, name) = link_parts(note.link)
    match kind {
        "item" => (model.items[name] ?? { title: note.url }).title,
        "symbol" => name,
        "topic" => name,
        _ => note.link,
    }
}

/// ctrl+l: the note linked to what it was opened from, or to nothing.
share fn toggle_link(boot: Boot, model: Model) -> (Model, [Map]) = {
    let editor = editor_written(model)
    if editor == () => return (model, [])
    let kept = note_with_id(model.notebook.notes, editor.id)
    let note = kept ?? (editor.start ?? new_note({ id: editor.id, created_at: model.now }))
    let target = editor.target
    if note.link == "" && target == () => return with_notice(model, "Open a note from a story, a symbol or a topic to link it")
    let linked = if note.link != "" => { ...note, link: "", url: "" } else => { ...note, link: target.link, url: target.url, about: if note.about == 0 => model.now else => note.about }
    // what was taken off can be put back
    let offered = target ?? (if note.link == "" => () else => { link: note.link, url: note.url, name: link_words(model, note) })
    let held = with_editor(model, place_written(model), { ...editor, target: offered, start: linked })
    if kept == () => (held, []) else => change_at_once(boot, held, linked, if linked.link == "" => "No longer linked" else => "Linked to " + offered.name)
}

/// The note an editor has, or will make.
share fn note_of_editor(model: Model, editor: NoteEditor) -> Note =
    note_with_id(model.notebook.notes, editor.id) ?? (editor.start ?? new_note({ id: editor.id }))
