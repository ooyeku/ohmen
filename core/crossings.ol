//! crossings: when an alert would have gone off, from the prices of the
//! time nobody was looking. Pure.

use core.providers.quotes { QuoteAlert, Bars }
use core.times { local_day_number }

/// Where a price met an alert: the price it went off at and when. With
/// `by_day` the bar is a day's, so only its date is known.
share type Crossing = { price: Float, time: Int, by_day: Bool }

/// The first time after `since` that a symbol's bars met `alert`, or `()`.
/// A price already past an alert on a level as the time begins does not
/// count until it has come back and crossed again. `step` is how many
/// seconds a bar covers.
share fn first_crossing(alert: QuoteAlert, bars: Bars, since: Int, step: Int) -> Crossing | () = {
    let met = first(filter(1..len(bars.times), (index) => bars.times[index] + step > since && is_met_in(alert, bars, index, since, step)))
    if met == () => return ()
    { price: price_met(alert, bars, met), time: max(since, bars.times[met]), by_day: step >= SECONDS_A_DAY }
}

let SECONDS_A_DAY = 86400

// Was the alert met in a bar? One that began before `since` counts by
// its close, which is the only price in it known to come after.
fn is_met_in(alert: QuoteAlert, bars: Bars, index: Int, since: Int, step: Int) -> Bool = {
    let is_begun = bars.times[index] < since
    let (high, low) = if is_begun => (bars.points[index], bars.points[index]) else => (bars.highs[index], bars.lows[index])
    let before = bars.points[index - 1]
    match alert.kind {
        "above" => before < alert.value && high >= alert.value,
        "below" => before > alert.value && low <= alert.value,
        "move" => {
            let close = close_before_day(bars, index, step)
            close != () && close > 0.0 && max(high - close, close - low) / close * 100.0 >= alert.value
        },
        _ => false,
    }
}

// The price a level was met at: the level, or the open of a bar that
// began past it. A move is told by the bar's close.
fn price_met(alert: QuoteAlert, bars: Bars, index: Int) -> Float = match alert.kind {
    "above" => max(alert.value, bars.opens[index]),
    "below" => min(alert.value, bars.opens[index]),
    _ => bars.points[index],
}

// The last price of the trading day before a bar's, which its move is
// counted from; `()` on the first day there is.
fn close_before_day(bars: Bars, index: Int, step: Int) -> Float | () = {
    if step >= SECONDS_A_DAY => return bars.points[index - 1]
    let day = local_day_number(bars.times[index], 0)
    let mut earlier = index - 1
    while earlier >= 0 && local_day_number(bars.times[earlier], 0) == day { earlier = earlier - 1 }
    if earlier < 0 => () else => bars.points[earlier]
}
