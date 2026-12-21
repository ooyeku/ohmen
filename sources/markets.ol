//! sources/markets: quotes, the weather and the clocks' zones over the
//! network (or, for zones, the system's own clock).

use core.providers.quotes { Quote, SymbolMatch, YAHOO_PROVIDER, yahoo_search_url, parse_yahoo_search }
use core.store { save_quote }
use core.weather { Weather, forecast_url, parse_forecast, FoundPlace, place_search_url, parse_places }
use sources.net { Response, body_of }

/// Quotes fetched over a range: those that came, and each failure as
/// `(symbol, why)`.
share type QuotesFetched = { quotes: [Quote], failures: [(String, String)], range: String }

/// The symbols a search found: each `{ symbol, name, exchange, kind }`.
share type SymbolSearch = { query: String, matches: [SymbolMatch] }

/// Fetch a quote for each symbol side by side over `range`, keep them in
/// `store` (when given and the range is the day's) and answer `{ quotes,
/// failures }`, `failures` a list of `(symbol, why)`.
share fn fetch_quotes(store: Any, get: (String, Map) -> Result<Response, String>, symbols: [String], now: Int, range: String = "1d") -> Result<QuotesFetched, String> = {
    let answers = par_map(symbols, (symbol) => (symbol, fetch_one_quote(get, symbol, now, range)))
    // Kept under the symbol asked for: Yahoo may answer with its own
    // spelling of it (BRK.B as BRK-B), and the watchlist has ours.
    let quotes = answers |> filter((pair) => is_ok(pair[1])) |> map((pair) => { ...unwrap(pair[1]), symbol: pair[0] })
    let failures = answers |> filter((pair) => is_err(pair[1])) |> map((pair) => (pair[0], error_text(pair[1])))
    if store != () && range == "1d" => {
        for quote in quotes { save_quote(store, quote)? }
    }
    Ok({ quotes: quotes, failures: failures, range: range })
}

/// The places a search found, for what was typed.
share type PlaceSearch = { query: String, matches: [FoundPlace] }

/// Fetch the weather at a place.
share fn fetch_weather(get: (String, Map) -> Result<Response, String>, latitude: Float, longitude: Float, units: String, now: Int) -> Result<Weather, String> = {
    let response = get(forecast_url(latitude, longitude, units), #{})?
    parse_forecast(body_of(response)?, now)
}

/// Search for places called `query`; answer `{ query, matches }`.
share fn fetch_places(get: (String, Map) -> Result<Response, String>, query: String) -> Result<PlaceSearch, String> =
    Ok({ query: query, matches: parse_places(body_of(get(place_search_url(query), #{})?)?)? })

/// Each zone's offset from UTC now, in seconds, as the system's clock
/// says it (`date +%z` under `TZ`): a map of zone to seconds. `local` is
/// the machine's own zone.
share fn zone_offsets(zones: [String]) -> Map<String, Int> = {
    let mut offsets = #{}
    for zone in col.unique(zones + ["local"]) {
        let environment = if zone == "local" => #{} else => #{ "TZ": zone }
        match os.exec(["date", "+%z"], { env: environment }) {
            Ok(run) if run.code == 0 => { offsets = map_set(offsets, zone, offset_seconds(str.trim(run.stdout))) },
            _ => (),
        }
    }
    offsets
}

/// Search Yahoo for symbols matching `query`; answer `{ query, matches }`.
share fn fetch_symbol_search(get: (String, Map) -> Result<Response, String>, query: String) -> Result<SymbolSearch, String> = {
    let response = get(yahoo_search_url(query), #{})?
    Ok({ query: query, matches: parse_yahoo_search(body_of(response)?)? })
}

fn fetch_one_quote(get: (String, Map) -> Result<Response, String>, symbol: String, now: Int, range: String) -> Result<Quote, String> = {
    let response = get(YAHOO_PROVIDER.quote_url(symbol, range), #{})
    match response {
        Err(why) => Err(why),
        Ok(answer) => match body_of(answer) {
            // Yahoo answers an unknown symbol with 404 and its reason in the body.
            Err(why) => if answer.status == 404 => YAHOO_PROVIDER.parse_quote(answer.body, now, range) else => Err(why),
            Ok(body) => YAHOO_PROVIDER.parse_quote(body, now, range),
        },
    }
}

fn offset_seconds(text: String) -> Int = {
    if str.length(text) != 5 => return 0
    let sign = if str.starts_with(text, "-") => -1 else => 1
    let hours = unwrap_or(str.parse_int(str.substring(text, 1, 3)), 0)
    let minutes = unwrap_or(str.parse_int(str.substring(text, 3, 5)), 0)
    sign * (hours * 3600 + minutes * 60)
}

fn error_text(result: Result<Quote, String>) -> String = match result {
    Err(why) => show(why),
    Ok(_) => "",
}
