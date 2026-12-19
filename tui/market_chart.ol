//! market_chart: the chart of a symbol's page: how much room it has, what
//! goes on it, and the drawing the model keeps. The chart is laid out when
//! something it shows changes and kept until then, so the cursor moves
//! over a drawing that is there already.

use core.market_data { index_at }
use core.providers.quotes { Quote, MarketEvent, day_shown, price_words }
use core.times { local_day_number }
use tui.chart_drawing { ChartInput, ChartDrawing, ChartMarker, draw_chart, plain_input }
use tui.frame { framed_row_width }
use tui.market_company { page_quarters }
use tui.market_notes { notes_of }
use tui.market_compare { compared_lines }
use tui.market_state { data_of }
use tui.market_studies { study_drawing }
use tui.model { Model, chart_quote }
use tui.plan { FRAME_ROWS, CHROME_ROWS }

/// Where the page puts things, in cells: the width inside the frame, the
/// rows inside it, the chart's width and rows, and the side column's
/// width (0 when the figures go under the chart).
share type PageLayout = { inner_width: Int, inner_rows: Int, chart_width: Int, chart_rows: Int, side_width: Int, figure_rows: Int }

// From this inner width the figures and the news sit beside the chart.
let SIDE_BY_SIDE_FROM = 96
let SIDE_WIDTH = 36
/// The cells between the chart and the figures beside it.
share let SIDE_GAP = 3
// Rows above the chart: the price, a gap, the range tabs, what is drawn
// over the chart; under it: the axis, the times and the cursor's reading.
let ROWS_ABOVE_CHART = 4
/// The rows under the chart: the axis, the times and the cursor's reading.
share let ROWS_UNDER_CHART = 3
// The figures' rows under the chart when there is no room beside it: the
// price's and, in a tall window, the company's.
let FIGURE_ROWS_UNDER = 4
let MORE_FIGURE_ROWS_UNDER = 7
let MORE_FIGURES_FROM = 30
let LEAST_CHART_ROWS = 4
// A page with fewer rows than this has the price, the ranges and the
// chart alone.
let FULL_PAGE_FROM = 11

/// Whether the page has room for more than the price, the ranges and the
/// chart.
share fn is_full_page(layout: PageLayout) -> Bool = layout.inner_rows >= FULL_PAGE_FROM

/// The page's layout for the window `model` is drawn in.
share fn page_layout(model: Model) -> PageLayout = {
    let (width, height) = model.size
    let inner_width = framed_row_width(width)
    let inner_rows = max(0, height - CHROME_ROWS - FRAME_ROWS)
    let side_width = if inner_width >= SIDE_BY_SIDE_FROM => SIDE_WIDTH else => 0
    let chart_width = if side_width > 0 => inner_width - side_width - SIDE_GAP else => inner_width
    // A gap goes with the figures under the chart.
    if inner_rows < FULL_PAGE_FROM => return { inner_width: inner_width, inner_rows: inner_rows, chart_width: inner_width, chart_rows: max(1, inner_rows - 2 - ROWS_UNDER_CHART), side_width: 0, figure_rows: 0 }
    let wanted_rows = if side_width > 0 => inner_rows else if inner_rows >= MORE_FIGURES_FROM => MORE_FIGURE_ROWS_UNDER else => FIGURE_ROWS_UNDER
    let figure_rows = if side_width > 0 => wanted_rows else => clamp(inner_rows - ROWS_ABOVE_CHART - ROWS_UNDER_CHART - LEAST_CHART_ROWS - 1, 0, wanted_rows)
    let under = if side_width > 0 || figure_rows == 0 => 0 else => figure_rows + 1
    { inner_width: inner_width, inner_rows: inner_rows, chart_width: chart_width, chart_rows: max(LEAST_CHART_ROWS, inner_rows - ROWS_ABOVE_CHART - ROWS_UNDER_CHART - under), side_width: side_width, figure_rows: figure_rows }
}

/// The lines a tab other than the chart shows at once, under the price
/// and a gap.
share fn page_rows_shown(model: Model) -> Int = max(1, page_layout(model).inner_rows - 2)

/// `model` with its page's chart laid out for what it shows now.
share fn with_drawing(model: Model) -> Model = {
    if model.mode != "detail" => return model
    let symbol = model.detail_symbol
    let quote = chart_quote(model, symbol, model.quote_range)
    let key = drawing_key(model, symbol, quote)
    if key == model.market.drawing_key => return model
    let drawing = if quote == () || len(quote.points) < 2 => () else => draw_chart(chart_input(model, symbol, quote))
    { ...model, market: { ...model.market, drawing: drawing, drawing_key: key } }
}

// What the drawing depends on. A quote is told from the next by when it
// was fetched, so no prices are compared.
fn drawing_key(model: Model, symbol: String | (), quote: Quote | ()) -> [Any] = [
    symbol, model.quote_range, if quote == () => () else => (quote.fetched_at, len(quote.points), quote.price), page_layout(model), model.market.view, model.offsets.local, model.market.notes[symbol ?? ""],
    map(["history ", "earnings ", "financials "], (kind) => (model.market.data[kind + (symbol ?? "")] ?? { fetched_at: 0 }).fetched_at),
    map(model.market.view.compares, (other) => (chart_quote(model, other, model.quote_range) ?? { fetched_at: 0 }).fetched_at),
]

// The chart as the page's view asks for it.
fn chart_input(model: Model, symbol: String, quote: Quote) -> ChartInput = {
    let layout = page_layout(model)
    let view = model.market.view
    let plain = plain_input(quote, layout.chart_width, layout.chart_rows, model.offsets.local ?? 0)
    let studied = study_drawing(view.study, plain.quote, data_of(model.market, "history", symbol))
    let turns = placed_markers(studied.turns, plain.quote, model.offsets.local ?? 0, (turn) => ("×", turn.words))
    let events = if view.shows_events => event_markers(model, symbol, plain.quote) + report_markers(model, symbol, plain.quote) + note_markers(model, symbol, plain.quote) else => []
    { ...plain, style: view.style, is_log: view.is_log, overlays: studied.overlays, pane: studied.pane, compares: compared_lines(model, symbol, plain.quote), markers: events + turns }
}

// What you wrote, on the days it is about.
fn note_markers(model: Model, symbol: String, shown: Quote) -> [ChartMarker] =
    placed_markers(notes_of(model, symbol), shown, model.offsets.local ?? 0, (note) => ("N", note.words))

// The company's reports, on the days they came out.
fn report_markers(model: Model, symbol: String, shown: Quote) -> [ChartMarker] = {
    let reported = filter(page_quarters(model, symbol), (quarter) => quarter.reported_at != ())
    let happenings = map(reported, (quarter) => { time: quarter.reported_at, value: quarter.value })
    placed_markers(happenings, shown, model.offsets.local ?? 0, (report) => ("E", `reported ${str.fixed(report.value, 2)} a share`))
}

let EVENT_SIGNS = #{ "dividend": "D", "split": "S" }

// What happened to the share in the chart's range, at the points it
// happened on.
fn event_markers(model: Model, symbol: String, shown: Quote) -> [ChartMarker] = {
    let history = data_of(model.market, "history", symbol)
    let events = if history == () => shown.events else => history.events
    placed_markers(events, shown, model.offsets.local ?? 0, (event) => (EVENT_SIGNS[event.kind] ?? "•", event_words(event)))
}

/// The sign and the words of something that happened.
share type Teller = (Any) -> (String, String)

/// `happenings` (each with a `time`) as markers on the points of `shown`,
/// `said(each)` answering the sign and the words. One before the first
/// point or after the last day is left out.
share fn placed_markers(happenings: [Any], shown: Quote, offset: Int, said: Teller) -> [ChartMarker] = {
    let times = shown.times
    if len(times) == 0 => return []
    let first_day = local_day_number(first(times), offset)
    let last_day = local_day_number(last(times), offset)
    let within = filter(happenings, (each) => local_day_number(each.time, offset) >= first_day && (each.time <= last(times) || local_day_number(each.time, offset) <= last_day))
    map(within, (each) => {
        let (sign, words) = said(each)
        { index: clamp(index_at(times, each.time), 0, len(times) - 1), sign: sign, words: words }
    })
}

/// A dividend or a split in words.
share fn event_words(event: MarketEvent) -> String = match event.kind {
    "dividend" => "dividend " + price_words(event.amount),
    "split" => "split " + event.words,
    _ => event.words,
}
