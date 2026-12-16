//! market_actions: what the keys and the mouse do in Markets and on a
//! symbol's page. Enter (or a click on a selected symbol) opens the page;
//! ← and → step the range and 1–8 (or a click on a tab) pick one; ↑ and
//! ↓ step to the symbol before or after without leaving the page; , and
//! . (or a click, or the wheel) move the chart's cursor; Esc goes back
//! to the list. A range longer than a day is fetched once per symbol and
//! kept. s sorts the list.

use heddle { task, focus }
use core.store { save_meta }
use core.providers.quotes { QUOTE_RANGES }
use fetch.markets { fetch_quotes }
use tui.model { Boot, Model, Message, MARKET_SORTS, with_rows, selected_row, with_selection_moved, chart_key, chart_quote, panel_key }
use tui.common { with_notice, store_effect, fetched_value, next_in }
use tui.market_page { page_layout, page_chart_geometry, range_at_column }
use tui.chart_panel { point_at_cell }

let SORT_WORDS = #{ "custom": "as added", "change": "by the day's move", "name": "by name" }

/// Enter on a symbol: its page, its chart for the chosen range fetched
/// when it is not kept yet.
share fn open_market_page(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = selected_row(model, "markets")
    if row == () => return (model, [])
    let opened = { ...model, mode: "detail", detail_symbol: row.id, chart_cursor: () }
    (opened, [focus("detail")] + chart_fetches(boot, opened, row.id, model.quote_range))
}

/// Esc on a symbol's page: the list, the symbol still selected.
share fn leave_market_page(model: Model) -> (Model, [Map]) =
    ({ ...model, mode: "dashboard", chart_cursor: () }, [focus(panel_key("markets"))])

/// ← and →: the range before or after the chosen one.
share fn step_range(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = {
    let at = col.index_of(QUOTE_RANGES, model.quote_range) ?? 0
    choose_range(boot, model, clamp(at + step, 0, len(QUOTE_RANGES) - 1))
}

/// 1–8 or a click on a tab: that range. A click carries where it landed
/// in `at`; a key, the range's place in `arg`.
share fn set_range(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let index = if message.at != () => range_at_column(message.at[0]) else => message.arg
    if index == () => (model, []) else => choose_range(boot, model, index)
}

fn choose_range(boot: Boot, model: Model, index: Int) -> (Model, [Map]) = {
    let range = QUOTE_RANGES[index] ?? model.quote_range
    if range == model.quote_range => return (model, [])
    let changed = { ...model, quote_range: range, chart_cursor: () }
    let symbol = shown_symbol(model)
    (changed, if symbol == () => [] else => chart_fetches(boot, changed, symbol, range))
}

/// ↑ and ↓ on a symbol's page: the symbol before or after it in the list,
/// the page staying open.
share fn step_symbol(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = {
    let moved = with_selection_moved(model, "markets", step)
    let row = selected_row(moved, "markets")
    if row == () || row.id == model.detail_symbol => return (moved, [])
    let changed = { ...moved, detail_symbol: row.id, chart_cursor: () }
    (changed, chart_fetches(boot, changed, row.id, model.quote_range))
}

/// , and . step the cursor a point; a click puts it under the pointer;
/// the wheel moves it three points a notch. The first step lands on the
/// latest point.
share fn move_cursor(model: Model, message: Message) -> (Model, [Map]) = {
    let quote = chart_quote(model, model.detail_symbol, model.quote_range)
    if quote == () || len(quote.points) < 2 => return (model, [])
    let count = len(quote.points)
    let geometry = page_chart_geometry(model, quote)
    let clicked_cell = if message.at == () => () else => message.at[0] - geometry.label_width - 2
    let cursor = if clicked_cell != () => (if clicked_cell < 0 => model.chart_cursor else => point_at_cell(clicked_cell, count, geometry))
        else if model.chart_cursor == () => count - 1
        else => clamp(model.chart_cursor + message.arg, 0, count - 1)
    ({ ...model, chart_cursor: cursor }, [])
}

/// s in Markets: the next order (as added, by the day's move, by name),
/// kept for next time.
share fn cycle_sort(boot: Boot, model: Model) -> (Model, [Map]) = {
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
            let charts = fold(answer.quotes, model.charts, (kept, quote) => map_set(kept, chart_key(quote.symbol, quote.range), quote))
            let errors = fold(answer.failures, model.chart_errors, (all, failure) => map_set(all, chart_key(failure[0], answer.range), failure[1]))
            ({ ...settled, charts: charts, chart_errors: errors }, [])
        },
    }
}

/// The fetch a chart of `symbol` over `range` needs: none for a day (the
/// day's quote has it) or a range already kept or on its way.
share fn chart_fetches(boot: Boot, model: Model, symbol: String, range: String) -> [Map] = {
    let key = chart_key(symbol, range)
    if range == "1d" || model.charts[key] != () || contains(model.chart_loading, key) => return []
    [task("detail.fetched", () => fetch_quotes((), boot.get, [symbol], model.now, range), { key: "chart:" + key })]
}

/// `model` with the chart fetches `effects` holds marked as loading.
share fn with_charts_loading(model: Model, effects: [Map]) -> Model = {
    let keys = filter(map(effects, (effect) => show(effect.key ?? "")), (key) => str.starts_with(key, "chart:"))
    if len(keys) == 0 => model else => { ...model, chart_loading: col.unique(model.chart_loading + map(keys, (key) => str.substring(key, 6, str.length(key)))), chart_errors: fold(keys, model.chart_errors, (all, key) => map_remove(all, str.substring(key, 6, str.length(key)))) }
}

// The symbol whose chart is on screen: the page's, or the Markets
// layout's chart panel's.
fn shown_symbol(model: Model) -> String | () =
    if model.mode == "detail" => model.detail_symbol else => (selected_row(model, "markets") ?? {}).id
