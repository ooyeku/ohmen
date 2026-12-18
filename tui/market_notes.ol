//! market_notes: what you wrote about a symbol, each note on a day with
//! the price it had then. n writes one for the day under the chart's
//! cursor, or for today; the chart marks them with an N. On the Notes
//! tab , and . select one, Enter changes it and x deletes it, which u
//! takes back.

use heddle { pad_left, pad_right }
use core.chart { moment_words }
use core.factors { change_between }
use core.providers.quotes { Quote, price_words }
use core.store { save_meta }
use tui.chart_drawing { direction_style }
use tui.common { with_notice, with_undo, store_effect }
use tui.frame { Span }
use tui.market_explain { signed_tenths }
use tui.model { Boot, Model, chart_quote }

/// A note: the moment it is about, the price then, and the words.
share type Note = { time: Int, price: Float, words: String }

/// The command line's purposes for a note: a new one, with its moment
/// and price after the colon, and a change of the one selected.
share let NEW_NOTE = "note:"
share let CHANGED_NOTE = "note-change"

/// A symbol's notes, newest first.
share fn notes_of(model: Model, symbol: String) -> [Note] = model.market.notes[symbol] ?? []

/// The Notes tab's lines.
share fn notes_lines(model: Model, symbol: String, quote: Quote) -> [[Span]] = {
    let notes = notes_of(model, symbol)
    if len(notes) == 0 => return [[("No notes on " + symbol + ". n writes one for today, or for the day under the chart's cursor.", "muted")]]
    [[(pad_right("", 2) + pad_right("Day", 14) + pad_left("price", 10) + pad_left("since", 10), "muted")]] + map(enumerate(notes), ((index, note)) => {
        let is_at = index == selected_place(model, notes)
        let since = change_between(note.price, quote.price) * 100.0
        [(if is_at => "› " else => "  ", { fg: "focus", bold: true }), (pad_right(moment_words(note.time, "1y", model.offsets.local ?? 0), 14), "muted"), (pad_left(price_words(note.price), 10), "fg"), (pad_left(signed_tenths(since), 10), direction_style(since)), ("   " + note.words, if is_at => "focus" else => "fg")]
    })
}

fn selected_place(model: Model, notes: [Note]) -> Int = clamp(model.market.note_at, 0, max(0, len(notes) - 1))

/// The purpose of the command line for a new note: about the point under
/// the chart's cursor, else now.
share fn new_note_purpose(model: Model) -> String = {
    let drawing = model.market.drawing
    let is_on_point = model.market.view.tab == "chart" && drawing != () && model.chart_cursor != ()
    let price = (chart_quote(model, model.detail_symbol, "1d") ?? { price: 0.0 }).price
    let (time, then) = if is_on_point => (drawing.quote.times[model.chart_cursor], drawing.quote.points[model.chart_cursor]) else => (model.now, price)
    `${NEW_NOTE}${time}:${then}`
}

/// Is the command line open for a note?
share fn is_note_purpose(purpose: String | ()) -> Bool = purpose != () && (purpose == CHANGED_NOTE || str.starts_with(purpose, NEW_NOTE))

/// What the command line asks for a note.
share fn note_prompt(model: Model) -> String =
    if model.command_purpose == CHANGED_NOTE => "Change note " else => "Note for " + moment_words(unwrap_or(str.parse_int(str.split(model.command_purpose, ":")[1]), model.now), "1y", model.offsets.local ?? 0) + " "

/// The note selected on the tab, or `()`.
share fn selected_note(model: Model) -> Note | () = {
    let notes = notes_of(model, model.detail_symbol)
    if len(notes) == 0 => () else => notes[selected_place(model, notes)]
}

/// Enter on the command line: the note kept, with nothing typed none.
share fn keep_note(boot: Boot, model: Model, purpose: String, typed: String) -> (Model, [Map]) = {
    if typed == "" => return (model, [])
    let notes = notes_of(model, model.detail_symbol)
    if purpose == CHANGED_NOTE => {
        let at = selected_place(model, notes)
        return with_notes(boot, model, map(enumerate(notes), ((index, note)) => if index == at => { ...note, words: typed } else => note), "Note changed")
    }
    let parts = str.split(purpose, ":")
    let note = { time: unwrap_or(str.parse_int(parts[1]), model.now), price: unwrap_or(str.parse_float(parts[2]), 0.0), words: typed }
    with_notes(boot, model, col.sort_by([note] + notes, (each) => 0 - each.time), "Note kept, on tab 6")
}

/// x: the selected note deleted.
share fn delete_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let notes = notes_of(model, model.detail_symbol)
    if len(notes) == 0 => return (model, [])
    let at = selected_place(model, notes)
    with_notes(boot, model, take(notes, at) + skip(notes, at + 1), "Note deleted. u brings it back")
}

/// , and .: the note before or after.
share fn move_in_notes(model: Model, step: Int) -> (Model, [Map]) = {
    let notes = notes_of(model, model.detail_symbol)
    ({ ...model, market: { ...model.market, note_at: clamp(selected_place(model, notes) + step, 0, max(0, len(notes) - 1)) } }, [])
}

fn with_notes(boot: Boot, model: Model, notes: [Note], words: String) -> (Model, [Map]) = {
    let remembered = with_undo(model, { kind: "notes", before: model.market.notes })
    with_all_notes(boot, remembered, map_set(model.market.notes, model.detail_symbol, notes), words)
}

/// Every symbol's notes replaced and saved.
share fn with_all_notes(boot: Boot, model: Model, notes: Map<String, [Note]>, words: String) -> (Model, [Map]) = {
    let (noticed, effects) = with_notice({ ...model, market: { ...model.market, notes: notes } }, words)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "market_notes", notes)))
}
