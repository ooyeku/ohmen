//! note_files: the notebook on disk. Every note is a Markdown file in
//! one folder, which is the notebook: an editor or a sync program may
//! change it too. The store keeps a copy of each as an index, so the
//! notes are there before the first frame and `/` finds them; `sync`
//! brings it up to what the folder holds.
//!
//! Nothing written is thrown away: a deleted note's file moves to
//! `.deleted` in the folder, and a file changed by another program since
//! ohmen read it is kept beside the one ohmen writes. If the whole
//! folder goes missing it is made again from the index.

use core.notes { Note, NOTE_ENDING, new_note, note_text, with_text, title_of, file_name_for, name_without_ending, notes_from_before }
use core.store { data_folder, load_meta, save_meta }

/// The folder a deleted note's file moves to, in the notes folder.
share let DELETED_FOLDER = ".deleted"

let NOTE_COLUMNS = "id, file, title, body, pinned, link, url, about, price, extra, created_at, edited_at, modified_ms, size"
let FOLDER_KEY = "notes_folder"
let MOVED_KEY = "notes_moved"

/// The folder the notes live in: what the settings say (`~` is your home
/// folder), or `notes` in ohmen's data folder.
share fn notes_folder(setting: String) -> String = {
    let typed = str.trim(setting)
    if typed == "" => return fs.join([data_folder(), "notes"])
    let home = unwrap_or(os.get_env("HOME"), ".")
    if typed == "~" => home else if str.starts_with(typed, "~/") => fs.join([home, str.substring(typed, 2, str.length(typed))]) else => typed
}

// ── the index ───────────────────────────────────────────────────────

/// The notes as the store last saw them.
share fn load_notes(connection: Any) -> [Note] = map(unwrap_or(db.query(connection, `SELECT ${NOTE_COLUMNS} FROM notes`), []), (row) => new_note({
    id: row.id, file: row.file, title: row.title, body: row.body, is_pinned: row.pinned == 1, link: row.link, url: row.url, about: row.about,
    price: to_float(row.price), extra: row.extra, created_at: row.created_at, edited_at: row.edited_at, modified_ms: row.modified_ms, size: row.size,
}))

fn index_note(connection: Any, note: Note) -> Result<Int, String> = db.execute(connection,
    `INSERT INTO notes (${NOTE_COLUMNS}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET file = excluded.file, title = excluded.title,
     body = excluded.body, pinned = excluded.pinned, link = excluded.link, url = excluded.url, about = excluded.about, price = excluded.price, extra = excluded.extra,
     created_at = excluded.created_at, edited_at = excluded.edited_at, modified_ms = excluded.modified_ms, size = excluded.size`,
    [note.id, note.file, title_of(note), note.body, if note.is_pinned => 1 else => 0, note.link, note.url, note.about, note.price, note.extra, note.created_at, note.edited_at, note.modified_ms, note.size])

fn forget_note(connection: Any, id: String) -> Result<Int, String> = db.execute(connection, "DELETE FROM notes WHERE id = ?", [id])

// ── the files ───────────────────────────────────────────────────────

// What a file says of itself, `()` when it is not there.
fn facts_of_file(path: String) -> Map | () = match fs.file_info(path) {
    Ok(facts) if facts.is_file => facts,
    _ => (),
}

// The names of the notes in the folder.
fn files_in(folder: String) -> Result<[String], String> =
    Ok(filter(map(fs.list_dir(folder)?, fs.basename), (name) => str.ends_with(str.to_lower(name), NOTE_ENDING) && !str.starts_with(name, ".")))

// A whole file or the one before it, never half of one.
fn write_whole(path: String, text: String) -> Result<(), String> = {
    let beside = fs.join([fs.dirname(path), "." + fs.basename(path) + ".writing"])
    fs.write_file(beside, text)?
    fs.move_file(beside, path)?
    Ok(())
}

// The folder there to write in. One that has gone is made again with
// every note the index holds.
fn ready_folder(connection: Any, folder: String) -> Result<(), String> = {
    if fs.is_dir(folder) => return Ok(())
    fs.create_dir_all(folder)?
    if load_meta(connection, FOLDER_KEY) == folder => {
        for note in load_notes(connection) { write_note(connection, folder, note)? }
    }
    Ok(())
}

// A note's file written and indexed as it now is.
fn write_note(connection: Any, folder: String, note: Note) -> Result<Note, String> = {
    let path = fs.join([folder, note.file])
    write_whole(path, note_text(note))?
    let facts = fs.file_info(path)?
    let written = { ...note, title: title_of(note), modified_ms: facts.modified_ms, size: facts.size }
    index_note(connection, written)?
    Ok(written)
}

/// Write a note: its file, then its place in the index. A new one is
/// given a file named by its title, and so is one whose title changed
/// (`is_renamed`). A file that another program changed since ohmen read
/// it is kept as a note of its own first. `Ok` is the note as written.
share fn save_note(connection: Any, folder: String, note: Note, is_renamed: Bool = false) -> Result<Note, String> = {
    ready_folder(connection, folder)?
    // another ohmen may have named the file since
    let indexed = first(filter(load_notes(connection), (each) => each.id == note.id))
    let known = if indexed != () && indexed.file != "" => { ...note, file: indexed.file } else => note
    let path = fs.join([folder, known.file])
    let facts = if known.file == "" => () else => facts_of_file(path)
    if facts != () && (facts.modified_ms != note.modified_ms || facts.size != note.size) => { keep_other(connection, folder, known, fs.read_file(path)?, facts)? }
    let others = filter(files_in(folder)?, (name) => name != known.file)
    let file = if known.file == "" || is_renamed => file_name_for(title_of(note), others) else => known.file
    if file != known.file && facts != () => { fs.move_file(path, fs.join([folder, file]))? }
    write_note(connection, folder, { ...known, file: file })
}

// The other program's version kept beside, when its words are not the
// ones about to be written.
fn keep_other(connection: Any, folder: String, note: Note, text: String, facts: Map) -> Result<(), String> = {
    let other = with_text({ ...note, extra: "" }, text)
    if other.body == note.body && other.title == title_of(note) => return Ok(())
    let title = title_of(other) + " (other copy)"
    let moment = facts.modified_ms / 1000
    write_note(connection, folder, { ...other, id: `${note.id}:other:${facts.modified_ms}`, title: title, is_pinned: false, file: file_name_for(title, files_in(folder)?), created_at: moment, edited_at: moment })?
    Ok(())
}

/// Delete a note: its file moves to `.deleted`, its place in the index
/// goes.
share fn delete_note_file(connection: Any, folder: String, note: Note) -> Result<(), String> = {
    let indexed = first(filter(load_notes(connection), (each) => each.id == note.id)) ?? note
    let path = fs.join([folder, indexed.file])
    if indexed.file != "" && fs.exists(path) => {
        let deleted = fs.join([folder, DELETED_FOLDER])
        fs.create_dir_all(deleted)?
        let taken = map(fs.list_dir(deleted)?, fs.basename)
        fs.move_file(path, fs.join([deleted, file_name_for(name_without_ending(indexed.file), taken)]))?
    }
    forget_note(connection, note.id)?
    Ok(())
}

/// The notes as the folder now holds them, the index brought up to date:
/// only a file that is new or changed is read. With another folder in
/// the settings the index starts over from that one.
share fn sync_notes(connection: Any, folder: String) -> Result<[Note], String> = {
    let known_folder = load_meta(connection, FOLDER_KEY)
    if known_folder != () && known_folder != folder => { db.execute(connection, "DELETE FROM notes", [])? }
    ready_folder(connection, folder)?
    if known_folder != folder => { save_meta(connection, FOLDER_KEY, folder)? }
    let indexed = load_notes(connection)
    let by_file = fold(indexed, #{}, (all, note) => map_set(all, note.file, note))
    let mut notes = []
    for file in files_in(folder)? {
        let path = fs.join([folder, file])
        let facts = facts_of_file(path)
        let known = by_file[file]
        if facts != () => {
            if known != () && known.modified_ms == facts.modified_ms && known.size == facts.size => { notes = notes + [known] }
            else => {
                let read = match fs.read_file(path) {
                    Ok(text) => read_note(known, file, text, facts),
                    // not text, or not ours to read: as it was, if it was
                    Err(_) => known,
                }
                if read != () => {
                    if read != known => { index_note(connection, read)? }
                    notes = notes + [read]
                }
            }
        }
    }
    let kept = map(notes, (note) => note.id)
    for gone in filter(indexed, (note) => !contains(kept, note.id)) { forget_note(connection, gone.id)? }
    Ok(notes)
}

fn read_note(known: Note | (), file: String, text: String, facts: Map) -> Note = {
    let moment = facts.modified_ms / 1000
    let before = known ?? new_note({ id: `note:file:${file}:${facts.modified_ms}`, file: file, created_at: moment })
    { ...with_text(before, text), edited_at: moment, modified_ms: facts.modified_ms, size: facts.size }
}

/// Move what was written on symbols and topics before there was a
/// notebook into it. What is moved is remembered by name, so a note
/// deleted since stays deleted; the old ones are left where they were.
/// `Ok(how many)`.
share fn move_old_notes(connection: Any, folder: String) -> Result<Int, String> = {
    let moved = load_meta(connection, MOVED_KEY) ?? []
    let old = notes_from_before(load_meta(connection, "market_notes") ?? #{}, load_meta(connection, "topic_notes") ?? #{})
    let waiting = filter(old, (note) => !contains(moved, note.id))
    if len(waiting) == 0 => return Ok(0)
    let mut done = moved
    for note in waiting {
        save_note(connection, folder, note)?
        done = done + [note.id]
        save_meta(connection, MOVED_KEY, done)?
    }
    Ok(len(waiting))
}
