//! chart_drawing: a symbol's price chart, laid out in cells. `draw_chart`
//! lays one out from what it is given: the
//! prices as a line, candles or bars against a scale at the left, the
//! lines across that say what a price means (the last close, the year's
//! high and low), studies over it, the volume under it on the same times,
//! a study's own pane, and the axis with the days something happened. A
//! day runs the length of its session, so how much is left shows.
//!
//! Only the price takes the colour of the move. A cursor, when there is
//! one, is a column of its own with the point under it lit; it is laid
//! over the drawn chart (`rows_with_cursor`), so moving it draws no chart
//! again, and the chart's geometry is shared with `update`, so a click
//! lands on the point drawn there.

use heddle { rich, pad_left, text_width, truncate }
use core.providers.quotes { Quote, price_words, day_shown, volume_words }
use core.chart { tick_words, time_label }
use core.canvas { Scale, Candle, scale_over, row_of, line_dots, dots_glyph, candle_column, bar_column, bar_rows, joined_candle }
use tui.frame { Span }

/// A line over a chart: its name, a value at each of the chart's points
/// (`()` where it has none) and its style.
share type ChartLine = { name: String, values: [Float | ()], style: Any }

/// A pane under the chart on its own scale: its lines, the levels marked
/// across it, and bars from zero (`[]` for none).
share type ChartPane = { name: String, low: Float, high: Float, lines: [ChartLine], guides: [Float], bars: [Float | ()] }

/// Something that happened at a point: the sign on the axis and what the
/// cursor says of it.
share type ChartMarker = { index: Int, sign: String, words: String }

/// What a chart shows: the prices and the stretch of time they span
/// (`()` to space them evenly), the room, how the price is drawn
/// (`"line"`, `"candles"` or `"bars"`), and what goes with it. With
/// `compares` every line is a percentage from the start.
share type ChartInput = {
    quote: Quote, span: (Int, Int) | (), width: Int, rows: Int, offset: Int,
    style: String, is_log: Bool, overlays: [ChartLine], compares: [ChartLine], pane: ChartPane | (), markers: [ChartMarker],
}

/// Where a chart's points sit: the scale labels' width, the plot's width
/// in cells, and each point's column in half cells.
share type ChartGeometry = { label_width: Int, plot_width: Int, columns: [Int] }

/// A chart laid out: its points, where they sit, its rows (the plot, the
/// volume, the pane), the axis with the times under it, and the lines
/// with a name, which the legend reads out.
share type ChartDrawing = { quote: Quote, geometry: ChartGeometry, rows: [[Span]], axis: [Span], times: [Span], markers: [ChartMarker], compares: [ChartLine], studied: [ChartLine] }

let TICKS_WANTED = 5
let TICK_ROWS_APART = 3
// The columns between a tick's label and the line: a space and the axis.
share let AXIS_COLUMNS = 2
let REFERENCE_LINE = "┈"
let CURSOR_LINE = "│"
let CURSOR_STYLE = { fg: "focus", bold: true }
// The volume's rows, by how tall the chart is: none on a short one.
let VOLUME_ROWS_BY_HEIGHT = [(20, 3), (11, 2)]
let LEAST_ROWS_FOR_PANE = 12
// A reference line is brought into the chart when it makes the scale at
// most this much taller, a study when it makes it at most twice as tall.
let REFERENCE_STRETCH = 0.15
let OVERLAY_STRETCH = 1.0

// ── laying out ──────────────────────────────────────────────────────

/// The chart `input` asks for.
share fn draw_chart(input: ChartInput) -> ChartDrawing = {
    let pane_rows = if input.pane == () || input.rows < LEAST_ROWS_FOR_PANE => 0 else => max(4, input.rows / 4)
    let volume_rows = if len(input.compares) > 0 || max([0] + input.quote.volumes) == 0 => 0
        else => (first(filter(VOLUME_ROWS_BY_HEIGHT, (step) => input.rows - pane_rows >= step[0])) ?? (0, 0))[1]
    let plot_rows = input.rows - pane_rows - volume_rows
    let references = references_of(input)
    let scale = scale_of(input, references, plot_rows)
    let label_of = (value) => tick_words(value, scale.step) + (if len(input.compares) > 0 => "%" else => "")
    let labels = map(scale.ticks, label_of)
    let label_width = max(map(labels, text_width) + (if pane_rows > 0 => [3] else => []))
    let plot_width = max(4, input.width - label_width - AXIS_COLUMNS)
    let geometry = { label_width: label_width, plot_width: plot_width, columns: point_columns(input, plot_width) }
    let label_at = fold(enumerate(scale.ticks), #{}, (placed, (index, tick)) => map_set(placed, to_string(row_of(scale, tick, plot_rows)), labels[index]))
    let plot = plot_cells(input, geometry, scale, references, plot_rows)
    let plotted = map(enumerate(plot), ((row, spans)) => labelled(label_at[to_string(row)], label_width, spans))
    let volume = if volume_rows == 0 => [] else => volume_spans(input.quote, geometry, volume_rows, label_width)
    let pane = if pane_rows == 0 => [] else => pane_spans(input.pane, geometry, pane_rows, label_width)
    { quote: input.quote, geometry: geometry, rows: plotted + volume + pane, axis: axis_spans(input, geometry), times: time_axis(input, geometry), markers: input.markers,
      compares: input.compares, studied: (if len(input.compares) > 0 => [] else => input.overlays) + (if input.pane == () => [] else => input.pane.lines) }
}

// A row: its label on the scale, the axis, and its cells.
fn labelled(label: String | (), label_width: Int, spans: [Span]) -> [Span] =
    [(pad_left(label ?? "", label_width), "muted"), (if label == () => " │" else => " ┤", "border")] + spans

// Each point's column, in half cells: by its time along the stretch the
// chart spans, or evenly.
fn point_columns(input: ChartInput, plot_width: Int) -> [Int] = {
    let last_column = plot_width * 2 - 1
    let count = len(input.quote.points)
    if input.span == () => return map(0..count, (index) => index * last_column / max(1, count - 1))
    let (from, to) = input.span
    map(input.quote.times, (moment) => clamp((moment - from) * last_column / max(1, to - from), 0, last_column))
}

/// The cell, counted from the line's left edge, that point `index` is
/// drawn in.
share fn cell_of_point(index: Int, geometry: ChartGeometry) -> Int = geometry.columns[index] / 2

/// The point drawn nearest `cell` from the line's left edge.
share fn point_at_cell(cell: Int, geometry: ChartGeometry) -> Int = {
    let wanted = cell * 2
    let distances = map(geometry.columns, (place) => math.abs(place - wanted))
    col.index_of(distances, min(distances)) ?? 0
}

// ── the scale and the lines across ──────────────────────────────────

type Reference = { value: Float, words: String }

// What the price is measured against: a day's chart the last close, and
// every chart the year's high and low where they are near.
fn references_of(input: ChartInput) -> [Reference] = {
    let quote = input.quote
    if len(input.compares) > 0 => return []
    let close = if quote.range == "1d" => [{ value: quote.previous_close, words: "last close " + price_words(quote.previous_close) }] else => []
    let year = filter([{ value: quote.year_high, words: "52-week high " + price_words(quote.year_high) }, { value: quote.year_low, words: "52-week low " + price_words(quote.year_low) }], (reference) => reference.value > 0.0)
    close + year
}

fn scale_of(input: ChartInput, references: [Reference], plot_rows: Int) -> Scale = {
    let quote = input.quote
    let is_compared = len(input.compares) > 0
    let has_range = input.style != "line" && !is_compared
    let own = if is_compared => known_values(flatten(map(input.compares, (line) => line.values)))
        else => (if has_range => quote.highs + quote.lows else => quote.points) + (if quote.range == "1d" => [quote.previous_close] else => [])
    let near = known_values(flatten(map(input.overlays, (line) => line.values)))
    let with_overlays = stretched(stretched((min(own), max(own)), if len(near) == 0 => min(own) else => min(near), OVERLAY_STRETCH), if len(near) == 0 => max(own) else => max(near), OVERLAY_STRETCH)
    let (low, high) = fold(references, with_overlays, (extent, reference) => stretched(extent, reference.value, REFERENCE_STRETCH))
    scale_over(low, high, min(TICKS_WANTED, max(2, plot_rows / TICK_ROWS_APART + 1)), input.is_log && !is_compared)
}

fn known_values(values: [Float | ()]) -> [Float] = filter(values, (value) => value != ())

// `extent` grown to hold `value`, unless that makes it more than
// `allowed` times itself taller.
fn stretched(extent: (Float, Float), value: Float, allowed: Float) -> (Float, Float) = {
    let (low, high) = extent
    let grown = math.max(high, value) - math.min(low, value) - (high - low)
    if grown > (high - low) * allowed => extent else => (math.min(low, value), math.max(high, value))
}

// ── the plot ────────────────────────────────────────────────────────

// The plot's rows as spans: the price over the studies over the lines
// across, a reference's words where its line has room for them.
fn plot_cells(input: ChartInput, geometry: ChartGeometry, scale: Scale, references: [Reference], rows: Int) -> [[Span]] = {
    let width = geometry.plot_width
    let inside = (value) => if value == () || value < scale.bottom || value > scale.top => () else => value
    let dots_of = (line) => line_dots(geometry.columns, map(line.values, inside), scale, width, rows)
    let is_compared = len(input.compares) > 0
    let lines = if is_compared => input.compares else => input.overlays
    let layers = map(lines, (line) => (dots_of(line), line.style))
    let direction = move_style(input.quote)
    let price_dots = if is_compared || input.style != "line" => [] else => line_dots(geometry.columns, input.quote.points, scale, width, rows)
    let candles = if is_compared || input.style == "line" => #{} else => candle_columns(input, geometry, scale, rows)
    let shown = filter(references, (reference) => reference.value >= scale.bottom && reference.value <= scale.top)
    let (bright_from, bright_to) = session_cells(input, geometry)
    map(0..rows, (row) => {
        let reference = first(filter(shown, (candidate) => row_of(scale, candidate.value, rows) == row))
        let cells = map(0..width, (cell) => {
            let place = row * width + cell
            let candle = candles[to_string(cell)]
            let dots = if len(price_dots) == 0 => 0 else => price_dots[place]
            if candle != () && candle.glyphs[row] != " " => (candle.glyphs[row], candle.style)
            else if dots != 0 => (dots_glyph(dots), if cell >= bright_from && cell <= bright_to => direction else => "muted")
            else => layer_cell(layers, place) ?? (if reference == () => (" ", ()) else => (REFERENCE_LINE, "border"))
        })
        joined_cells(if reference == () => cells else => with_words(cells, reference.words))
    })
}

// The uppermost study with dots in a cell, the first drawn on top.
fn layer_cell(layers: [([Int], Any)], place: Int) -> Span | () = {
    for (dots, style) in layers {
        if dots[place] != 0 => return (dots_glyph(dots[place]), style)
    }
    ()
}

// A reference's words set into the rightmost run of its line long enough
// for them; the line alone when nothing is.
fn with_words(cells: [Span], words: String) -> [Span] = {
    let letters = str.chars(" " + words + " ")
    let mut free = 0
    for back in 0..len(cells) {
        let at = len(cells) - 1 - back
        free = if cells[at][0] == REFERENCE_LINE => free + 1 else => 0
        if free == len(letters) => return take(cells, at) + map(letters, (letter) => (letter, "muted")) + skip(cells, at + len(letters))
    }
    cells
}

// The cells between a day's open and its close: the early and the late
// trading outside them are drawn quietly.
fn session_cells(input: ChartInput, geometry: ChartGeometry) -> (Int, Int) = {
    let session = input.quote.session
    if input.span == () || session == () => return (0, geometry.plot_width)
    let (from, to) = input.span
    let cell_of = (moment) => (moment - from) * (geometry.plot_width * 2 - 1) / max(1, to - from) / 2
    (cell_of(session.open), cell_of(session.close))
}

type CandleColumn = { glyphs: [String], style: String }

// The steps as candles or bars, by the cell they stand in. Steps closer
// than two cells are joined, so there is always air between two.
fn candle_columns(input: ChartInput, geometry: ChartGeometry, scale: Scale, rows: Int) -> Map<String, CandleColumn> = {
    let quote = input.quote
    let groups = fold(enumerate(geometry.columns), [], (grouped, (index, place)) => {
        let cell = place / 4 * 2
        let current = last(grouped)
        if current != () && current[0] == cell => col.set(grouped, len(grouped) - 1, (cell, current[1] + [index])) else => grouped + [(cell, [index])]
    })
    fold(groups, #{}, (drawn, (cell, indexes)) => {
        let pick = (values) => map(indexes, (index) => values[index])
        let candle = joined_candle(pick(quote.opens), pick(quote.highs), pick(quote.lows), pick(quote.points))
        let glyphs = if input.style == "candles" => candle_column(candle, scale, rows) else => bar_column(candle, scale, rows)
        map_set(drawn, to_string(cell), { glyphs: glyphs, style: if candle.close >= candle.open => "ok" else => "danger" })
    })
}

// Neighbouring cells in one style as one span.
fn joined_cells(cells: [Span]) -> [Span] = {
    let mut spans = []
    let mut run = []
    let mut run_style = ()
    for (glyph, style) in cells {
        if style != run_style && len(run) > 0 => {
            spans = spans + [(str.join(run, ""), run_style)]
            run = []
        }
        run = run + [glyph]
        run_style = style
    }
    if len(run) == 0 => spans else => spans + [(str.join(run, ""), run_style)]
}

// ── under the plot ──────────────────────────────────────────────────

// The volume as bars under the price; the cursor reads each one out.
fn volume_spans(quote: Quote, geometry: ChartGeometry, rows: Int, label_width: Int) -> [[Span]] = {
    let by_cell = values_by_cell(map(quote.volumes, to_float), geometry)
    let most = max(known_values(by_cell) + [1.0])
    let bars = bar_rows(map(by_cell, (value) => if value == () => () else => value / most), rows)
    map(enumerate(bars), ((row, glyphs)) => labelled((), label_width, [(str.join(glyphs, ""), "quiet")]))
}

// A value a cell: the average of the points in it. Where points are
// further apart than cells, each has its own cells and a gap before the
// next.
fn values_by_cell(values: [Float | ()], geometry: ChartGeometry) -> [Float | ()] = {
    let width = geometry.plot_width
    let cells = fold(enumerate(geometry.columns), #{}, (placed, (index, place)) => {
        let key = to_string(place / 2)
        if values[index] == () => placed else => map_set(placed, key, (placed[key] ?? []) + [values[index]])
    })
    let count = len(geometry.columns)
    let apart = if count < 2 => 1 else => max(1, (last(geometry.columns) - first(geometry.columns)) / 2 / (count - 1))
    let reach = max(1, apart - 1)
    let averages = map(0..width, (cell) => {
        let found = cells[to_string(cell)]
        if found == () => () else => sum(found) / to_float(len(found))
    })
    if reach == 1 => averages
    // the last point stands in the last cell, its bar cut short
    else => map(0..width, (cell) => first(filter(map(0..reach, (back) => if cell - back < 0 => () else => averages[cell - back]), (value) => value != ())))
}

// A study's pane: its name and levels at the axis, its bars and lines.
fn pane_spans(pane: ChartPane, geometry: ChartGeometry, rows: Int, label_width: Int) -> [[Span]] = {
    let width = geometry.plot_width
    let scale = { bottom: pane.low, top: pane.high, ticks: pane.guides, step: 1.0, is_log: false }
    let layers = map(pane.lines, (line) => (line_dots(geometry.columns, line.values, scale, width, rows), line.style))
    let guide_rows = map(pane.guides, (guide) => row_of(scale, guide, rows))
    let zero_row = row_of(scale, 0.0, rows)
    let bars = if len(pane.bars) == 0 => [] else => values_by_cell(pane.bars, geometry)
    map(0..rows, (row) => {
        let guide = col.index_of(guide_rows, row)
        let cells = map(0..width, (cell) => {
            let bar = if len(bars) == 0 => () else => bars[cell]
            let bar_row = if bar == () => -1 else => row_of(scale, bar, rows)
            let filled = bar != () && row >= min(bar_row, zero_row) && row <= max(bar_row, zero_row)
            layer_cell(layers, row * width + cell) ?? (if filled => ("▒", if bar >= 0.0 => "ok" else => "danger") else if guide != () => (REFERENCE_LINE, "border") else => (" ", ()))
        })
        let label = if guide == () => () else => truncate(tick_words(pane.guides[guide], guide_step(pane.guides)), label_width)
        labelled(label, label_width, joined_cells(cells))
    })
}

fn guide_step(guides: [Float]) -> Float = if len(guides) < 2 => 1.0 else if math.abs(guides[1] - guides[0]) >= 2.0 => 1.0 else => 0.01

// The bottom axis, with a sign where something happened.
fn axis_spans(input: ChartInput, geometry: ChartGeometry) -> [Span] = {
    let signs = fold(input.markers, #{}, (placed, marker) => map_set(placed, to_string(cell_of_point(marker.index, geometry)), marker.sign))
    let cells = map(0..geometry.plot_width, (cell) => {
        let sign = signs[to_string(cell)]
        if sign == () => ("─", "border") else => (sign, { fg: "accent", bold: true })
    })
    [(str.repeat(" ", geometry.label_width) + " └", "border")] + joined_cells(cells)
}

// The first, middle and last times, under where they fall.
fn time_axis(input: ChartInput, geometry: ChartGeometry) -> [Span] = {
    let times = input.quote.times
    // A quote cached before charts kept their times has none.
    if len(times) < 2 || first(times) == 0 => return [("", ())]
    let (from, middle, to) = if input.span == () => (first(times), times[len(times) / 2], last(times)) else => (input.span[0], (input.span[0] + input.span[1]) / 2, input.span[1])
    let label = (moment) => time_label(moment, input.quote.range, input.offset)
    let room = geometry.plot_width - text_width(label(from)) - text_width(label(to))
    let middle_room = room - text_width(label(middle))
    let between = if middle_room < 4 => str.repeat(" ", max(1, room))
        else => str.repeat(" ", middle_room / 2) + label(middle) + str.repeat(" ", middle_room - middle_room / 2)
    [(str.repeat(" ", geometry.label_width + AXIS_COLUMNS) + label(from) + between + label(to), "muted")]
}

// ── the cursor ──────────────────────────────────────────────────────

/// The chart's nodes: its rows with the cursor's column (and the one a
/// measure starts from) laid over them, the axis and the times.
share fn chart_nodes(drawing: ChartDrawing, cursor: Int | (), anchor: Int | (), key: String) -> [Map] = {
    let geometry = drawing.geometry
    let width = geometry.label_width + AXIS_COLUMNS + geometry.plot_width
    let points = filter([anchor, cursor], (point) => point != ())
    let places = map(points, (point) => geometry.label_width + AXIS_COLUMNS + cell_of_point(clamp(point, 0, len(geometry.columns) - 1), geometry))
    map(enumerate(drawing.rows), ((index, spans)) => rich(fold(places, spans, with_column_lit), { key: key + ":line:" + to_string(index), width: width }))
        + [rich(drawing.axis, { key: key + ":axis", truncate: "end" }), rich(drawing.times, { key: key + ":times", truncate: "end" })]
}

// `spans` with the cell at `place` lit: the cursor's line, or what is
// drawn there in the cursor's colour.
fn with_column_lit(spans: [Span], place: Int) -> [Span] = {
    let mut lit = []
    let mut start = 0
    for (words, style) in spans {
        let length = str.length(words)
        if place < start || place >= start + length => { lit = lit + [(words, style)] } else => {
            let at = place - start
            let glyph = str.substring(words, at, at + 1)
            let is_empty = glyph == " " || glyph == REFERENCE_LINE
            let pieces = [(str.substring(words, 0, at), style), (if is_empty => CURSOR_LINE else => glyph, if is_empty => "border" else => CURSOR_STYLE), (str.substring(words, at + 1, length), style)]
            lit = lit + filter(pieces, (piece) => piece[0] != "")
        }
        start = start + length
    }
    lit
}

// ── what the price did ──────────────────────────────────────────────

/// Which way the price went over the chart's range, as a colour: a day
/// against the previous close, a longer range from its first point.
share fn move_style(quote: Quote) -> String = direction_style(period_change(quote))

/// The colour of a rise, a fall, or neither.
share fn direction_style(change: Float) -> String = if change > 0.0 => "ok" else if change < 0.0 => "danger" else => "muted"

/// What the price did over the chart's range.
share fn period_change(quote: Quote) -> Float =
    if quote.range == "1d" || len(quote.points) == 0 => quote.change else => quote.price - first(quote.points)

/// The price a range is measured from: a day's last close, a longer
/// range's first price.
share fn range_start(quote: Quote) -> Float = if quote.range == "1d" || len(quote.points) == 0 => quote.previous_close else => first(quote.points)

/// A plain chart of `quote`: a line, with no study and no comparison.
share fn plain_input(quote: Quote, width: Int, rows: Int, offset: Int) -> ChartInput = {
    let (shown, span) = (if quote.range == "1d" => day_shown(quote) else => ()) ?? (quote, ())
    { quote: shown, span: span, width: width, rows: rows, offset: offset, style: "line", is_log: false, overlays: [], compares: [], pane: (), markers: [] }
}
