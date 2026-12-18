//! filings: what companies file with the SEC, from EDGAR's open data:
//! the earnings a share of each quarter and when each report came out. A
//! company abroad files its reports as plain notices, so for those only
//! the dates are known. Pure: no I/O.

use core.xml { elements_named, first_element, child_text }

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

// ── the filings themselves ──────────────────────────────────────────

/// One document a company filed: its form, the day it was filed and the
/// moment, what it is in a plain line, and where it can be read.
share type Filing = { id: String, form: String, date: String, moment: Int, words: String, url: String }

/// A report of an insider's trades: when it was filed and where its data
/// is.
share type InsiderReport = { moment: Int, url: String }

/// What a company filed lately, newest first: the documents worth
/// reading, and the insiders' reports (form 4) apart from them.
share type CompanyFilings = { filings: [Filing], insider_reports: [InsiderReport] }

/// A company that files nothing with the SEC.
share let NOTHING_FILED: CompanyFilings = { filings: [], insider_reports: [] }

let ARCHIVES = "https://www.sec.gov/Archives/edgar/data/"
let MOST_FILINGS = 60
let MOST_INSIDER_REPORTS = 60
let INSIDER_FORM = "4"

// The forms listed, and what each is. The rest (prospectuses, exhibits
// of fees, letters to and from the SEC) are left out.
let FORM_WORDS = #{
    "10-K": "Annual report", "10-Q": "Quarterly report", "8-K": "News the company must report",
    "20-F": "Annual report of a company abroad", "40-F": "Annual report of a Canadian company", "6-K": "Notice from a company abroad",
    "DEF 14A": "Proxy statement for the shareholders' meeting", "S-1": "Registration of new shares", "S-4": "Registration of shares for a merger",
    "SC 13D": "An owner of over 5% with plans for the company", "SCHEDULE 13D": "An owner of over 5% with plans for the company",
    "SC 13G": "A passive owner of over 5%", "SCHEDULE 13G": "A passive owner of over 5%",
}

// What an 8-K's item numbers stand for. 9.01 is only its exhibits.
let ITEM_WORDS = #{
    "1.01": "a material agreement", "1.02": "a material agreement ended", "1.03": "bankruptcy", "1.05": "a cybersecurity incident",
    "2.01": "an acquisition or sale completed", "2.02": "results", "2.03": "new debt", "2.04": "debt due early", "2.05": "restructuring costs", "2.06": "an impairment",
    "3.01": "a listing notice", "3.02": "shares sold privately", "3.03": "changed shareholder rights",
    "4.01": "a new auditor", "4.02": "past accounts not to be relied on", "5.01": "a change of control", "5.02": "directors or officers",
    "5.03": "changed bylaws", "5.07": "the shareholders' votes", "7.01": "a disclosure to investors", "8.01": "other events",
}

// Forms whose period says what they cover.
let PERIOD_FORMS = ["10-K", "10-Q", "20-F", "40-F"]

/// The answer to `filings_url` as what was filed.
share fn parse_filings(text: String, number: String) -> Result<CompanyFilings, String> = {
    let document = json.parse(text)?
    let recent = (document.filings ?? #{}).recent ?? #{}
    let forms = recent.form ?? []
    let field = (name, index) => show((recent[name] ?? [])[index] ?? "")
    let folder_of = (index) => `${ARCHIVES}${unwrap_or(str.parse_int(number), 0)}/${str.replace(field("accessionNumber", index), "-", "")}/`
    let listed = take(filter(0..len(forms), (index) => FORM_WORDS[plain_form(forms[index])] != ()), MOST_FILINGS)
    let insiders = take(filter(0..len(forms), (index) => forms[index] == INSIDER_FORM), MOST_INSIDER_REPORTS)
    Ok({
        filings: map(listed, (index) => {
            id: field("accessionNumber", index), form: forms[index], date: field("filingDate", index), moment: accepted_at(field("acceptanceDateTime", index)),
            words: filing_words(forms[index], field("items", index), field("reportDate", index)), url: folder_of(index) + field("primaryDocument", index),
        }),
        // The document named is a page made from the data; the data has the
        // same name without the page's folder.
        insider_reports: map(insiders, (index) => { moment: accepted_at(field("acceptanceDateTime", index)), url: folder_of(index) + last(str.split(field("primaryDocument", index), "/")) }),
    })
}

fn plain_form(form: String) -> String = str.replace(form, "/A", "")

fn filing_words(form: String, items: String, period: String) -> String = {
    let plain = plain_form(form)
    let named = filter(map(str.split(items, ","), (item) => ITEM_WORDS[str.trim(item)]), (words) => words != ())
    let said = if len(named) > 0 => capitalized(str.join(named, ", "))
        else if contains(PERIOD_FORMS, plain) && period != "" => `${FORM_WORDS[plain]} to ${period}`
        else => FORM_WORDS[plain]
    if plain == form => said else => said + ", amended"
}

fn capitalized(words: String) -> String = str.to_upper(str.substring(words, 0, 1)) + str.substring(words, 1, str.length(words))

/// What insiders bought and sold on the open market: shares and money.
share type InsiderTrades = { bought: Float, bought_value: Float, sold: Float, sold_value: Float, reports: Int }

/// No trades.
share let NO_TRADES: InsiderTrades = { bought: 0.0, bought_value: 0.0, sold: 0.0, sold_value: 0.0, reports: 0 }

// Form 4's codes for a purchase and a sale on the open market. Grants,
// options exercised and shares kept back for tax have others.
let BOUGHT_CODE = "P"
let SOLD_CODE = "S"

/// `trades` with those of one form 4 added.
share fn with_insider_report(trades: InsiderTrades, text: String) -> InsiderTrades = {
    let number_in = (inner, name) => unwrap_or(str.parse_float(str.trim(child_text(child_inner(inner, name), "value"))), 0.0)
    let counted = fold(elements_named(text, "nonDerivativeTransaction"), trades, (total, trade) => {
        let code = str.trim(child_text(trade.inner, "transactionCode"))
        let shares = number_in(trade.inner, "transactionShares")
        let value = shares * number_in(trade.inner, "transactionPricePerShare")
        if code == BOUGHT_CODE => { ...total, bought: total.bought + shares, bought_value: total.bought_value + value }
        else if code == SOLD_CODE => { ...total, sold: total.sold + shares, sold_value: total.sold_value + value }
        else => total
    })
    { ...counted, reports: counted.reports + 1 }
}

fn child_inner(text: String, name: String) -> String = {
    let found = first_element(text, name)
    if found == () => "" else => found.inner
}
