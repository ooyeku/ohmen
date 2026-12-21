//! note_view: the notes as they are drawn: the Notebook's list and the
//! note beside it, the quick note over the screen, and on the dashboard
//! the selected note under the list. Headings, quotes and the marks of a
//! list are lit as they are typed; the text itself is never changed.

use heddle { box, column, row, rich, text, input, dialog, pad_left }
use core.html { READING_MEASURE }
use core.item { age_words }
use core.notes { Note, note_with_id, title_of, word_count, first_line_of, is_blank }
use tui.frame { Span, framed, focused_title, framed_row_width, spans_with_right, truncate_spans, spans_width }
use tui.model { Model, Row }
use tui.note_lines { NoteLine, note_lines, place_of_cursor, selected_cells, cut_cells }
use tui.notebook { note_of_editor, link_words, selected_note_of }
use tui.notebook_state { NoteEditor }
use tui.plan { note_pane_width, note_text_size, quick_width, quick_text_size, body_rows }

let TITLE_STYLE = { fg: "heading", bold: true }
let PIN = "▲"
// From this width a row of the list has the note's first words too.
let FIRST_WORDS_FROM = 70
let AGE_CELLS = 5

// ── the list ────────────────────────────────────────────────────────

/// A note in a list: its pin, its title, what it is about and its age.
share fn note_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let note = note_with_id(model.notebook.notes, entry.id)
    if note == () => return [("", ())]
    let about = link_words(model, note)
    let first_words = if width < FIRST_WORDS_FROM || note.title == "" => "" else => first_line_of(note)
    let left = [(if note.is_pinned => PIN + " " else => "  ", "accent"), (title_of(note), "fg")] + (if first_words == "" => [] else => [("   " + first_words, "muted")])
    let right = if about == "" => [] else => truncate_spans([("  " + about, "muted")], width / 3)
    spans_with_right(left, right + [(pad_left(age_words(note.edited_at, model.now), AGE_CELLS), "muted")], width)
}

// ── a note's text ───────────────────────────────────────────────────

let MARKED = "^(\\s*)([-*+] \\[[ xX]\\] |[-*+] |\\d+[.)] )(.*)$"

// A line of the text in its styles. `opening` is the text its line of
// the note starts with: a heading runs on as one where it is broken.
fn line_spans(line: NoteLine, opening: String, is_start: Bool) -> [Span] = {
    if str.starts_with(opening, "#") => return [(line.text, TITLE_STYLE)]
    if str.starts_with(opening, ">") => return [(line.text, "muted")]
    let found = if is_start => unwrap_or(re.captures(MARKED, line.text), ()) else => ()
    if found == () => return [(line.text, "fg")]
    let is_done = str.contains(str.to_lower(found[2]), "[x]")
    [(found[1] + found[2], "accent"), (found[3], if is_done => "muted" else => "fg")]
}

// The line of the note that line `index` is part of, from its start.
fn opening_of(lines: [NoteLine], index: Int) -> String = {
    let mut at = index
    while at > 0 && lines[at - 1].goes_on { at = at - 1 }
    lines[at].text
}

// The lines that show, as nodes. While it is written the line with the
// cursor has the terminal's, and what is selected is on the selection's
// colour.
fn text_nodes(key: String, lines: [NoteLine], top: Int, size: (Int, Int), editor: NoteEditor | ()) -> [Map] = {
    let (width, rows) = size
    let (at, column_at) = if editor == () || editor.part != "body" => (-1, 0) else => place_of_cursor(lines, editor.body.cursor)
    map(top..min(len(lines), top + rows), (index) => {
        let line = lines[index]
        let spans = line_spans(line, opening_of(lines, index), index == 0 || !lines[index - 1].goes_on)
        let cells = if editor == () => () else => selected_cells(line, editor.body)
        let shown = if cells == () => spans else => with_selection(spans, cells)
        let props = { key: `${key}:line:${index - top}`, width: width + 1, height: 1 }
        rich(shown, if index == at => { ...props, caret: min(column_at, width) } else => props)
    })
}

// The cells from `from` to `to` on the selection's colour.
fn with_selection(spans: [Span], cells: (Int, Int)) -> [Span] = {
    let (from, to) = cells
    let (before, rest) = cut_cells(spans, from)
    let (inside, after) = cut_cells(rest, to - from)
    let lit = if len(inside) == 0 => [(" ", "fg")] else => inside
    before + map(lit, ((words, style)) => (words, if typeof(style) == "String" => { fg: style, bg: "selection" } else => { ...style, bg: "selection" })) + after
}

// ── the Notebook ────────────────────────────────────────────────────

/// The note beside the list, or in a narrow window in its place: the one
/// written, else the one selected.
share fn draw_note_pane(model: Model) -> Map = {
    let (width, height) = (note_pane_width(model.size[0]), body_rows(model))
    let editor = model.notebook.editor
    let note = if editor == () => selected_note_of(model) else => note_of_editor(model, editor)
    let options = { on_click: "note.click", label: "Note" }
    let is_written = editor != ()
    if note == () => return framed("note", [("Note", TITLE_STYLE)], [], (width, height), false, column(map(enumerate(EMPTY_LINES), ((index, words)) => rich([(words, "muted")], { key: "note:empty:" + to_string(index), wrap: true })), { width: "fill" }))
    let (text_width, rows) = note_text_size(model)
    let margin = max(0, (framed_row_width(width) - text_width) / 2)
    let lines = if is_written => editor.lines else => note_lines(note.body, text_width)
    let top = if is_written => min(editor.top, max(0, len(lines) - 1)) else => 0
    let title = if is_written => input("note:title", editor.title, { on_edit: "note.title", label: "Title", placeholder: "Title", context: "note:title" })
        else => rich([(title_of(note), TITLE_STYLE)], { key: "note:name", truncate: "end" })
    let body = text_box("note:body", text_nodes("note", lines, top, (text_width, rows), editor), rows, is_written)
    let page = column([box({ key: "note:head", dir: "row", height: 1 }, [title]), about_line(model, note, editor, text_width), text("note:gap", ""), body], { key: "note:page", width: text_width + 1 })
    let placed = row([box({ key: "note:margin", width: margin }, []), page], { key: "note:place", width: "fill" })
    framed("note", if is_written => focused_title("Note") else => [("Note", TITLE_STYLE)], note_facts(model, note) + place_in(top, rows, len(lines)), (width, height), is_written,
        box({ key: "note:keys", context: "note", dir: "column", width: "fill" }, [placed]))
}

let EMPTY_LINES = ["No notes yet.", "a starts one here, and ctrl+n starts one from any view.", "D opens a note for the day.", "n on a story, a symbol or a topic writes one about it."]

// The text: a place to type while it is written, else one to click.
fn text_box(key: String, nodes: [Map], rows: Int, is_written: Bool) -> Map = {
    let props = { key: key, dir: "column", height: rows, width: "fill", on_click: "note.click" }
    box(if !is_written => props else => { ...props, focusable: true, label: "Text", context: "note:body", on_text: "note.type", on_drag: "note.drag", on_wheel: "note.wheel" }, nodes)
}

fn note_facts(model: Model, note: Note) -> [Span] = {
    let count = word_count(note)
    let edited = if note.edited_at == 0 || is_blank(note) => "" else => " · edited " + (if model.now - note.edited_at < 60 => "now" else => age_words(note.edited_at, model.now) + " ago")
    let unsaved = if model.notebook.problem == "" => [] else => [("not saved · ", "warn")]
    unsaved + [(`${count} ${if count == 1 => "word" else => "words"}${edited}`, "muted")]
}

// How far down a note that runs past its frame is.
fn place_in(top: Int, rows: Int, count: Int) -> [Span] = if count <= rows => [] else => [(` · ${100 * min(top, count - rows) / (count - rows)}%`, "muted")]

// Under the title: what the note is about, or what it could be linked to.
fn about_line(model: Model, note: Note, editor: NoteEditor | (), width: Int) -> Map = {
    let about = link_words(model, note)
    let target = if editor == () => () else => editor.target
    let can_open = model.notebook.quick == ()
    if about != "" => rich(spans_with_right([("On ", "muted"), (about, "accent")], if editor == () || !can_open => [] else => [("ctrl+o opens it", "muted")], width), if can_open => { key: "note:about", on_click: "note.follow", width: width } else => { key: "note:about", width: width })
    else if target != () => rich(truncate_spans([("ctrl+l links it to ", "muted"), (target.name, "muted")], width), { key: "note:about", on_click: "note.link", width: width })
    else => text("note:about", "")
}

// ── the quick note ──────────────────────────────────────────────────

/// The quick note over whatever is on screen, or nothing.
share fn draw_quick_note(model: Model) -> [Map] = {
    let quick = model.notebook.quick
    if quick == () => return []
    let (width, rows) = quick_text_size(model.size)
    let note = note_of_editor(model, quick)
    let title = input("quick:title", quick.title, { on_edit: "note.title", label: "Title", placeholder: "Title", context: "note:title" })
    let body = text_box("quick:body", text_nodes("quick", quick.lines, quick.top, (width, rows), quick), rows, true)
    let facts = rich(spans_with_right([], note_facts(model, note), width), { key: "quick:facts", width: width })
    let page = column([box({ key: "quick:head", dir: "row", height: 1 }, [title]), about_line(model, note, quick, width), text("quick:gap", ""), body, facts], { key: "quick:page" })
    [dialog("Quick note", box({ key: "quick:keys", context: "note", dir: "column" }, [page]), [], { key: "quick", width: quick_width(model.size), modal: true })]
}

// ── on the dashboard ────────────────────────────────────────────────

/// The selected note under the dashboard's list, in `rows` rows: its
/// title in the line above it, then as much of it as fits.
share fn note_peek(model: Model, width: Int, rows: Int) -> [[Span]] = {
    let note = selected_note_of(model)
    if note == () || rows < 3 => return []
    let lines = note_lines(note.body, min(width, READING_MEASURE))
    let shown = map(0..min(len(lines), rows - 1), (index) => map(line_spans({ ...lines[index], text: str.trim_end(lines[index].text) }, opening_of(lines, index), index == 0 || !lines[index - 1].goes_on), (span) => (span[0], if span[1] == "fg" => "quiet" else => span[1])))
    let name = truncate_spans([(title_of(note), "muted")], width - 4)
    [[("─ ", "border")] + name + [(" " + str.repeat("─", max(0, width - 3 - spans_width(name))), "border")]] + shown
}
