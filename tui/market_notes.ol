//! market_notes: the notes about a symbol, each on a day with the price it
//! had then. They are notes of the Notebook, linked to the symbol. n
//! writes one for the day under the chart's cursor, or for today; the
//! chart marks them with an N. On the Notes tab , and . select one, Enter
//! opens it in the Notebook and x deletes it, which u takes back.

use heddle { pad_left, pad_right }
use core.chart { moment_words }
use core.factors { change_between }
use core.providers.quotes { Quote, price_words }
use tui.chart_drawing { direction_style }
use tui.frame { Span }
use tui.market_explain { signed_tenths }
use tui.model { Boot, Model, chart_quote }
use tui.notebook { open_linked_note }

/// A note as a symbol's page shows it: the moment it is about, the price
/// then, its title, its text and which note it is.
share type Note = { time: Int, price: Float, words: String, text: String, id: String }

/// A symbol's notes, newest first.
share fn notes_of(model: Model, symbol: String) -> [Note] = model.market.notes[symbol] ?? []

/// The Notes tab's lines.
share fn notes_lines(model: Model, symbol: String, quote: Quote) -> [[Span]] = {
    let notes = notes_of(model, symbol)
    if len(notes) == 0 => return [[("No notes on " + symbol + ". n writes one for today, or for the day under the chart's cursor.", "muted")]]
    [[(pad_right("", 2) + pad_right("Day", 14) + pad_left("price", 10) + pad_left("since", 10), "muted")]] + map(enumerate(notes), ((index, note)) => {
        let is_at = index == selected_place(model, notes)
        let since = change_between(note.price, quote.price) * 100.0
        let price = if note.price == 0.0 => [(pad_left("", 20), ())] else => [(pad_left(price_words(note.price), 10), "fg"), (pad_left(signed_tenths(since), 10), direction_style(since))]
        [(if is_at => "› " else => "  ", { fg: "focus", bold: true }), (pad_right(moment_words(note.time, "1y", model.offsets.local ?? 0), 14), "muted")] + price + [("   " + note.words, if is_at => "focus" else => "fg")]
    })
}

fn selected_place(model: Model, notes: [Note]) -> Int = clamp(model.market.note_at, 0, max(0, len(notes) - 1))

/// n: a quick note linked to the symbol, about the point under the
/// chart's cursor, else now.
share fn start_symbol_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let drawing = model.market.drawing
    let is_on_point = model.market.view.tab == "chart" && drawing != () && model.chart_cursor != ()
    let price = (chart_quote(model, model.detail_symbol, "1d") ?? { price: 0.0 }).price
    let (time, then) = if is_on_point => (drawing.quote.times[model.chart_cursor], drawing.quote.points[model.chart_cursor]) else => (model.now, price)
    open_linked_note(boot, model, "symbol:" + model.detail_symbol, time, then)
}

/// The note selected on the tab, or `()`.
share fn selected_note(model: Model) -> Note | () = {
    let notes = notes_of(model, model.detail_symbol)
    if len(notes) == 0 => () else => notes[selected_place(model, notes)]
}

/// , and .: the note before or after.
share fn move_in_notes(model: Model, step: Int) -> (Model, [Map]) = {
    let notes = notes_of(model, model.detail_symbol)
    ({ ...model, market: { ...model.market, note_at: clamp(selected_place(model, notes) + step, 0, max(0, len(notes) - 1)) } }, [])
}
