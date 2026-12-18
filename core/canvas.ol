//! canvas: the cells of a price chart. A line is drawn in braille, two dots
//! across and four up in a cell; candles and bars take a cell across and
//! half a cell up; volume is bars in eighths of a cell. Where a price
//! falls is a scale's business, straight or logarithmic. Pure: numbers
//! in, glyphs out; the colours are the caller's.

use core.chart { nice_ticks, tick_words }

/// A chart's scale: the prices at its bottom and top, the round ticks
/// between them, the step their labels are written to, and whether equal
/// heights are equal percentages (`is_log`) or equal amounts.
share type Scale = { bottom: Float, top: Float, ticks: [Float], step: Float, is_log: Bool }

let BRAILLE_BASE = 10240
// The dot bits of a braille cell's left and right column, top to bottom.
let LEFT_DOTS = [1, 2, 4, 64]
let RIGHT_DOTS = [8, 16, 32, 128]
let DOTS_A_CELL = 4
let EIGHTHS = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
// On a log scale that spans this many times its bottom, the ticks are
// 1, 2 and 5 times powers of ten; under it, round amounts still suit.
let DECADE_TICKS_FROM = 4.0
let DECADE_STEPS = [1.0, 2.0, 5.0]

/// A scale from `low` to `high`, which fill its height, with about
/// `count` round ticks between them.
share fn scale_over(low: Float, high: Float, count: Int, is_log: Bool = false) -> Scale = {
    let logs = is_log && low > 0.0
    if logs && high / low >= DECADE_TICKS_FROM => {
        let ticks = filter(decade_ticks(low, high), (tick) => tick >= low && tick <= high)
        return { bottom: low, top: high, ticks: ticks, step: first(ticks) ?? 1.0, is_log: true }
    }
    let round = nice_ticks(low, high, count)
    let inside = ticks_inside(round, low, high)
    // Few round amounts fall between two close prices: look for finer ones.
    let ticks = if len(inside) >= LEAST_TICKS => inside else => ticks_inside(nice_ticks(low, high, count * 2), low, high)
    if len(ticks) < LEAST_TICKS => return { bottom: first(round), top: last(round), ticks: round, step: round[1] - round[0], is_log: logs && first(round) > 0.0 }
    { bottom: low, top: high, ticks: ticks, step: ticks[1] - ticks[0], is_log: logs }
}

let LEAST_TICKS = 2

fn ticks_inside(ticks: [Float], low: Float, high: Float) -> [Float] = filter(ticks, (tick) => tick >= low && tick <= high)

fn decade_ticks(low: Float, high: Float) -> [Float] = {
    let from = to_int(math.floor(math.log10(low)))
    let to = to_int(math.ceil(math.log10(high)))
    let all_ticks = flatten(map(from..(to + 1), (power) => map(DECADE_STEPS, (step) => step * math.pow(10.0, to_float(power)))))
    filter(all_ticks, (tick) => tick >= low * 0.8 && tick <= high * 1.25)
}

/// Where `value` falls on `scale`, 0.0 at the bottom and 1.0 at the top.
share fn height_of(scale: Scale, value: Float) -> Float = {
    let place = if scale.is_log => math.ln(math.max(value, 0.000001)) else => value
    let bottom = if scale.is_log => math.ln(scale.bottom) else => scale.bottom
    let top = if scale.is_log => math.ln(scale.top) else => scale.top
    if top - bottom <= 0.0 => 0.5 else => (place - bottom) / (top - bottom)
}

/// The row, from the top, that `value` falls in of `rows`.
share fn row_of(scale: Scale, value: Float, rows: Int) -> Int = {
    let dots_tall = rows * DOTS_A_CELL
    (dots_tall - 1 - dot_of(scale, value, rows)) / DOTS_A_CELL
}

fn dot_of(scale: Scale, value: Float, rows: Int) -> Int = {
    let dots_tall = rows * DOTS_A_CELL
    clamp(to_int(math.round(height_of(scale, value) * to_float(dots_tall - 1))), 0, dots_tall - 1)
}

/// The dots of a line through `values`, each at its dot column in
/// `columns` (two a cell, ascending): a number a cell, row by row from
/// the top, 0 where the line does not pass. A value of `()` is a gap.
share fn line_dots(columns: [Int], values: [Float | ()], scale: Scale, width: Int, rows: Int) -> [Int] = {
    let dots_tall = rows * DOTS_A_CELL
    let mut cells = map(0..(width * rows), (unused) => 0)
    let mut previous = ()
    for (index, value) in enumerate(values) {
        if value == () => { previous = () } else => {
            let column = columns[index]
            let height = dot_of(scale, value, rows)
            let (from_column, from_height) = previous ?? (column, height)
            let span = max(1, column - from_column)
            let mut lower = from_height
            for step_column in (if column == from_column => column else => from_column + 1)..(column + 1) {
                let reached = if step_column == column => height else => from_height + (height - from_height) * (step_column - from_column) / span
                let dots = if step_column % 2 == 0 => LEFT_DOTS else => RIGHT_DOTS
                // A step between columns is a stroke, so the line stays joined.
                for dot in min(lower, reached)..(max(lower, reached) + 1) {
                    let from_top = dots_tall - 1 - dot
                    let cell = from_top / DOTS_A_CELL * width + step_column / 2
                    cells = col.set(cells, cell, cells[cell] | dots[from_top % DOTS_A_CELL])
                }
                lower = reached
            }
            previous = (column, height)
        }
    }
    cells
}

/// The glyph of a cell's dots.
share fn dots_glyph(dots: Int) -> String = if dots == 0 => " " else => str.from_char_code(BRAILLE_BASE + dots)

/// What one candle covers: the prices it opened, peaked, bottomed and
/// closed at.
share type Candle = { open: Float, high: Float, low: Float, close: Float }

/// Steps joined into one candle: the first's open, the last's close, the
/// highest high and the lowest low.
share fn joined_candle(opens: [Float], highs: [Float], lows: [Float], closes: [Float]) -> Candle =
    { open: first(opens), high: max(highs), low: min(lows), close: last(closes) }

/// A candle's column of `rows` cells, top first: a thin line for the
/// range and a thick one between the open and the close.
share fn candle_column(candle: Candle, scale: Scale, rows: Int) -> [String] = {
    let half_of = (value) => dot_of(scale, value, rows) / 2
    let (low, high) = (half_of(candle.low), half_of(candle.high))
    let (body_low, body_high) = (half_of(math.min(candle.open, candle.close)), half_of(math.max(candle.open, candle.close)))
    let weight = (half) => if half >= body_low && half <= body_high => 2 else if half >= low && half <= high => 1 else => 0
    map(0..rows, (row) => CANDLE_GLYPHS[weight((rows - 1 - row) * 2 + 1) * 3 + weight((rows - 1 - row) * 2)])
}

// By the weight of the cell's upper half, then its lower: none, thin,
// thick.
let CANDLE_GLYPHS = [" ", "╷", "╻", "╵", "│", "╽", "╹", "╿", "┃"]

/// A bar's column of `rows` cells, top first: a line for the range, a
/// tick at its left for the open and at its right for the close.
share fn bar_column(candle: Candle, scale: Scale, rows: Int) -> [String] = {
    let (top, bottom) = (row_of(scale, candle.high, rows), row_of(scale, candle.low, rows))
    let (open_row, close_row) = (row_of(scale, candle.open, rows), row_of(scale, candle.close, rows))
    map(0..rows, (row) =>
        if row == open_row && row == close_row => "┼"
        else if row == open_row => "┤"
        else if row == close_row => "├"
        else if row >= top && row <= bottom => "│"
        else => " ")
}

/// `values` (0.0 to 1.0, or `()` for none) as bars `rows` tall, a cell
/// each: the rows as lists of glyphs, top first.
share fn bar_rows(values: [Float | ()], rows: Int) -> [[String]] = {
    let eighths = map(values, (value) => if value == () || value <= 0.0 => 0 else => max(1, to_int(math.round(value * to_float(rows * 8)))))
    map(0..rows, (row) => map(eighths, (filled) => EIGHTHS[clamp(filled - (rows - 1 - row) * 8, 0, 8)]))
}

/// The scale's labels, one a tick, in the decimals its step needs.
share fn scale_labels(scale: Scale) -> [String] = map(scale.ticks, (tick) => tick_words(tick, scale.step))
