//! freshness: how old what a panel shows is, and what to say when its
//! source can't be reached. A panel with fresh data says its age; one
//! whose source failed goes on showing the cache and says since when;
//! one with nothing to show names the source, why, and when it is asked
//! again. Pure.

use core.item { age_words }
use core.schedule { NO_CONNECTION }
use core.store { StoredFeed }
use core.times { moment_words }
use tui.frame { Span }
use tui.model { Model, chart_quote, chart_key }

/// Where a panel's data stands: its source by name, when the data came
/// (0 for never), why the last try failed (`""` when it didn't) and when
/// the next one is.
share type SourceState = { name: String, at: Int, problem: String, next_at: Int }

// The sources behind each page that gathers from several.
let GATHERED_FROM = #{ "today": ["hn", "feeds", "headlines", "markets"], "topics": ["hn", "feeds", "headlines", "markets"] }

// The data each tab of a symbol's page is drawn from, beside its quote.
let TAB_KINDS = #{ "financials": "financials", "earnings": "earnings", "peers": "peers", "risk": "history", "filings": "filings" }

/// The state of the source behind `panel`, or `()` for one with none:
/// to-dos are yours and the System panel is live.
share fn source_state(model: Model, panel: String) -> SourceState | () = match panel {
    "hn" => if model.search != () => () else => slot_state(model, "hn", "Hacker News", model.refreshed["hn:" + model.hn_tab] ?? 0),
    "feeds" => feeds_state(model, "feed", "Feeds"),
    "headlines" => if model.config.headlines.enabled => feeds_state(model, "headline", "Headlines") else => (),
    "markets" => if len(model.watchlist) == 0 => () else => slot_state(model, "quotes", "Yahoo Finance", model.refreshed.quotes ?? 0),
    _ => gathered_state(model, GATHERED_FROM[panel] ?? []),
}

fn slot_state(model: Model, slot_name: String, name: String, at: Int) -> SourceState = {
    let slot = model.slots[slot_name]
    let problem = if slot.failures == 0 => "" else => model.failures[if slot_name == "hn" => "Hacker News" else => "Markets"] ?? ""
    { name: name, at: at, problem: problem, next_at: slot.next_at }
}

// Feeds are in trouble together only when none of them answers; one that
// fails alone is named in the last line.
fn feeds_state(model: Model, kind: String, name: String) -> SourceState | () = {
    let feeds = filter(model.feeds, (feed) => feed.kind == kind)
    if len(feeds) == 0 => return ()
    let is_failing = all(feeds, (feed) => feed.failures > 0)
    { name: name, at: max(map(feeds, (feed) => feed.fetched_at)), problem: if is_failing => feeds[0].error else => "", next_at: min(map(feeds, (feed) => feed.next_at)) }
}

// Several sources as one: the oldest of those that fail, else the oldest.
fn gathered_state(model: Model, panels: [String]) -> SourceState | () = {
    let states = filter(map(panels, (panel) => source_state(model, panel)), (state) => state != () && state.at > 0)
    if len(states) == 0 => return ()
    let failing = filter(states, (state) => state.problem != "")
    first(col.sort_by(if len(failing) > 0 => failing else => states, (state) => state.at))
}

/// The state of what a symbol's page shows on its tab, or `()` while
/// nothing has come, or on the notes, which are yours.
share fn page_state(model: Model, symbol: String) -> SourceState | () = {
    let tab = model.market.view.tab
    let kind = TAB_KINDS[tab]
    if kind == () => {
        let quote = if tab == "chart" => chart_quote(model, symbol, model.quote_range) else => ()
        if quote == () || quote.fetched_at == 0 => return ()
        let problem = model.chart_errors[chart_key(symbol, model.quote_range)] ?? (if model.quote_range == "1d" && model.slots.quotes.failures > 0 => model.failures.Markets else => ())
        return { name: "", at: quote.fetched_at, problem: problem ?? "", next_at: 0 }
    }
    let kept = model.market.data[kind + " " + symbol]
    if kept == () => () else => { name: if kind == "history" => "prices" else => kind, at: kept.fetched_at, problem: kept.problem, next_at: 0 }
}

/// A state in a panel's top edge: the data's age, or since when it is
/// from when its source fails.
share fn state_spans(model: Model, state: SourceState | ()) -> [Span] =
    if state == () || state.at == 0 => []
    else if state.problem == "" => [(age_words(state.at, model.now), "muted")]
    else => [("from " + moment_words(state.at, model.now, model.offsets.local ?? 0), "warn")]

/// What a panel with nothing to show says of its source's trouble, or
/// `()` when there is none.
share fn problem_words(model: Model, panel: String) -> String | () = {
    let state = source_state(model, panel)
    if state == () || state.problem == "" => () else => `${state.name}: ${state.problem}. Trying again ${next_try_words(state, model.now)}.`
}

fn next_try_words(state: SourceState, now: Int) -> String =
    if state.next_at - now < 60 => "in a moment" else => "in " + age_words(now, state.next_at)

/// The last line's words for the sources that fail: that there is no
/// connection and how old what shows is, the one source and why, or how
/// many.
share fn trouble_words(model: Model) -> String = {
    let names = map_keys(model.failures)
    if len(names) == 0 => return ""
    // a feed can be gone on its own; two sources out of reach, one of
    // them not a feed, is the connection
    let sources = filter(names, (name) => !str.starts_with(name, "feed "))
    if len(names) > 1 && len(sources) > 0 && all(sources, (name) => model.failures[name] == NO_CONNECTION) => {
        let state = gathered_state(model, GATHERED_FROM.today)
        return if state == () || state.problem == "" => "Offline" else => "Offline, data from " + moment_words(state.at, model.now, model.offsets.local ?? 0)
    }
    if len(names) == 1 => `${names[0]}: ${model.failures[names[0]]}` else => `${len(names)} sources failing`
}
