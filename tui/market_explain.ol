//! market_explain: why a share moved, for w: the move under the cursor,
//! over a measure or over the whole range, split into what its market
//! gives, what its sector did beyond that and what is its own, with the
//! events and the headlines of that time.

use core.chart { moment_words }
use core.factors { MoveParts, Relation, index_for, sector_fund, factor_name, relation_of, parts_of_move, move_between }
use core.item { Item }
use core.market_data { DailyHistory, index_at }
use core.providers.quotes { MarketEvent, Quote }
use tui.market_state { data_of }
use tui.model { Model, chart_quote }

/// A stretch of time in question: from the close before `from` to the
/// last price by `to`; `is_live` when it ends now.
share type Stretch = { from: Int, to: Int, words: String, is_live: Bool }

/// The answer to w. `parts` is `()` when the market's prices are missing
/// or the symbol is the market itself, and `relation` goes with it.
share type Explanation = { stretch: Stretch, moved: Float, parts: MoveParts | (), relation: Relation | (), index: String, fund: String, events: [MarketEvent] }

/// What explains the move in question, or `()` while the symbol's daily
/// prices are not there (or do not reach back that far).
share fn explanation(model: Model) -> Explanation | () = {
    let symbol = model.detail_symbol
    let history = data_of(model.market, "history", symbol)
    let drawing = model.market.drawing
    if history == () || drawing == () => return ()
    let stretch = stretch_in_question(model, drawing.quote, history)
    let moved = move_over(model, symbol, history, stretch)
    if moved == () => return ()
    let (index, fund) = factors_of(model, symbol)
    let market_history = if index == symbol => () else => data_of(model.market, "history", index)
    let relation = if market_history == () => () else => relation_of(history, market_history)
    let market_moved = if relation == () => () else => move_over(model, index, market_history, stretch)
    let fund_history = if fund == "" => () else => data_of(model.market, "history", fund)
    let sector_moved = if fund_history == () => () else => move_over(model, fund, fund_history, stretch)
    {
        stretch: stretch, moved: moved, relation: relation, index: index, fund: fund,
        // Without the sector yet, its part would pass for the share's own.
        parts: if market_moved == () || is_awaited(model, fund) => () else => parts_of_move(moved, market_moved, sector_moved, relation.beta),
        events: filter(history.events, (event) => event.time > stretch.from && event.time <= stretch.to),
    }
}

// Is `fund`'s history still to come? One that failed is done without.
fn is_awaited(model: Model, fund: String) -> Bool =
    fund != "" && data_of(model.market, "history", fund) == () && model.market.errors["history " + fund] == ()

/// The index and the sector's fund a symbol goes by, the fund `""` with
/// none.
share fn factors_of(model: Model, symbol: String) -> (String, String) = {
    let profile = data_of(model.market, "profile", symbol)
    (index_for(symbol), sector_fund(symbol, if profile == () => "" else => profile.sector))
}

// Up to now, the latest price ends the move; before, that day's close.
fn move_over(model: Model, symbol: String, history: DailyHistory, stretch: Stretch) -> Float | () = {
    let quote = if stretch.is_live => chart_quote(model, symbol, "1d") else => ()
    move_between(history, stretch.from, stretch.to, if quote == () => () else => quote.price)
}

// What is asked about: between the two ends of a measure, the step under
// the cursor (the whole day, on a chart of a day's steps), or the range.
fn stretch_in_question(model: Model, shown: Quote, history: DailyHistory) -> Stretch = {
    let offset = model.offsets.local ?? 0
    let count = len(shown.times)
    if shown.range == "1d" => {
        let start = if shown.session == () => first(shown.times) else => shown.session.early
        return { from: start - 1, to: model.now, words: "today", is_live: true }
    }
    let within = (point) => clamp(point, 0, count - 1)
    let (cursor, anchor) = (model.chart_cursor, model.market.anchor)
    let (start, end) = if cursor == () => (0, count - 1) else => (min(within(cursor), within(anchor ?? cursor)), max(within(cursor), within(anchor ?? cursor)))
    let is_one_step = cursor != () && start == end
    let day_at = (moment) => max(0, index_at(history.bars.times, moment))
    let day_end = (day) => if day + 1 < len(history.bars.times) => history.bars.times[day + 1] - 1 else => model.now
    let step_end = (step) => if step + 1 < count => shown.times[step + 1] - 1 else => model.now
    let is_by_days = shown.range == "5d"
    let from = if is_by_days => history.bars.times[day_at(shown.times[start])] - 1 else if is_one_step => shown.times[start] - 1 else => step_end(start)
    let to = if is_by_days => day_end(day_at(shown.times[end])) else => step_end(end)
    let date = (moment) => moment_words(moment, "1y", offset)
    let (first_date, last_date) = (date(shown.times[start]), date(shown.times[end]))
    let words = if first_date == last_date => (if shown.range == "5y" || shown.range == "max" => "from " else => "on ") + first_date else => "from " + first_date + " to " + last_date
    { from: from, to: to, words: words, is_live: to >= model.now }
}

/// The move in a sentence, the largest part that went its way named.
share fn explained_words(symbol: String, found: Explanation) -> String = {
    let moved = found.moved
    let start = if math.abs(moved) < 0.05 => `${symbol} barely moved ${found.stretch.words}` else => `${symbol} ${if moved > 0.0 => "rose" else => "fell"} ${str.fixed(math.abs(moved), 1)}% ${found.stretch.words}`
    if found.parts == () || math.abs(moved) < 0.05 => return start + "."
    let parts = found.parts
    let toward = (part) => if moved > 0.0 => part else => 0.0 - part
    let (market, sector, own) = (toward(parts.market), toward(parts.sector ?? 0.0), toward(parts.own))
    let index = factor_name(found.index)
    if market >= sector && market >= own => `${start}, mostly with the market: the ${index} ${if parts.market_moved > 0.0 => "rose" else => "fell"} ${str.fixed(math.abs(parts.market_moved), 1)}%.`
    else if sector >= own => `${start}, mostly with its sector: ${factor_name(found.fund)} did ${str.fixed(math.abs(parts.sector), 1)} points ${if parts.sector > 0.0 => "better" else => "worse"} than the ${index}.`
    else => `${start}, mostly on its own: the market${if parts.sector == () => "" else => " and its sector"} would have made it ${signed_tenths(parts.market + (parts.sector ?? 0.0))}.`
}

/// A percentage with its sign and one decimal.
share fn signed_tenths(percent: Float) -> String = (if percent >= 0.05 => "+" else if percent <= -0.05 => "-" else => "") + str.fixed(math.abs(percent), 1) + "%"
