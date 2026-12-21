//! market_actions: what the keys and the mouse do in Markets and on a
//! symbol's page. Enter (or a click on a selected symbol) opens the page
//! as the symbol was left; ← and → (or a click on a tab) step the range;
//! ↑ and ↓ step to the symbol before or after without leaving the page; ,
//! and . (or a click, or the wheel) move the chart's cursor and m measures
//! from it; k goes through the price's styles, l makes the scale
//! logarithmic, e hides the events; Esc goes back to the list. What the
//! page needs is fetched by tui/market_needs.ol. s sorts the list.

use heddle { task, focus }
use core.store { save_meta }
use core.market_data { data_key }
use core.providers.quotes { QUOTE_RANGES, with_quote_defaults, price_words }
use sources.market_source { fetch_chart }
use tui.model { Boot, Model, Message, MARKET_SORTS, with_rows, selected_row, selected_symbol, with_selection_moved, chart_key, chart_quote, panel_key }
use tui.common { with_notice, store_effect, fetched_value, next_in }
use tui.market_needs { with_symbol_shown, with_view }
use tui.market_lists { cycle_table_sort }
use tui.market_table { is_table_shown }
use tui.market_page { range_at_column }
use tui.market_peers { PEER_SORTS }
use tui.market_state { CHART_STYLES }
use tui.market_studies { STUDIES }
use tui.chart_drawing { AXIS_COLUMNS, point_at_cell }

let SORT_WORDS = #{ "custom": "as added", "change": "by the day's move", "name": "by name" }

/// Enter on a symbol: its page, as it was left.
share fn open_market_page(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = selected_row(model, "markets")
    if row == () || row.kind != "quote" => return (model, [])
    (with_symbol_shown(model, row.id), [focus("detail")])
}

/// Esc on a symbol's page: the list, the symbol still selected.
share fn leave_market_page(model: Model) -> (Model, [Map]) =
    ({ ...model, mode: "dashboard", chart_cursor: () }, [focus(panel_key("markets"))])

/// ← and →: the range before or after the chosen one.
share fn step_range(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = {
    let at = col.index_of(QUOTE_RANGES, model.quote_range) ?? 0
    choose_range(boot, model, clamp(at + step, 0, len(QUOTE_RANGES) - 1))
}

/// A click on a tab: that range. A click carries where it landed in
/// `at`; a key or a command, the range's place in `arg`.
share fn set_range(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let index = if message.at != () => range_at_column(message.at[0]) else => message.arg
    if index == () => (model, []) else => choose_range(boot, model, index)
}

fn choose_range(boot: Boot, model: Model, index: Int) -> (Model, [Map]) = {
    let range = QUOTE_RANGES[index] ?? model.quote_range
    if range == model.quote_range => return (model, [])
    let changed = { ...model, quote_range: range, chart_cursor: (), market: { ...model.market, anchor: () } }
    let symbol = shown_symbol(model)
    if symbol == () => return (changed, [])
    if model.mode != "detail" => return (changed, chart_fetches(boot, changed, symbol, range))
    // A range that failed is asked for again when it is chosen again.
    let failed = model.chart_errors[chart_key(symbol, range)] != ()
    let asked = if failed => map_remove(model.market.asked, data_key("chart:" + range, symbol)) else => model.market.asked
    with_view(boot, { ...changed, market: { ...changed.market, asked: asked } }, {})
}

/// ↑ and ↓ on a symbol's page: the symbol before or after it in the list,
/// the page staying open.
share fn step_symbol(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = {
    let moved = with_selection_moved(model, "markets", step)
    let row = selected_row(moved, "markets")
    if row == () || row.kind != "quote" || row.id == model.detail_symbol => return (moved, [])
    (with_symbol_shown(moved, row.id, true), [])
}

/// , and . step the cursor a point; a click puts it under the pointer;
/// the wheel moves it three points a notch. The first step lands on the
/// latest point.
share fn move_cursor(model: Model, message: Message) -> (Model, [Map]) = {
    let drawing = model.market.drawing
    if drawing == () => return (model, [])
    let count = len(drawing.quote.points)
    let clicked_cell = if message.at == () => () else => message.at[0] - drawing.geometry.label_width - AXIS_COLUMNS
    let cursor = if clicked_cell != () => (if clicked_cell < 0 => model.chart_cursor else => point_at_cell(clicked_cell, drawing.geometry))
        else if model.chart_cursor == () => count - 1
        else => clamp(model.chart_cursor + message.arg, 0, count - 1)
    ({ ...model, chart_cursor: cursor }, [])
}

/// m: measure from the point under the cursor (the latest with no
/// cursor) to where the cursor goes next; m again ends it.
share fn toggle_measure(model: Model) -> (Model, [Map]) = {
    let drawing = model.market.drawing
    if drawing == () => return (model, [])
    let start = model.chart_cursor ?? len(drawing.quote.points) - 1
    let anchor = if model.market.anchor == () => start else => ()
    ({ ...model, chart_cursor: start, market: { ...model.market, anchor: anchor } }, [])
}

/// k: the price's next style: a line, candles, bars.
share fn cycle_style(boot: Boot, model: Model) -> (Model, [Map]) =
    with_view(boot, model, { style: next_in(CHART_STYLES, model.market.view.style) })

/// i: the next study, or none after the last.
share fn cycle_study(boot: Boot, model: Model) -> (Model, [Map]) =
    with_view(boot, model, { study: next_in(STUDIES, model.market.view.study) })

/// w: why the price moved, for what the cursor or a measure is on.
share fn open_explanation(model: Model) -> (Model, [Map]) =
    if model.mode != "detail" || model.market.drawing == () => (model, []) else => ({ ...model, market: { ...model.market, is_explaining: true } }, [focus("explain:action:0")])

/// Esc on that answer: back to the chart.
share fn close_explanation(model: Model) -> (Model, [Map]) = ({ ...model, market: { ...model.market, is_explaining: false } }, [focus("detail")])

/// q on Financials: the reports by year, or by quarter.
share fn toggle_yearly(boot: Boot, model: Model) -> (Model, [Map]) = with_view(boot, model, { is_yearly: !model.market.view.is_yearly })

/// s on Peers: sorted by the next column.
share fn cycle_peer_sort(boot: Boot, model: Model) -> (Model, [Map]) = with_view(boot, model, { peer_sort: next_in(PEER_SORTS, model.market.view.peer_sort) })

/// a: the command line with an alert started: at the price under the
/// cursor, or with the price left to type.
share fn alert_started(model: Model) -> String = {
    let quote = chart_quote(model, model.detail_symbol, "1d")
    let drawing = model.market.drawing
    if quote == () || drawing == () || model.chart_cursor == () || model.market.view.tab != "chart" => return `watch ${model.detail_symbol} above `
    let level = drawing.quote.points[model.chart_cursor]
    `watch ${quote.symbol} ${if level >= quote.price => "above" else => "below"} ${price_words(level)}`
}

/// l: a logarithmic scale, where equal heights are equal percentages, or
/// the plain one.
share fn toggle_log(boot: Boot, model: Model) -> (Model, [Map]) = with_view(boot, model, { is_log: !model.market.view.is_log })

/// e: the events on the chart's axis, or none.
share fn toggle_events(boot: Boot, model: Model) -> (Model, [Map]) = with_view(boot, model, { shows_events: !model.market.view.shows_events })

/// s in Markets: the next order (as added, by the day's move, by name),
/// kept for next time.
share fn cycle_sort(boot: Boot, model: Model) -> (Model, [Map]) = {
    if is_table_shown(model) => return cycle_table_sort(boot, model)
    if model.market_tab != "list" => return (model, [])
    let sort = next_in(MARKET_SORTS, model.market_sort ?? "custom", 1)
    let (noticed, effects) = with_notice(with_rows({ ...model, market_sort: sort }), "Sorted " + SORT_WORDS[sort])
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "market_sort", sort)))
}

/// A range's chart arrived (or failed): kept under its symbol and range.
share fn on_chart_fetched(model: Model, message: Message) -> (Model, [Map]) = {
    let wanted = show(message.key ?? "")
    let loading = filter(model.chart_loading, (key) => "chart:" + key != wanted)
    let settled = { ...model, chart_loading: loading }
    match fetched_value(message, ["quotes", "failures"]) {
        Err(why) => ({ ...settled, chart_errors: map_set(model.chart_errors, str.substring(wanted, 6, str.length(wanted)), why) }, []),
        Ok(answer) => {
            let charts = fold(answer.quotes, model.charts, (kept, quote) => map_set(kept, chart_key(quote.symbol, quote.range), with_quote_defaults(quote)))
            let cleared = fold(answer.quotes, model.chart_errors, (all, quote) => map_remove(all, chart_key(quote.symbol, quote.range)))
            let errors = fold(answer.failures, cleared, (all, failure) => map_set(all, chart_key(failure[0], answer.range), failure[1]))
            ({ ...settled, charts: charts, chart_errors: errors }, [])
        },
    }
}

/// The fetch the Markets layout's chart of `symbol` over `range` needs: none for a day (the
/// day's quote has it) or a range already kept or on its way.
share fn chart_fetches(boot: Boot, model: Model, symbol: String, range: String) -> [Map] = {
    let key = chart_key(symbol, range)
    if range == "1d" || model.charts[key] != () || contains(model.chart_loading, key) => return []
    [task("detail.fetched", () => fetch_chart(boot.store, boot.get, symbol, range, model.now), { key: "chart:" + key })]
}

/// `model` with the chart fetches `effects` holds marked as loading.
share fn with_charts_loading(model: Model, effects: [Map]) -> Model = {
    let keys = filter(map(effects, (effect) => show(effect.key ?? "")), (key) => str.starts_with(key, "chart:"))
    if len(keys) == 0 => model else => { ...model, chart_loading: col.unique(model.chart_loading + map(keys, (key) => str.substring(key, 6, str.length(key)))), chart_errors: fold(keys, model.chart_errors, (all, key) => map_remove(all, str.substring(key, 6, str.length(key)))) }
}

// The symbol whose chart is on screen: the page's, or the Markets
// layout's chart panel's.
fn shown_symbol(model: Model) -> String | () =
    if model.mode == "detail" => model.detail_symbol else => selected_symbol(model)
