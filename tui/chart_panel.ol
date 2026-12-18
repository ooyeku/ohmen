//! chart_panel: the Markets layout's panel with the selected symbol's
//! chart (tui/chart_drawing.ol draws it), its price above and the day's
//! and the year's range under it.

use heddle { column, text, rich }
use core.providers.quotes { price_words, signed_words, signed_percent_words, QUOTE_RANGES, RANGE_LABELS }
use core.times { clock_words }
use tui.chart_drawing { draw_chart, chart_nodes, plain_input, move_style }
use tui.model { Model, chart_quote }
use tui.frame { framed, framed_row_width, spans_with_right }
use tui.plan { FRAME_ROWS }

// Rows above the line (name, price, a gap) and below it (the axis, its
// times, a gap, the day's range).
let FACT_ROWS = 3
let AXIS_ROWS = 4
let LEAST_CHART_ROWS = 3

/// The Markets layout's chart panel for `symbol` (or a note when there
/// is none), `size` cells big.
share fn draw_chart_panel(model: Model, symbol: String | (), size: (Int, Int), focused: Bool) -> Map = {
    let (width, height) = size
    let inner_width = max(10, framed_row_width(width))
    let quote = chart_quote(model, symbol, model.quote_range)
    let name = if symbol == () => "Chart" else => symbol
    let title = [(name, { fg: "heading", bold: true })]
    let range_spans = flatten(map(enumerate(QUOTE_RANGES), ((index, range)) =>
        (if index == 0 => [] else => [(" ", ())]) + [(RANGE_LABELS[range], if range == model.quote_range => { fg: "fg", underline: true } else => "muted")]))
    if quote == () || len(quote.points) < 2 => {
        let note = if symbol == () => "Pick a symbol in Markets." else => "No chart for this range yet."
        return framed("chart", title, range_spans, size, focused, column([text("chart:empty", note, { style: "muted", truncate: "end" })], { width: inner_width }), { label: "Chart" })
    }
    let direction = move_style(quote)
    let as_of = "as of " + clock_words(quote.quote_time, model.offsets.local ?? 0)
    let facts = [
        rich(spans_with_right([(quote.name, { fg: "heading", bold: true })], [(quote.exchange, "muted")], inner_width), { key: "chart:name", truncate: "end" }),
        rich(spans_with_right([(price_words(quote.price) + " " + quote.currency + "   ", "fg"), (signed_words(quote.change) + "  " + signed_percent_words(quote.change_percent), direction)], [(as_of, "muted")], inner_width), { key: "chart:price", truncate: "end" }),
        text("chart:gap", ""),
    ]
    let chart_height = max(LEAST_CHART_ROWS, height - FRAME_ROWS - FACT_ROWS - AXIS_ROWS)
    let plot = chart_nodes(draw_chart(plain_input(quote, inner_width, chart_height, model.offsets.local ?? 0)), (), (), "chart")
    let ranges_line = `day ${price_words(quote.day_low)} – ${price_words(quote.day_high)}     52 weeks ${price_words(quote.year_low)} – ${price_words(quote.year_high)}`
    let footer = [text("chart:gap:2", ""), text("chart:range", ranges_line, { style: "muted", truncate: "end" })]
    framed("chart", title, range_spans, size, focused, column(facts + plot + footer, { width: inner_width }), { label: "Chart" })
}
