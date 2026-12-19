//! market_page: a symbol's own page, opened from Markets with Enter or a
//! click. At the top the symbol, its name and where it trades, the price
//! and the day's move, the market's state and when the price was set;
//! under that the ranges as tabs (the chosen one lit, a click picks
//! one) and what the price did over it; then the chart, with a cursor
//! that reads out a point's time and price, and what a measure from one
//! point to another comes to. Beside the chart when there is room (under
//! it when not) the figures, each with what it is measured against; a
//! home listing's day for a share listed at home in another currency; and
//! the news that names the symbol, or with none, what is coming up.
//! tui/market_chart.ol lays the chart out and says where things are, so a
//! click lands where the view drew.

use tui.page_topics { topic_of_this }
use heddle { box, column, row, text, rich, memo, text_width, pad_right }
use core.item { Item, age_words }
use core.market_data { DailyHistory, usual_volume_by, average_daily_volume, next_dividend, currency_pair }
use core.providers.quotes { alert_words, Quote, MarketEvent, QUOTE_RANGES, RANGE_LABELS, price_words, signed_words, signed_percent_words, volume_words }
use core.chart { moment_words }
use core.times { clock_words, local_day_number }
use tui.model { Model, chart_quote, chart_key }
use tui.common { SECONDS_A_MINUTE }
use tui.freshness { page_state, state_spans }
use tui.frame { Span, framed, spans_with_right, truncate_spans }
use tui.market_chart { PageLayout, page_layout, is_full_page, event_words, page_rows_shown, ROWS_UNDER_CHART, SIDE_GAP }
use tui.chart_drawing { ChartDrawing, ChartLine, chart_nodes, move_style, direction_style, period_change, range_start }
use tui.market_company { company_figures, financials_lines, earnings_lines }
use tui.market_state { data_of, peers_of }
use tui.market_filings { filings_lines }
use tui.market_notes { notes_lines }
use tui.market_peers { peers_lines }
use tui.market_risk { risk_lines }
use tui.market_tabs { title_entries, entries_width }
use tui.rows { range_bar }

let LEAST_CHART_ROWS = 3
let TAB_GAP = 1
let FIGURE_LABEL_WIDTH = 16
let MOST_NEWS = 8
let NEWS_KINDS = ["headline", "hn", "feed"]
// Words a company's name starts with that would match too much news.
let COMMON_NAME_WORDS = ["the", "first", "united", "american", "general", "national", "global", "international", "new"]

/// The range whose tab is at column `column` of the tabs' row, or `()`.
share fn range_at_column(column: Int) -> Int | () = {
    let mut start = 0
    for (index, range) in enumerate(QUOTE_RANGES) {
        let tab_width = text_width(RANGE_LABELS[range]) + 2
        if column >= start && column < start + tab_width => return index
        start = start + tab_width + TAB_GAP
    }
    ()
}

/// The page for `symbol`, `size` cells big.
share fn draw_market_page(model: Model, symbol: String, size: (Int, Int)) -> Map = {
    let day_quote = chart_quote(model, symbol, "1d")
    let entries = page_title(model, symbol)
    // The facts go when the tabs need their room.
    let facts = if entries_width(entries) + facts_width(day_quote) + TITLE_EDGES > size[0] => [] else => facts_of(day_quote)
    let layout = page_layout(model)
    let body = if day_quote == () => [page_note(model, symbol)] else => page_body(model, symbol, day_quote, layout)
    // The page's own keys work on every tab, a tab's only on it.
    let is_chart = model.market.view.tab == "chart"
    box({ key: "detail:page", context: "detail", width: size[0], height: size[1] }, [
        framed("detail", map(entries, (entry) => entry[0]), facts, size, true, column(body, { width: layout.inner_width }),
            { context: "detail:" + model.market.view.tab, label: symbol, on_click: "page.tab", on_wheel: if is_chart => () else => "page.scroll" }),
    ])
}

// The corners, the strokes beside the title and the facts, and the
// spaces around them.
let TITLE_EDGES = 10

/// The frame's title, each span with the tab it picks: what is drawn and
/// what a click reads.
share fn page_title(model: Model, symbol: String) -> [(Span, String | ())] = {
    let day_quote = chart_quote(model, symbol, "1d")
    title_entries(model, symbol, if day_quote == () => "" else => day_quote.name, facts_width(day_quote))
}

fn facts_of(quote: Quote | ()) -> [Span] = if quote == () => [] else => [(quote.exchange + " · " + state_words(quote.market_state), "muted")]

fn facts_width(quote: Quote | ()) -> Int = sum([0] + map(facts_of(quote), (span) => text_width(span[0])))

/// `model` with the lines of the tab on screen, worked out again only
/// when an answer, a price or the minute changes.
share fn with_tab_lines(model: Model) -> Model = {
    let market = model.market
    let quote = chart_quote(model, model.detail_symbol, "1d")
    if model.mode != "detail" || market.view.tab == "chart" || quote == () => return model
    let key = [quote.symbol, market.view, market.answers, quote.fetched_at, model.size, model.now / SECONDS_A_MINUTE, market.errors, market.notes, market.note_at, market.filing_at, model.config.markets.sec_contact == "", peer_times(model, quote.symbol)]
    if key == market.lines_key => return model
    { ...model, market: { ...market, lines: tab_lines(model, quote.symbol, quote), lines_key: key } }
}

// When each peer's price was fetched, on the tab that shows them.
fn peer_times(model: Model, symbol: String) -> [Int] =
    if model.market.view.tab != "peers" => [] else => map(peers_of(model.market, symbol), (peer) => (chart_quote(model, peer, "1d") ?? { fetched_at: 0 }).fetched_at)

// The lines of the tab on screen, when it is one that scrolls.
fn tab_lines(model: Model, symbol: String, quote: Quote) -> [[Span]] = {
    let width = page_layout(model).inner_width
    match model.market.view.tab {
        "financials" => financials_lines(model, symbol, quote, width),
        "earnings" => earnings_lines(model, symbol, quote, width),
        "peers" => peers_lines(model, symbol, width),
        "risk" => risk_lines(model, symbol, width),
        "notes" => notes_lines(model, symbol, quote),
        "filings" => filings_lines(model, symbol, width),
        _ => [],
    }
}

// A tab's lines from the one scrolled to.
fn tab_body(model: Model) -> Map = {
    let market = model.market
    memo("detail:tab", [market.lines_key, market.scroll], () => {
        let lines = take(skip(market.lines, market.scroll), page_rows_shown(model))
        column(map(enumerate(lines), ((index, spans)) => rich(if len(spans) == 0 => [("", ())] else => spans, { key: "detail:tab:" + to_string(index), truncate: "end" })), { key: "detail:tab:lines" })
    })
}

// No day's quote yet: say why and what to do.
fn page_note(model: Model, symbol: String) -> Map = {
    let problem = (model.quote_problems ?? #{})[symbol]
    let words = if problem != () => `Yahoo has no quote for ${symbol}: ${problem}. Press d to remove it, or esc to go back.`
        else => `Fetching ${symbol}'s quote… r fetches again.`
    text("detail:note", words, { style: if problem != () => "warn" else => "muted", wrap: true })
}

fn page_body(model: Model, symbol: String, day_quote: Quote, layout: PageLayout) -> [Map] = {
    if model.market.view.tab != "chart" => return [price_line(model, day_quote, layout.inner_width), text("detail:gap:1", ""), tab_body(model)]
    let quote = chart_quote(model, symbol, model.quote_range)
    let chart = chart_block(model, symbol, quote, layout)
    let figures = figure_rows(model, symbol, day_quote, if layout.side_width > 0 => layout.side_width else => (layout.inner_width - SIDE_GAP) / 2)
    if !is_full_page(layout) => return [price_line(model, day_quote, layout.inner_width), range_tabs(model, quote, layout.inner_width)] + chart
    let main = if layout.side_width == 0 => chart + (if layout.figure_rows == 0 => [] else => [text("detail:gap:figures", "")] + figures_in_columns(take(figures, layout.figure_rows * 2), layout.inner_width))
        else => [row([
            column(chart, { width: layout.chart_width }),
            column(figures + [text("detail:gap:news", "")] + news_rows(model, symbol, day_quote, layout.side_width), { width: layout.side_width }),
        ], { gap: SIDE_GAP, width: "fill" })]
    [price_line(model, day_quote, layout.inner_width), text("detail:gap:1", ""), range_tabs(model, quote, layout.inner_width), legend(model, layout.chart_width)] + main
}

// What is drawn over the plain line, read at the cursor, or at the end:
// what each compared symbol did and how far this one is ahead, or the
// studies' values; then how the chart is drawn when not as it starts.
fn legend(model: Model, width: Int) -> Map = {
    let view = model.market.view
    let drawing = model.market.drawing
    let read = if drawing == () => [] else => {
        let at = clamp(model.chart_cursor ?? len(drawing.quote.points) - 1, 0, len(drawing.quote.points) - 1)
        compared_spans(drawing.compares, at) + flatten(map(drawing.studied, (line) => value_spans(line, at, price_words)))
    }
    let is_compared = drawing != () && len(drawing.compares) > 0
    let words = (if view.style == "line" || is_compared => [] else => [view.style]) + (if view.is_log && !is_compared => ["log scale"] else => []) + (if view.shows_events => [] else => ["events hidden"])
    rich(truncate_spans(read + [(str.join(words, "   "), "muted")], width), { key: "detail:legend" })
}

fn value_spans(line: ChartLine, at: Int, worded: (Float) -> String) -> [Span] =
    [(line.name + " ", line.style), ((if line.values[at] == () => "none yet" else => worded(line.values[at])) + "   ", "fg")]

fn compared_spans(lines: [ChartLine], at: Int) -> [Span] = {
    if len(lines) < 2 => return []
    let (own, other) = (lines[0].values[at], lines[1].values[at])
    let ahead = if own == () || other == () => [] else => [(`${if own >= other => "ahead of" else => "behind"} ${lines[1].name} by ${str.fixed(math.abs(own - other), 1)} points   `, "muted")]
    flatten(map(lines, (line) => value_spans(line, at, signed_percent_words))) + ahead
}

fn price_line(model: Model, quote: Quote, width: Int) -> Map = {
    let direction = if quote.change > 0.0 => "ok" else if quote.change < 0.0 => "danger" else => "muted"
    let left = [(price_words(quote.price), { fg: "heading", bold: true }), (" " + quote.currency + "   ", "muted"),
        (signed_words(quote.change) + "  " + signed_percent_words(quote.change_percent), direction), ("  today", "muted")]
    let state = page_state(model, quote.symbol)
    let is_chart = state == () || state.name == ""
    let as_of = [("as of " + clock_words(quote.quote_time, model.offsets.local ?? 0), "muted")]
    let right = if is_chart && state != () && state.problem != "" => state_spans(model, state)
        else => as_of + (if is_chart => [] else => [(" · " + state.name + " ", "muted")] + state_spans(model, state))
    rich(spans_with_right(left, right, width), { key: "detail:price", truncate: "end" })
}

// The ranges as tabs, the chosen one lit; a click on one picks it. On the
// right, what the price did over the chosen range.
fn range_tabs(model: Model, quote: Quote | (), width: Int) -> Map = {
    let tabs = flatten(map(enumerate(QUOTE_RANGES), ((index, range)) => {
        let chosen = range == model.quote_range
        (if index == 0 => [] else => [(str.repeat(" ", TAB_GAP), ())]) + [(" " + RANGE_LABELS[range] + " ", if chosen => { fg: "accent", reverse: true, bold: true } else => "muted")]
    }))
    let moved = if quote == () || len(quote.points) < 2 => []
        else => {
            let change = period_change(quote)
            let percent = percent_of(change, range_start(quote))
            [(signed_words(change) + "  " + signed_percent_words(percent), move_style(quote)), (" over " + RANGE_LABELS[quote.range], "muted")]
        }
    box({ key: "detail:ranges", on_click: "range.set", width: "fill", height: 1 }, [rich(spans_with_right(tabs, moved, width), { key: "detail:ranges:tabs", truncate: "end" })])
}

// The chart and the cursor's reading under it, or what to do while the
// range loads or when it failed.
fn chart_block(model: Model, symbol: String, quote: Quote | (), layout: PageLayout) -> [Map] = {
    let key = chart_key(symbol, model.quote_range)
    let label = RANGE_LABELS[model.quote_range] ?? model.quote_range
    let note = if quote != () && len(quote.points) >= 2 => ()
        else if model.chart_errors[key] != () => (`Could not fetch the ${label} chart: ${model.chart_errors[key]}. ← → for another range, r to try again.`, "warn")
        else if contains(model.chart_loading, key) => (`Fetching the ${label} chart…`, "muted")
        else if quote != () => (`Not enough prices for a ${label} chart yet.`, "muted")
        else => (`No ${label} chart yet. r fetches it.`, "muted")
    if note != () => return [box({ key: "detail:chart", width: "fill", height: layout.chart_rows + ROWS_UNDER_CHART }, [text("detail:chart:note", note[0], { style: note[1], wrap: true })])]
    let drawing = model.market.drawing
    if drawing == () => return [box({ key: "detail:chart", width: "fill", height: layout.chart_rows + ROWS_UNDER_CHART }, [])]
    let within = (point) => if point == () => () else => clamp(point, 0, len(drawing.quote.points) - 1)
    let (cursor, anchor) = (within(model.chart_cursor), within(model.market.anchor))
    let lines = chart_nodes(drawing, cursor, anchor, "detail:chart")
    let reading = if anchor != () && cursor != () => measured_reading(model, drawing, anchor, cursor) else => cursor_reading(model, drawing, cursor)
    [box({ key: "detail:chart", dir: "column", on_click: "chart.cursor", on_wheel: "chart.cursor", width: "fill", height: layout.chart_rows + 2 }, lines),
        rich(truncate_spans(reading, layout.chart_width), { key: "detail:cursor" })]
}

fn percent_of(change: Float, start: Float) -> Float = if start == 0.0 => 0.0 else => change / start * 100.0

// The point under the cursor: when, the price, the move to it from the
// range's start, and what happened on it. With no cursor, how to bring
// one.
fn cursor_reading(model: Model, drawing: ChartDrawing, cursor: Int | ()) -> [Span] = {
    if cursor == () => return [(", . or a click put a cursor on the chart", "muted")]
    let quote = drawing.quote
    let price = quote.points[cursor]
    let moved = price - range_start(quote)
    let happened = map(filter(drawing.markers, (marker) => marker.index == cursor), (marker) => ("   " + marker.words, "accent"))
    let steps = if model.market.view.style == "line" => [] else => [(`   O ${price_words(quote.opens[cursor])}  H ${price_words(quote.highs[cursor])}  L ${price_words(quote.lows[cursor])}`, "muted")]
    let traded = if quote.volumes[cursor] == 0 => [] else => [("   volume " + volume_words(quote.volumes[cursor]), "muted")]
    let from = if quote.range == "1d" => "   from the last close" else => "   from the range's start"
    [(point_words(model, quote, cursor), "fg"), (price_words(price), { fg: "heading", bold: true }), ("   " + signed_words(moved) + "  " + signed_percent_words(percent_of(moved, range_start(quote))), direction_style(moved))]
        + happened + steps + traded + [(from, "muted")]
}

fn point_words(model: Model, quote: Quote, index: Int) -> String = {
    let moment = quote.times[index] ?? 0
    let is_outside = quote.range == "1d" && quote.session != () && (moment < quote.session.open || moment >= quote.session.close)
    let hours = if !is_outside => "" else if moment < quote.session.open => "early  " else => "late  "
    if moment == 0 => "" else => moment_words(moment, quote.range, model.offsets.local ?? 0) + "   " + hours
}

// A year's growth says little from a few days, so a measure shorter than
// this has none.
let ANNUALIZED_FROM_DAYS = 30
let DAYS_A_YEAR = 365.25

// From the point the measure starts at to the cursor, whichever comes
// first: the change, the days between and what it comes to a year.
fn measured_reading(model: Model, drawing: ChartDrawing, anchor: Int, cursor: Int) -> [Span] = {
    let quote = drawing.quote
    let (from, to) = (min(anchor, cursor), max(anchor, cursor))
    let change = quote.points[to] - quote.points[from]
    let seconds = quote.times[to] - quote.times[from]
    let days = seconds / 86400
    let length = if days == 0 => `${seconds / 60} min` else if days == 1 => "1 day" else => `${days} days`
    let growth = quote.points[to] / math.max(quote.points[from], 0.000001)
    let yearly = if days < ANNUALIZED_FROM_DAYS => [] else => [("   " + signed_percent_words((math.pow(growth, DAYS_A_YEAR / to_float(days)) - 1.0) * 100.0) + " a year", "muted")]
    [("measured  ", "accent"), (str.trim(point_words(model, quote, from)) + " to " + str.trim(point_words(model, quote, to)) + "   ", "fg"),
        (signed_words(change) + "  " + signed_percent_words(percent_of(change, quote.points[from])), direction_style(change)), ("   " + length, "fg")] + yearly
}

// The figures as rows, each label then its value with what it is
// measured against.
fn figure_rows(model: Model, symbol: String, quote: Quote, width: Int) -> [Map] = {
    let figures = price_figures(quote, width) + volume_figures(model, symbol, quote) + home_figures(model, symbol, quote) + topic_figures(model) + company_figures(model, quote) + alert_figures(model, symbol)
    map(enumerate(figures), ((index, figure)) => rich(truncate_spans([(pad_right(figure[0], FIGURE_LABEL_WIDTH), "muted")] + figure[1], width), { key: "detail:figure:" + to_string(index) }))
}

let NOT_GIVEN = [("not given", "muted")]

fn price_figures(quote: Quote, width: Int) -> [(String, [Span])] = [
    ("Open", if quote.open <= 0.0 => NOT_GIVEN else => [(price_words(quote.open), "fg")]),
    ("Previous close", [(price_words(quote.previous_close), "fg")]),
    ("Day range", range_figure(quote, quote.day_low, quote.day_high, width)),
    ("52 weeks", if quote.year_high <= 0.0 => NOT_GIVEN else => range_figure(quote, quote.year_low, quote.year_high, width)),
]

// The alerts set on it; `:unwatch` with the symbol ends them.
fn alert_figures(model: Model, symbol: String) -> [(String, [Span])] =
    map(filter(model.alerts, (alert) => alert.symbol == symbol), (alert) => ("Alert", [(str.replace(alert_words(alert), symbol + " ", ""), "fg")]))

// From a low to a high with a mark where the price is between them.
fn range_figure(quote: Quote, low: Float, high: Float, width: Int) -> [Span] = {
    let room = max(3, width - FIGURE_LABEL_WIDTH - text_width(price_words(low)) - text_width(price_words(high)) - 2)
    [(price_words(low) + " ", "fg")] + range_bar(low, high, quote.price, room, direction_style(quote.change)) + [(" " + price_words(high), "fg")]
}

// The day's volume against what has usually traded by this time of day,
// and the average of a whole day.
fn volume_figures(model: Model, symbol: String, quote: Quote) -> [(String, [Span])] = {
    if quote.volume == 0 => return [("Volume", NOT_GIVEN)]
    let usual = usual_volume(model, symbol, quote)
    let against = if usual == () || usual == 0 => [] else => [(`  ${str.fixed(to_float(quote.volume) / to_float(usual), 1)}× usual`, "muted")]
    let history = data_of(model.market, "history", symbol)
    let average = if history == () => () else => average_daily_volume(history, AVERAGE_VOLUME_DAYS, model.now)
    [("Volume", [(volume_words(quote.volume), "fg")] + against)]
        + (if average == () => [] else => [("Average volume", [(volume_words(average), "fg"), (`  ${AVERAGE_VOLUME_DAYS} days`, "muted")])])
}

let AVERAGE_VOLUME_DAYS = 30

fn usual_volume(model: Model, symbol: String, quote: Quote) -> Int | () = {
    let half_hours = data_of(model.market, "month", symbol)
    if half_hours == () || quote.session == () => return ()
    usual_volume_by(half_hours, min(quote.quote_time, quote.session.close) - quote.session.open, quote.session.open, model.offsets.local ?? 0)
}

// A share listed at home in another currency: its day there, and the
// currency's, which together make its day here.
fn home_figures(model: Model, symbol: String, quote: Quote) -> [(String, [Span])] = {
    let profile = data_of(model.market, "profile", symbol)
    if profile == () || profile.home == "" => return []
    let pair = currency_pair(profile.home_currency, quote.currency)
    map(filter([(profile.home, profile.home), (profile.home_currency + " in " + quote.currency, pair)], (listed) => chart_quote(model, listed[1], "1d") != ()), ((label, listed)) => {
        let day = chart_quote(model, listed, "1d")
        (label, [(if listed == pair => str.fixed(day.price, 4) else => price_words(day.price), "fg"), ("  " + signed_percent_words(day.change_percent), direction_style(day.change))])
    })
}

// The figures in two columns, under a narrow chart.
fn figures_in_columns(figures: [Map], width: Int) -> [Map] = {
    let half = (len(figures) + 1) / 2
    let column_width = (width - SIDE_GAP) / 2
    [row([column(take(figures, half), { width: column_width }), column(skip(figures, half), { width: column_width })], { gap: SIDE_GAP, width: "fill" })]
}

// The newest stories and headlines that name the symbol or its company,
// looked for again only when the items, the symbol or the width change:
// moving the cursor leaves them be.
fn news_rows(model: Model, symbol: String, quote: Quote, width: Int) -> [Map] =
    [memo("detail:news:memo", [model.items, symbol, quote.name, width, model.now / SECONDS_A_MINUTE, (model.market.data["history " + symbol] ?? { fetched_at: 0 }).fetched_at], () => column(found_news_rows(model, symbol, quote, width), { key: "detail:news" }))]

fn found_news_rows(model: Model, symbol: String, quote: Quote, width: Int) -> [Map] = {
    let found = take(news_about(model, symbol, quote), MOST_NEWS)
    let heading = rich([("In the news", { fg: "heading", bold: true })], { key: "detail:news:heading" })
    if len(found) == 0 => return [heading, text("detail:news:none", "Nothing in today's news names " + symbol + ".", { style: "muted", wrap: true })] + coming_up(model, symbol, width)
    [heading] + map(enumerate(found), ((index, item)) =>
        rich(spans_with_right([(item.title, "fg")], [("  " + age_words(item.time, model.now), "muted")], width), { key: "detail:news:" + to_string(index), truncate: "end" }))
}

// What is expected of a share soon, for a day with no news of it.
fn coming_up(model: Model, symbol: String, width: Int) -> [Map] = {
    let history = data_of(model.market, "history", symbol)
    let dividend = if history == () => () else => next_dividend(history, model.now)
    if dividend == () => return []
    let when = moment_words(dividend.time, "1y", model.offsets.local ?? 0)
    let days = local_day_number(dividend.time, 0) - local_day_number(model.now, 0)
    [text("detail:next:gap", ""), rich([("Coming up", { fg: "heading", bold: true })], { key: "detail:next:heading" }),
        rich(spans_with_right([("Dividend, about " + when, "fg")], [(`${days} days`, "muted")], width), { key: "detail:next:dividend", truncate: "end" }),
        text("detail:next:why", `Going by the last ones; the latest was ${price_words(dividend.amount)} a share.`, { style: "muted", wrap: true })]
}

/// The items that name `symbol` as a word, or its company by the first
/// word of its name, newest first.
share fn news_about(model: Model, symbol: String, quote: Quote) -> [Item] = {
    let name_word = first(str.words(str.to_lower(quote.name ?? ""))) ?? ""
    let by_name = str.length(name_word) >= 4 && !contains(COMMON_NAME_WORDS, name_word)
    let ticker = str.replace(symbol, "^", "")
    let candidates = filter(map_values(model.items), (item) => contains(NEWS_KINDS, item.kind) && item.state != "dismissed")
    let naming = filter(candidates, (item) => {
        let words = str.words(unwrap(re.replace("[^\\p{L}\\p{N}\\s.-]", item.title, " ")))
        (str.length(ticker) >= 2 && contains(words, ticker)) || (by_name && contains(map(words, str.to_lower), name_word))
    })
    col.sort_by(naming, (item) => 0 - item.time)
}

fn state_words(state: String) -> String = match state {
    "open" => "open",
    "pre" => "pre-market",
    "post" => "after hours",
    _ => "closed",
}

// The industry you follow that the symbol is in, and the key to it.
fn topic_figures(model: Model) -> [(String, [Span])] = {
    let topic = topic_of_this(model)
    if topic == () => [] else => [("Topic", [(topic.name, "fg"), ("  W", "muted")])]
}
