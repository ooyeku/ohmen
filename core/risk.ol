//! risk: what holding a share has been like, from its daily closes: how
//! far it has fallen from its highs, how much it swings, how its days
//! were spread and what each month brought. Pure: no I/O.

use core.factors { YEAR_OF_DAYS, change_between }
use core.market_data { latest }
use core.providers.quotes { Bars }
use core.times { local_fields }

/// A fall from a high: how deep in percent (below zero), and the moments
/// of the high, of the low and of the close that was back at the high,
/// `()` while none is.
share type Drawdown = { depth: Float, high_at: Int, low_at: Int, back_at: Int | () }

/// How far each close was under the highest until then, in percent: 0 at
/// a new high.
share fn depths_of(closes: [Float]) -> [Float] = {
    let mut highest = 0.0
    let mut depths = []
    for close in closes {
        highest = math.max(highest, close)
        depths = depths + [change_between(highest, close) * 100.0]
    }
    depths
}

/// The deepest fall in `bars`, or `()` when there is none.
share fn worst_drawdown(bars: Bars) -> Drawdown | () = {
    let depths = depths_of(bars.points)
    if len(depths) == 0 => return ()
    let depth = min(depths)
    if depth >= 0.0 => return ()
    let low = col.index_of(depths, depth)
    let high = last(filter(0..low, (index) => depths[index] >= 0.0)) ?? 0
    let back = first(filter(low..len(depths), (index) => depths[index] >= 0.0))
    { depth: depth, high_at: bars.times[high], low_at: bars.times[low], back_at: if back == () => () else => bars.times[back] }
}

/// The daily moves of the last `days`, in percent.
share fn daily_moves(closes: [Float], days: Int) -> [Float] = {
    let kept = latest(closes, days + 1)
    map(1..len(kept), (index) => change_between(kept[index - 1], kept[index]) * 100.0)
}

/// How much a share swings: the spread of its daily moves over some
/// days, as a yearly percentage, now and the least and most of the last
/// year.
share type Swing = { now: Float, low: Float, high: Float }

/// The swing over `window` days, or `()` with too few.
share fn swing_of(closes: [Float], window: Int) -> Swing | () = {
    let moves = daily_moves(closes, YEAR_OF_DAYS + window - 1)
    if len(moves) < window => return ()
    // Sums up to each day, so a window is one subtraction.
    let mut total = 0.0
    let mut squares = 0.0
    let mut totals = [0.0]
    let mut square_totals = [0.0]
    for move in moves {
        total = total + move
        squares = squares + move * move
        totals = totals + [total]
        square_totals = square_totals + [squares]
    }
    let count = to_float(window)
    let swings = map(window..len(totals), (end) => {
        let mean = (totals[end] - totals[end - window]) / count
        let mean_square = (square_totals[end] - square_totals[end - window]) / count
        math.sqrt(math.max(0.0, mean_square - mean * mean) * to_float(YEAR_OF_DAYS))
    })
    { now: last(swings), low: min(swings), high: max(swings) }
}

/// How many of `moves` fall between each of `edges` and the next, with
/// those under the first and over the last at the ends.
share fn spread_of(moves: [Float], edges: [Float]) -> [Int] = {
    let under = map(edges, (edge) => len(filter(moves, (move) => move < edge))) + [len(moves)]
    map(enumerate(under), ((index, count)) => if index == 0 => count else => count - under[index - 1])
}

/// A month's return in percent; `month` is 1 to 12.
share type MonthReturn = { year: Int, month: Int, percent: Float }

/// The return of each month after the first, close to close, oldest
/// first. The last is the month so far.
share fn monthly_returns(bars: Bars) -> [MonthReturn] = {
    let mut ends = []
    for (index, moment) in enumerate(bars.times) {
        let fields = local_fields(moment, 0)
        let end = { year: fields.year, month: fields.month, close: bars.points[index] }
        let is_same = len(ends) > 0 && last(ends).month == end.month
        ends = (if is_same => take(ends, len(ends) - 1) else => ends) + [end]
    }
    map(1..len(ends), (index) => { year: ends[index].year, month: ends[index].month, percent: change_between(ends[index - 1].close, ends[index].close) * 100.0 })
}

/// The middle value, or `()` of none.
share fn median_of(values: [Float]) -> Float | () = {
    let count = len(values)
    if count == 0 => return ()
    let sorted = col.sort(values)
    if count % 2 == 1 => sorted[count / 2] else => (sorted[count / 2 - 1] + sorted[count / 2]) / 2.0
}
