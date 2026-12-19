//! note_lines: a note's text as the lines the screen shows, broken at
//! spaces to the width there is, and where the cursor is among them.
//! Heddle's textarea scrolls a long line sideways; a note is prose, so
//! ohmen lays it out itself and applies Heddle's edits to the text.

use heddle { text_width, textarea_edit }
use tui.frame { Span }

/// A line on the screen: its words, where in the text it starts and how
/// much of the text it holds (in letters as the cursor counts them), and
/// whether the text goes on in the next one without a line's end.
share type NoteLine = { text: String, start: Int, length: Int, goes_on: Bool }

/// What is typed and where the cursor is, as Heddle keeps an input.
share type Typed = { value: String, cursor: Int, anchor: Int | () }

fn is_plain(text: String) -> Bool = str.byte_len(text) == str.length(text)

/// How many places the cursor has in `text`.
share fn letters_in(text: String) -> Int = if is_plain(text) => str.length(text) else => len(str.graphemes(text))

fn letters_between(text: String, from: Int, to: Int) -> String =
    if is_plain(text) => str.substring(text, from, to) else => str.join(take(skip(str.graphemes(text), from), to - from), "")

/// `text` in lines at most `width` cells wide.
share fn note_lines(text: String, width: Int) -> [NoteLine] = {
    let room = max(4, width)
    let mut lines = []
    let mut start = 0
    for line in str.split(text, "\n") {
        let length = letters_in(line)
        if text_width(line) <= room => { lines = lines + [{ text: line, start: start, length: length, goes_on: false }] }
        else => { lines = lines + broken(line, start, room) }
        start = start + length + 1
    }
    lines
}

// A line too long for the width: its words put on one line after
// another, a word wider than a whole line cut where it must be. The
// spaces at a break stay with the line before it.
fn broken(line: String, from: Int, room: Int) -> [NoteLine] = {
    let mut lines = []
    let mut current = ""
    let mut cells = 0
    let mut start = from
    for word in pieces_of(line, room) {
        let word_cells = text_width(word)
        if current != "" && cells + word_cells - (if str.ends_with(word, " ") => 1 else => 0) > room => {
            let length = letters_in(current)
            lines = lines + [{ text: current, start: start, length: length, goes_on: true }]
            start = start + length
            current = word
            cells = word_cells
        } else => {
            current = current + word
            cells = cells + word_cells
        }
    }
    lines + [{ text: current, start: start, length: letters_in(current), goes_on: false }]
}

// The words of a line, each with the space after it, none wider than
// `room`.
fn pieces_of(line: String, room: Int) -> [String] = {
    let words = str.split(line, " ")
    let last_index = len(words) - 1
    flatten(map(enumerate(words), ((index, word)) => {
        let spaced = if index == last_index => word else => word + " "
        if text_width(word) <= room => (if spaced == "" => [] else => [spaced]) else => cut_word(spaced, room)
    }))
}

fn cut_word(word: String, room: Int) -> [String] = {
    let mut pieces = []
    let mut piece = ""
    for letter in str.graphemes(word) {
        if piece != "" && letter != " " && text_width(piece + letter) > room => {
            pieces = pieces + [piece]
            piece = letter
        } else => { piece = piece + letter }
    }
    pieces + [piece]
}

/// The line the cursor is on, and the cell of it.
share fn place_of_cursor(lines: [NoteLine], cursor: Int) -> (Int, Int) = {
    let index = line_holding(lines, cursor)
    let line = lines[index]
    (index, text_width(letters_between(line.text, 0, cursor - line.start)))
}

fn line_holding(lines: [NoteLine], cursor: Int) -> Int = {
    let mut low = 0
    let mut high = len(lines) - 1
    while low < high {
        let middle = (low + high + 1) / 2
        if lines[middle].start <= cursor => { low = middle } else => { high = middle - 1 }
    }
    low
}

/// The cursor's place at cell `column` of line `index`: in a line that
/// goes on, before the space it ends with.
share fn cursor_at(lines: [NoteLine], index: Int, column: Int) -> Int = {
    let line = lines[clamp(index, 0, len(lines) - 1)]
    let most = last_place(line) - line.start
    if is_plain(line.text) => return line.start + clamp(column, 0, most)
    let mut cells = 0
    let mut place = 0
    for letter in take(str.graphemes(line.text), most) {
        let after = cells + text_width(letter)
        if after > column => break
        cells = after
        place = place + 1
    }
    line.start + place
}

// The last place of the cursor on a line.
fn last_place(line: NoteLine) -> Int = line.start + line.length - (if line.goes_on => 1 else => 0)

// The moves that follow the lines of the screen, with and without
// holding the selection.
let SELECTING = ["select_up", "select_down", "select_home", "select_end", "select_word_left", "select_word_right"]

/// `typed` after the edit `op`, with `text` for what is typed or pasted,
/// and the cell ↑ and ↓ keep to (`goal`, `()` after any other edit).
share fn note_edited(typed: Typed, lines: [NoteLine], goal: Int | (), op: String, text: String = "") -> (Typed, Int | ()) = {
    let (index, column) = place_of_cursor(lines, typed.cursor)
    let wanted = goal ?? column
    let kept = if contains(SELECTING, op) => typed.anchor ?? typed.cursor else => ()
    let at = (cursor) => { ...typed, cursor: cursor, anchor: kept }
    match str.replace(op, "select_", "") {
        "up" => (at(if index == 0 => 0 else => cursor_at(lines, index - 1, wanted)), wanted),
        "down" => (at(if index == len(lines) - 1 => last_place(lines[index]) else => cursor_at(lines, index + 1, wanted)), wanted),
        "home" => (at(lines[index].start), ()),
        "end" => (at(last_place(lines[index])), ()),
        "word_left" => ({ ...textarea_edit(typed, "word_left"), anchor: kept }, ()),
        "word_right" => ({ ...textarea_edit(typed, "word_right"), anchor: kept }, ()),
        "top" => (at(0), ()),
        "bottom" => (at(last_place(last(lines))), ()),
        "newline" => (with_new_line(typed), ()),
        "insert" => (textarea_edit(typed, { op: "insert", text: text }), ()),
        _ => (textarea_edit(typed, op), ()),
    }
}

/// `typed` with the cursor moved `count` lines, for a page at a time.
share fn moved_by_lines(typed: Typed, lines: [NoteLine], goal: Int | (), count: Int) -> (Typed, Int) = {
    let (index, column) = place_of_cursor(lines, typed.cursor)
    let wanted = goal ?? column
    ({ ...typed, cursor: cursor_at(lines, clamp(index + count, 0, len(lines) - 1), wanted), anchor: () }, wanted)
}

// What starts an item of a list: its indent, then a dash with a box to
// tick or without, or a number.
let ITEM_START = "^(\\s*)([-*+] \\[[ xX]\\] |[-*+] |(\\d+)([.)]) )(.*)$"

// Enter: in a list the next line starts an item too, and on an item with
// nothing in it the list ends.
fn with_new_line(typed: Typed) -> Typed = {
    let before = letters_between(typed.value, 0, typed.cursor)
    let line = last(str.split(before, "\n"))
    let found = if typed.anchor != () => () else => unwrap_or(re.captures(ITEM_START, line), ())
    if found == () => return textarea_edit(typed, "newline")
    if str.trim(found[5]) == "" => return textarea_edit({ ...typed, anchor: typed.cursor - letters_in(line) }, "backspace")
    let mark = if found[3] != () && found[3] != "" => to_string(unwrap(str.parse_int(found[3])) + 1) + found[4] + " "
        else => unwrap(re.replace("\\[[xX]\\]", found[2], "[ ]"))
    textarea_edit(typed, { op: "insert", text: "\n" + found[1] + mark })
}

/// The cells of a line the selection covers, `(from, to)`, or `()`.
share fn selected_cells(line: NoteLine, typed: Typed) -> (Int, Int) | () = {
    if typed.anchor == () || typed.anchor == typed.cursor => return ()
    let (from, to) = (min(typed.anchor, typed.cursor), max(typed.anchor, typed.cursor))
    if to <= line.start || from > line.start + line.length => return ()
    let cell = (place) => text_width(letters_between(line.text, 0, clamp(place - line.start, 0, line.length)))
    let (start, end) = (cell(from), cell(to))
    // a line's end that is selected shows as a cell
    if to > line.start + line.length && !line.goes_on => (start, end + 1) else if end > start => (start, end) else => ()
}

/// The text selected, or `""`.
share fn text_selected(typed: Typed) -> String =
    if typed.anchor == () => "" else => letters_between(typed.value, min(typed.anchor, typed.cursor), max(typed.anchor, typed.cursor))

/// Spans cut at `cells`: what is before it, and the rest.
share fn cut_cells(spans: [Span], cells: Int) -> ([Span], [Span]) = {
    let mut before = []
    let mut after = []
    let mut used = 0
    for (words, style) in spans {
        let width = text_width(words)
        if used + width <= cells => { before = before + [(words, style)] }
        else if used >= cells => { after = after + [(words, style)] }
        else => {
            let mut kept = ""
            for letter in str.graphemes(words) {
                if len(after) == 0 && text_width(kept + letter) <= cells - used => { kept = kept + letter }
                else => { after = if len(after) == 0 => [(letter, style)] else => [(after[0][0] + letter, style)] }
            }
            before = before + [(kept, style)]
        }
        used = used + width
    }
    (before, after)
}
