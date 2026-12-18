//! company: what a company's reports come to: the earnings of each
//! quarter beside the year before and how the share moved on the news,
//! when the next report is due, the last twelve months, and where its
//! valuation stands in its own past. Pure: no I/O.

use core.factors { change_between }
use core.market_data { DailyHistory, index_at }
use core.providers.filings { Earnings, days_between }
use core.providers.fundamentals { Financials, Reported }

/// A quarter's earnings a share: the same quarter a year before, the
/// moment it was reported and the share's move in percent on the first
/// day that could trade on it, each `()` when unknown.
share type QuarterEarnings = { date: String, value: Float, year_before: Float | (), reported_at: Int | (), reaction: Float | () }

let SECONDS_A_DAY = 86400
let SESSION_SECONDS = 23400
// A quarter's report comes out this many days after it ends. A company
// abroad files other notices sooner, so its first are passed over.
let REPORT_FROM_DAYS = 5
let REPORT_FROM_DAYS_ABROAD = 14
let REPORT_TO_DAYS = 100
// Within this many days, two quarters are a year apart.
let YEAR_APART = (350, 380)
// The same weekday a year on.
let SAME_WEEKDAY_NEXT_YEAR = 364
let FEWEST_FILED = 4

/// The quarters known, newest first: as filed with the SEC, adjusted for
/// the splits since, or net income over the shares when it filed none.
share fn quarters_of(earnings: Earnings | (), financials: Financials | (), history: DailyHistory | ()) -> [QuarterEarnings] = {
    let filed = if earnings == () => [] else => earnings.quarters
    let splits = if history == () => [] else => filter(history.events, (event) => event.kind == "split")
    let quarters = if len(filed) >= FEWEST_FILED => map(filed, (quarter) => { date: quarter.date, value: quarter.value / shares_since(splits, quarter.filed) }) else => computed_quarters(financials)
    let reports = if earnings == () => [] else => earnings.reports
    let from_days = if earnings != () && earnings.is_abroad => REPORT_FROM_DAYS_ABROAD else => REPORT_FROM_DAYS
    reverse(map(quarters, (quarter) => {
        let before = first(filter(quarters, (other) => {
            let apart = days_between(other.date, quarter.date)
            apart >= YEAR_APART[0] && apart <= YEAR_APART[1]
        }))
        let end = moment_of_date(quarter.date)
        let reported_at = first(filter(reports, (moment) => moment >= end + from_days * SECONDS_A_DAY && moment <= end + REPORT_TO_DAYS * SECONDS_A_DAY))
        { date: quarter.date, value: quarter.value, year_before: if before == () => () else => before.value, reported_at: reported_at,
          reaction: if reported_at == () || history == () => () else => reaction_to(history, reported_at) }
    }))
}

/// Were the quarters worked out from net income and shares?
share fn is_computed(earnings: Earnings | ()) -> Bool = earnings == () || len(earnings.quarters) < FEWEST_FILED

// How many of today's shares one became, since the day `filed`.
fn shares_since(splits: [Any], filed: String) -> Float = fold(splits, 1.0, (shares, split) => {
    let parts = map(str.split(split.words, ":"), (part) => unwrap_or(str.parse_float(part), 1.0))
    if len(parts) != 2 || parts[1] == 0.0 || split.time <= moment_of_date(filed) => shares else => shares * parts[0] / parts[1]
})

fn computed_quarters(financials: Financials | ()) -> [Reported] = {
    if financials == () => return []
    let shares = financials.quarterly.OrdinarySharesNumber ?? []
    map(financials.quarterly.NetIncome ?? [], (income) => {
        let count = value_on(shares, income.date)
        if count == () || count == 0.0 => () else => { date: income.date, value: income.value / count }
    }) |> filter((quarter) => quarter != ())
}

/// The moment a date (`"2026-09-30"`) begins, or 0.
share fn moment_of_date(date: String) -> Int = unwrap_or(dates.epoch_day(date), 0) * SECONDS_A_DAY

/// The value for exactly `date`, or `()`.
share fn value_on(reported: [Reported], date: String) -> Float | () = {
    let found = first(filter(reported, (each) => each.date == date))
    if found == () => () else => found.value
}

// The move, in percent, of the first day still trading once the report
// was out: the same day for one before the close, else the next.
fn reaction_to(history: DailyHistory, reported_at: Int) -> Float | () = {
    let bars = history.bars
    let day = index_at(bars.times, reported_at - SESSION_SECONDS) + 1
    if day < 1 || day >= len(bars.times) => () else => change_between(bars.points[day - 1], bars.points[day]) * 100.0
}

/// When the next report is likely: a year after last year's, on the same
/// weekday. `()` with no report to go by.
share fn next_report(quarters: [QuarterEarnings], now: Int) -> Int | () = {
    let expected = map(filter(quarters, (quarter) => quarter.reported_at != ()), (quarter) => quarter.reported_at + SAME_WEEKDAY_NEXT_YEAR * SECONDS_A_DAY)
    let ahead = filter(expected, (moment) => moment > now)
    if len(ahead) == 0 => () else => min(ahead)
}

/// The earnings a share of the four quarters from the `from`th newest, or
/// `()` when one is missing.
share fn year_of_earnings(quarters: [QuarterEarnings], from: Int = 0) -> Float | () = {
    let four = take(skip(quarters, from), 4)
    if len(four) < 4 => () else => sum(map(four, (quarter) => quarter.value))
}

/// The last twelve months of something reported by quarter, or `()`.
share fn last_year_of(financials: Financials, name: String) -> Float | () = {
    let reported = financials.quarterly[name] ?? []
    if len(reported) < 4 => () else => sum(map(skip(reported, len(reported) - 4), (each) => each.value))
}

/// The newest value reported, or `()`.
share fn newest(reported: [Reported]) -> Float | () = if len(reported) == 0 => () else => last(reported).value

/// One series over another, date by date, in percent.
share fn shares_of(part: [Reported], whole: [Reported]) -> [Reported] = map(part, (each) => {
    let base = value_on(whole, each.date)
    if base == () || base == 0.0 => () else => { date: each.date, value: each.value / base * 100.0 }
}) |> filter((each) => each != ())

/// A valuation ratio now and over its own past: the lowest and the
/// highest, since `since`, with now among them.
share type Standing = { now: Float, low: Float, high: Float, since: String }

/// Where a ratio stands. Between reports it moves with the price, so the
/// last one is carried on by the share's move since its date. `()` when
/// there is none, or it is negative.
share fn standing_of(financials: Financials, name: String, history: DailyHistory | (), price: Float) -> Standing | () = {
    let all = col.sort_by((financials.yearly[name] ?? []) + (financials.quarterly[name] ?? []), (each) => each.date)
    let known = filter(all, (each) => each.value > 0.0)
    if len(known) == 0 || last(all).value <= 0.0 => return ()
    let then = if history == () => -1 else => index_at(history.bars.times, moment_of_date(last(known).date) + SECONDS_A_DAY - 1)
    let now = if then < 0 => last(known).value else => last(known).value * price / history.bars.points[then]
    let values = map(known, (each) => each.value) + [now]
    { now: now, low: min(values), high: max(values), since: first(known).date }
}

/// An amount as a table shows it: `4.12T`, `26.8B`, `480.2M`.
share fn amount_words(amount: Float) -> String = {
    let size = math.abs(amount)
    let (scaled, unit) = if size >= 1000000000000.0 => (amount / 1000000000000.0, "T") else if size >= 1000000000.0 => (amount / 1000000000.0, "B") else if size >= 1000000.0 => (amount / 1000000.0, "M") else => (amount, "")
    str.fixed(scaled, if unit == "T" => 2 else => 1) + unit
}
