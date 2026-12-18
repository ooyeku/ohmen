//! quotes: market prices behind one adapter. A provider answers a URL for
//! a symbol and a range, and reads its response into a Quote; the rest of
//! ohmen only ever sees Quotes, so another provider is one more record
//! here. Yahoo's public chart endpoint is the one built in: no key, a
//! day's prices in five-minute steps, the session's hours. Also here: the
//! braille charts quotes draw, and alerts. Pure: no I/O.

/// A symbol's price at a moment. `change` and `change_percent` are
/// against the previous close; `market_state` is `"pre"`, `"open"`,
/// `"post"` or `"closed"`; `quote_time` is when the exchange set the
/// price and `fetched_at` when ohmen asked (Unix seconds); `points` are
/// the range's closing prices, oldest first, `times` when each was set
/// and `volumes` how much traded in each step; `open` is the day's first
/// price and `volume` the day's shares traded so far. `opens`, `highs`
/// and `lows` are each step's other prices; `extended` is a day's trading
/// outside the session, before the open and after the close; `session`
/// is when the day's trading opens and closes; `events` are the
/// dividends and splits in the range.
share type Quote = {
    symbol: String,
    name: String,
    currency: String,
    exchange: String,
    price: Float,
    previous_close: Float,
    open: Float,
    volume: Int,
    change: Float,
    change_percent: Float,
    day_high: Float,
    day_low: Float,
    year_high: Float,
    year_low: Float,
    market_state: String,
    quote_time: Int,
    fetched_at: Int,
    range: String,
    points: [Float],
    times: [Int],
    volumes: [Int],
    opens: [Float],
    highs: [Float],
    lows: [Float],
    extended: ExtendedHours,
    session: Session | (),
    events: [MarketEvent],
}

/// A day's prices outside its session, oldest first.
share type ExtendedHours = { points: [Float], times: [Int], volumes: [Int] }

/// A trading day: when the early trading starts, the session opens and
/// closes, and the late trading ends (Unix seconds).
share type Session = { early: Int, open: Int, close: Int, late: Int }

/// Something that happened to a share on a day: `kind` `"dividend"`
/// (`amount` a share) or `"split"` (`words` its ratio, `2:1`).
share type MarketEvent = { kind: String, time: Int, amount: Float, words: String }

/// An alert on a symbol: `kind` `"move"` (the day's change passes
/// `value` percent either way), `"above"` or `"below"` (the price passes
/// `value`).
share type QuoteAlert = { symbol: String, kind: String, value: Float }

/// A symbol Yahoo's search found: its symbol, its name, where it trades
/// and what kind of thing it is (`Equity`, `ETF`, `Index`).
share type SymbolMatch = { symbol: String, name: String, exchange: String, kind: String }

/// The ranges a quote's page can show, as the provider names them.
share let QUOTE_RANGES = ["1d", "5d", "1mo", "6mo", "ytd", "1y", "5y", "max"]

/// Each range as the range tabs say it.
share let RANGE_LABELS = #{ "1d": "1D", "5d": "5D", "1mo": "1M", "6mo": "6M", "ytd": "YTD", "1y": "1Y", "5y": "5Y", "max": "MAX" }

let YAHOO_CHART_API = "https://query1.finance.yahoo.com/v8/finance/chart/"
// Each range's step between prices, chosen so a range is a few hundred
// points at most.
let RANGE_INTERVALS = #{ "1d": "5m", "5d": "30m", "1mo": "1d", "6mo": "1d", "ytd": "1d", "1y": "1d", "5y": "1wk", "max": "3mo" }
// What ohmen asks of a range besides its prices: a day's trading before
// the open and after the close, a longer range's dividends and splits.
let DAY_EXTRAS = "&includePrePost=true"
let RANGE_EXTRAS = "&includePrePost=false&events=div,split"
let NO_EXTENDED_HOURS = { points: [], times: [], volumes: [] }
let YAHOO_SEARCH_API = "https://query2.finance.yahoo.com/v1/finance/search"
let LEFT_OUT_QUOTE_TYPES = ["FUTURE", "OPTION"]
let SPARK_BARS = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
let BRAILLE_BASE = 10240
// The dot bits of a braille cell's left and right column, top to bottom.
let LEFT_DOTS = [1, 2, 4, 64]
let RIGHT_DOTS = [8, 16, 32, 128]
let DOTS_A_CELL = 4

/// Yahoo's chart URL for a symbol over a range.
share fn yahoo_quote_url(symbol: String, range: String = "1d") -> String = {
    let interval = RANGE_INTERVALS[range] ?? "5m"
    yahoo_chart_url(symbol, range, interval) + (if range == "1d" => DAY_EXTRAS else => RANGE_EXTRAS)
}

/// Yahoo's chart URL for a symbol, `range` long in steps of `interval`.
share fn yahoo_chart_url(symbol: String, range: String, interval: String) -> String =
    `${YAHOO_CHART_API}${http.encode_query({ s: symbol }) |> str.replace("s=", "")}?range=${range}&interval=${interval}`

/// Yahoo's chart response read into a Quote, `now` in Unix seconds;
/// `Err` with the provider's own words when it refused (an unknown
/// symbol), or when the response is not a chart.
share fn parse_yahoo_chart(text: String, now: Int, range: String = "1d") -> Result<Quote, String> = {
    let result = yahoo_chart_result(text)?
    let meta = result.meta
    let session = session_of(meta)
    let bars = if contains(INTRADAY_RANGES, range) => chart_bars(result) else => with_last_day_opened(chart_bars(result))
    let in_session = if range != "1d" || session == () => bars else => bars_where(bars, (moment) => moment >= session.open && moment < session.close)
    // Before the open a day has only its early trading: that is its line.
    let shown = if len(in_session.times) == 0 => bars else => in_session
    let extended = if len(in_session.times) == 0 || len(in_session.times) == len(bars.times) => NO_EXTENDED_HOURS
        else => bars_where(bars, (moment) => moment < session.open || moment >= session.close)
    let points = shown.points
    let first_open = first(shown.opens)
    let price = to_float(meta.regularMarketPrice ?? last(points) ?? 0)
    let previous_close = to_float(meta.chartPreviousClose ?? meta.previousClose ?? price)
    let reference_close = if range == "1d" => to_float(meta.previousClose ?? previous_close) else => previous_close
    let change = price - reference_close
    Ok({
        symbol: show(meta.symbol ?? ""),
        name: show(meta.shortName ?? meta.longName ?? meta.symbol ?? ""),
        currency: show(meta.currency ?? ""),
        exchange: show(meta.fullExchangeName ?? meta.exchangeName ?? ""),
        price: price,
        previous_close: reference_close,
        open: to_float(meta.regularMarketOpen ?? (if range == "1d" => first_open else => ()) ?? reference_close),
        volume: to_int(meta.regularMarketVolume ?? 0),
        change: change,
        change_percent: if reference_close == 0.0 => 0.0 else => change / reference_close * 100.0,
        day_high: to_float(meta.regularMarketDayHigh ?? price),
        day_low: to_float(meta.regularMarketDayLow ?? price),
        year_high: to_float(meta.fiftyTwoWeekHigh ?? 0),
        year_low: to_float(meta.fiftyTwoWeekLow ?? 0),
        market_state: market_state_at(meta.currentTradingPeriod, now),
        quote_time: meta.regularMarketTime ?? now,
        fetched_at: now,
        range: range,
        points: points,
        times: shown.times,
        volumes: shown.volumes,
        opens: shown.opens,
        highs: shown.highs,
        lows: shown.lows,
        extended: { points: extended.points, times: extended.times, volumes: extended.volumes },
        session: session,
        events: chart_events(result.events),
    })
}

/// Prices in steps, oldest first: each step's time, its open, high, low
/// and close (`points`), and its volume.
share type Bars = { points: [Float], times: [Int], volumes: [Int], opens: [Float], highs: [Float], lows: [Float] }

/// The one result in a Yahoo chart answer, or `Err` with its reason.
share fn yahoo_chart_result(text: String) -> Result<Any, String> = {
    let document = json.parse(text)?
    let chart = document.chart
    if chart == () => return Err("not a chart response")
    if chart.error != () => return Err(show(chart.error.description ?? chart.error.code ?? "refused"))
    let result = first(chart.result ?? [])
    if result == () => Err("no data for this symbol") else => Ok(result)
}

/// The steps of a Yahoo chart result that have a price.
share fn chart_bars(result: Any) -> Bars = {
    let quote = first(result.indicators.quote ?? []) ?? #{}
    let closes = quote.close ?? []
    let priced = filter(0..len(closes), (index) => closes[index] != ())
    let stamps = result.timestamp ?? []
    let prices_of = (values) => map(priced, (index) => to_float((values ?? [])[index] ?? closes[index]))
    {
        points: prices_of(closes),
        times: map(priced, (index) => stamps[index] ?? 0),
        volumes: map(priced, (index) => to_int((quote.volume ?? [])[index] ?? 0)),
        opens: prices_of(quote.open),
        highs: prices_of(quote.high),
        lows: prices_of(quote.low),
    }
}

/// Daily bars with the last one's time at its open like the others': while
/// a day trades, Yahoo dates its bar by the latest trade.
share fn with_last_day_opened(bars: Bars) -> Bars = {
    let count = len(bars.times)
    if count < 2 => return bars
    let (before, latest) = (bars.times[count - 2], bars.times[count - 1])
    let since_open = (latest - before) % SECONDS_A_DAY
    if since_open > SECONDS_A_DAY / 2 => bars else => { ...bars, times: col.set(bars.times, count - 1, latest - since_open) }
}

let SECONDS_A_DAY = 86400
let INTRADAY_RANGES = ["1d", "5d"]

/// The bars whose time `keeps` holds for.
share fn bars_where(bars: Bars, keeps: (Int) -> Bool) -> Bars = {
    let kept = filter(0..len(bars.times), (index) => keeps(bars.times[index]))
    let pick = (values) => map(kept, (index) => values[index])
    { points: pick(bars.points), times: pick(bars.times), volumes: pick(bars.volumes), opens: pick(bars.opens), highs: pick(bars.highs), lows: pick(bars.lows) }
}

/// The dividends and splits a Yahoo chart answer lists, oldest first.
share fn chart_events(events: Any) -> [MarketEvent] = {
    if events == () => return []
    let dividends = map(map_values(events.dividends ?? #{}), (paid) => { kind: "dividend", time: paid.date ?? 0, amount: to_float(paid.amount ?? 0), words: price_words(to_float(paid.amount ?? 0)) })
    let splits = map(map_values(events.splits ?? #{}), (split) => { kind: "split", time: split.date ?? 0, amount: to_float(split.numerator ?? 1) / to_float(split.denominator ?? 1), words: show(split.splitRatio ?? "") })
    col.sort_by(dividends + splits, (event) => event.time)
}

// The trading day the prices are of. Yahoo says it twice: the periods of
// the prices answered, and the current day's.
fn session_of(meta: Any) -> Session | () = {
    let periods = meta.currentTradingPeriod
    if periods == () || periods.regular == () => return ()
    let answered = if typeof(meta.tradingPeriods) == "List" || meta.tradingPeriods == () => () else => meta.tradingPeriods
    let period = (name) => first(first((answered ?? #{})[name] ?? []) ?? []) ?? periods[name] ?? periods.regular
    { early: period("pre").start, open: period("regular").start, close: period("regular").end, late: period("post").end }
}

/// The steps a day's chart shows and the stretch of time it spans: the
/// session from its open to its close while it trades, with the late
/// trading after it once it has closed. Before the open the stretch
/// starts with the early trading. `()` for a quote with no session.
share fn day_shown(quote: Quote) -> (Quote, (Int, Int)) | () = {
    let session = quote.session
    if session == () || len(quote.times) == 0 => return ()
    if last(quote.times) < session.open => return (quote, (session.early, session.close))
    let late = filter(0..len(quote.extended.times), (index) => quote.extended.times[index] >= session.close)
    if len(late) == 0 || quote.market_state == "open" => return (quote, (session.open, session.close))
    let late_points = map(late, (index) => quote.extended.points[index])
    let with_late = { ...quote,
        points: quote.points + late_points, times: quote.times + map(late, (index) => quote.extended.times[index]),
        volumes: quote.volumes + map(late, (index) => quote.extended.volumes[index]),
        opens: quote.opens + late_points, highs: quote.highs + late_points, lows: quote.lows + late_points }
    (with_late, (session.open, session.late))
}

/// Where the market is in its day at `now`, from the session's periods
/// (`{ pre, regular, post }`, each `{ start, end }`).
share fn market_state_at(periods: Any, now: Int) -> String = {
    if periods == () => return "closed"
    if is_within(periods.regular, now) => "open"
    else if is_within(periods.pre, now) => "pre"
    else if is_within(periods.post, now) => "post"
    else => "closed"
}

/// `quote` with every field a quote kept by an older ohmen may lack
/// filled in with "not given": no exchange, no open, no volume.
share fn with_quote_defaults(quote: Map) -> Quote = {
    let points = quote.points ?? []
    let a_point_each = (values, instead) => if values != () && len(values) == len(points) => values else => instead
    {
        symbol: "", name: quote.symbol ?? "", currency: "", exchange: "", price: 0.0, previous_close: 0.0, open: 0.0, volume: 0,
        change: 0.0, change_percent: 0.0, day_high: 0.0, day_low: 0.0, year_high: 0.0, year_low: 0.0, market_state: "closed",
        quote_time: 0, fetched_at: 0, range: "1d", points: [], times: [], extended: NO_EXTENDED_HOURS, session: (), events: [],
        ...quote,
        // Each point has these, so a cursor can read any of them.
        volumes: a_point_each(quote.volumes, map(points, (point) => 0)),
        opens: a_point_each(quote.opens, points), highs: a_point_each(quote.highs, points), lows: a_point_each(quote.lows, points),
    }
}

/// Is a quote too old to stand as current? A quote fetched more than
/// `stale_after` seconds ago is stale, whatever the market is doing.
share fn is_stale(quote: Quote, now: Int, stale_after: Int) -> Bool = now - (quote.fetched_at ?? 0) > stale_after

/// A price as a quote panel shows it: two decimals, thousands grouped,
/// four decimals under one (a penny stock, a currency).
share fn price_words(price: Float) -> String =
    if math.abs(price) < 1.0 => str.fixed(price, 4)
    else => str.thousands(price, 2)

/// A signed change: `+1.25`, `-0.40`.
share fn signed_words(change: Float) -> String = {
    let sign = if change > 0.0 => "+" else if change < 0.0 => "-" else => ""
    sign + str.thousands(math.abs(change), 2)
}

/// A count of shares as a column shows it: `845`, `14.6K`, `14.6M`,
/// `2.1B`.
share fn volume_words(volume: Int) -> String = {
    let amount = to_float(volume)
    if amount >= 1000000000.0 => str.fixed(amount / 1000000000.0, 1) + "B"
    else if amount >= 1000000.0 => str.fixed(amount / 1000000.0, 1) + "M"
    else if amount >= 1000.0 => str.fixed(amount / 1000.0, 1) + "K"
    else => to_string(volume)
}

/// A signed percentage: `+1.06%`.
share fn signed_percent_words(percent: Float) -> String = signed_words(percent) + "%"

/// A sparkline of `points` in block elements, `width` cells: one bar a
/// cell, eight heights. Blocks draw the same in every font; braille, in
/// a font that shows a cell's unraised dots, does not.
share fn block_sparkline(points: [Float], width: Int) -> String = {
    let cells = max(1, width)
    if len(points) < 2 => return str.repeat(" ", cells)
    let samples = map(0..cells, (cell) => points[cell * (len(points) - 1) / max(1, cells - 1)])
    let low = min(samples)
    let spread = max(samples) - low
    let top = len(SPARK_BARS) - 1
    str.join(map(samples, (price) => SPARK_BARS[if spread <= 0.0 => top / 2 else => to_int(math.round((price - low) / spread * to_float(top)))]), "")
}

/// A line chart of `points` in braille, `width` cells wide and `rows`
/// tall (each cell is two points across and four dots up): a list of
/// `rows` strings, top first. Fewer points than columns are spread out;
/// more are sampled.
///
/// The scale runs from the lowest point to the highest unless `scale`
/// gives `(low, high)` (a chart with an axis passes its ticks' ends). A
/// cell with no dot is a space: the empty braille pattern shows as faint
/// dots in many fonts.
share fn braille_chart(points: [Float], width: Int, rows: Int = 1, scale: (Float, Float) | () = ()) -> [String] = {
    let columns = max(1, width) * 2
    let dots_tall = max(1, rows) * DOTS_A_CELL
    if len(points) < 2 => return map(0..rows, (unused) => str.repeat(" ", max(1, width)))
    let samples = map(0..columns, (column) => points[column * (len(points) - 1) / max(1, columns - 1)])
    let low = if scale == () => min(samples) else => scale[0]
    let high = if scale == () => max(samples) else => scale[1]
    let spread = if high - low == 0.0 => 1.0 else => high - low
    // Each column's dot height, 0 at the bottom.
    let heights = map(samples, (price) => clamp(math.round((price - low) / spread * to_float(dots_tall - 1)) |> to_int, 0, dots_tall - 1))
    let mut cells = map(0..(rows * max(1, width)), (unused) => 0)
    for column in 0..columns {
        let height = heights[column]
        let previous = if column == 0 => height else => heights[column - 1]
        let bottom = min(height, previous)
        let top = max(height, previous)
        // A step between columns is drawn as a stroke, so the line stays joined.
        for dot in bottom..(top + 1) {
            let from_top = dots_tall - 1 - dot
            let row = from_top / DOTS_A_CELL
            let within = from_top % DOTS_A_CELL
            let cell = row * max(1, width) + column / 2
            let bit = if column % 2 == 0 => LEFT_DOTS[within] else => RIGHT_DOTS[within]
            cells = col.set(cells, cell, cells[cell] | bit)
        }
    }
    map(0..rows, (row) => {
        let start = row * max(1, width)
        str.join(map(start..(start + max(1, width)), (cell) => if cells[cell] == 0 => " " else => str.from_char_code(BRAILLE_BASE + cells[cell])), "")
    })
}

/// The alert a watch command names: `NVDA move 5%`, `AAPL above 300`,
/// `TSLA below 180`; `Err` says what was wrong.
share fn parse_alert(words: String) -> Result<QuoteAlert, String> = {
    let parts = str.words(str.trim(words))
    if len(parts) != 3 => return Err("say it as: SYMBOL move 5% | above 300 | below 180")
    let symbol = str.to_upper(parts[0])
    let kind = str.to_lower(parts[1])
    if !contains(["move", "above", "below"], kind) => return Err(`${kind}? use move, above or below`)
    let value = str.parse_float(str.replace(str.replace(parts[2], "%", ""), ",", ""))
    match value {
        Ok(number) if number > 0.0 => Ok({ symbol: symbol, kind: kind, value: number }),
        _ => Err(`${parts[2]} is not a positive number`),
    }
}

/// An alert as a watch command says it.
share fn alert_words(alert: QuoteAlert) -> String =
    if alert.kind == "move" => `${alert.symbol} move ${str.fixed(alert.value, 1)}%`
    else => `${alert.symbol} ${alert.kind} ${price_words(alert.value)}`

/// Does `quote` set `alert` off?
share fn is_alert_met(alert: QuoteAlert, quote: Quote) -> Bool = match alert.kind {
    "move" => math.abs(quote.change_percent) >= alert.value,
    "above" => quote.price >= alert.value,
    "below" => quote.price <= alert.value,
    _ => false,
}

fn is_within(period: Any, now: Int) -> Bool = period != () && now >= (period.start ?? 0) && now < (period.end ?? 0)

/// Yahoo's symbol search for `query`: equities, funds, indexes and
/// crypto, no news.
share fn yahoo_search_url(query: String) -> String =
    YAHOO_SEARCH_API + "?" + http.encode_query({ q: query }) + "&quotesCount=8&newsCount=0&listsCount=0"

/// Yahoo's symbol search read into `[{ symbol, name, exchange, kind }]`,
/// best match first; futures and options left out (they are not what a
/// watchlist wants).
share fn parse_yahoo_search(body: String) -> Result<[SymbolMatch], String> = {
    let value = match json.parse(body) {
        Ok(parsed) => parsed,
        Err(_) => return Err("the search answer is not JSON"),
    }
    let quotes = if typeof(value) == "List" || typeof(value) == "String" => [] else => value.quotes ?? []
    Ok(quotes
        |> filter((quote) => quote.symbol != () && !contains(LEFT_OUT_QUOTE_TYPES, quote.quoteType ?? ""))
        |> map((quote) => {
            symbol: str.to_upper(show(quote.symbol)),
            name: show(quote.longname ?? quote.shortname ?? quote.symbol),
            exchange: show(quote.exchDisp ?? quote.exchange ?? ""),
            kind: show(quote.typeDisp ?? quote.quoteType ?? ""),
        }))
}

// Values are not hoisted: the provider names its functions, so it comes
// after them.
/// A provider: a name, how to ask for a symbol over a range, and how to
/// read the answer (`Ok(quote)` or `Err(why)`).
share let YAHOO_PROVIDER = {
    name: "Yahoo Finance",
    quote_url: yahoo_quote_url,
    parse_quote: parse_yahoo_chart,
}
