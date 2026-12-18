//! fetch/market_source: the data of a symbol's page, kept in the store and
//! fetched again once it is older than its kind allows. When the network
//! or a source fails, what the store has still answers, with the reason
//! nothing newer came.

use core.market_data { KeptData, kept_seconds, history_url, month_url, parse_history, parse_month, peers_url, parse_peers, company_profile }
use core.providers.quotes { Quote, yahoo_search_url }
use core.providers.filings { Earnings, NO_FILINGS, company_search_url, parse_company_number, earnings_url, filings_url, parse_quarters, parse_reports }
use core.providers.fundamentals { financials_url, parse_financials, reporting_currency_url, parse_reporting_currency }
use core.store { save_market_data, load_market_data }
use fetch.markets { QuotesFetched, fetch_quotes }
use fetch.net { Response, body_of }

/// The network as a fetcher sees it.
share type Getter = (String, Map) -> Result<Response, String>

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
        Ok(data) => Ok({ quotes: [data.value], failures: [], range: range }),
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
