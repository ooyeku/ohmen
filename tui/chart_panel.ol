//! chart_panel: a symbol's price chart, and the Markets layout's panel
//! that shows one. The line is drawn in braille against a scale of round
//! ticks on the left and the times along the bottom; only the line takes
//! the colour of the move over the range. A day's chart has the previous
//! close as a faint line across. A cursor, when there is one, is a
//! column of its own with the point under it lit; the chart's geometry
//! is shared with `update`, so a click lands on the point drawn there.

use heddle { column, text, rich, pad_left, text_width }
use core.providers.quotes { Quote, price_words, signed_words, signed_percent_words, braille_chart, QUOTE_RANGES, RANGE_LABELS }
use core.chart { nice_ticks, tick_words, time_label }
use core.times { clock_words }
use tui.model { Model, chart_quote }
use tui.frame { Span, framed, framed_row_width, spans_with_right }
use tui.plan { FRAME_ROWS }

// Rows above the line (name, price, a gap) and below it (the axis, its
// times, a gap, the day's range).
let FACT_ROWS = 3
let AXIS_ROWS = 4
let LEAST_CHART_ROWS = 3
let TICKS_WANTED = 5
let TICK_ROWS_APART = 3
// The columns between a tick's label and the line: a space and the axis.
let AXIS_COLUMNS = 2
let CLOSE_LINE = "┈"
let CURSOR_LINE = "│"
let CURSOR_STYLE = { fg: "focus", bold: true }

/// Where a chart's line sits: the ticks and the scale's ends, the
/// labels' width, and the line's width and rows in cells.
share type ChartGeometry = { ticks: [Float], bottom: Float, top: Float, step: Float, label_width: Int, plot_width: Int, rows: Int }

/// The geometry of `quote`'s chart in `width` cells and `rows` rows. A
/// day's scale takes in the previous close, so its line is on the chart.
share fn chart_geometry(quote: Quote, width: Int, rows: Int) -> ChartGeometry = {
    let with_close = if quote.range == "1d" => quote.points + [quote.previous_close] else => quote.points
    let ticks = nice_ticks(min(with_close), max(with_close), min(TICKS_WANTED, max(2, rows / TICK_ROWS_APART + 1)))
    let step = if len(ticks) > 1 => ticks[1] - ticks[0] else => 1.0
    let label_width = fold(map(ticks, (tick) => tick_words(tick, step)), 0, (widest, label) => max(widest, text_width(label)))
    { ticks: ticks, bottom: first(ticks) ?? min(with_close), top: last(ticks) ?? max(with_close), step: step, label_width: label_width,
      plot_width: max(4, width - label_width - AXIS_COLUMNS), rows: rows }
}

/// The cell, counted from the line's left edge, that point `index` of
/// `count` is drawn in.
share fn cell_of_point(index: Int, count: Int, geometry: ChartGeometry) -> Int = {
    let columns = geometry.plot_width * 2
    (index * (columns - 1) / max(1, count - 1)) / 2
}

/// The point drawn at `cell` from the line's left edge, of `count`.
share fn point_at_cell(cell: Int, count: Int, geometry: ChartGeometry) -> Int = {
    let columns = geometry.plot_width * 2
    let column = clamp(cell * 2, 0, columns - 1)
    clamp(to_int(math.round(to_float(column * (count - 1)) / to_float(max(1, columns - 1)))), 0, max(0, count - 1))
}

/// Which way the price went over the chart's range, as a colour: a day
/// against the previous close, a longer range from its first point.
share fn move_style(quote: Quote) -> String = {
    let moved = period_change(quote)
    if moved > 0.0 => "ok" else if moved < 0.0 => "danger" else => "muted"
}

/// What the price did over the chart's range.
share fn period_change(quote: Quote) -> Float =
    if quote.range == "1d" || len(quote.points) == 0 => quote.change else => quote.price - first(quote.points)

/// The chart's rows: the line with its scale, then the bottom axis and
/// the times under it. `cursor` is the point the cursor is on, or `()`.
share fn chart_rows(model: Model, quote: Quote, geometry: ChartGeometry, cursor: Int | (), key: String) -> [Map] = {
    let direction = move_style(quote)
    let lines = braille_chart(quote.points, geometry.plot_width, geometry.rows, (geometry.bottom, geometry.top))
    let row_of = (value) => to_int(math.round((geometry.top - value) / math.max(geometry.top - geometry.bottom, 0.000001) * to_float(geometry.rows - 1)))
    let tick_rows = map(geometry.ticks, row_of)
    let close_row = if quote.range == "1d" => row_of(quote.previous_close) else => -1
    let cursor_cell = if cursor == () => -1 else => cell_of_point(cursor, len(quote.points), geometry)
    let labels = map(geometry.ticks, (tick) => tick_words(tick, geometry.step))
    let body = map(enumerate(lines), ((index, line)) => {
        let tick_index = first(filter(0..len(geometry.ticks), (candidate) => tick_rows[candidate] == index))
        let label = if tick_index == () => str.repeat(" ", geometry.label_width) else => pad_left(labels[tick_index], geometry.label_width)
        let axis = if tick_index == () => " │" else => " ┤"
        rich([(label, "muted"), (axis, "border")] + line_spans(line, direction, index == close_row, cursor_cell), { key: key + ":line:" + to_string(index), width: geometry.label_width + AXIS_COLUMNS + geometry.plot_width })
    })
    let axis_line = str.repeat(" ", geometry.label_width) + " └" + str.repeat("─", geometry.plot_width)
    let times = time_axis(model, quote, geometry.label_width + AXIS_COLUMNS, geometry.plot_width)
    body + [text(key + ":axis", axis_line, { style: "border", truncate: "end" }), rich(times, { key: key + ":times", truncate: "end" })]
}

// A row of the line as spans: the dots in the move's colour, the close
// line where it runs, the cursor's column lit.
fn line_spans(line: String, direction: String, on_close_row: Bool, cursor_cell: Int) -> [Span] = {
    let mut spans = []
    let mut run = ""
    let mut run_style = ()
    for (cell, glyph) in enumerate(str.graphemes(line)) {
        let is_dot = glyph != " "
        let (piece, style) = if cell == cursor_cell => (if is_dot => glyph else => CURSOR_LINE, if is_dot => CURSOR_STYLE else => "border")
            else if is_dot => (glyph, direction)
            else if on_close_row => (CLOSE_LINE, "border")
            else => (" ", ())
        if style == run_style => { run = run + piece } else => {
            if run != "" => { spans = spans + [(run, run_style)] }
            run = piece
            run_style = style
        }
    }
    if run == "" => spans else => spans + [(run, run_style)]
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
    let plot = chart_rows(model, quote, chart_geometry(quote, inner_width, chart_height), (), "chart")
    let ranges_line = `day ${price_words(quote.day_low)} – ${price_words(quote.day_high)}     52 weeks ${price_words(quote.year_low)} – ${price_words(quote.year_high)}`
    let footer = [text("chart:gap:2", ""), text("chart:range", ranges_line, { style: "muted", truncate: "end" })]
    framed("chart", title, range_spans, size, focused, column(facts + plot + footer, { width: inner_width }), { label: "Chart" })
}
