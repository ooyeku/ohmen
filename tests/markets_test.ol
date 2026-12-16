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
    assert_eq(YAHOO_PROVIDER.quote_url("^GSPC", "1d"), "https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?range=1d&interval=5m&includePrePost=false")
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
    assert_eq(time_label(moment, "1mo", 0), "Dec 15")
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
