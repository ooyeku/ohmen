//! filings: what companies file with the SEC, from EDGAR's open data:
//! the earnings a share of each quarter and when each report came out. A
//! company abroad files its reports as plain notices, so for those only
//! the dates are known. Pure: no I/O.

/// A quarter's diluted earnings a share and the day it was filed, which
/// tells whether a later split changes it.
share type QuarterShare = { date: String, value: Float, filed: String }

/// What EDGAR has on a company's earnings: the quarters oldest first
/// (empty for a company abroad) and the moments its reports came out.
share type Earnings = { quarters: [QuarterShare], reports: [Int], is_abroad: Bool }

/// A company that files nothing.
share let NO_FILINGS: Earnings = { quarters: [], reports: [], is_abroad: false }

let COMPANY_SEARCH = "https://efts.sec.gov/LATEST/search-index?"
let DATA_API = "https://data.sec.gov/"
let CIK_DIGITS = 10
// Results come out under this item of a form 8-K.
let RESULTS_ITEM = "2.02"
// A quarter and a year, in days, as fiscal calendars have them.
let QUARTER_DAYS = (80, 100)
let YEAR_DAYS = (350, 380)

/// The URL that answers which company has a ticker.
share fn company_search_url(symbol: String) -> String = COMPANY_SEARCH + http.encode_query({ keysTyped: symbol })

/// The SEC's number for the company with exactly this ticker, or `""`.
share fn parse_company_number(text: String, symbol: String) -> String = {
    let document = unwrap_or(json.parse(text), #{})
    let found = first(filter((document.hits ?? #{}).hits ?? [], (hit) => contains(map(str.split(show((hit._source ?? #{}).tickers ?? ""), ","), str.trim), symbol)))
    if found == () => "" else => str.pad_start(show(found._id), CIK_DIGITS, "0")
}

/// The URL of the diluted earnings a share a company filed.
share fn earnings_url(number: String) -> String = `${DATA_API}api/xbrl/companyconcept/CIK${number}/us-gaap/EarningsPerShareDiluted.json`

/// The URL of a company's filings.
share fn filings_url(number: String) -> String = `${DATA_API}submissions/CIK${number}.json`

/// The answer to `earnings_url` by quarter, each as filed last. The
/// fourth quarter is never filed on its own: it is the year less the
/// other three.
share fn parse_quarters(text: String) -> Result<[QuarterShare], String> = {
    let document = json.parse(text)?
    let facts = filter(flatten(map_values(document.units ?? #{})), (fact) => fact.start != () && fact["end"] != ())
    let lasting = (days) => filter(facts, (fact) => {
        let length = days_between(fact.start, fact["end"])
        length >= days[0] && length <= days[1]
    })
    let quarters = filed_last(lasting(QUARTER_DAYS))
    let fourths = map(filed_last(lasting(YEAR_DAYS)), (year) => {
        let within = filter(quarters, (quarter) => quarter.date > year.start && quarter.date < year.date)
        let has_own = any(quarters, (quarter) => quarter.date == year.date)
        if has_own || len(within) != 3 => () else => { date: year.date, start: "", value: year.value - sum(map(within, (quarter) => quarter.value)), filed: year.filed }
    }) |> filter((quarter) => quarter != ())
    Ok(map(col.sort_by(quarters + fourths, (quarter) => quarter.date), (quarter) => { date: quarter.date, value: quarter.value, filed: quarter.filed }))
}

fn filed_last(facts: [Any]) -> [Any] = map_values(fold(facts, #{}, (by_end, fact) => {
    let date = show(fact["end"])
    let known = by_end[date]
    if known != () && known.filed > fact.filed => by_end else => map_set(by_end, date, { date: date, start: show(fact.start), value: to_float(fact.val), filed: show(fact.filed) })
}))

/// The days from one date to another.
share fn days_between(from: String, to: String) -> Int = unwrap_or(dates.epoch_day(show(to)), 0) - unwrap_or(dates.epoch_day(show(from)), 0)

/// The moments a company's reports came out, oldest first, and whether it
/// files as one abroad: its notices then, of which some are reports.
share type Reports = { moments: [Int], is_abroad: Bool }

/// The answer to `filings_url`.
share fn parse_reports(text: String) -> Result<Reports, String> = {
    let document = json.parse(text)?
    let recent = (document.filings ?? #{}).recent ?? #{}
    let forms = recent.form ?? []
    let moments_where = (is_wanted) => col.sort(filter(map(filter(0..len(forms), is_wanted), (index) => accepted_at(show(recent.acceptanceDateTime[index]))), (moment) => moment > 0))
    let results = moments_where((index) => forms[index] == "8-K" && str.contains(show((recent.items ?? [])[index] ?? ""), RESULTS_ITEM))
    if len(results) > 0 => Ok({ moments: results, is_abroad: false }) else => Ok({ moments: moments_where((index) => forms[index] == "6-K"), is_abroad: true })
}

// "2026-11-02T21:30:23.000Z" as a moment, 0 when it cannot be read.
fn accepted_at(written: String) -> Int = {
    let day = unwrap_or(dates.epoch_day(str.substring(written, 0, min(10, str.length(written)))), 0)
    if day == 0 || str.length(written) < 19 => return day * 86400
    let part = (at) => unwrap_or(str.parse_int(str.substring(written, at, at + 2)), 0)
    day * 86400 + part(11) * 3600 + part(14) * 60 + part(17)
}
