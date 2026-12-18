//! watchlist: the symbols followed, and the favourites starred above
//! them. a (or +) opens a box that suggests symbols from Yahoo's search
//! as you type, f stars a symbol, J and K move a star up and down, d (or
//! -) removes one (u brings it back), p makes a symbol's chart the one
//! the Markets layout opens on. A symbol added shows at once, loading,
//! and its quote is fetched straight away.
//! The watchlist and the favourites are kept in the store and written
//! into config.toml's [markets], so the file says what the panel shows.

use heddle { task, focus, after, input_state, input_edit, input_value }
use core.store { save_meta }
use core.config { config_text_with_list }
use fetch.markets { fetch_symbol_search }
use tui.model { Boot, Model, Message, with_rows, selected_row }
use tui.common { with_undo, with_notice, store_effect, fetched_value }
use tui.fetching { quotes_effect }

let MOST_SYMBOL_CHOICES = 8
// How long typing pauses before the symbol box searches.
let SEARCH_PAUSE_MS = 250

/// `:quote add AAPL` and `:quote remove AAPL`.
share fn change_watchlist(boot: Boot, model: Model, words: [String]) -> (Model, [Map]) = {
    let action = str.to_lower(first(words) ?? "")
    let symbols = map(skip(words, 1), str.to_upper)
    if len(symbols) == 0 => return with_notice(model, ":quote add AAPL  or  :quote remove AAPL")
    match action {
        "add" => add_symbols(boot, model, symbols),
        "remove" => remove_symbols(boot, model, symbols),
        _ => with_notice(model, ":quote add AAPL  or  :quote remove AAPL"),
    }
}

/// The watchlist and favourites set, kept, and the notice `words` shown.
share fn set_watchlist(boot: Boot, model: Model, watchlist: [String], words: String, favourites: [String] | () = ()) -> (Model, [Map]) = {
    let kept_favourites = filter(favourites ?? model.favourites, (symbol) => contains(watchlist, symbol))
    let changed = with_rows({ ...model, watchlist: watchlist, favourites: kept_favourites })
    let (noticed, effects) = with_notice(changed, words)
    (noticed, effects + kept_effects(boot, watchlist, kept_favourites))
}

fn add_symbols(boot: Boot, model: Model, symbols: [String]) -> (Model, [Map]) = {
    let fresh = filter(symbols, (symbol) => !contains(model.watchlist, symbol))
    if len(fresh) == 0 => return with_notice(model, `${str.join(symbols, ", ")} is already in the watchlist`)
    let remembered = with_undo(model, { kind: "watchlist", before: model.watchlist, favourites_before: model.favourites })
    let (changed, effects) = set_watchlist(boot, remembered, model.watchlist + fresh, `Added ${str.join(fresh, ", ")}`)
    let problems = fold(fresh, changed.quote_problems ?? #{}, (all, symbol) => map_remove(all, symbol))
    let selected = { ...changed, quote_problems: problems, selected: map_set(changed.selected, "markets", last(fresh)) }
    (with_rows(selected), effects + [quotes_effect(boot, changed, fresh)])
}

fn remove_symbols(boot: Boot, model: Model, symbols: [String]) -> (Model, [Map]) = {
    let remembered = with_undo(model, { kind: "watchlist", before: model.watchlist, favourites_before: model.favourites })
    set_watchlist(boot, remembered, filter(model.watchlist, (symbol) => !contains(symbols, symbol)), `Removed ${str.join(symbols, ", ")}. u brings it back`)
}

/// d: remove the symbol under the cursor.
share fn remove_selected_symbol(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = selected_row(model, "markets")
    if row == () || row.kind != "quote" => (model, [])
    else if !contains(model.watchlist, row.id) => with_notice(model, `${row.id} is not on your list`)
    else => remove_symbols(boot, model, [row.id])
}

/// f: star the symbol under the cursor, or take its star away.
share fn toggle_favourite(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = selected_row(model, "markets")
    if row == () => return (model, [])
    if row.kind != "quote" => return (model, [])
    // a symbol of the Overview's joins the list when it is starred
    let watchlist = if contains(model.watchlist, row.id) => model.watchlist else => model.watchlist + [row.id]
    let starred = contains(model.favourites, row.id)
    let favourites = if starred => filter(model.favourites, (symbol) => symbol != row.id) else => model.favourites + [row.id]
    set_watchlist(boot, model, watchlist, if starred => `${row.id} unstarred` else => `${row.id} starred`, favourites)
}

/// J and K: move a starred symbol down or up among the stars.
share fn move_favourite(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = {
    let row = selected_row(model, "markets")
    if row == () || !contains(model.favourites, row.id) => return with_notice(model, "Star a symbol with f to move it")
    let at = first(filter(0..len(model.favourites), (index) => model.favourites[index] == row.id))
    let other = at + step
    if other < 0 || other >= len(model.favourites) => return (model, [])
    let favourites = model.favourites |> col.set(at, model.favourites[other]) |> col.set(other, row.id)
    let changed = with_rows({ ...model, favourites: favourites })
    (changed, kept_effects(boot, model.watchlist, favourites))
}

/// p: the chart the Markets layout opens on.
share fn pin_chart(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = selected_row(model, "markets")
    if row == () || row.kind != "quote" => return (model, [])
    let (noticed, effects) = with_notice({ ...model, chart_symbol: row.id }, `The Markets layout opens on ${row.id}`)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "chart_symbol", row.id)))
}

/// a: the symbol box. Suggestions from Yahoo's search come in as you
/// type; up and down choose one, Enter adds it.
share fn ask_for_symbol(model: Model) -> (Model, [Map]) = {
    let opened = { ...model, command: input_state(""), command_purpose: "symbol", symbol_choices: [], symbol_at: 0, symbol_query: "" }
    (opened, [focus("command")])
}

/// A keystroke in the symbol box: the text changes now, the search
/// waits for a pause in typing.
share fn edit_symbol_box(model: Model, edit: Map | String) -> (Model, [Map]) = {
    let command = input_edit(model.command, edit)
    let typed = str.trim(input_value(command))
    let changed = { ...model, command: command }
    if typed == "" => return ({ ...changed, symbol_choices: [], symbol_query: "" }, [])
    (changed, [after(SEARCH_PAUSE_MS, { tag: "symbols.query", arg: typed })])
}

/// The pause is over: search, if the box still says the same thing.
share fn search_symbol_box(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = {
    if model.command_purpose != "symbol" || str.trim(input_value(model.command)) != typed => return (model, [])
    (model, [task("symbols.found", () => fetch_symbol_search(boot.get, typed), { key: "symbols" })])
}

/// Up and down in the symbol box.
share fn move_in_choices(model: Model, step: Int) -> Model =
    { ...model, symbol_at: clamp((model.symbol_at ?? 0) + step, 0, max(0, len(model.symbol_choices ?? []) - 1)) }

/// Enter in the symbol box: the chosen suggestion is added. Typed before
/// any suggestion came, the symbol is looked up first: added when Yahoo
/// knows it, named as unknown when it does not.
share fn add_from_symbol_box(boot: Boot, model: Model) -> (Model, [Map]) = {
    let typed = str.trim(input_value(model.command))
    let choices = if model.symbol_query == typed => model.symbol_choices ?? [] else => []
    let closed = close_symbol_box(model)
    if typed == "" => return (closed, [focus("panel:markets")])
    let chosen = first(skip(choices, model.symbol_at ?? 0))
    if chosen != () => {
        let (added, effects) = add_symbols(boot, closed, [chosen.symbol])
        return (added, effects + [focus("panel:markets")])
    }
    let (noticed, effects) = with_notice({ ...closed, symbol_pending: typed }, `Looking up ${typed}…`)
    (noticed, effects + [focus("panel:markets"), task("symbols.found", () => fetch_symbol_search(boot.get, typed), { key: "symbols" })])
}

/// Esc in the symbol box.
share fn close_symbol_box(model: Model) -> Model = { ...model, command: (), command_purpose: (), symbol_choices: [], symbol_query: "", symbol_at: 0 }

/// The search's matches: suggestions while the box is open, or the
/// answer to a symbol typed and entered before they came.
share fn on_symbols_found(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = match fetched_value(message, ["query", "matches"]) {
    Err(why) => if model.symbol_pending != () => with_notice({ ...model, symbol_pending: () }, "Could not reach Yahoo's symbol search: " + why) else => (model, []),
    Ok(answer) => {
        if model.command_purpose == "symbol" && str.trim(input_value(model.command)) == answer.query =>
            return ({ ...model, symbol_choices: take(answer.matches, MOST_SYMBOL_CHOICES), symbol_query: answer.query, symbol_at: 0 }, [])
        if model.symbol_pending != answer.query => return (model, [])
        let settled = { ...model, symbol_pending: () }
        let exact = first(filter(answer.matches, (found) => found.symbol == str.to_upper(answer.query)))
        let best = first(answer.matches)
        if exact != () => add_symbols(boot, settled, [exact.symbol])
        else if best == () => with_notice(settled, `Yahoo knows no symbol ${str.to_upper(answer.query)}`)
        else => with_notice(settled, `No symbol ${str.to_upper(answer.query)}. Did you mean ${best.symbol} (${best.name})?`)
    },
}

// Keep both lists: in the store, and in config.toml when there is one.
fn kept_effects(boot: Boot, watchlist: [String], favourites: [String]) -> [Map] =
    store_effect(boot, (store) => save_meta(store, "watchlist", watchlist))
    + store_effect(boot, (store) => save_meta(store, "favourites", favourites))
    + (if boot.config_path == () => [] else => [task("config.saved", () => write_markets_settings(boot.config_path, watchlist, favourites))])

fn write_markets_settings(path: String, watchlist: [String], favourites: [String]) -> Result<(), String> = {
    let text = fs.read_file(path)?
    let changed = text |> config_text_with_list("markets", "watchlist", watchlist) |> config_text_with_list("markets", "favourites", favourites)
    if changed == text => Ok(()) else => fs.write_file(path, changed)
}
