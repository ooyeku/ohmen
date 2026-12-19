//! prefix: what may follow a key that starts a sequence, such as `g`. The
//! first key waits for the second; after a moment a panel over the foot
//! of the screen lists every key that can follow and what it does here,
//! read from the key table. Typed quickly, the second key acts at once and the
//! panel is never seen. Esc, or a key that follows nothing, ends the
//! wait and does nothing else.
//!
//! Heddle waits on a sequence by itself and tells no one, so the first
//! key is bound (tui/keys.ol) to `prefix.start` and the second comes as
//! text to the keys line, which has the focus while ohmen waits.

use heddle { after, box, column, focus, rich }
use tui.frame { Span, framed, framed_row_width, truncate_spans, spans_width }
use tui.hints { Follower, followers_of }
use tui.model { Model, Message, home_key }

/// How long the second key may take before the panel shows.
share let PREFIX_PAUSE_MS = 350

let CLOCK_CATCH_UP_MS = 1

/// The view key that has the focus while the second key is awaited.
share let PREFIX_FOCUS = "prefix"

// The narrowest a key and its words are laid out in, and the most side
// by side.
let LEAST_CELL = 34
let MOST_CELLS = 4
let KEY_STYLE = { fg: "accent", bold: true }

/// The first key: the second is awaited, the panel due after a pause.
/// `count` tells this wait from one before it.
share fn start_prefix(model: Model, chord: String) -> (Model, [Map]) = {
    let count = model.prefix_count + 1
    ({ ...model, prefix: { chord: chord, is_shown: false }, prefix_count: count }, [focus(PREFIX_FOCUS), after(CLOCK_CATCH_UP_MS, { tag: "prefix.pause", arg: count })])
}

/// The pause begins. Heddle counts a timer from its last turn, which
/// may be seconds before the key, so a first timer brings its clock up to
/// date and the pause is counted from there.
share fn begin_pause(model: Model, count: Int) -> [Map] =
    if model.prefix == () || count != model.prefix_count => [] else => [after(PREFIX_PAUSE_MS, { tag: "prefix.show", arg: count })]

/// The pause is over: the panel shows, if the same key still waits.
share fn show_prefix(model: Model, count: Int) -> Model =
    if model.prefix == () || count != model.prefix_count => model else => { ...model, prefix: { ...model.prefix, is_shown: true } }

/// The wait over, the focus back where it was.
share fn close_prefix(model: Model) -> (Model, [Map]) = ({ ...model, prefix: () }, [focus(home_key(model))])

/// The message the second key sends, or `()` when it follows nothing.
share fn message_after_prefix(model: Model, chord: String) -> Message | () = {
    let follower = if model.prefix == () => () else => first(filter(followers_of(model, model.prefix.chord), (each) => each.chord == chord))
    if follower == () => () else => { ...follower.msg, source: "key" }
}

/// The rows the panel takes at the foot of the body; 0 while it is closed.
share fn prefix_rows(model: Model, width: Int, body_height: Int) -> Int =
    if model.prefix == () || !model.prefix.is_shown => 0
    else => {
        let count = len(followers_of(model, model.prefix.chord))
        min(body_height, rows_down(count, cells_across(count, width, body_height)) + 2)
    }

// As many columns as fit, and one more where the rows would not.
fn cells_across(count: Int, width: Int, body_height: Int) -> Int = {
    let across = clamp(framed_row_width(width) / LEAST_CELL, 1, MOST_CELLS)
    if rows_down(count, across) + 2 > body_height => across + 1 else => across
}

fn rows_down(count: Int, across: Int) -> Int = (count + across - 1) / across

/// `body` with the panel over its last rows, the rest of it left where
/// it was.
share fn with_prefix_panel(model: Model, body: Map, width: Int, body_height: Int) -> Map = {
    let rows = prefix_rows(model, width, body_height)
    if rows == 0 => return body
    let followers = followers_of(model, model.prefix.chord)
    let across = cells_across(len(followers), width, body_height)
    let cell_width = framed_row_width(width) / across
    let down = rows_down(len(followers), across)
    // down the first column, then the next
    let lines = map(0..down, (row_index) => rich(flatten(map(0..across, (column_index) => {
        let place = column_index * down + row_index
        if place >= len(followers) => [] else => cell_of(followers[place], cell_width)
    })), { key: "prefix:line:" + to_string(row_index), truncate: "end" }))
    column([
        box({ key: "prefix:under", dir: "column", width: "fill", height: body_height - rows, overflow: "clip" }, [body]),
        framed("prefix:panel", [(" " + model.prefix.chord + " then ", { fg: "heading", bold: true })], [], (width, rows), false, column(lines, { key: "prefix:lines" })),
    ], { key: "prefix:over", width: "fill", height: body_height })
}

fn cell_of(follower: Follower, width: Int) -> [Span] = {
    let spans = truncate_spans([(follower.chord + "  ", KEY_STYLE), (follower.words, "fg")], width - 2)
    spans + [(str.repeat(" ", width - spans_width(spans)), ())]
}

/// The keys line, taking the second key while it is awaited.
share fn listening_for_key(model: Model, keys_line: Map) -> Map =
    if model.prefix == () => keys_line
    else => box({ key: PREFIX_FOCUS, context: "prefix", focusable: true, on_text: "prefix.key", label: "The next key", dir: "row", width: "fill", height: 1 }, [keys_line])
