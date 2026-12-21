//! Markets and weather: Yahoo's chart read into a Quote, the market's
//! state, staleness, braille charts, alerts; Open-Meteo read into words.
use core.chart { nice_ticks, tick_words, time_label }
use core.providers.quotes { volume_words, block_sparkline, parse_yahoo_chart, market_state_at, is_stale, price_words, signed_words, signed_percent_words, braille_chart, parse_alert, alert_words, is_alert_met, yahoo_quote_url, YAHOO_PROVIDER }
use core.weather { parse_forecast, weather_words, sky_words, forecast_url }

let FIXTURES = "tests/fixtures/"
let NOW = 1797355673

fn fixture(name) = unwrap(fs.read_file(FIXTURES + name))
fn apple() = unwrap(parse_yahoo_chart(fixture("yahoo_chart_aapl.json"), NOW))

test "a chart response becomes a quote with its change against the last close" {
    let quote = apple()
    assert_eq(quote.symbol, "AAPL")
    assert_eq(quote.price, 329.14)
    assert_eq(quote.previous_close, 332.67)
    assert_eq(signed_words(quote.change), "-3.53")
    assert_eq(signed_percent_words(quote.change_percent), "-1.06%")
    assert_eq(quote.market_state, "open")
    assert(len(quote.points) > 10)
}

test "the provider is one record: its URL and its reader" {
    assert_eq(YAHOO_PROVIDER.quote_url("^GSPC", "1d"), "https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?range=1d&interval=5m&includePrePost=true")
    assert(is_ok(YAHOO_PROVIDER.parse_quote(fixture("yahoo_chart_aapl.json"), NOW, "1d")))
}

test "a refusal is an error in the provider's words" {
    let refused = "{\"chart\":{\"result\":null,\"error\":{\"code\":\"Not Found\",\"description\":\"No data found, symbol may be delisted\"}}}"
    assert_eq(parse_yahoo_chart(refused, NOW), Err("No data found, symbol may be delisted"))
}

test "the market's state from the session's periods" {
    let periods = { pre: { start: 100, end: 200 }, regular: { start: 200, end: 300 }, post: { start: 300, end: 400 } }
    assert_eq(map([150, 250, 350, 450], (now) => market_state_at(periods, now)), ["pre", "open", "post", "closed"])
}

test "a quote older than the limit is stale" {
    assert(!is_stale(apple(), NOW + 60, 180))
    assert(is_stale(apple(), NOW + 600, 180))
}

test "prices, changes and percentages" {
    assert_eq(price_words(48211.5), "48,211.50")
    assert_eq(price_words(0.4321), "0.4321")
    assert_eq(signed_words(1.5), "+1.50")
    assert_eq(signed_words(0.0), "0.00")
}

test "a braille chart: one row a cell per two points, rising left to right" {
    let rising = braille_chart([1.0, 2.0, 3.0, 4.0], 2, 1)
    assert_eq(len(rising), 1)
    assert_eq(str.length(rising[0]), 2)
    assert_eq(braille_chart([1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0], 4, 2) |> len, 2)
    assert_eq(braille_chart([5.0], 3, 1), ["   "])
    // a cell with no dot is a space, never the empty braille pattern
    assert(!any(braille_chart([1.0, 1.0, 9.0, 9.0], 4, 3), (line) => str.contains(line, "\u{2800}")))
    assert_eq(braille_chart([1.0, 1.0, 1.0, 1.0], 2, 2)[0], "  ")
}

test "alerts: read from words, said back, met by a quote" {
    let alert = unwrap(parse_alert("aapl move 1%"))
    assert_eq(alert, { symbol: "AAPL", kind: "move", value: 1.0 })
    assert_eq(alert_words(alert), "AAPL move 1.0%")
    assert(is_alert_met(alert, apple()))
    assert(!is_alert_met(unwrap(parse_alert("AAPL above 400")), apple()))
    assert(is_alert_met(unwrap(parse_alert("AAPL below 330")), apple()))
    assert(is_err(parse_alert("AAPL sideways 3")))
    assert(is_err(parse_alert("AAPL move")))
}

test "Open-Meteo's forecast in words" {
    let weather = unwrap(parse_forecast(fixture("open_meteo.json"), NOW))
    assert_eq(weather.code, 3)
    assert_eq(sky_words(3), "Overcast")
    assert(str.starts_with(weather_words(weather), "17° Overcast · "))
    assert_eq(len(weather.daily), 3)
    assert(str.contains(forecast_url(40.71, -74.01), "latitude=40.71"))
}

test "a sparkline is block bars, lowest to highest" {
    assert_eq(block_sparkline([1.0, 2.0, 3.0, 8.0], 4), "▁▂▃█")
    assert_eq(block_sparkline([5.0, 5.0], 3), "▄▄▄")
    assert_eq(block_sparkline([5.0], 2), "  ")
}

test "a chart's ticks are round and cover the prices" {
    assert_eq(nice_ticks(101.3, 118.9, 4), [100.0, 110.0, 120.0])
    assert_eq(nice_ticks(101.3, 118.9, 5), [100.0, 105.0, 110.0, 115.0, 120.0])
    assert_eq(nice_ticks(0.42, 0.47, 3), [0.4, 0.425, 0.45, 0.475])
    assert_eq(tick_words(1250.0, 250.0), "1,250")
    assert_eq(tick_words(0.44, 0.02), "0.44")
}

test "the time axis speaks the range's language" {
    let moment = 1797355673
    assert_eq(time_label(moment, "1d", 0), "17:27")
    assert_eq(time_label(moment, "5d", 0), "Tue 15")
    assert_eq(time_label(moment, "1mo", 0), "15 Dec")
    assert_eq(time_label(moment, "1y", 0), "Dec '26")
}

test "a chart's points carry their times" {
    let quote = unwrap(parse_yahoo_chart(unwrap(fs.read_file("tests/fixtures/yahoo_chart_aapl.json")), 1797355673))
    assert_eq(len(quote.times), len(quote.points))
    assert(quote.times[0] > 0)
}

test "a quote carries the day's open and volume; volumes read short" {
    let quote = apple()
    assert_eq(quote.volume, 14611505)
    assert(quote.open > 300.0)
    assert_eq(len(quote.volumes), len(quote.points))
    assert_eq(map([845, 14611, 14611505, 2100000000], volume_words), ["845", "14.6K", "14.6M", "2.1B"])
}

// ── what the prices mean ────────────────────────────────────────────

use core.canvas { scale_over, row_of, line_dots, candle_column, bar_rows }
use core.market_data { usual_volume_by, average_daily_volume, next_dividend, company_profile, index_at }
use core.providers.quotes { day_shown, chart_events, with_quote_defaults }

let DAY = 86400
let NO_PRICES = { points: [], times: [], volumes: [], opens: [], highs: [], lows: [] }

test "a day's chart runs from the open to the close, with the late trading once it has closed" {
    let quote = apple()
    let (shown, span) = day_shown(quote)
    assert_eq(span, (1797345000, 1797368400))
    assert_eq(len(shown.points), len(quote.points))
    let late = { points: [330.0, 331.0], times: [1797368400, 1797368700], volumes: [0, 0] }
    let (closed, closed_span) = day_shown({ ...quote, market_state: "post", extended: late })
    assert_eq(len(closed.points), len(quote.points) + 2)
    assert_eq(last(closed.highs), 331.0)
    assert_eq(closed_span, (1797345000, quote.session.late))
}

test "dividends and splits come out oldest first, in words" {
    let events = chart_events(unwrap(json.parse("{\"dividends\": {\"200\": {\"amount\": 0.26, \"date\": 200}}, \"splits\": {\"100\": {\"date\": 100, \"numerator\": 4, \"denominator\": 1, \"splitRatio\": \"4:1\"}}}")))
    assert_eq(map(events, (event) => (event.kind, event.words)), [("split", "4:1"), ("dividend", "0.2600")])
    assert_eq(chart_events(()), [])
}

test "the usual volume by now counts the same stretch of each day before" {
    // Two days of three half hours, and today's, which is left out.
    let times = flatten(map([0, 1, 2], (day) => map(0..3, (step) => 1000 * DAY + day * DAY + 50000 + step * 1800)))
    let bars = { ...NO_PRICES, times: times, volumes: [100, 50, 50, 300, 50, 50, 9, 9, 9] }
    assert_eq(usual_volume_by(bars, 1800, times[6], 0), 200)
    assert_eq(usual_volume_by(bars, 2700, times[6], 0), 225)
    assert_eq(usual_volume_by(bars, 23400, times[6], 0), 300)
    assert_eq(usual_volume_by(bars, 1800, times[0], 0), ())
    assert_eq(average_daily_volume({ bars: bars, events: [] }, 2, 1002 * DAY + 60000), 50)
}

test "the next dividend is the last one's day plus the usual gap" {
    let paid = (day) => { kind: "dividend", time: day * DAY, amount: 0.25, words: "0.25" }
    let history = { bars: NO_PRICES, events: map([0, 91, 182, 274], paid) }
    assert_eq(next_dividend(history, 300 * DAY).time, 365 * DAY)
    assert_eq(next_dividend(history, 900 * DAY), (), "they have stopped")
    assert_eq(next_dividend({ ...history, events: [paid(1)] }, 2 * DAY), ())
}

test "a company that reports in another currency has its listing at home; others have none" {
    let matches = { quotes: [
        { symbol: "SAP", longname: "SAP SE", sector: "Technology", industry: "Software" },
        { symbol: "SAP.F", longname: "SAP SE" }, { symbol: "SAP.DE", longname: "SAP SE" }, { symbol: "SAP.TO", longname: "Saputo Inc." },
    ] }
    let abroad = company_profile(matches, "SAP", "USD", "EUR")
    assert_eq((abroad.home, abroad.home_currency, abroad.sector), ("SAP.DE", "EUR", "Technology"))
    assert_eq(company_profile(matches, "SAP", "USD", "USD").home, "")
    assert_eq(company_profile({ quotes: [] }, "^GSPC", "USD", "").name, "^GSPC")
}

test "a scale holds its prices; on a logarithmic one equal percentages are equal heights" {
    let plain = scale_over(100.0, 400.0, 5)
    assert(plain.bottom <= 100.0 && plain.top >= 400.0)
    let logs = scale_over(100.0, 10000.0, 5, true)
    assert_eq(logs.ticks, [100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0])
    assert_eq(row_of(logs, 1000.0, 21), 10)
    assert(!scale_over(-5.0, 5.0, 4, true).is_log, "no logarithm of a fall")
}

test "a line is joined between its points, a gap is left out, candles and bars fill their cells" {
    let scale = { bottom: 0.0, top: 1.0, ticks: [0.0, 1.0], step: 1.0, is_log: false }
    let dots = line_dots([0, 7], [0.0, 1.0], scale, 4, 2)
    assert(all([0, 1, 2, 3], (cell) => dots[cell] != 0 || dots[cell + 4] != 0), "every column has its dot")
    assert_eq(sum(line_dots([0, 3, 7], [(), 0.5, ()], scale, 4, 1) |> map((cell) => if cell == 0 => 0 else => 1)), 1)
    assert_eq(candle_column({ open: 0.4, high: 1.0, low: 0.0, close: 0.6 }, scale, 4), ["│", "╽", "╿", "│"])
    assert_eq(bar_rows([0.0, 0.5, 1.0, ()], 2), [[" ", " ", "█", " "], [" ", "█", "█", " "]])
    assert_eq((index_at([10, 20, 30], 25), index_at([10, 20, 30], 5), index_at([10, 20, 30], 99)), (1, -1, 2))
}

test "a quote kept without volumes or highs still has one for each point" {
    let kept = with_quote_defaults({ symbol: "OLD", points: [1.0, 2.0], times: [10, 20] })
    assert_eq((kept.volumes, kept.highs, kept.lows), ([0, 0], [1.0, 2.0], [1.0, 2.0]))
}

// ── studies and factors ─────────────────────────────────────────────

use core.studies { moving_average, exponential_average, relative_strength, bollinger_bands, average_true_range, convergence, volume_weighted_price, crossings }
use core.factors { index_for, sector_fund, relation_of, parts_of_move, move_between }

fn is_near(found, wanted) = math.abs(found - wanted) < 0.0001

test "averages start once they have enough prices" {
    assert_eq(moving_average([1.0, 2.0, 3.0, 4.0], 2), [(), 1.5, 2.5, 3.5])
    assert_eq(exponential_average([1.0, 3.0, 5.0], 3), [(), (), 3.0])
    assert_eq(exponential_average([1.0, 3.0, 5.0, 9.0], 3)[3], 6.0)
    assert_eq(moving_average([1.0], 5), [()])
}

test "the strength index, the bands, the true range and MACD come out as by hand" {
    assert_eq(relative_strength([1.0, 2.0, 3.0, 2.0], 2), [(), (), 100.0, 50.0])
    let bands = bollinger_bands([2.0, 4.0, 6.0, 8.0], 4, 2.0)
    assert(is_near(bands.middle[3], 5.0) && is_near(bands.upper[3], 5.0 + 2.0 * math.sqrt(5.0)) && bands.lower[2] == ())
    assert_eq(average_true_range([10.0, 15.0], [8.0, 13.0], [9.0, 14.0], 2), [(), 4.0])
    let flat = convergence(map(0..40, (index) => 5.0))
    assert_eq((flat.line[24], flat.line[25], flat.signal[32], flat.signal[33], flat.apart[39]), ((), 0.0, (), 0.0, 0.0))
    assert_eq(len(flat.signal), 40)
    assert_eq(volume_weighted_price([1.0, 4.0], [1.0, 4.0], [1.0, 4.0], [1, 2]), [1.0, 3.0])
    assert_eq(crossings([1.0, 3.0, 3.0, 1.0], [2.0, 2.0, (), 2.0]), [(1, true), (3, false)])
}

test "a share's market and sector, how it moves with them, and a move in parts" {
    assert_eq((index_for("SAP.DE"), index_for("SAP"), sector_fund("SAP", "Technology"), sector_fund("SAP.DE", "Technology")), ("^GDAXI", "^GSPC", "XLK", ""))
    let history_of = (prices) => { bars: { ...NO_PRICES, points: prices, times: map(0..len(prices), (index) => index * DAY) }, events: [] }
    let market_moves = map(0..60, (index) => math.sin(to_float(index)) / 50.0)
    let priced = (moves) => fold(moves, [100.0], (prices, move) => prices + [last(prices) * (1.0 + move)])
    let (market, share_of_it) = (history_of(priced(market_moves)), history_of(priced(map(market_moves, (move) => move * 1.5))))
    let relation = relation_of(share_of_it, market)
    assert(is_near(relation.beta, 1.5) && is_near(relation.correlation, 1.0) && relation.days == 60)
    assert_eq(relation_of(history_of([1.0, 2.0]), market), ())
    let parts = parts_of_move(3.0, 1.0, 1.5, 1.2)
    assert(is_near(parts.market, 1.2) && is_near(parts.sector, 0.5) && is_near(parts.own, 1.3))
    let rising = history_of([100.0, 110.0, 121.0])
    assert(is_near(move_between(rising, DAY - 1, DAY, ()), 10.0) && is_near(move_between(rising, 0, 2 * DAY, 150.0), 50.0))
    assert_eq(move_between(rising, -1, DAY, ()), ())
}

test "a day still trading is dated by its open, as the days before it" {
    use core.providers.quotes { with_last_day_opened }
    let days = { ...NO_PRICES, times: [50000, DAY + 50000, 2 * DAY + 61234] }
    assert_eq(with_last_day_opened(days).times, [50000, DAY + 50000, 2 * DAY + 50000])
    let an_hour_earlier = { ...NO_PRICES, times: [50000, DAY + 46400] }
    assert_eq(with_last_day_opened(an_hour_earlier).times, an_hour_earlier.times, "the clocks changed")
}

// ── what a company reports ──────────────────────────────────────────

use core.providers.fundamentals { parse_financials, financials_url }
use core.providers.filings { parse_quarters, parse_reports, parse_company_number }
use core.company { quarters_of, next_report, year_of_earnings, standing_of, shares_of, last_year_of, amount_words, moment_of_date }

let YAHOO_SERIES = "{\"timeseries\": {\"result\": [{\"meta\": {\"type\": [\"annualOperatingRevenue\"]}, \"annualOperatingRevenue\": [null, {\"asOfDate\": \"2025-12-31\", \"currencyCode\": \"EUR\", \"reportedValue\": {\"raw\": 36800000000}}]}, {\"meta\": {\"type\": [\"quarterlyNetIncome\"]}}]}}"

test "Yahoo's series are read by name; none at all is an error" {
    let read = unwrap(parse_financials(YAHOO_SERIES))
    assert_eq((read.currency, read.yearly.OperatingRevenue, read.quarterly.NetIncome), ("EUR", [{ date: "2025-12-31", value: 36800000000.0 }], []))
    assert(is_err(parse_financials("{\"timeseries\": {\"result\": []}}")))
    assert(str.contains(financials_url("^GSPC"), "%5EGSPC") && str.contains(financials_url("SAP"), "quarterlyPeRatio"))
}

// A year of filings: three quarters and the year, the first quarter
// filed again later.
fn filed(start, end, value, day) = `{"start": "${start}", "end": "${end}", "val": ${value}, "filed": "${day}"}`
let FILED_EARNINGS = "{\"units\": {\"USD/shares\": [" + str.join([
    filed("2025-01-01", "2025-03-31", 1.0, "2025-04-30"), filed("2025-01-01", "2025-03-31", 1.1, "2026-04-30"), filed("2025-04-01", "2025-06-30", 1.2, "2025-07-30"),
    filed("2025-01-01", "2025-06-30", 2.2, "2025-07-30"), filed("2025-07-01", "2025-09-30", 1.3, "2025-10-30"), filed("2025-01-01", "2025-12-31", 5.0, "2026-01-30"),
    filed("2026-01-01", "2026-03-31", 1.5, "2026-04-30"),
], ", ") + "]}}"

test "the quarters filed with the SEC, the fourth from the year, each as filed last" {
    let quarters = unwrap(parse_quarters(FILED_EARNINGS))
    assert_eq(map(quarters, (quarter) => quarter.date), ["2025-03-31", "2025-06-30", "2025-09-30", "2025-12-31", "2026-03-31"])
    assert(quarters[0].value == 1.1 && is_near(quarters[3].value, 1.4))
    let hits = "{\"hits\": {\"hits\": [{\"_id\": \"99\", \"_source\": {\"tickers\": \"SAPX\"}}, {\"_id\": \"1000184\", \"_source\": {\"tickers\": \"SAP, SAPGF\"}}]}}"
    assert_eq((parse_company_number(hits, "SAP"), parse_company_number(hits, "ZZZ")), ("0001000184", ""))
    let filings = "{\"filings\": {\"recent\": {\"form\": [\"8-K\", \"8-K\", \"10-Q\"], \"items\": [\"2.02,9.01\", \"5.02\", \"\"], \"acceptanceDateTime\": [\"2026-04-30T20:30:00.000Z\", \"2026-03-01T12:00:00.000Z\", \"2026-04-30T21:00:00.000Z\"]}}}"
    assert_eq(unwrap(parse_reports(filings)), { moments: [moment_of_date("2026-04-30") + 73800], is_abroad: false })
}

test "a quarter beside the year before, its report and the next day's move" {
    let open_on = (date) => moment_of_date(date) + 48600
    let history = { bars: { ...NO_PRICES, points: [100.0, 100.0, 110.0], times: [open_on("2026-04-29"), open_on("2026-04-30"), open_on("2026-05-01")] }, events: [] }
    let earnings = { quarters: unwrap(parse_quarters(FILED_EARNINGS)), reports: [moment_of_date("2026-04-30") + 73800], is_abroad: false }
    let quarters = quarters_of(earnings, (), history)
    let newest = quarters[0]
    assert_eq((newest.date, newest.value, newest.year_before), ("2026-03-31", 1.5, 1.1))
    assert(is_near(newest.reaction, 10.0), "reported after the close, so the next day moves")
    assert_eq(next_report(quarters, open_on("2026-05-01")), moment_of_date("2027-04-29") + 73800)
    assert(is_near(year_of_earnings(quarters), 1.5 + 1.4 + 1.3 + 1.2))
    assert_eq(year_of_earnings(quarters, 2), ())
    let split = { ...history, events: [{ kind: "split", time: open_on("2026-05-01"), amount: 2.0, words: "2:1" }] }
    assert_eq(quarters_of(earnings, (), split)[0].value, 0.75, "a split since halves it")
}

test "margins, the last twelve months and where a ratio stands in its past" {
    let quarter = (date, value) => { date: date, value: value }
    let ratios = { currency: "USD", yearly: #{ "PeRatio": [quarter("2024-12-31", 40.0)] }, quarterly: #{ "PeRatio": [quarter("2025-09-30", 20.0)], "NetIncome": map(["a", "b", "c", "d", "e"], (date) => quarter(date, 2.0)) } }
    let history = { bars: { ...NO_PRICES, points: [50.0, 60.0], times: [moment_of_date("2025-09-30"), moment_of_date("2025-10-30")] }, events: [] }
    assert_eq(standing_of(ratios, "PeRatio", history, 75.0), { now: 30.0, low: 20.0, high: 40.0, since: "2024-12-31" })
    assert_eq(standing_of(ratios, "PbRatio", history, 75.0), ())
    assert_eq(last_year_of(ratios, "NetIncome"), 8.0)
    assert_eq(shares_of([quarter("a", 5.0), quarter("b", 1.0)], [quarter("a", 20.0)]), [quarter("a", 25.0)])
    assert_eq(map([4120000000000.0, -26800000000.0, 480200000.0], amount_words), ["4.12T", "-26.8B", "480.2M"])
}

// ── risk ────────────────────────────────────────────────────────────

use core.risk { depths_of, worst_drawdown, swing_of, spread_of, monthly_returns, median_of }

test "the worst fall, from its high to its low and back" {
    let closes = [100.0, 120.0, 90.0, 60.0, 100.0, 120.0, 110.0]
    let times = map([0, 1, 2, 3, 4, 5, 6], (day) => day * DAY)
    assert_eq(worst_drawdown({ ...NO_PRICES, points: closes, times: times }), { depth: -50.0, high_at: DAY, low_at: 3 * DAY, back_at: 5 * DAY })
    assert_eq(worst_drawdown({ ...NO_PRICES, points: [1.0, 2.0], times: [0, DAY] }), ())
    assert_eq(depths_of([10.0, 5.0, 20.0]), [0.0, -50.0, 0.0])
}

test "the swing is the daily moves' spread as a yearly rate" {
    let closes = fold(0..60, [100.0], (all, index) => all + [last(all) * (if index % 2 == 0 => 1.01 else => 0.99)])
    let swing = swing_of(closes, 30)
    assert(math.abs(swing.now - math.sqrt(252.0)) < 0.01, "1% a day either way")
    assert_eq(swing_of([1.0, 2.0], 30), ())
}

test "the days by size, the months close to close, the middle value" {
    assert_eq(spread_of([-6.0, -0.5, 0.0, 0.4, 7.0], [-5.0, 0.0, 5.0]), [1, 1, 2, 1])
    let on = (date) => moment_of_date(date) + 48600
    let bars = { ...NO_PRICES, points: [100.0, 110.0, 99.0, 198.0], times: [on("2025-11-28"), on("2025-12-01"), on("2025-12-31"), on("2026-01-30")] }
    assert_eq(map(monthly_returns(bars), (each) => (each.year, each.month, math.round(each.percent))), [(2025, 12, -1), (2026, 1, 100)])
    assert_eq((median_of([3.0, 1.0, 2.0]), median_of([1.0, 2.0]), median_of([])), (2.0, 1.5, ()))
}

use core.spreadsheet { prices_csv, reports_csv }

test "prices and reports as comma-separated values" {
    let quote = { ...unwrap(parse_financials(YAHOO_SERIES)), range: "1d", times: [moment_of_date("2026-12-18") + 34200], points: [2.5], opens: [1.0], highs: [3.0], lows: [0.5], volumes: [10] }
    let words = prices_csv(quote, 0)
    assert_eq(str.lines(words)[0], "date,open,high,low,close,volume")
    assert(str.starts_with(str.lines(words)[1], "2026-12-18 09:30,1") && str.ends_with(str.lines(words)[1], ",10"))
    assert(str.starts_with(str.lines(prices_csv({ ...quote, range: "1y" }, 0))[1], "2026-12-18,1"))
    assert_eq(str.lines(reports_csv(unwrap(parse_financials(YAHOO_SERIES)), true))[0], "in EUR,2025-12-31")
}

use core.overview { parse_movers }
use core.providers.filings { NO_TRADES, parse_filings, with_insider_report }
use core.providers.releases { parse_release_days, parse_last_reading, MAIN_RELEASES }
use core.screens { parse_screen, meets_screen }
use sources.net { with_access }

test "a company's filings are listed in plain words, its insiders' reports apart" {
    let filed = unwrap(parse_filings(fixture("sec_filings_crm.json"), "0001108524"))
    assert_eq(map(filed.filings, (filing) => (filing.form, filing.words)), [
        ("10-Q", "Quarterly report to 2026-10-31"), ("8-K", "Results"), ("8-K", "A disclosure to investors"),
        ("DEF 14A", "Proxy statement for the shareholders' meeting"), ("10-K", "Annual report to 2026-01-31"),
    ])
    assert_eq(first(filed.filings).url, "https://www.sec.gov/Archives/edgar/data/1108524/000110852426000260/crm-20261031.htm")
    assert_eq(len(filed.insider_reports), 2)
    assert(str.ends_with(first(filed.insider_reports).url, "/000110852426000266/form4.xml"), "the data, without the folder of the page made from it")
}

test "an insider's trades on the market are added up; a grant is none" {
    let trade = (code, shares, price) => `<nonDerivativeTransaction><transactionCoding><transactionFormType>4</transactionFormType><transactionCode>${code}</transactionCode></transactionCoding><transactionAmounts><transactionShares><value>${shares}</value></transactionShares><transactionPricePerShare><value>${price}</value></transactionPricePerShare></transactionAmounts></nonDerivativeTransaction>`
    let trades = with_insider_report(NO_TRADES, "<ownershipDocument>" + trade("S", "100", "250.5") + trade("A", "900", "0") + trade("P", "10", "200") + "</ownershipDocument>")
    assert_eq((trades.sold, trades.sold_value, trades.bought_value, trades.reports), (100.0, 25050.0, 2000.0, 1))
}

test "a screen is a name and conditions on the table's columns; an unknown value meets none" {
    let screen = unwrap(parse_screen("cheap pe < 20 and cap > 200B", ["pe", "cap"]))
    assert_eq(screen.name, "cheap")
    assert(meets_screen(screen, #{ "pe": 12.0, "cap": 300000000000.0 }))
    assert(!meets_screen(screen, #{ "pe": 12.0, "cap": 100000000000.0 }))
    assert(!meets_screen(screen, #{ "cap": 300000000000.0 }))
    assert(str.contains(show(parse_screen("cheap price < 20", ["pe"])), "price is no column"))
    assert(is_err(parse_screen("cheap pe", ["pe"])))
}

test "the main economic releases are kept, with what they last said" {
    let days = unwrap(parse_release_days("{\"release_dates\": [{\"release_id\": 10, \"release_name\": \"Consumer Price Index\", \"date\": \"2027-01-13\"}, {\"release_id\": 50, \"release_name\": \"Employment Situation\", \"date\": \"2027-01-08\"}, {\"release_id\": 7, \"release_name\": \"Coinbase Cryptocurrencies\", \"date\": \"2027-01-02\"}]}"))
    assert_eq(map(days, (release) => release.label), ["Jobs and unemployment", "Consumer prices"])
    assert_eq(parse_last_reading("{\"observations\": [{\"date\": \"2026-11-01\", \"value\": \"2.7431\"}]}", MAIN_RELEASES[0]), "2.7% on the year")
    assert_eq(parse_last_reading("{\"observations\": [{\"date\": \"2026-11-01\", \"value\": \".\"}]}", MAIN_RELEASES[0]), "")
}

test "the SEC's contact goes to its documents only, and FRED's key never into an error" {
    let echo = (url, headers) => Err(url + " " + show(headers["user-agent"] ?? "none"))
    let get = with_access(echo, "A Reader reader@example.com", "secret")
    assert(str.contains(show(get("https://www.sec.gov/Archives/x.htm", #{})), "reader@example.com"))
    assert(!str.contains(show(get("https://data.sec.gov/submissions/x.json", #{})), "reader@example.com"))
    assert(!str.contains(show(get("https://api.stlouisfed.org/fred/releases/dates?file_type=json", #{})), "secret"))
}

test "the day's movers come with a price and no chart" {
    let movers = unwrap(parse_movers(fixture("yahoo_day_gainers.json"), NOW))
    assert_eq(len(movers), 3)
    assert(all(movers, (quote) => quote.change_percent > 0.0 && quote.price > 0.0 && len(quote.points) == 0))
}

test "an alert's crossing is found in the prices of a time nobody looked" {
    use core.crossings { first_crossing }
    // two days of four half hours, the second day opening higher
    let day = 86400 * 20000 + 14 * 3600
    let times = map(0..4, (index) => day + index * 1800) + map(0..4, (index) => day + 86400 + index * 1800)
    let closes = [100.0, 101.0, 102.0, 101.0, 106.0, 107.0, 104.0, 99.0]
    let bars = { points: closes, times: times, volumes: map(closes, (each) => 0), opens: [100.0, 100.0, 101.0, 102.0, 105.5, 106.0, 107.0, 104.0],
        highs: map(closes, (price) => price + 1.0), lows: map(closes, (price) => price - 1.0) }
    let crossed = (kind, value, since) => first_crossing({ symbol: "A", kind: kind, value: value }, bars, since, 1800)
    assert_eq(crossed("above", 102.5, day), { price: 102.5, time: times[2], by_day: false })
    // opened past the level: the open is the price
    assert_eq(crossed("above", 104.0, day).price, 105.5)
    assert_eq(crossed("below", 100.5, times[3] + 1).time, times[7])
    // already past it when the time begins, and never back
    assert_eq(crossed("above", 50.0, day), ())
    assert_eq(crossed("move", 5.0, day), { price: 106.0, time: times[4], by_day: false })
    assert_eq(crossed("move", 9.0, day), ())
    // a bar under way counts by its close alone
    assert_eq(crossed("above", 102.5, times[2] + 60).time, times[4])
}
