//! fundamentals: what a company reports, from Yahoo's open time series:
//! its income statement, balance sheet and cash flow, by year and by
//! quarter, and its valuation ratios over time. Pure: no I/O.

let SERIES_API = "https://query2.finance.yahoo.com/ws/fundamentals-timeseries/v1/finance/timeseries/"
// From 2010 to 2038: everything there is. Yahoo answers nothing when the
// end does not fit 32 bits.
let SERIES_SPAN = "&period1=1262304000&period2=2145916800"

/// The URL that answers only which currency a company reports in.
share fn reporting_currency_url(symbol: String) -> String = series_url(symbol, ["annualOperatingRevenue"])

fn series_url(symbol: String, names: [String]) -> String =
    `${SERIES_API}${http.encode_query({ s: symbol }) |> str.replace("s=", "")}?type=${str.join(names, ",")}${SERIES_SPAN}`

/// The currency the answer to `reporting_currency_url` is in, or `""`.
share fn parse_reporting_currency(text: String) -> String = {
    let document = unwrap_or(json.parse(text), #{})
    let series = first((document.timeseries ?? #{}).result ?? []) ?? #{}
    show((first(filter(series.annualOperatingRevenue ?? [], (point) => point != ())) ?? #{}).currencyCode ?? "")
}
