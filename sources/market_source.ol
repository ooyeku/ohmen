//! sources/market_source: the data of a symbol's page, kept in the store and
//! fetched again once it is older than its kind allows. When the network
//! or a source fails, what the store has still answers, with the reason
//! nothing newer came.

use core.market_data { KeptData, kept_seconds, history_url, month_url, parse_history, parse_month, peers_url, parse_peers, company_profile }
use core.providers.quotes { Quote, yahoo_search_url }
use core.overview { movers_url, parse_movers }
use core.providers.filings { Earnings, CompanyFilings, InsiderTrades, NO_FILINGS, NOTHING_FILED, NO_TRADES, company_search_url, parse_company_number, earnings_url, filings_url, parse_quarters, parse_reports, parse_filings, with_insider_report }
use core.providers.fundamentals { financials_url, parse_financials, reporting_currency_url, parse_reporting_currency }
use core.providers.releases { EconomicRelease, MAIN_RELEASES, release_days_url, parse_release_days, last_reading_url, parse_last_reading }
use core.places { WeatherPlace, place_of_key, city_of_zone }
use core.weather { PlaceForecast, PlaceFound, place_search_url, parse_place_search, place_forecast_url, parse_place_forecast }
use core.store { save_market_data, load_market_data }
use sources.markets { QuotesFetched, fetch_quotes }
use sources.net { Response, body_of }

/// The network as a fetcher sees it.
share type Getter = (String, Map) -> Result<Response, String>

/// A symbol's bars over the time since `since`, with the one before it,
/// and how many seconds each covers: half hours as far back as Yahoo has
/// them, days beyond. Always from the network.
share fn fetch_bars_since(get: Getter, symbol: String, since: Int, now: Int) -> Result<Map, String> =
    if now - since < HALF_HOURS_REACH => Ok({ bars: parse_month(text_at(get, month_url(symbol))?)?, step: 1800 })
    else => Ok({ bars: (parse_history(text_at(get, history_url(symbol))?)?).bars, step: 86400 })

// A month of half hours, less the days before `since` a move needs.
let HALF_HOURS_REACH = 25 * 86400

// What brings a value when the store has none that stands.
type Fetcher = () -> Result<Any, String>

/// One kind of data for a symbol: from the store while it stands, else
/// from its source. `currency` is what the symbol trades in.
share fn fetch_market_data(store: Any, get: Getter, kind: String, symbol: String, currency: String, now: Int) -> Result<KeptData, String> =
    kept_or_fetched(store, kind, symbol, now, () => fetch_kind(get, kind, symbol, currency, now))

/// A symbol's chart over a range, kept as long as `kept_seconds` says.
share fn fetch_chart(store: Any, get: Getter, symbol: String, range: String, now: Int) -> Result<QuotesFetched, String> = {
    let kept = kept_or_fetched(store, "chart:" + range, symbol, now, () => {
        let fetched = fetch_quotes((), get, [symbol], now, range)?
        if len(fetched.quotes) == 0 => Err((first(fetched.failures) ?? ("", "no answer"))[1]) else => Ok(fetched.quotes[0])
    })
    match kept {
        // an old chart shown because a fresh one did not come says why
        Ok(data) => Ok({ quotes: [data.value], failures: if data.problem == "" => [] else => [(symbol, data.problem)], range: range }),
        Err(why) => Ok({ quotes: [], failures: [(symbol, why)], range: range }),
    }
}

fn kept_or_fetched(store: Any, kind: String, symbol: String, now: Int, fetch: Fetcher) -> Result<KeptData, String> = {
    let kept = if store == () => () else => load_market_data(store, kind, symbol)
    if kept != () && now - kept.fetched_at < kept_seconds(kind) => return Ok(kept)
    match fetch() {
        Ok(value) => {
            let data = { kind: kind, symbol: symbol, value: value, fetched_at: now, problem: "" }
            if store != () => { save_market_data(store, data)? }
            Ok(data)
        },
        Err(why) => if kept == () => Err(show(why)) else => Ok({ ...kept, problem: show(why) }),
    }
}

fn fetch_kind(get: Getter, kind: String, symbol: String, currency: String, now: Int) -> Result<Any, String> = match kind {
    "history" => parse_history(text_at(get, history_url(symbol))?),
    "month" => parse_month(text_at(get, month_url(symbol))?),
    "peers" => parse_peers(text_at(get, peers_url(symbol))?),
    "financials" => parse_financials(text_at(get, financials_url(symbol))?),
    "earnings" => fetch_earnings(get, symbol),
    "profile" => fetch_profile(get, symbol, currency),
    "filings" => fetch_filings(get, symbol),
    "insiders" => fetch_insiders(get, symbol, now),
    "movers" => parse_movers(text_at(get, movers_url(symbol))?, now),
    "releases" => fetch_releases(get, now),
    "forecast" => fetch_forecast(get, symbol),
    _ => Err("no source for " + kind),
}

// The earnings a company filed with the SEC. One that trades elsewhere
// files nothing there, and one abroad no earnings by quarter.
fn fetch_earnings(get: Getter, symbol: String) -> Result<Earnings, String> = {
    if str.contains(symbol, ".") => return Ok(NO_FILINGS)
    let number = parse_company_number(text_at(get, company_search_url(symbol))?, symbol)
    if number == "" => return Ok(NO_FILINGS)
    let reports = parse_reports(text_at(get, filings_url(number))?)?
    let quarters = if reports.is_abroad => [] else => parse_quarters(text_at(get, earnings_url(number))?)?
    Ok({ quarters: quarters, reports: reports.moments, is_abroad: reports.is_abroad })
}

fn fetch_filings(get: Getter, symbol: String) -> Result<CompanyFilings, String> = {
    if str.contains(symbol, ".") => return Ok(NOTHING_FILED)
    let number = parse_company_number(text_at(get, company_search_url(symbol))?, symbol)
    if number == "" => Ok(NOTHING_FILED) else => parse_filings(text_at(get, filings_url(number))?, number)
}

// The insiders' trades of the last three months, a report at a time: the
// SEC asks for no more than ten requests a second.
fn fetch_insiders(get: Getter, symbol: String, now: Int) -> Result<InsiderTrades, String> = {
    let filed = fetch_filings(get, symbol)?
    let recent = filter(filed.insider_reports, (report) => report.moment > now - INSIDER_SECONDS)
    let mut trades = NO_TRADES
    for report in recent {
        trades = with_insider_report(trades, text_at(get, report.url)?)
        time.sleep(SEC_PAUSE_MS)
    }
    Ok(trades)
}

/// How far back the insiders' trades go.
share let INSIDER_SECONDS = 90 * 86400
let SEC_PAUSE_MS = 120

// A place's forecast. `place` is its key (core/places.ol): where it is,
// or what it is called and the zone it is in.
fn fetch_forecast(get: Getter, place: String) -> Result<PlaceForecast, String> = {
    let wanted = place_of_key(place)
    let found = if wanted.latitude != () => { name: wanted.name, latitude: wanted.latitude, longitude: wanted.longitude } else => found_place(get, wanted)?
    parse_place_forecast(text_at(get, place_forecast_url(found.latitude, found.longitude, wanted.units))?, found.name)
}

// The place by its name, or for a clock called something of one's own by
// its zone's city.
fn found_place(get: Getter, wanted: WeatherPlace) -> Result<PlaceFound, String> = match parse_place_search(text_at(get, place_search_url(wanted.name))?, wanted.zone) {
    Err(why) if wanted.zone != "" => parse_place_search(text_at(get, place_search_url(city_of_zone(wanted.zone)))?, wanted.zone),
    answer => answer,
}

// The main releases ahead, each with its last figure. A figure that does
// not come leaves its day.
fn fetch_releases(get: Getter, now: Int) -> Result<[EconomicRelease], String> = {
    let due = parse_release_days(text_at(get, release_days_url(now))?)?
    let readings = fold(filter(MAIN_RELEASES, (release) => any(due, (each) => each.label == release.label)), #{}, (all, release) =>
        map_set(all, release.label, parse_last_reading(unwrap_or(text_at(get, last_reading_url(release)), ""), release)))
    Ok(map(due, (release) => { ...release, reading: readings[release.label] ?? "" }))
}

// The company and, when it reports in another currency than it trades
// in, where it is listed at home.
fn fetch_profile(get: Getter, symbol: String, currency: String) -> Result<Any, String> = {
    let matches = json.parse(text_at(get, yahoo_search_url(symbol))?)?
    let reports_in = match text_at(get, reporting_currency_url(symbol)) {
        Ok(text) => parse_reporting_currency(text),
        // Funds and indexes report nothing.
        Err(_) => "",
    }
    let profile = company_profile(matches, symbol, currency, reports_in)
    if reports_in == "" || reports_in == currency || profile.home != "" => return Ok(profile)
    // The listing at home has another ticker: the company's name finds it.
    let named = json.parse(text_at(get, yahoo_search_url(profile.name))?)?
    let home = company_profile({ quotes: (matches.quotes ?? []) + (named.quotes ?? []) }, symbol, currency, reports_in)
    Ok({ ...profile, home: home.home, home_currency: home.home_currency })
}

fn text_at(get: Getter, url: String) -> Result<String, String> = body_of(get(url, #{})?)
