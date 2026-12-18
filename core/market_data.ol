//! market_data: what a symbol's page needs beyond its chart, and where
//! each kind comes from: ten years of daily prices, a month of half
//! hours, the company's sector and home listing. Each kind says how long
//! an answer stands before it is fetched again. The sources are Yahoo's
//! open endpoints, read here and nowhere else. Also what the prices say
//! on their own: the volume usual by this time of day, the next dividend.
//! Pure: no I/O.

use core.providers.quotes { Bars, MarketEvent, SymbolMatch, yahoo_chart_url, yahoo_chart_result, chart_bars, chart_events, with_last_day_opened }
use core.times { local_day_number }

/// Daily prices, oldest first, with the dividends and splits in them.
share type DailyHistory = { bars: Bars, events: [MarketEvent] }

/// A company as Yahoo's search tells it: its full name, sector and
/// industry, and for one listed at home under another currency, that
/// listing and its currency (both `""` otherwise).
share type CompanyProfile = { name: String, sector: String, industry: String, home: String, home_currency: String }

/// A kind of data kept for a symbol and when it was fetched; `problem`
/// is why a fresher one did not come, or `""`.
share type KeptData = { kind: String, symbol: String, value: Any, fetched_at: Int, problem: String }

let SECONDS_AN_HOUR = 3600
let SECONDS_A_DAY = 86400

/// How long each kind stands, in seconds: prices for hours, what a
/// company reports for a day, who it is for a week.
let KEPT_SECONDS = #{
    "history": 3 * SECONDS_AN_HOUR,
    "month": 12 * SECONDS_AN_HOUR,
    "profile": 7 * SECONDS_A_DAY,
    "peers": 7 * SECONDS_A_DAY,
    "financials": SECONDS_A_DAY,
    "earnings": 12 * SECONDS_AN_HOUR,
    "filings": 2 * SECONDS_AN_HOUR,
    "insiders": 12 * SECONDS_AN_HOUR,
    "movers": 300,
    "forecast": 1800,
    "releases": 12 * SECONDS_AN_HOUR,
    // a chart by its range: a day's for a symbol off the watchlist
    "chart:1d": 240,
}

let CHART_KEPT_SECONDS = 900

/// How long an answer of `kind` stands: a chart (`chart:1y`) for a
/// quarter of an hour, the rest as KEPT_SECONDS says.
share fn kept_seconds(kind: String) -> Int = KEPT_SECONDS[kind] ?? CHART_KEPT_SECONDS

/// The key a kind of data is kept under for a symbol.
share fn data_key(kind: String, symbol: String) -> String = kind + " " + symbol

/// Ten years of a symbol's days.
share fn history_url(symbol: String) -> String = yahoo_chart_url(symbol, "10y", "1d") + "&events=div,split"

/// A month of a symbol's half hours.
share fn month_url(symbol: String) -> String = yahoo_chart_url(symbol, "1mo", "30m") + "&includePrePost=false"

/// The answer to `history_url`.
share fn parse_history(text: String) -> Result<DailyHistory, String> = {
    let result = yahoo_chart_result(text)?
    Ok({ bars: with_last_day_opened(chart_bars(result)), events: chart_events(result.events) })
}

/// The answer to `month_url`.
share fn parse_month(text: String) -> Result<Bars, String> = Ok(chart_bars(yahoo_chart_result(text)?))

/// The companies Yahoo's readers look at along with `symbol`.
share fn peers_url(symbol: String) -> String = PEERS_API + (http.encode_query({ s: symbol }) |> str.replace("s=", ""))

let PEERS_API = "https://query2.finance.yahoo.com/v6/finance/recommendationsbysymbol/"

/// The answer to `peers_url`: the symbols, closest first.
share fn parse_peers(text: String) -> Result<[String], String> = {
    let document = json.parse(text)?
    let answer = first((document.finance ?? #{}).result ?? []) ?? #{}
    Ok(map(filter(answer.recommendedSymbols ?? [], (peer) => peer.symbol != ()), (peer) => show(peer.symbol)))
}

// Where the shares of a company that reports in a currency trade at
// home, by the end of their symbol. Frankfurt and the other German
// regional exchanges list everyone, so they say nothing.
let HOME_SUFFIXES = #{
    "EUR": [".DE", ".AS", ".PA", ".MI", ".MC", ".BR", ".HE", ".IR", ".LS", ".VI"],
    "GBP": [".L"], "CHF": [".SW"], "JPY": [".T"], "TWD": [".TW", ".TWO"], "KRW": [".KS", ".KQ"],
    "CNY": [".HK", ".SS", ".SZ"], "HKD": [".HK"], "INR": [".NS", ".BO"], "DKK": [".CO"], "SEK": [".ST"],
    "NOK": [".OL"], "AUD": [".AX"], "CAD": [".TO", ".V"], "BRL": [".SA"], "ZAR": [".JO"], "MXN": [".MX"],
    "SGD": [".SI"], "ILS": [".TA"],
}

/// The company `symbol` names in a search's answer, its home listing
/// found when it reports in another currency than it trades in.
share fn company_profile(matches: Any, symbol: String, trades_in: String, reports_in: String) -> CompanyProfile = {
    let quotes = matches.quotes ?? []
    let own = first(filter(quotes, (quote) => quote.symbol == symbol)) ?? #{}
    let name = show(own.longname ?? own.shortname ?? symbol)
    let abroad = reports_in != "" && trades_in != "" && reports_in != whole_currency(trades_in)[0]
    let suffixes = if abroad => HOME_SUFFIXES[reports_in] ?? [] else => []
    let home = first(filter(quotes, (quote) => quote.symbol != symbol && show(quote.longname ?? "") == name && any(suffixes, (suffix) => str.ends_with(show(quote.symbol), suffix))))
    { name: name, sector: show(own.sector ?? ""), industry: show(own.industry ?? ""),
      home: if home == () => "" else => show(home.symbol), home_currency: if home == () => "" else => reports_in }
}

/// The currency a price is in and how many of it make one: London
/// quotes pence (`GBp`), Johannesburg cents, Tel Aviv agorot.
share fn whole_currency(currency: String) -> (String, Float) = MINOR_CURRENCIES[currency] ?? (currency, 1.0)

let MINOR_CURRENCIES = #{ "GBp": ("GBP", 100.0), "ZAc": ("ZAR", 100.0), "ILA": ("ILS", 100.0) }

/// The pair that says what `currency` is worth in `priced_in`.
share fn currency_pair(currency: String, priced_in: String) -> String = currency + priced_in + "=X"

// ── what the prices say ─────────────────────────────────────────────

/// How much usually trades `elapsed` seconds into a session: the average
/// over the days `half_hours` holds before the day of `now`, the last
/// half hour counted in part. `()` with no such day.
share fn usual_volume_by(half_hours: Bars, elapsed: Int, now: Int, offset: Int) -> Int | () = {
    let days = days_of(half_hours, offset)
    let before = filter(days, (day) => day.number < local_day_number(now, offset))
    if len(before) == 0 => return ()
    let by_then = map(before, (day) => sum(map(day.indexes, (index) => {
        let since_open = half_hours.times[index] - half_hours.times[day.indexes[0]]
        let part = clamp(elapsed - since_open, 0, HALF_HOUR)
        half_hours.volumes[index] * part / HALF_HOUR
    })))
    sum(by_then) / len(by_then)
}

let HALF_HOUR = 1800

type DayIndexes = { number: Int, indexes: [Int] }

fn days_of(bars: Bars, offset: Int) -> [DayIndexes] = fold(enumerate(bars.times), [], (days, (index, moment)) => {
    let number = local_day_number(moment, offset)
    let current = last(days)
    if current != () && current.number == number => col.set(days, len(days) - 1, { number: number, indexes: current.indexes + [index] })
    else => days + [{ number: number, indexes: [index] }]
})

/// A day's average volume over the last `days` finished days of a
/// history, or `()` when it has none.
share fn average_daily_volume(history: DailyHistory, days: Int, now: Int) -> Int | () = {
    let finished = filter(0..len(history.bars.times), (index) => history.bars.times[index] < now - now % SECONDS_A_DAY)
    let volumes = filter(map(latest(finished, days), (index) => history.bars.volumes[index]), (volume) => volume > 0)
    if len(volumes) == 0 => () else => sum(volumes) / len(volumes)
}

/// The dividends of a history, oldest first.
share fn dividends_of(history: DailyHistory) -> [MarketEvent] = filter(history.events, (event) => event.kind == "dividend")

/// When the next dividend is likely, from the gaps between the last few:
/// the last one's day plus the usual gap. `()` with fewer than two, or
/// when the last is so old that they seem to have stopped.
share fn next_dividend(history: DailyHistory, now: Int) -> MarketEvent | () = {
    let recent = latest(dividends_of(history), 5)
    if len(recent) < 2 => return ()
    let gaps = col.sort(map(1..len(recent), (index) => recent[index].time - recent[index - 1].time))
    let usual = gaps[len(gaps) / 2]
    let expected = last(recent).time + usual
    if expected < now - usual / 4 => () else => { ...last(recent), time: max(expected, now) }
}

/// What the dividends of the last year come to, a share.
share fn yearly_dividend(history: DailyHistory, now: Int) -> Float =
    sum([0.0] + map(filter(dividends_of(history), (paid) => paid.time > now - 366 * SECONDS_A_DAY), (paid) => paid.amount))

/// The last `count` of `values`, or all of them when there are fewer.
share fn latest(values: [Any], count: Int) -> [Any] = skip(values, max(0, len(values) - count))

/// The index of the last of `times` (ascending) at or before `moment`,
/// or -1.
share fn index_at(times: [Int], moment: Int) -> Int = {
    let mut low = 0
    let mut high = len(times)
    while low < high {
        let middle = (low + high) / 2
        if times[middle] <= moment => { low = middle + 1 } else => { high = middle }
    }
    low - 1
}
