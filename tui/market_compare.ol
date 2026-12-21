//! market_compare: other symbols beside the one on the page: the picker
//! c opens, which suggests the market's index, the sector's fund, the
//! companies Yahoo counts as its peers and the watchlist, and searches as
//! you type; and their prices as lines, every one a percentage from the
//! start of the range. p on the Peers tab opens the same picker for the
//! companies it lists.

use heddle { task, focus, after, input_state, input_edit, input_value }
use core.factors { index_for, sector_fund, factor_name }
use core.market_data { index_at }
use core.providers.quotes { Quote }
use sources.markets { fetch_symbol_search }
use tui.chart_drawing { ChartLine, range_start }
use tui.common { with_notice, fetched_value }
use tui.market_needs { with_view }
use tui.market_state { data_of, peers_of }
use tui.model { Boot, Model, Message, chart_quote }

/// How many symbols compare at once.
share let MOST_COMPARED = 3
// And how many peers a company has at most: a place in a column is one
// small digit, the company's own among them.
let MOST_PEERS = 8
let COMPARED_STYLES = ["fg", "warn", "quiet"]
let SEARCH_PAUSE_MS = 250

/// The picker while it is open: what it picks (`"compares"` or
/// `"peers"`), the line typed, what the search found
/// for `query`, and the choice selected.
share type Picker = { purpose: String, input: Map, query: String, found: [Choice], at: Int }

/// A symbol the picker offers, and why.
share type Choice = { symbol: String, name: String, why: String }

/// c, or p on Peers: the picker, empty, its suggestions under it.
share fn open_picker(model: Model, purpose: String) -> (Model, [Map]) =
    if model.mode != "detail" => (model, []) else => (with_picker(model, { purpose: purpose, input: input_state(""), query: "", found: [], at: 0 }), [focus("picker")])

/// Esc: the picker closed.
share fn close_picker(model: Model) -> (Model, [Map]) = (with_picker(model, ()), [focus("detail")])

fn with_picker(model: Model, picker: Picker | ()) -> Model = { ...model, market: { ...model.market, picker: picker } }

/// What the picker offers now: what compares already, then what goes
/// with the symbol; while something is typed, what matches it.
share fn picker_choices(model: Model) -> [Choice] = {
    let picker = model.market.picker
    let typed = str.to_lower(str.trim(input_value(picker.input)))
    let offered = chosen_choices(model) + suggested_choices(model)
    let matching = if typed == "" => offered else => filter(offered, (choice) => str.starts_with(str.to_lower(choice.symbol), typed) || str.contains(str.to_lower(choice.name), typed))
    fold(matching + (if typed == "" => [] else => picker.found), [], (kept, choice) => if choice.symbol == model.detail_symbol || any(kept, (each) => each.symbol == choice.symbol) => kept else => kept + [choice])
}

fn chosen_choices(model: Model) -> [Choice] = map(picked_symbols(model), (symbol) => { symbol: symbol, name: name_of(model, symbol), why: "picked" })

/// What is picked already, for what the picker is open for.
share fn picked_symbols(model: Model) -> [String] =
    if model.market.picker.purpose == "peers" => peers_of(model.market, model.detail_symbol) else => model.market.view.compares

fn suggested_choices(model: Model) -> [Choice] = {
    let symbol = model.detail_symbol
    let profile = data_of(model.market, "profile", symbol)
    let fund = sector_fund(symbol, if profile == () => "" else => profile.sector)
    let factors = [{ symbol: index_for(symbol), name: name_of(model, index_for(symbol)), why: "the market" }]
        + (if fund == "" => [] else => [{ symbol: fund, name: name_of(model, fund), why: "its sector" }])
    (if model.market.picker.purpose == "peers" => [] else => factors)
        + map(data_of(model.market, "peers", symbol) ?? [], (peer) => { symbol: peer, name: name_of(model, peer), why: "a peer" })
        + map(model.watchlist, (watched) => { symbol: watched, name: name_of(model, watched), why: "on your list" })
}

fn name_of(model: Model, symbol: String) -> String = {
    let known = factor_name(symbol)
    if known != symbol => known else => (chart_quote(model, symbol, "1d") ?? chart_quote(model, symbol, model.quote_range) ?? { name: "" }).name
}

/// A keystroke in the picker; the search follows once typing pauses.
share fn edit_picker(model: Model, edit: Any) -> (Model, [Map]) = {
    let picker = model.market.picker
    if picker == () => return (model, [])
    let input = input_edit(picker.input, edit)
    let typed = str.trim(input_value(input))
    let is_same = typed == str.trim(input_value(picker.input))
    (with_picker(model, { ...picker, input: input, at: if is_same => picker.at else => 0 }), if is_same || typed == "" => [] else => [after(SEARCH_PAUSE_MS, { tag: "picker.query", arg: typed })])
}

/// The pause is over: search, if the line still says the same.
share fn search_picker(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = {
    let picker = model.market.picker
    if picker == () || str.trim(input_value(picker.input)) != typed => return (model, [])
    (model, [task("picker.found", () => fetch_symbol_search(boot.get, typed), { key: "picker" })])
}

/// The search's matches, kept if they are for what is typed now.
share fn on_picker_found(model: Model, message: Message) -> (Model, [Map]) = {
    let picker = model.market.picker
    if picker == () => return (model, [])
    match fetched_value(message, ["query", "matches"]) {
        Err(why) => with_notice(model, "Could not reach Yahoo's symbol search: " + why),
        Ok(answer) => if answer.query != str.trim(input_value(picker.input)) => (model, [])
            else => (with_picker(model, { ...picker, query: answer.query, found: map(answer.matches, (found) => { symbol: found.symbol, name: found.name, why: found.exchange }) }), []),
    }
}

/// The selection moved `step` lines.
share fn move_in_picker(model: Model, step: Int) -> (Model, [Map]) = {
    let picker = model.market.picker
    if picker == () => (model, []) else => (with_picker(model, { ...picker, at: clamp(picker.at + step, 0, max(0, len(picker_choices(model)) - 1)) }), [])
}

/// Enter, or a click on a line: that symbol picked, or no longer. The
/// picker stays, so several can be picked.
share fn choose_in_picker(boot: Boot, model: Model, index: Any) -> (Model, [Map]) = {
    let picker = model.market.picker
    if picker == () => return (model, [])
    let choice = first(skip(picker_choices(model), if typeof(index) == "Int" => index else => picker.at))
    if choice == () => return (model, [])
    let picked = picked_symbols(model)
    let most = if picker.purpose == "peers" => MOST_PEERS else => MOST_COMPARED
    let is_picked = contains(picked, choice.symbol)
    if !is_picked && len(picked) >= most => return with_notice(model, `${most} at most: take one off first`)
    let changed = if is_picked => filter(picked, (symbol) => symbol != choice.symbol) else => picked + [choice.symbol]
    let cleared = with_picker(model, { ...picker, input: input_state(""), query: "", found: [], at: if typeof(index) == "Int" => index else if str.trim(input_value(picker.input)) == "" => picker.at else => 0 })
    with_view(boot, cleared, map_set(#{}, picker.purpose, changed))
}

// ── the lines ───────────────────────────────────────────────────────

/// The page's symbol and those beside it as percentages from where each
/// started: the last close over a day, the first price over longer. The
/// ones still loading are left out; `[]` with none to compare.
share fn compared_lines(model: Model, symbol: String, shown: Quote) -> [ChartLine] = {
    let others = filter(map(enumerate(model.market.view.compares), ((index, other)) => (other, chart_quote(model, other, shown.range), COMPARED_STYLES[index] ?? "quiet")), (entry) => entry[1] != () && len(entry[1].points) >= 2)
    if len(others) == 0 => return []
    let own = range_start(shown)
    [{ name: symbol, values: map(shown.points, (price) => percent_from(own, price)), style: "accent" }]
        + map(others, ((other, quote, style)) => { name: other, values: percentages_at(quote, shown.times), style: style })
}

// A quote's percentage from its start at each of `times`; `()` before
// its first price.
fn percentages_at(quote: Quote, times: [Int]) -> [Float | ()] = {
    let start = range_start(quote)
    map(times, (moment) => {
        let index = index_at(quote.times, moment + SAME_STEP)
        if index < 0 => () else => percent_from(start, quote.points[index])
    })
}

// Two markets open minutes apart are the same step.
let SAME_STEP = 60

fn percent_from(start: Float, price: Float) -> Float = if start == 0.0 => 0.0 else => (price / start - 1.0) * 100.0
