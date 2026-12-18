//! fundamentals: what a company reports, from Yahoo's open time series:
//! its income statement, balance sheet and cash flow, by year and by
//! quarter, and its valuation ratios at each quarter's end. Yahoo's other
//! company pages (estimates, ratings, price targets, the forward P/E)
//! answer only with a session token, so ohmen goes without them.
//! Pure: no I/O.

let SERIES_API = "https://query2.finance.yahoo.com/ws/fundamentals-timeseries/v1/finance/timeseries/"
// From 2010 to 2038: everything there is. Yahoo answers nothing when the
// end does not fit 32 bits.
let SERIES_SPAN = "&period1=1262304000&period2=2145916800"

/// A number for the year or the quarter that ended on `date`
/// (`"2026-09-30"`).
share type Reported = { date: String, value: Float }

/// A company's numbers by Yahoo's name for them, oldest first, in
/// `currency`.
share type Financials = { currency: String, yearly: Map<String, [Reported]>, quarterly: Map<String, [Reported]> }

let REPORTED_NAMES = [
    "OperatingRevenue", "GrossProfit", "OperatingIncome", "NetIncome", "ReconciledDepreciation",
    "CashAndCashEquivalents", "TotalDebt", "StockholdersEquity", "TotalAssets",
    "OperatingCashFlow", "CapitalExpenditure", "FreeCashFlow", "CashDividendsPaid", "RepurchaseOfCapitalStock", "OrdinarySharesNumber",
    "PeRatio", "PsRatio", "PbRatio", "EnterprisesValueEBITDARatio",
]

/// The URL of everything a company reports.
share fn financials_url(symbol: String) -> String =
    series_url(symbol, map(REPORTED_NAMES, (name) => "annual" + name) + map(REPORTED_NAMES, (name) => "quarterly" + name))

/// The URL that answers only which currency a company reports in.
share fn reporting_currency_url(symbol: String) -> String = series_url(symbol, ["annualOperatingRevenue"])

fn series_url(symbol: String, names: [String]) -> String =
    `${SERIES_API}${http.encode_query({ s: symbol }) |> str.replace("s=", "")}?type=${str.join(names, ",")}${SERIES_SPAN}`

/// The currency the answer to `reporting_currency_url` is in, or `""`.
share fn parse_reporting_currency(text: String) -> String = match parse_financials(text) {
    Ok(financials) => financials.currency,
    Err(_) => "",
}

/// The answer to `financials_url`; `Err` when it has no numbers.
share fn parse_financials(text: String) -> Result<Financials, String> = {
    let document = json.parse(text)?
    let results = (document.timeseries ?? #{}).result ?? []
    let series = fold(results, #{}, (all, result) => {
        let name = show(first((result.meta ?? #{}).type ?? []) ?? "")
        map_set(all, name, filter(result[name] ?? [], (point) => point != () && point.reportedValue != ()))
    })
    let revenue = series.annualOperatingRevenue ?? []
    if len(flatten(map_values(series))) == 0 => return Err("Yahoo has no reports for it")
    let numbers_of = (prefix) => fold(REPORTED_NAMES, #{}, (all, name) =>
        map_set(all, name, map(series[prefix + name] ?? [], (point) => { date: show(point.asOfDate), value: to_float(point.reportedValue.raw) })))
    Ok({ currency: if len(revenue) == 0 => "" else => show(last(revenue).currencyCode ?? ""), yearly: numbers_of("annual"), quarterly: numbers_of("quarterly") })
}
