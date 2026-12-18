//! market_risk: the Risk tab: how far a share has fallen from its highs,
//! how much it swings against its own year, what it moves with, how its
//! days were spread and what each month brought.

use heddle { pad_left, pad_right }
use core.factors { YEAR_OF_DAYS, index_for, sector_fund, factor_name, relation_of }
use core.market_data { DailyHistory }
use core.risk { Drawdown, MonthReturn, depths_of, worst_drawdown, daily_moves, swing_of, spread_of, monthly_returns }
use tui.chart_drawing { direction_style }
use tui.frame { Span }
use tui.market_explain { signed_tenths }
use tui.market_needs { watched_beside }
use tui.market_state { data_of }
use tui.model { Model }
use tui.rows { range_bar }

let HEADING = { fg: "heading", bold: true }
let LABEL_WIDTH = 20
let SECONDS_A_DAY = 86400
let MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

/// The Risk tab's lines, `width` cells wide.
share fn risk_lines(model: Model, symbol: String, width: Int) -> [[Span]] = {
    let history = data_of(model.market, "history", symbol)
    let problem = model.market.errors["history " + symbol]
    if history == () => return [[(if problem != () => `No daily prices for ${symbol}: ${problem}. r tries again.` else => "Fetching the daily prices…", "muted")]]
    if len(history.bars.points) < 2 => return [[(`${symbol} has too few daily prices.`, "muted")]]
    fall_lines(history, width) + [[]] + swing_lines(history, width) + [[]] + relation_lines(model, symbol, history)
        + together_lines(model, symbol, width) + [[]] + spread_lines(history, width) + [[]] + month_lines(history, width)
}

// ── the falls ───────────────────────────────────────────────────────

let FALL_ROWS = 5
let FALL_LABEL_WIDTH = 7

fn month_words(moment: Int) -> String = {
    let date = to_string(unwrap(dates.from_epoch_day(moment / SECONDS_A_DAY)))
    MONTHS[unwrap_or(str.parse_int(str.substring(date, 5, 7)), 1) - 1] + " " + str.substring(date, 0, 4)
}

fn fall_lines(history: DailyHistory, width: Int) -> [[Span]] = {
    let bars = history.bars
    let depths = depths_of(bars.points)
    let worst = worst_drawdown(bars)
    let heading = [("Below its highest close", HEADING), (", since " + month_words(first(bars.times)), "muted")]
    if worst == () => return [heading, [("It is at its highest, and has never been below it.", "muted")]]
    let now = last(depths)
    let now_line = [("Now ", "muted"), (if now >= 0.0 => "at its highest" else => signed_tenths(now), { fg: "fg", bold: true }), ("   worst ", "muted"), (signed_tenths(worst.depth), { fg: "fg", bold: true }), (fall_words(worst), "muted")]
    [heading, now_line] + fall_chart(depths, worst.depth, width)
}

fn fall_words(worst: Drawdown) -> String = {
    let fell = `, ${month_words(worst.high_at)} to ${month_words(worst.low_at)}`
    if worst.back_at == () => fell + ", not back yet" else => `${fell}, back ${length_words(worst.back_at - worst.low_at)} later`
}

fn length_words(seconds: Int) -> String = {
    let days = seconds / SECONDS_A_DAY
    if days < 60 => `${days} days` else => `${to_int(math.round(to_float(days) / 30.4))} months`
}

// The falls hanging from the line of the high, each column the deepest
// of its days, in half cells.
fn fall_chart(depths: [Float], deepest: Float, width: Int) -> [[Span]] = {
    let columns = min(width - FALL_LABEL_WIDTH, len(depths))
    let halves = map(0..columns, (column) => {
        let from = column * len(depths) / columns
        let depth = min(take(skip(depths, from), max(1, (column + 1) * len(depths) / columns - from)))
        to_int(math.round(depth / deepest * to_float(FALL_ROWS * 2)))
    })
    map(0..FALL_ROWS, (row) => {
        let label = if row == 0 => "0%" else if row == FALL_ROWS - 1 => str.fixed(deepest, 0) + "%" else => ""
        let cells = map(halves, (filled) => if filled >= row * 2 + 2 => "█" else if filled == row * 2 + 1 => "▀" else => " ")
        [(pad_left(label, FALL_LABEL_WIDTH - 1) + " ", "muted"), (str.join(cells, ""), "danger")]
    })
}

// ── the swings ──────────────────────────────────────────────────────

let SWING_WINDOWS = [30, 90]
let BAR_WIDTH = 24

fn swing_lines(history: DailyHistory, width: Int) -> [[Span]] = {
    let lines = map(SWING_WINDOWS, (window) => {
        let swing = swing_of(history.bars.points, window)
        if swing == () => return ()
        [(pad_right(`Last ${window} days`, LABEL_WIDTH), "muted"), (pad_left(str.fixed(swing.now, 1) + "%", 7), { fg: "fg", bold: true }), (pad_left(str.fixed(swing.low, 1) + "%", 9) + " ", "muted")]
            + range_bar(swing.low, swing.high, swing.now, clamp(width - LABEL_WIDTH - 28, 6, BAR_WIDTH), "accent") + [(" " + str.fixed(swing.high, 1) + "%", "muted")]
    }) |> filter((line) => line != ())
    [[("Volatility", HEADING), (", as a yearly rate, against its range over the last year", "muted")]] + lines
}

// ── what it moves with ──────────────────────────────────────────────

fn relation_lines(model: Model, symbol: String, history: DailyHistory) -> [[Span]] = {
    let profile = data_of(model.market, "profile", symbol)
    let fund = sector_fund(symbol, if profile == () => "" else => profile.sector)
    let factors = filter([index_for(symbol), fund], (factor) => factor != "" && factor != symbol)
    let lines = map(factors, (factor) => {
        let other = data_of(model.market, "history", factor)
        let relation = if other == () => () else => relation_of(history, other)
        if relation == () => return ()
        [(pad_right(factor_name(factor), LABEL_WIDTH), "muted"), (pad_left(str.fixed(relation.beta, 2), 7), { fg: "fg", bold: true }), ("  for each 1%", "muted"), (pad_left(str.fixed(relation.correlation, 2), 8), { fg: "fg", bold: true }), ("  " + closeness_words(relation.correlation), "muted")]
    }) |> filter((line) => line != ())
    if len(lines) == 0 => [] else => [[("Moves with", HEADING), (", beta and correlation over the last year", "muted")]] + lines + [[]]
}

fn closeness_words(correlation: Float) -> String = {
    let size = math.abs(correlation)
    let words = if size >= 0.7 => "closely" else if size >= 0.4 => "in part" else if size >= 0.2 => "loosely" else => "hardly at all"
    if correlation <= -0.2 => words + ", the other way" else => words
}

let CELL_WIDTH = 9
let GRID_LABEL_WIDTH = 10

// How closely the symbol and the watchlist move with each other.
fn together_lines(model: Model, symbol: String, width: Int) -> [[Span]] = {
    let room = max(2, (width - GRID_LABEL_WIDTH) / CELL_WIDTH)
    let symbols = take(filter([symbol] + watched_beside(model, symbol), (each) => data_of(model.market, "history", each) != ()), room)
    if len(symbols) < 2 => return []
    let histories = map(symbols, (each) => data_of(model.market, "history", each))
    let columns = take(symbols, len(symbols) - 1)
    let heading = [(pad_right("", GRID_LABEL_WIDTH), "muted")] + map(columns, (each) => (pad_left(each, CELL_WIDTH), if each == symbol => "accent" else => "muted"))
    let lines = map(1..len(symbols), (row) => [(pad_right(symbols[row], GRID_LABEL_WIDTH), "muted")] + map(0..row, (column) => {
        let relation = relation_of(histories[row], histories[column])
        if relation == () => (pad_left("-", CELL_WIDTH), "muted") else => (pad_left(str.fixed(relation.correlation, 2), CELL_WIDTH), correlation_style(relation.correlation))
    }))
    [[("Correlation", HEADING), (" with your list over the last year: 1 is in step, 0 unrelated", "muted")], heading] + lines
}

fn correlation_style(correlation: Float) -> Any =
    if correlation >= 0.7 => { fg: "fg", bold: true } else if correlation >= 0.3 => "fg" else if correlation >= 0.0 => "muted" else => "danger"

// ── the days and the months ─────────────────────────────────────────

let EDGES = [-5.0, -2.0, -1.0, 0.0, 1.0, 2.0, 5.0]
let EDGE_WORDS = ["below -5%", "-5% to -2%", "-2% to -1%", "-1% to 0%", "0% to 1%", "1% to 2%", "2% to 5%", "above 5%"]
let LONGEST_BAR = 40

fn spread_lines(history: DailyHistory, width: Int) -> [[Span]] = {
    let moves = daily_moves(history.bars.points, YEAR_OF_DAYS)
    let counts = spread_of(moves, EDGES)
    let beyond = (percent) => len(filter(moves, (move) => math.abs(move) > percent))
    let most = max(1, max(counts))
    let longest = clamp(width - LABEL_WIDTH - 8, 8, LONGEST_BAR)
    [[("Daily moves", HEADING), (`, the last ${len(moves)} days: ${beyond(2.0)} beyond 2%, ${beyond(5.0)} beyond 5%`, "muted")]]
        + map(enumerate(counts), ((index, count)) => [(pad_right(EDGE_WORDS[index], LABEL_WIDTH), "muted"), (str.repeat("█", (count * longest + most - 1) / most), if index < 4 => "danger" else => "ok"), (if count == 0 => "0" else => " " + to_string(count), "muted")])
}

let MOST_YEARS = 6
let MONTH_WIDTH = 7
let NARROW_MONTH_WIDTH = 5
let YEAR_LABEL_WIDTH = 6

fn month_lines(history: DailyHistory, width: Int) -> [[Span]] = {
    let returns = monthly_returns(history.bars)
    if len(returns) == 0 => return []
    // Whole percents where tenths would not fit.
    let is_wide = width >= YEAR_LABEL_WIDTH + 12 * MONTH_WIDTH
    let month_width = if is_wide => MONTH_WIDTH else => NARROW_MONTH_WIDTH
    let newest_year = last(returns).year
    let years = filter(newest_year - MOST_YEARS + 1..newest_year + 1, (year) => any(returns, (each) => each.year == year))
    let cell = (percent) => if percent == () => (pad_left("", month_width), ()) else => (pad_left(str.fixed(percent, if is_wide => 1 else => 0), month_width), direction_style(percent))
    let of_year = (year) => [(pad_right(to_string(year), YEAR_LABEL_WIDTH), "muted")] + map(1..13, (month) => cell(percent_in(returns, year, month)))
    let usual = [(pad_right("Mean", YEAR_LABEL_WIDTH), "muted")] + map(1..13, (month) => cell(mean_in(returns, month)))
    [[("Months", HEADING), (`, in percent; the mean is of the full ones since ${first(returns).year}`, "muted")],
        [(pad_right("", YEAR_LABEL_WIDTH), "muted")] + map(MONTHS, (name) => (pad_left(name, month_width), "muted"))] + map(reverse(years), of_year) + [usual]
}

fn percent_in(returns: [MonthReturn], year: Int, month: Int) -> Float | () = {
    let found = first(filter(returns, (each) => each.year == year && each.month == month))
    if found == () => () else => found.percent
}

// The mean of a month over the years, without the one still running.
fn mean_in(returns: [MonthReturn], month: Int) -> Float | () = {
    let full = filter(take(returns, len(returns) - 1), (each) => each.month == month)
    if len(full) == 0 => () else => sum(map(full, (each) => each.percent)) / to_float(len(full))
}
