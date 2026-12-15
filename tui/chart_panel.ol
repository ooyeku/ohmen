//! chart_panel: one symbol's chart, framed like the other panels. Its
//! name, price and move over the range at the top; the line in braille
//! against a scale of round ticks on the left and the times along the
//! bottom; the day's and the year's range under it. Only the line takes
//! the move's colour.

use heddle { column, text, rich, pad_left, text_width }
use core.providers.quotes { Quote, price_words, signed_words, signed_percent_words, braille_chart, QUOTE_RANGES }
use core.chart { nice_ticks, tick_words, time_label }
use core.times { clock_words }
use tui.model { Model }
use tui.frame { Span, framed, framed_row_width, spans_with_right }
use tui.plan { FRAME_ROWS }

// Rows above the line (name, price, ranges, a gap) and below it (the
// axis, its times, a gap, the day's range).
let FACT_ROWS = 4
let AXIS_ROWS = 4
let LEAST_CHART_ROWS = 3
let TICKS_WANTED = 5
let TICK_ROWS_APART = 3

/// The chart panel for `symbol`'s quote (or a note when there is none),
/// `size` cells big. `focused` lights its frame.
share fn draw_chart_panel(model: Model, symbol: String | (), quote: Quote | (), size: (Int, Int), focused: Bool, context: String | () = ()) -> Map = {
    let (width, height) = size
    let inner_width = max(10, framed_row_width(width))
    let options = { context: context, label: "Chart" }
    let name = if symbol == () => "Chart" else => symbol
    let title = if focused => [(" " + name + " ", { fg: "focus", reverse: true, bold: true })] else => [(name, { fg: "heading", bold: true })]
    let range_spans = flatten(map(enumerate(QUOTE_RANGES), ((index, range)) =>
        (if index == 0 => [] else => [(" ", ())]) + [(range, if range == model.quote_range => { fg: "fg", underline: true } else => "muted")]))
    if quote == () || len(quote.points) < 2 => {
        let note = if symbol == () => "Pick a symbol in Markets." else => "No chart for this range yet."
        return framed(context ?? "chart", title, range_spans, size, focused, column([text("chart:empty", note, { style: "muted", truncate: "end" })], { width: inner_width }), options)
    }
    let direction = if quote.change > 0.0 => "ok" else if quote.change < 0.0 => "danger" else => "muted"
    let as_of = "as of " + clock_words(quote.quote_time, model.offsets.local ?? 0)
    let facts = [
        rich(spans_with_right([(quote.name, { fg: "heading", bold: true })], [(quote.exchange, "muted")], inner_width), { key: "chart:name", truncate: "end" }),
        rich(spans_with_right([(price_words(quote.price) + " " + quote.currency + "   ", "fg"), (signed_words(quote.change) + "  " + signed_percent_words(quote.change_percent), direction)], [(as_of, "muted")], inner_width), { key: "chart:price", truncate: "end" }),
        text("chart:gap", ""),
    ]
    let chart_rows = max(LEAST_CHART_ROWS, height - FRAME_ROWS - FACT_ROWS - AXIS_ROWS)
    let plot = plot_lines(model, quote, inner_width, chart_rows, direction)
    let ranges_line = `day ${price_words(quote.day_low)} – ${price_words(quote.day_high)}     52 weeks ${price_words(quote.year_low)} – ${price_words(quote.year_high)}`
    let footer = [text("chart:gap:2", ""), text("chart:range", ranges_line, { style: "muted", truncate: "end" })]
    framed(context ?? "chart", title, range_spans, size, focused, column(facts + plot + footer, { width: inner_width }), options)
}

// The line with its scale: each row a tick's label (where a tick falls)
// and an axis, then the bottom axis and the times under it.
fn plot_lines(model: Model, quote: Quote, width: Int, rows: Int, direction: String) -> [Map] = {
    let low = min(quote.points)
    let high = max(quote.points)
    let ticks = nice_ticks(low, high, min(TICKS_WANTED, max(2, rows / TICK_ROWS_APART + 1)))
    let step = if len(ticks) > 1 => ticks[1] - ticks[0] else => 1.0
    let bottom = first(ticks) ?? low
    let top = last(ticks) ?? high
    let labels = map(ticks, (tick) => tick_words(tick, step))
    let label_width = fold(labels, 0, (widest, label) => max(widest, text_width(label)))
    let plot_width = max(4, width - label_width - 2)
    let lines = braille_chart(quote.points, plot_width, rows, (bottom, top))
    // The row each tick sits on, top row 0.
    let tick_rows = map(ticks, (tick) => to_int(math.round((top - tick) / math.max(top - bottom, 0.000001) * to_float(rows - 1))))
    let body = map(enumerate(lines), ((index, line)) => {
        let tick_index = first(filter(0..len(ticks), (candidate) => tick_rows[candidate] == index))
        let label = if tick_index == () => str.repeat(" ", label_width) else => pad_left(labels[tick_index], label_width)
        let axis = if tick_index == () => " │" else => " ┤"
        rich([(label, "muted"), (axis, "border"), (line, direction)], { key: "chart:line:" + to_string(index) })
    })
    let axis_line = str.repeat(" ", label_width) + " └" + str.repeat("─", plot_width)
    let times = time_axis(model, quote, label_width + 2, plot_width)
    body + [text("chart:axis", axis_line, { style: "border", truncate: "end" }), rich(times, { key: "chart:times", truncate: "end" })]
}

// The first, middle and last points' times, under where they fall.
fn time_axis(model: Model, quote: Quote, indent: Int, plot_width: Int) -> [Span] = {
    // A quote cached before charts kept their times has none.
    let times = quote.times ?? []
    if len(times) < 2 || first(times) == 0 => return [("", ())]
    let offset = model.offsets.local ?? 0
    let first_label = time_label(first(times), quote.range, offset)
    let middle_label = time_label(times[len(times) / 2], quote.range, offset)
    let last_label = time_label(last(times), quote.range, offset)
    let room = plot_width - text_width(first_label) - text_width(last_label)
    let middle_room = room - text_width(middle_label)
    if middle_room < 4 => [(str.repeat(" ", indent) + first_label + str.repeat(" ", max(1, room)) + last_label, "muted")]
    else => [(str.repeat(" ", indent) + first_label + str.repeat(" ", middle_room / 2) + middle_label + str.repeat(" ", middle_room - middle_room / 2) + last_label, "muted")]
}
