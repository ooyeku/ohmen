//! market_needs: the data a symbol's page wants for what it shows, and
//! the fetches that bring it. After every turn on the page the needs are
//! worked out from the model and those not held, or older than they may
//! be, are asked for; so a key only says what to show, and a source that
//! fails is asked again once its time is up or with r.

use heddle { task }
use core.factors { index_for, sector_fund }
use core.market_data { data_key, kept_seconds, currency_pair, whole_currency }
use core.store { save_meta }
use fetch.market_source { fetch_market_data, fetch_chart }
use tui.market_state { data_of, view_of, peers_of }
use tui.model { Boot, Model, Message, chart_key, chart_quote }
use tui.common { fetched_value, store_effect }

/// A kind of data (`"history"`, `"chart:1y"`) for a symbol.
share type Need = { kind: String, symbol: String }

let CHART_KIND = "chart:"
let MARKET_TASK = "market:"

/// What the page on screen wants.
share fn page_needs(model: Model) -> [Need] = {
    let symbol = model.detail_symbol
    if model.mode != "detail" || symbol == () => return []
    [{ kind: "history", symbol: symbol }, { kind: "month", symbol: symbol }, { kind: "profile", symbol: symbol }]
        + chart_needs(model, symbol) + home_needs(model, symbol) + compare_needs(model, symbol) + explain_needs(model, symbol) + company_needs(model, symbol)
        + (if model.market.view.tab == "peers" => peer_needs(model, symbol) else if model.market.view.tab == "risk" => risk_needs(model, symbol) else => [])
}

// The range's chart; a day's comes with the watchlist's quotes.
fn chart_needs(model: Model, symbol: String) -> [Need] =
    if model.quote_range == "1d" && contains(model.watchlist, symbol) => [] else => [{ kind: CHART_KIND + model.quote_range, symbol: symbol }]

// A day's prices, unless the watchlist brings them.
fn day_needs(model: Model, symbols: [String]) -> [Need] =
    map(filter(symbols, (symbol) => !contains(model.watchlist, symbol)), (symbol) => { kind: "chart:1d", symbol: symbol })

// The symbols beside this one over the same range, and its peers while
// the picker offers them.
fn compare_needs(model: Model, symbol: String) -> [Need] = {
    let others = model.market.view.compares
    let charts = if model.quote_range == "1d" => day_needs(model, others) else => map(others, (other) => { kind: CHART_KIND + model.quote_range, symbol: other })
    charts + (if model.market.picker == () => [] else => [{ kind: "peers", symbol: symbol }])
}

// What a company reports, and the market it is measured against.
fn company_needs(model: Model, symbol: String) -> [Need] = {
    let profile = data_of(model.market, "profile", symbol)
    let index = index_for(symbol)
    (if index == symbol => [] else => [{ kind: "history", symbol: index }])
        + (if profile == () || profile.sector == "" => [] else => [{ kind: "financials", symbol: symbol }, { kind: "earnings", symbol: symbol }])
}

// What a move is split by: the market's and the sector's prices.
fn explain_needs(model: Model, symbol: String) -> [Need] = {
    if !model.market.is_explaining => return []
    let profile = data_of(model.market, "profile", symbol)
    let fund = sector_fund(symbol, if profile == () => "" else => profile.sector)
    let factors = filter([index_for(symbol), fund], (factor) => factor != "" && factor != symbol)
    // The index's history is there for the beta already.
    (if fund == "" => [] else => [{ kind: "history", symbol: fund }]) + day_needs(model, factors)
}

// For a company listed at home in another currency, the day there and
// the currencies' day.
fn home_needs(model: Model, symbol: String) -> [Need] = {
    let profile = data_of(model.market, "profile", symbol)
    let quote = chart_quote(model, symbol, "1d")
    if profile == () || quote == () || profile.home == "" => return []
    [{ kind: "chart:1d", symbol: profile.home }, { kind: "chart:1d", symbol: currency_pair(profile.home_currency, quote.currency) }]
}

// The peers' prices and reports. One that reports in another currency
// than it trades in needs its listing at home to be sized.
fn peer_needs(model: Model, symbol: String) -> [Need] = {
    let peers = peers_of(model.market, symbol)
    let reports = flatten(map(peers, (peer) => [{ kind: "history", symbol: peer }, { kind: "financials", symbol: peer }] + abroad_needs(model, peer)))
    [{ kind: "peers", symbol: symbol }] + day_needs(model, peers) + reports
}

fn abroad_needs(model: Model, peer: String) -> [Need] = {
    let (financials, quote) = (data_of(model.market, "financials", peer), chart_quote(model, peer, "1d"))
    if financials == () || quote == () || whole_currency(quote.currency)[0] == financials.currency => [] else => [{ kind: "profile", symbol: peer }] + home_needs(model, peer)
}

let MOST_WATCHED_BESIDE = 7

/// The symbols of the list whose moves are set beside the page's.
share fn watched_beside(model: Model, symbol: String) -> [String] = take(filter(model.watchlist, (watched) => watched != symbol), MOST_WATCHED_BESIDE)

// The sector's and the watchlist's prices, to see what moves together.
fn risk_needs(model: Model, symbol: String) -> [Need] = {
    let profile = data_of(model.market, "profile", symbol)
    let fund = sector_fund(symbol, if profile == () => "" else => profile.sector)
    map((if fund == "" => [] else => [fund]) + watched_beside(model, symbol), (other) => { kind: "history", symbol: other })
}

/// `model` with what its page needs marked as asked for, and the fetches.
share fn with_needs_asked(boot: Boot, model: Model) -> (Model, [Map]) = {
    let due = filter(col.unique(page_needs(model)), (need) => is_due(model, need))
    if len(due) == 0 => return (model, [])
    let keys = map(due, (need) => data_key(need.kind, need.symbol))
    let market = model.market
    let asked = fold(keys, market.asked, (all, key) => map_set(all, key, model.now))
    let errors = fold(keys, market.errors, (all, key) => map_remove(all, key))
    // Charts are marked as loading with the others of their kind.
    let loading = market.loading + filter(keys, (key) => !str.starts_with(key, CHART_KIND))
    ({ ...model, market: { ...market, asked: asked, errors: errors, loading: loading } }, map(due, (need) => need_effect(boot, model, need)))
}

fn is_due(model: Model, need: Need) -> Bool = {
    let key = data_key(need.kind, need.symbol)
    let is_chart_loading = str.starts_with(need.kind, CHART_KIND) && contains(model.chart_loading, chart_key(need.symbol, range_of(need.kind)))
    let asked_at = model.market.asked[key]
    !contains(model.market.loading, key) && !is_chart_loading && (asked_at == () || model.now - asked_at >= kept_seconds(need.kind))
}

fn range_of(kind: String) -> String = str.substring(kind, str.length(CHART_KIND), str.length(kind))

fn need_effect(boot: Boot, model: Model, need: Need) -> Map = {
    let currency = (chart_quote(model, need.symbol, "1d") ?? { currency: "" }).currency
    if str.starts_with(need.kind, CHART_KIND) => {
        let range = range_of(need.kind)
        return task("detail.fetched", () => fetch_chart(boot.store, boot.get, need.symbol, range, model.now), { key: CHART_KIND + chart_key(need.symbol, range) })
    }
    task("market.fetched", () => fetch_market_data(boot.store, boot.get, need.kind, need.symbol, currency, model.now), { key: MARKET_TASK + data_key(need.kind, need.symbol) })
}

/// Data for the page arrived, or why it did not.
share fn on_market_fetched(model: Model, message: Message) -> (Model, [Map]) = {
    let market = model.market
    let key = str.replace(show(message.key ?? ""), MARKET_TASK, "")
    let settled = { ...market, answers: market.answers + 1, loading: filter(market.loading, (each) => each != key) }
    let changed = match fetched_value(message, ["kind", "symbol", "value"]) {
        Err(why) => { ...settled, errors: map_set(market.errors, key, why) },
        Ok(kept) => { ...settled, data: map_set(market.data, data_key(kept.kind, kept.symbol), kept) },
    }
    ({ ...model, market: changed }, [])
}

/// r on a symbol's page: everything it shows is asked for again.
share fn with_needs_forgotten(model: Model) -> Model = { ...model, market: { ...model.market, asked: #{}, errors: #{} } }

// ── the page's symbol and how it is drawn ───────────────────────────

/// `model` with `symbol` on its page, drawn as it was left; the range it
/// was left on too, unless `keeps_range`.
share fn with_symbol_shown(model: Model, symbol: String, keeps_range: Bool = false) -> Model = {
    let left_range = (model.market.views[symbol] ?? {}).range
    let left = view_of(model.market, symbol)
    let view = if keeps_range => { ...left, tab: model.market.view.tab } else => left
    { ...model, mode: "detail", detail_symbol: symbol, chart_cursor: (),
      quote_range: if keeps_range => model.quote_range else => left_range ?? model.quote_range,
      market: { ...model.market, view: view, scroll: 0, note_at: 0, anchor: () } }
}

/// The page's view changed by `changes` and remembered for its symbol.
share fn with_view(boot: Boot, model: Model, changes: Map) -> (Model, [Map]) = {
    let view = { ...model.market.view, ...changes }
    let remembered = { ...model, market: { ...model.market, view: view } }
    if model.mode != "detail" || model.detail_symbol == () => return (remembered, [])
    let views = map_set(model.market.views, model.detail_symbol, { ...view, range: model.quote_range })
    ({ ...remembered, market: { ...remembered.market, views: views } }, store_effect(boot, (store) => save_meta(store, "market_views", views)))
}
