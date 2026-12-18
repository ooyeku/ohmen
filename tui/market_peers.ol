//! market_peers: the Peers tab: a company beside those like it, on size,
//! valuation, growth, margin and return, with each one's place in every
//! column. s sorts by the next column; p picks the companies.

use heddle { pad_left, pad_right }
use core.company { last_year_of, newest, standing_of, amount_words }
use core.factors { move_between }
use core.providers.fundamentals { Financials }
use core.risk { median_of }
use core.times { local_fields, moment_of }
use tui.chart_drawing { direction_style }
use tui.frame { Span }
use tui.market_company { price_basis, priced_earnings }
use tui.market_explain { signed_tenths }
use tui.market_state { data_of, peers_of }
use tui.model { Model, chart_quote }
use tui.rows { muted_lines }

let SYMBOL_WIDTH = 9
let NAME_WIDTH = 26
let NAMES_FROM = 110
let ALL_COLUMNS_FROM = 80
let PLACES = ["¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"]
let SECONDS_A_DAY = 86400
let QUARTERS_WITH_YEAR_BEFORE = 5

/// A column: its name in the model and on the page, its width, how its
/// numbers are written, whether the least comes first, and whether the
/// number is a return, which is coloured by its direction.
type PeerColumn = { name: String, label: String, width: Int, worded: (Float) -> String, is_least_first: Bool, is_return: Bool }

fn ratio_words(ratio: Float) -> String = str.fixed(ratio, 1)
fn percent_words(percent: Float) -> String = str.fixed(percent, 1) + "%"

let COLUMNS = [
    { name: "size", label: "Cap", width: 9, worded: amount_words, is_least_first: false, is_return: false },
    { name: "earnings", label: "P/E", width: 8, worded: ratio_words, is_least_first: true, is_return: false },
    { name: "enterprise", label: "EV/EBITDA", width: 11, worded: ratio_words, is_least_first: true, is_return: false },
    { name: "growth", label: "Growth", width: 9, worded: signed_tenths, is_least_first: false, is_return: false },
    { name: "margin", label: "Margin", width: 8, worded: percent_words, is_least_first: false, is_return: false },
    { name: "month", label: "1M", width: 9, worded: signed_tenths, is_least_first: false, is_return: true },
    { name: "year_to_date", label: "YTD", width: 9, worded: signed_tenths, is_least_first: false, is_return: true },
    { name: "year", label: "1Y", width: 9, worded: signed_tenths, is_least_first: false, is_return: true },
]

/// The columns' names, in the order s sorts by them.
share let PEER_SORTS: [String] = map(COLUMNS, (column) => column.name)

/// The Peers tab's lines, `width` cells wide.
share fn peers_lines(model: Model, symbol: String, width: Int) -> [[Span]] = {
    let peers = peers_of(model.market, symbol)
    if len(peers) == 0 => return [[(no_peers_words(model, symbol), "muted")]]
    let columns = filter(COLUMNS, (column) => width >= ALL_COLUMNS_FROM || column.name != "enterprise")
    let companies = map([symbol] + peers, (each) => numbers_of(model, each, symbol))
    let sort = first(filter(COLUMNS, (column) => column.name == model.market.view.peer_sort)) ?? COLUMNS[0]
    let ordered = in_order(companies, sort)
    let name_width = if width >= NAMES_FROM => NAME_WIDTH else => 0
    let heading = [(pad_right("", SYMBOL_WIDTH + name_width), "muted")] + map(columns, (column) => (pad_left(column.label, column.width), if column.name == sort.name => { fg: "heading", bold: true } else => "muted"))
    let median = [(pad_right("Median", SYMBOL_WIDTH + name_width), "muted")] + map(columns, (column) => {
        let middle = median_of(known_values(companies, column))
        (pad_left(if middle == () => "- " else => column.worded(middle) + " ", column.width), "muted")
    })
    [heading] + map(ordered, (company) => company_line(company, companies, columns, symbol, name_width)) + [[]] + [median] + [[]] + note_lines(model, symbol, companies, width)
}

fn no_peers_words(model: Model, symbol: String) -> String = {
    let problem = model.market.errors["peers " + symbol]
    if problem != () => `Yahoo names no peers for ${symbol}. p picks some.`
    else if data_of(model.market, "peers", symbol) == () && model.market.view.peers == () => "Fetching its peers…"
    else => "No peers. p picks some."
}

// The peers whose prices or reports are still on their way: until they
// are here the places are not the last word.
fn awaited_peers(model: Model, peers: [String]) -> [String] = filter(peers, (peer) =>
    any(["history", "financials"], (kind) => data_of(model.market, kind, peer) == () && model.market.errors[kind + " " + peer] == ()))

fn note_lines(model: Model, symbol: String, companies: [Map], width: Int) -> [[Span]] = {
    let awaited = awaited_peers(model, map(skip(companies, 1), (company) => company.symbol))
    if len(awaited) > 0 => return muted_lines("Fetching " + str.join(awaited, ", ") + "…", width)
    let currency = first(companies).currency
    let elsewhere = filter(companies, (company) => company.currency != "" && company.currency != currency)
    let source = if model.market.view.peers == () => "Yahoo's peers for it" else => "The peers you picked"
    muted_lines("The small figure is the place in the column: the largest is 1, for P/E and EV/EBITDA the lowest.", width)
        + muted_lines("Growth is the last quarter's revenue on the year before, margin the last 12 months' operating margin.", width)
        + (if len(elsewhere) == 0 => [] else => muted_lines(`Priced in another currency, so without a cap here: ${str.join(map(elsewhere, (company) => company.symbol), ", ")}.`, width))
        + muted_lines(source + ". p picks others.", width)
}

/// A company's numbers by column name, `()` for one not known.
share fn numbers_of(model: Model, symbol: String, beside: String) -> Map = {
    let quote = chart_quote(model, symbol, "1d")
    let financials = data_of(model.market, "financials", symbol)
    let history = data_of(model.market, "history", symbol)
    let currency = if quote == () => "" else => quote.currency
    let own_currency = (chart_quote(model, beside, "1d") ?? { currency: "" }).currency
    let blank = { symbol: symbol, label: if quote == () => "" else => quote.name, currency: currency, size: (), earnings: (), enterprise: (), growth: (), margin: (), month: (), year_to_date: (), year: () }
    let reported = if financials == () || quote == () => blank else => {
        let basis = price_basis(model, quote, financials.currency)
        let shares = newest(financials.quarterly.OrdinarySharesNumber ?? [])
        let standing = (name) => {
            let found = standing_of(financials, name, history, quote.price)
            if found == () => () else => found.now
        }
        { ...blank, size: if basis == () || shares == () || currency != own_currency => () else => shares * basis.price * basis.rate,
          earnings: priced_earnings(model, quote, financials) ?? standing("PeRatio"), enterprise: standing("EnterprisesValueEBITDARatio"), growth: growth_of(financials), margin: margin_of(financials) }
    }
    if history == () || quote == () => return reported
    let since = (moment) => move_between(history, moment, model.now, quote.price)
    let this_year = local_fields(model.now, model.offsets.local ?? 0).year
    { ...reported, month: since(model.now - 30 * SECONDS_A_DAY), year: since(model.now - 365 * SECONDS_A_DAY), year_to_date: since((moment_of(this_year, 1, 1, 0, 0, 0) ?? model.now) - 1) }
}

fn growth_of(financials: Financials) -> Float | () = {
    let revenue = financials.quarterly.OperatingRevenue ?? []
    if len(revenue) < QUARTERS_WITH_YEAR_BEFORE => return ()
    let before = revenue[len(revenue) - QUARTERS_WITH_YEAR_BEFORE].value
    if before <= 0.0 => () else => (last(revenue).value / before - 1.0) * 100.0
}

fn margin_of(financials: Financials) -> Float | () = {
    let (income, revenue) = (last_year_of(financials, "OperatingIncome"), last_year_of(financials, "OperatingRevenue"))
    if income == () || revenue == () || revenue == 0.0 => () else => income / revenue * 100.0
}

fn known_values(companies: [Map], column: PeerColumn) -> [Float] = filter(map(companies, (company) => company[column.name]), (value) => value != ())

// Best first; those with no number last, as they came.
fn in_order(companies: [Map], column: PeerColumn) -> [Map] = {
    let known = col.sort_by(filter(companies, (company) => company[column.name] != ()), (company) => if column.is_least_first => company[column.name] else => 0.0 - company[column.name])
    known + filter(companies, (company) => company[column.name] == ())
}

fn company_line(company: Map, companies: [Map], columns: [PeerColumn], symbol: String, name_width: Int) -> [Span] = {
    let is_own = company.symbol == symbol
    let name = if name_width == 0 => [] else => [(pad_right(str.substring(company.label, 0, min(str.length(company.label), name_width - 2)), name_width), if is_own => "fg" else => "muted")]
    [(pad_right(company.symbol, SYMBOL_WIDTH), { fg: if is_own => "accent" else => "fg", bold: is_own })] + name + flatten(map(columns, (column) => {
        let value = company[column.name]
        if value == () => return [(pad_left("- ", column.width), "muted")]
        let ahead = len(filter(known_values(companies, column), (other) => if column.is_least_first => other < value else => other > value))
        let style = if column.is_return => direction_style(value) else => { fg: "fg", bold: is_own }
        [(pad_left(column.worded(value), column.width - 1), style), (PLACES[ahead] ?? " ", "muted")]
    }))
}
