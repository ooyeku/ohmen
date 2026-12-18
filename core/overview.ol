//! overview: what the market's overview shows: the indices, the sectors
//! by the funds that hold them, rates, currencies and commodities, each
//! under a plain name, and the day's movers as Yahoo lists them. Pure.

use core.providers.quotes { Quote, with_quote_defaults }

/// A symbol and what the overview calls it.
share type NamedSymbol = { symbol: String, label: String }

/// The indices, and how much movement options expect of the first.
share let OVERVIEW_INDICES: [NamedSymbol] = [
    { symbol: "^GSPC", label: "S&P 500" }, { symbol: "^IXIC", label: "Nasdaq" }, { symbol: "^DJI", label: "Dow Jones" },
    { symbol: "^RUT", label: "Russell 2000" }, { symbol: "^VIX", label: "Volatility (VIX)" },
]

/// Rates, currencies and commodities.
share let OVERVIEW_RATES: [NamedSymbol] = [
    { symbol: "^TNX", label: "10-year yield, %" }, { symbol: "DX-Y.NYB", label: "Dollar index" }, { symbol: "EURUSD=X", label: "Euro in dollars" },
    { symbol: "CL=F", label: "Oil, a barrel" }, { symbol: "GC=F", label: "Gold, an ounce" },
]

/// The S&P 500's sectors, by the fund that holds each.
share let OVERVIEW_SECTORS: [NamedSymbol] = [
    { symbol: "XLK", label: "Technology" }, { symbol: "XLF", label: "Financials" }, { symbol: "XLV", label: "Health care" },
    { symbol: "XLY", label: "Consumer discretionary" }, { symbol: "XLC", label: "Communication" }, { symbol: "XLI", label: "Industrials" },
    { symbol: "XLP", label: "Consumer staples" }, { symbol: "XLE", label: "Energy" }, { symbol: "XLU", label: "Utilities" },
    { symbol: "XLRE", label: "Real estate" }, { symbol: "XLB", label: "Materials" },
]

/// Yahoo's lists of the day's movers: its name and ours.
share let MOVER_LISTS = [("day_gainers", "Up most today"), ("day_losers", "Down most today")]

let MOST_MOVERS = 5

/// The URL of one of Yahoo's lists.
share fn movers_url(list: String) -> String = `https://query1.finance.yahoo.com/v1/finance/screener/predefined/saved?scrIds=${list}&count=${MOST_MOVERS}`

/// The answer to `movers_url`: a day's quote for each, without its chart.
share fn parse_movers(text: String, now: Int) -> Result<[Quote], String> = {
    let document = json.parse(text)?
    let answer = first((document.finance ?? #{}).result ?? []) ?? #{}
    let number = (value) => if value == () => 0.0 else => to_float(value)
    Ok(map(take(filter(answer.quotes ?? [], (quote) => quote.symbol != ()), MOST_MOVERS), (quote) => with_quote_defaults({
        symbol: show(quote.symbol), name: show(quote.longName ?? quote.shortName ?? quote.symbol), currency: show(quote.currency ?? ""), exchange: show(quote.fullExchangeName ?? quote.exchange ?? ""),
        price: number(quote.regularMarketPrice), previous_close: number(quote.regularMarketPreviousClose), change: number(quote.regularMarketChange), change_percent: number(quote.regularMarketChangePercent),
        volume: to_int(number(quote.regularMarketVolume)), market_state: if quote.marketState == "REGULAR" => "open" else => "closed", quote_time: to_int(number(quote.regularMarketTime)), fetched_at: now,
    })))
}
