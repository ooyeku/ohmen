//! market_company: a company's numbers on its page: what the side of the
//! chart says of it (size, valuation, yield, beta, the next report), the
//! Financials tab (the statements by quarter or by year, the margins, the
//! valuation in its own past) and the Earnings tab (each quarter beside
//! the year before and how the share took it). Each tab is a list of
//! lines, which the page scrolls.

use heddle { pad_left, pad_right, text_width }
use core.chart { moment_words }
use core.company { QuarterEarnings, Standing, quarters_of, is_computed, next_report, year_of_earnings, last_year_of, newest, shares_of, value_on, standing_of, amount_words }
use core.factors { index_for, factor_name, relation_of }
use core.market_data { currency_pair, whole_currency, yearly_dividend }
use core.providers.fundamentals { Financials, Reported }
use core.providers.quotes { Quote, price_words, signed_percent_words, block_sparkline }
use core.times { local_day_number, date_to_day_number, day_number_to_date }
use tui.chart_drawing { direction_style }
use tui.frame { Span }
use tui.market_state { data_of }
use tui.model { Model, chart_quote }
use tui.rows { range_bar, muted_lines }

let HEADING = { fg: "heading", bold: true }

// ── what a company's numbers are priced by ──────────────────────────

/// The share's price in the currency the company reports in, and what one
/// of that currency is in the quote's.
share type PriceBasis = { price: Float, rate: Float }

/// The price to set against what a company reports: the quote's own, or
/// the listing at home for one quoted in another currency. `()` while
/// that is not there.
share fn price_basis(model: Model, quote: Quote, currency: String) -> PriceBasis | () = {
    let (whole, parts) = whole_currency(quote.currency)
    if whole == currency => return { price: quote.price / parts, rate: 1.0 }
    let profile = data_of(model.market, "profile", quote.symbol)
    if profile == () || profile.home == "" => return ()
    let (at_home, pair) = (chart_quote(model, profile.home, "1d"), chart_quote(model, currency_pair(profile.home_currency, quote.currency), "1d"))
    if at_home == () || pair == () => () else => { price: at_home.price / whole_currency(at_home.currency)[1], rate: pair.price }
}

/// The quarters of the page's symbol, newest first.
share fn page_quarters(model: Model, symbol: String) -> [QuarterEarnings] =
    quarters_of(data_of(model.market, "earnings", symbol), data_of(model.market, "financials", symbol), data_of(model.market, "history", symbol))

/// The company's figures beside the chart: `(label, value)`, those that
/// are known.
share fn company_figures(model: Model, quote: Quote) -> [(String, [Span])] = {
    let symbol = quote.symbol
    let financials = data_of(model.market, "financials", symbol)
    let history = data_of(model.market, "history", symbol)
    reported_figures(model, quote, financials) + yield_figures(model, quote, history) + beta_figures(model, symbol, history) + report_figures(model, symbol)
}

fn reported_figures(model: Model, quote: Quote, financials: Financials | ()) -> [(String, [Span])] = {
    let basis = if financials == () => () else => price_basis(model, quote, financials.currency)
    if basis == () => return []
    let shares = newest(financials.quarterly.OrdinarySharesNumber ?? [])
    let earned = year_of_earnings(page_quarters(model, quote.symbol))
    let (currency, unused) = whole_currency(quote.currency)
    let size = if shares == () => [] else => [("Market cap", [(amount_words(shares * basis.price * basis.rate) + " " + currency, "fg")])]
    let valued = if earned == () => [] else => [
        ("P/E", if earned <= 0.0 => [("loss", "fg"), ("  last 12 months", "muted")] else => [(str.fixed(basis.price / earned, 1), "fg"), ("  last 12 months", "muted")]),
        ("Earnings", [(price_words(earned) + " " + financials.currency, "fg"), ("  a share", "muted")]),
    ]
    size + valued
}

fn yield_figures(model: Model, quote: Quote, history: Any) -> [(String, [Span])] = {
    let paid = if history == () => 0.0 else => yearly_dividend(history, model.now)
    if paid == 0.0 || quote.price == 0.0 => [] else => [("Dividend", [(str.fixed(paid / quote.price * 100.0, 2) + "%", "fg"), ("  " + price_words(paid) + " a year", "muted")])]
}

fn beta_figures(model: Model, symbol: String, history: Any) -> [(String, [Span])] = {
    let index = index_for(symbol)
    let market = data_of(model.market, "history", index)
    let relation = if history == () || market == () || index == symbol => () else => relation_of(history, market)
    if relation == () => [] else => [("Beta", [(str.fixed(relation.beta, 2), "fg"), ("  to the " + factor_name(index), "muted")])]
}

fn report_figures(model: Model, symbol: String) -> [(String, [Span])] = {
    let due = next_report(page_quarters(model, symbol), model.now)
    if due == () => [] else => [("Next report", [("about " + day_words_short(model, due), "fg"), ("  " + days_until(model, due), "muted")])]
}

fn day_words_short(model: Model, moment: Int) -> String = {
    // The year goes without saying: it is the next one.
    let words = str.words(moment_words(moment, "1y", model.offsets.local ?? 0))
    str.join(take(words, 2), " ")
}

fn days_until(model: Model, moment: Int) -> String = {
    let days = local_day_number(moment, 0) - local_day_number(model.now, 0)
    if days == 1 => "1 day" else => `${days} days`
}

/// Why a company tab has nothing to show yet, or `()` when it has.
fn missing_words(model: Model, symbol: String, kind: String) -> String | () = {
    if data_of(model.market, kind, symbol) != () => return ()
    let problem = model.market.errors[kind + " " + symbol] ?? model.market.errors["profile " + symbol]
    let profile = data_of(model.market, "profile", symbol)
    if str.starts_with(symbol, "^") => `${symbol} is an index, so it reports nothing.`
    else if problem != () => `No reports for ${symbol}: ${problem}. r tries again.`
    else if profile != () && profile.sector == "" => `${symbol} is not a company, so it reports nothing.`
    else => "Fetching the reports…"
}

// ── the Financials tab ──────────────────────────────────────────────

let LABEL_WIDTH = 20
let COLUMN_WIDTH = 10
let TREND_WIDTH = 8
let CHANGE_WIDTH = 12
let MOST_PERIODS = 5

// The lines of the statements: a heading, or a label and Yahoo's name.
let STATEMENTS = [
    ("Income", [("Revenue", "OperatingRevenue"), ("Gross profit", "GrossProfit"), ("Operating income", "OperatingIncome"), ("Net income", "NetIncome")]),
    ("Cash flow", [("From operations", "OperatingCashFlow"), ("Capital spending", "CapitalExpenditure"), ("Free cash flow", "FreeCashFlow"), ("Dividends paid", "CashDividendsPaid"), ("Buybacks", "RepurchaseOfCapitalStock")]),
    ("Balance", [("Cash", "CashAndCashEquivalents"), ("Debt", "TotalDebt"), ("Equity", "StockholdersEquity"), ("Assets", "TotalAssets"), ("Shares", "OrdinarySharesNumber")]),
]
let MARGINS = [("Gross", "GrossProfit"), ("Operating", "OperatingIncome"), ("Net", "NetIncome"), ("Free cash flow", "FreeCashFlow")]
let RATIOS = [("P/E", "PeRatio"), ("Price to sales", "PsRatio"), ("Price to book", "PbRatio"), ("EV/EBITDA", "EnterprisesValueEBITDARatio")]

/// The Financials tab's lines, `width` cells wide.
share fn financials_lines(model: Model, symbol: String, quote: Quote, width: Int) -> [[Span]] = {
    let missing = missing_words(model, symbol, "financials")
    if missing != () => return [[(missing, "muted")]]
    let financials = data_of(model.market, "financials", symbol)
    let is_yearly = model.market.view.is_yearly
    let reported = if is_yearly => financials.yearly else => financials.quarterly
    let periods = periods_of(reported, width)
    if len(periods) == 0 => return [[("Nothing reported by " + (if is_yearly => "year" else => "quarter") + ". q shows the other.", "muted")]]
    let table = { periods: periods, is_yearly: is_yearly, has_trend: width >= LABEL_WIDTH + TREND_WIDTH + len(periods) * COLUMN_WIDTH + CHANGE_WIDTH }
    let heading = [(if is_yearly => "By year" else => "By quarter", HEADING), (", in " + financials.currency + ". q shows it by " + (if is_yearly => "quarter" else => "year") + ".", "muted")]
    let statements = flatten(map(STATEMENTS, ((title, lines)) => [[]] + [period_line(title, table)] + reported_lines(lines, reported, table)))
    let revenue = reported.OperatingRevenue ?? []
    let margins = map(MARGINS, ((label, name)) => number_line(label, shares_of(reported[name] ?? [], revenue), table, percent_words, true))
    [heading] + statements + [[]] + [period_line("Share of revenue", table)] + margins + [[]] + valuation_lines(model, symbol, quote, financials, width)
}

type Table = { periods: [String], is_yearly: Bool, has_trend: Bool }

fn periods_of(reported: Map<String, [Reported]>, width: Int) -> [String] = {
    let dates_known = col.sort(col.unique(map(flatten([reported.OperatingRevenue ?? [], reported.NetIncome ?? []]), (each) => each.date)))
    let fitting = clamp((width - LABEL_WIDTH - CHANGE_WIDTH) / COLUMN_WIDTH, 1, MOST_PERIODS)
    skip(dates_known, max(0, len(dates_known) - fitting))
}

let MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

/// The month a period ended in: `Sep 2026`.
/// A fiscal quarter that runs a few days into a month is the one before's.
fn period_words(date: String) -> String = {
    let ended = date_days_before(date, FISCAL_OVERRUN_DAYS)
    MONTHS[unwrap_or(str.parse_int(str.substring(ended, 5, 7)), 1) - 1] + " " + str.substring(ended, 0, 4)
}

let FISCAL_OVERRUN_DAYS = 6

fn date_days_before(date: String, days: Int) -> String = day_number_to_date((date_to_day_number(date) ?? days) - days)

fn period_line(title: String, table: Table) -> [Span] =
    [(pad_right(title, LABEL_WIDTH + (if table.has_trend => TREND_WIDTH else => 0)), HEADING)] + map(table.periods, (date) => (pad_left(period_words(date), COLUMN_WIDTH), "muted")) + [(pad_left("on a year", CHANGE_WIDTH), "muted")]

// The lines with any number in them.
fn reported_lines(lines: [(String, String)], reported: Map<String, [Reported]>, table: Table) -> [[Span]] =
    map(filter(lines, ((label, name)) => len(reported[name] ?? []) > 0), ((label, name)) => number_line(label, if contains(SPENDING, name) => map(reported[name], (each) => { ...each, value: 0.0 - each.value }) else => reported[name], table, amount_words, false))

// Yahoo has money going out as negative; a table of what was spent has
// the amounts.
let SPENDING = ["CapitalExpenditure", "CashDividendsPaid", "RepurchaseOfCapitalStock"]

fn percent_words(percent: Float) -> String = str.fixed(percent, 1) + "%"

// A label, how it went as bars, a value a period and the change from the
// same period a year before: in percent, or for a share in points.
fn number_line(label: String, series: [Reported], table: Table, worded: (Float) -> String, is_share: Bool) -> [Span] = {
    let values = map(table.periods, (date) => value_on(series, date))
    let known = filter(values, (value) => value != ())
    let trend = if !table.has_trend => [] else => [(pad_right(if len(known) < 2 => "" else => block_sparkline(known, len(known)), TREND_WIDTH), "muted")]
    let now = last(values)
    let before = year_before(series, last(table.periods), table)
    let change = if now == () || before == () => (pad_left("", CHANGE_WIDTH), ())
        else if is_share => (pad_left(signed_points(now - before), CHANGE_WIDTH), direction_style(now - before))
        else if before == 0.0 => (pad_left("", CHANGE_WIDTH), ())
        else => (pad_left(signed_percent_words((now - before) / math.abs(before) * 100.0), CHANGE_WIDTH), "fg")
    [(pad_right(label, LABEL_WIDTH), "muted")] + trend + map(values, (value) => (pad_left(if value == () => "-" else => worded(value), COLUMN_WIDTH), "fg")) + [change]
}

fn signed_points(points: Float) -> String = (if points > 0.0 => "+" else => "") + str.fixed(points, 1) + " pts"

// The value a year before `date`: the period before it by year, the
// fourth before it by quarter.
fn year_before(series: [Reported], date: String, table: Table) -> Float | () = {
    let earlier = filter(series, (each) => each.date < date)
    let back = if table.is_yearly => 1 else => 4
    if len(earlier) < back => () else => earlier[len(earlier) - back].value
}

fn valuation_lines(model: Model, symbol: String, quote: Quote, financials: Financials, width: Int) -> [[Span]] = {
    let history = data_of(model.market, "history", symbol)
    let own = priced_earnings(model, quote, financials)
    let standings = map(RATIOS, ((label, name)) => (label, with_own(standing_of(financials, name, history, quote.price), if name == "PeRatio" => own else => ()))) |> filter((entry) => entry[1] != ())
    if len(standings) == 0 => return []
    let since = period_words(min_of(map(standings, (entry) => entry[1].since)))
    [[("Valuation", HEADING), (", with the price now, against its own range since " + since, "muted")]] + map(standings, ((label, standing)) => standing_line(label, standing, width))
}

// A standing with `own` as where it is now, when that is known.
fn with_own(standing: Standing | (), own: Float | ()) -> Standing | () =
    if standing == () || own == () => standing else => { ...standing, now: own, low: math.min(standing.low, own), high: math.max(standing.high, own) }

/// The price over the last twelve months' earnings, or `()`.
share fn priced_earnings(model: Model, quote: Quote, financials: Financials) -> Float | () = {
    let basis = price_basis(model, quote, financials.currency)
    let earned = year_of_earnings(page_quarters(model, quote.symbol))
    if basis == () || earned == () || earned <= 0.0 => () else => basis.price / earned
}

fn min_of(written: [String]) -> String = first(col.sort(written))

let BAR_WIDTH = 24

fn standing_line(label: String, standing: Standing, width: Int) -> [Span] =
    [(pad_right(label, LABEL_WIDTH), "muted"), (pad_left(str.fixed(standing.now, 1), 7), { fg: "fg", bold: true }), (pad_left(str.fixed(standing.low, 1), 9) + " ", "muted")]
        + range_bar(standing.low, standing.high, standing.now, clamp(width - LABEL_WIDTH - 28, 6, BAR_WIDTH), "accent") + [(" " + str.fixed(standing.high, 1), "muted")]

// ── the Earnings tab ────────────────────────────────────────────────

let MOST_QUARTERS = 16
let QUARTER_WIDTH = 12

/// The Earnings tab's lines, `width` cells wide.
share fn earnings_lines(model: Model, symbol: String, quote: Quote, width: Int) -> [[Span]] = {
    let quarters = page_quarters(model, symbol)
    let missing = missing_words(model, symbol, "earnings") ?? (if len(quarters) == 0 => missing_words(model, symbol, "financials") ?? `No earnings a share are filed for ${symbol}.` else => ())
    if missing != () && len(quarters) == 0 => return [[(missing, "muted")]]
    let shown = take(quarters, MOST_QUARTERS)
    let titles = [(pad_right("Quarter to", QUARTER_WIDTH), HEADING), (pad_left("a share", COLUMN_WIDTH), "muted"), (pad_left("year before", QUARTER_WIDTH + 2), "muted"), (pad_left("change", QUARTER_WIDTH), "muted"), (pad_left("reported", QUARTER_WIDTH + 4), "muted"), (pad_left("next day", COLUMN_WIDTH), "muted")]
    summary_lines(model, symbol, quarters) + [[]] + [titles] + map(shown, (quarter) => quarter_line(model, quarter)) + [[]] + source_lines(model, symbol, width)
}

fn summary_lines(model: Model, symbol: String, quarters: [QuarterEarnings]) -> [[Span]] = {
    let due = next_report(quarters, model.now)
    let next = if due == () => [] else => [[("Next report ", "muted"), ("about " + moment_words(due, "1y", model.offsets.local ?? 0), HEADING), (", in " + days_until(model, due) + ", going by last year's day", "muted")]]
    let (year, year_ago) = (year_of_earnings(quarters), year_of_earnings(quarters, 4))
    let growth = if year == () || year_ago == () || year_ago <= 0.0 => [] else => {
        let change = (year / year_ago - 1.0) * 100.0
        [(signed_percent_words(change), direction_style(change)), (" on the year before", "muted")]
    }
    let earned = if year == () => [] else => [[("Last 12 months ", "muted"), (price_words(year) + " a share   ", HEADING)] + growth]
    next + earned + reaction_lines(quarters)
}

// How the share has taken its reports.
fn reaction_lines(quarters: [QuarterEarnings]) -> [[Span]] = {
    let reactions = filter(map(take(quarters, MOST_QUARTERS), (quarter) => quarter.reaction), (reaction) => reaction != ())
    if len(reactions) < 4 => return []
    let usual = sum(map(reactions, math.abs)) / to_float(len(reactions))
    let rises = len(filter(reactions, (reaction) => reaction > 0.0))
    [[("The day after, ", "muted"), ("it moves " + str.fixed(usual, 1) + "% on average", HEADING), (`, up after ${rises} of the last ${len(reactions)}`, "muted")]]
}

fn quarter_line(model: Model, quarter: QuarterEarnings) -> [Span] = {
    let before = quarter.year_before
    let change = if before == () || before <= 0.0 => () else => (quarter.value / before - 1.0) * 100.0
    let cell = (words, width, style) => (pad_left(words, width), style)
    [(pad_right(period_words(quarter.date), QUARTER_WIDTH), "fg"), cell(str.fixed(quarter.value, 2), COLUMN_WIDTH, { fg: "fg", bold: true }),
        cell(if before == () => "-" else => str.fixed(before, 2), QUARTER_WIDTH + 2, "muted"),
        if change == () => cell("-", QUARTER_WIDTH, "muted") else => cell(signed_percent_words(change), QUARTER_WIDTH, direction_style(change)),
        cell(if quarter.reported_at == () => "-" else => moment_words(quarter.reported_at, "1y", model.offsets.local ?? 0), QUARTER_WIDTH + 4, "muted"),
        if quarter.reaction == () => cell("-", COLUMN_WIDTH, "muted") else => cell(signed_percent_words(quarter.reaction), COLUMN_WIDTH, direction_style(quarter.reaction))]
}

// Where the numbers are from, and what no open source has.
fn source_lines(model: Model, symbol: String, width: Int) -> [[Span]] = {
    let earnings = data_of(model.market, "earnings", symbol)
    let source = if is_computed(earnings) => "Worked out from the net income and the shares Yahoo has." else => "As filed with the SEC, adjusted for splits; the fourth quarter is the year less the other three."
    let dates_from = if earnings != () && earnings.is_abroad => muted_lines("It files its reports abroad, so the days are of its first notice after each quarter.", width) else => []
    muted_lines(source, width) + dates_from + muted_lines("Estimates, ratings and price targets: no open source has them.", width)
}
