//! market_page: a symbol's own page, opened from Markets with Enter or a
//! click. At the top the symbol, its name and where it trades, the price
//! and the day's move, the market's state and when the price was set;
//! under that the ranges as tabs (the chosen one lit, a click picks
//! one) and what the price did over it; then the chart, with a cursor
//! that reads out a point's time and price. Beside the chart when there
//! is room (under it when not) the figures: the open, the previous
//! close, the day's and the year's range, the volume; and the news that
//! names the symbol. `page_layout` is shared with `update`, so a click
//! lands where the view drew.

use heddle { box, column, row, text, rich, memo, text_width, pad_right }
use core.item { Item, age_words }
use core.providers.quotes { Quote, QUOTE_RANGES, RANGE_LABELS, price_words, signed_words, signed_percent_words, volume_words }
use core.chart { moment_words }
use core.times { clock_words }
use tui.model { Model, chart_quote, chart_key }
use tui.common { SECONDS_A_MINUTE }
use tui.frame { Span, framed, framed_row_width, spans_with_right, truncate_spans }
use tui.plan { FRAME_ROWS, CHROME_ROWS }
use tui.chart_panel { ChartGeometry, chart_geometry, chart_rows, move_style, period_change }
use tui.rows { range_bar }

/// Where the page puts things, in cells: the width inside the frame,
/// the chart's width and rows, and the side column's width (0 when the
/// figures go under the chart).
share type PageLayout = { inner_width: Int, chart_width: Int, chart_rows: Int, side_width: Int }

// From this inner width the figures and the news sit beside the chart.
let SIDE_BY_SIDE_FROM = 96
let SIDE_WIDTH = 36
let SIDE_GAP = 3
// Rows above the chart: the price, a gap, the range tabs, a gap; under
// it: the axis, the times and the cursor's reading.
let ROWS_ABOVE_CHART = 4
let ROWS_UNDER_CHART = 3
// The figures under the chart when there is no room beside it.
let FIGURE_ROWS_UNDER = 4
let LEAST_CHART_ROWS = 3
let TAB_GAP = 1
let FIGURE_LABEL_WIDTH = 16
let MOST_NEWS = 8
let NEWS_KINDS = ["headline", "hn", "feed"]
// Words a company's name starts with that would match too much news.
let COMMON_NAME_WORDS = ["the", "first", "united", "american", "general", "national", "global", "international", "new"]

/// The page's layout for the window `model` is drawn in.
share fn page_layout(model: Model) -> PageLayout = {
    let (width, height) = model.size
    let inner_width = framed_row_width(width)
    let inner_rows = max(0, height - CHROME_ROWS - FRAME_ROWS)
    let side_width = if inner_width >= SIDE_BY_SIDE_FROM => SIDE_WIDTH else => 0
    let chart_width = if side_width > 0 => inner_width - side_width - SIDE_GAP else => inner_width
    let under = if side_width > 0 => 0 else => FIGURE_ROWS_UNDER
    { inner_width: inner_width, chart_width: chart_width, chart_rows: max(LEAST_CHART_ROWS, inner_rows - ROWS_ABOVE_CHART - ROWS_UNDER_CHART - under), side_width: side_width }
}

/// The chart's geometry on the page, for the quote it shows.
share fn page_chart_geometry(model: Model, quote: Quote) -> ChartGeometry = {
    let layout = page_layout(model)
    chart_geometry(quote, layout.chart_width, layout.chart_rows)
}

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
    let day_quote = model.quotes[symbol]
    let title = [(" " + symbol + " ", { fg: "focus", reverse: true, bold: true })] + (if day_quote == () => [] else => [("  " + day_quote.name, { fg: "heading", bold: true })])
    let facts = if day_quote == () => [] else => [(day_quote.exchange + " · " + state_words(day_quote.market_state), "muted")]
    let layout = page_layout(model)
    let body = if day_quote == () => [page_note(model, symbol)] else => page_body(model, symbol, day_quote, layout)
    framed("detail", title, facts, size, true, column(body, { width: layout.inner_width }), { context: "detail", label: symbol })
}

// No day's quote yet: say why and what to do.
fn page_note(model: Model, symbol: String) -> Map = {
    let problem = (model.quote_problems ?? #{})[symbol]
    let words = if problem != () => `Yahoo has no quote for ${symbol}: ${problem}. Press d to remove it, or esc to go back.`
        else => `Fetching ${symbol}'s quote… r fetches again.`
    text("detail:note", words, { style: if problem != () => "warn" else => "muted", wrap: true })
}

fn page_body(model: Model, symbol: String, day_quote: Quote, layout: PageLayout) -> [Map] = {
    let range = model.quote_range
    let quote = chart_quote(model, symbol, range)
    let chart = chart_block(model, symbol, quote, layout)
    let figures = figure_rows(model, day_quote, quote, if layout.side_width > 0 => layout.side_width else => layout.inner_width)
    let main = if layout.side_width == 0 => chart + [text("detail:gap:figures", "")] + figures_in_columns(figures, layout.inner_width)
        else => [row([
            column(chart, { width: layout.chart_width }),
            column(figures + [text("detail:gap:news", "")] + news_rows(model, symbol, day_quote, layout.side_width), { width: layout.side_width }),
        ], { gap: SIDE_GAP, width: "fill" })]
    [price_line(model, day_quote, layout.inner_width), text("detail:gap:1", ""), range_tabs(model, quote, layout.inner_width), text("detail:gap:2", "")] + main
}

fn price_line(model: Model, quote: Quote, width: Int) -> Map = {
    let direction = if quote.change > 0.0 => "ok" else if quote.change < 0.0 => "danger" else => "muted"
    let left = [(price_words(quote.price), { fg: "heading", bold: true }), (" " + quote.currency + "   ", "muted"),
        (signed_words(quote.change) + "  " + signed_percent_words(quote.change_percent), direction), ("  today", "muted")]
    let right = [("as of " + clock_words(quote.quote_time, model.offsets.local ?? 0), "muted")]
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
            let start = if quote.range == "1d" => quote.previous_close else => first(quote.points)
            let percent = if start == 0.0 => 0.0 else => change / start * 100.0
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
        else if contains(model.chart_loading, key) => (`Loading the ${label} chart…`, "muted")
        else if quote != () => (`Not enough prices for a ${label} chart yet.`, "muted")
        else => (`No ${label} chart yet. r fetches it.`, "muted")
    if note != () => return [box({ key: "detail:chart", width: "fill", height: layout.chart_rows + ROWS_UNDER_CHART }, [text("detail:chart:note", note[0], { style: note[1], wrap: true })])]
    let geometry = chart_geometry(quote, layout.chart_width, layout.chart_rows)
    let cursor = if model.chart_cursor == () => () else => clamp(model.chart_cursor, 0, len(quote.points) - 1)
    let lines = chart_rows(model, quote, geometry, cursor, "detail:chart")
    [box({ key: "detail:chart", dir: "column", on_click: "chart.cursor", on_wheel: "chart.cursor", width: "fill", height: layout.chart_rows + 2 }, lines), cursor_reading(model, quote, cursor, layout.chart_width)]
}

// The point under the cursor: when, the price, and the move to it from
// the range's start. With no cursor, how to bring one.
fn cursor_reading(model: Model, quote: Quote, cursor: Int | (), width: Int) -> Map = {
    if cursor == () => return rich([(", . or a click put a cursor on the chart", "muted")], { key: "detail:cursor", truncate: "end" })
    let price = quote.points[cursor]
    let start = if quote.range == "1d" => quote.previous_close else => first(quote.points)
    let moved = price - start
    let percent = if start == 0.0 => 0.0 else => moved / start * 100.0
    let moment = (quote.times ?? [])[cursor] ?? 0
    let when = if moment == 0 => "" else => moment_words(moment, quote.range, model.offsets.local ?? 0) + "   "
    let style = if moved > 0.0 => "ok" else if moved < 0.0 => "danger" else => "muted"
    rich(truncate_spans([(when, "fg"), (price_words(price), { fg: "heading", bold: true }), ("   " + signed_words(moved) + "  " + signed_percent_words(percent), style), (if quote.range == "1d" => "  from the last close" else => "  from the range's start", "muted")], width), { key: "detail:cursor" })
}

// The figures as (label, value) rows.
fn figure_rows(model: Model, day_quote: Quote, quote: Quote | (), width: Int) -> [Map] = {
    let direction = if day_quote.change > 0.0 => "ok" else if day_quote.change < 0.0 => "danger" else => "muted"
    let average = average_volume(quote)
    let bar_of = (low, high) => max(3, width - FIGURE_LABEL_WIDTH - text_width(price_words(low)) - text_width(price_words(high)) - 2)
    let figures = [
        ("Open", if (day_quote.open ?? 0.0) <= 0.0 => [("not given", "muted")] else => [(price_words(day_quote.open), "fg")]),
        ("Previous close", [(price_words(day_quote.previous_close), "fg")]),
        ("Day range", [(price_words(day_quote.day_low) + " ", "fg")] + range_bar(day_quote.day_low, day_quote.day_high, day_quote.price, bar_of(day_quote.day_low, day_quote.day_high), direction) + [(" " + price_words(day_quote.day_high), "fg")]),
        ("52 weeks", if day_quote.year_high <= 0.0 => [("not given", "muted")]
            else => [(price_words(day_quote.year_low) + " ", "fg")] + range_bar(day_quote.year_low, day_quote.year_high, day_quote.price, bar_of(day_quote.year_low, day_quote.year_high), direction) + [(" " + price_words(day_quote.year_high), "fg")]),
        ("Volume", [(if (day_quote.volume ?? 0) == 0 => "not given" else => volume_words(day_quote.volume), if (day_quote.volume ?? 0) == 0 => "muted" else => "fg")]),
    ] + (if average == () => [] else => [("Avg volume " + RANGE_LABELS[quote.range], [(volume_words(average), "fg")])])
    map(enumerate(figures), ((index, figure)) => rich(truncate_spans([(pad_right(figure[0], FIGURE_LABEL_WIDTH), "muted")] + figure[1], width), { key: "detail:figure:" + to_string(index) }))
}

// A day's volume averaged over a range of daily or longer steps.
fn average_volume(quote: Quote | ()) -> Int | () = {
    if quote == () || contains(["1d", "5d"], quote.range) => return ()
    let volumes = filter(quote.volumes ?? [], (volume) => volume > 0)
    if len(volumes) == 0 => () else => sum(volumes) / len(volumes)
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
    [memo("detail:news:memo", [model.items, symbol, quote.name, width, model.now / SECONDS_A_MINUTE], () => column(found_news_rows(model, symbol, quote, width), { key: "detail:news" }))]

fn found_news_rows(model: Model, symbol: String, quote: Quote, width: Int) -> [Map] = {
    let found = take(news_about(model, symbol, quote), MOST_NEWS)
    let heading = rich([("In the news", { fg: "heading", bold: true })], { key: "detail:news:heading" })
    if len(found) == 0 => return [heading, text("detail:news:none", "Nothing in today's news names " + symbol + ".", { style: "muted", wrap: true })]
    [heading] + map(enumerate(found), ((index, item)) =>
        rich(spans_with_right([(item.title, "fg")], [("  " + age_words(item.time, model.now), "muted")], width), { key: "detail:news:" + to_string(index), truncate: "end" }))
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
