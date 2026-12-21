//! market_filings: the Filings tab of a symbol's page: what the company
//! filed with the SEC, newest first, each in a plain line, and what its
//! insiders bought and sold. , and . select a filing, Enter opens it: in
//! the reader with the contact the SEC asks for in the settings, else in
//! the browser.

use heddle { pad_left, pad_right }
use core.company { amount_words }
use core.item { Item }
use core.providers.filings { Filing, CompanyFilings, InsiderTrades }
use core.times { date_words, day_number_to_date, local_day_number }
use sources.market_source { INSIDER_SECONDS }
use tui.frame { Span }
use tui.market_chart { page_rows_shown }
use tui.market_lists { filing_item }
use tui.market_state { data_of }
use tui.model { Model }
use tui.rows { muted_lines }

/// The lines above the first filing.
let LINES_ABOVE = 3
let DATE_WIDTH = 12
let FORM_WIDTH = 16

fn filed_by(model: Model, symbol: String) -> CompanyFilings | () = data_of(model.market, "filings", symbol)

/// The tab's lines, `width` cells wide.
share fn filings_lines(model: Model, symbol: String, width: Int) -> [[Span]] = {
    let filed = filed_by(model, symbol)
    let problem = model.market.errors["filings " + symbol]
    if filed == () => return muted_lines(if problem == () => "Fetching what it filed…" else => `The SEC did not answer: ${problem}. r tries again.`, width)
    if len(filed.filings) == 0 => return muted_lines(`${symbol} files nothing with the SEC.`, width)
    let at = clamp(model.market.filing_at, 0, len(filed.filings) - 1)
    [insider_line(model, symbol, filed), [], [(pad_right("", 2) + pad_right("Filed", DATE_WIDTH) + pad_right("Form", FORM_WIDTH) + "What it is", "muted")]]
        + map(enumerate(filed.filings), ((index, filing)) => [
            (if index == at => "› " else => "  ", { fg: "focus", bold: true }), (pad_right(date_words(filing.date), DATE_WIDTH), "muted"),
            (pad_right(filing.form, FORM_WIDTH), "fg"), (filing.words, if index == at => { fg: "fg", bold: true } else => "fg"),
        ])
}

// What the insiders did in the last three months, in money when the
// reports could be read, else how many there were.
fn insider_line(model: Model, symbol: String, filed: CompanyFilings) -> [Span] = {
    let recent = len(filter(filed.insider_reports, (report) => report.moment > model.now - INSIDER_SECONDS))
    let heading = ("Insiders, 90 days   ", { fg: "heading", bold: true })
    let trades = data_of(model.market, "insiders", symbol)
    let problem = model.market.errors["insiders " + symbol]
    if recent == 0 => [heading, ("no reports", "muted")]
    else if model.config.markets.sec_contact == "" => [heading, (`${recent} reports of trades`, "fg"), ("   sec_contact in config.toml adds them up", "muted")]
    else if trades == () => [heading, (`${recent} reports of trades`, "fg"), (if problem == () => "   adding them up…" else => "   could not read them: " + problem, "muted")]
    else => [heading] + traded_spans(trades)
}

fn traded_spans(trades: InsiderTrades) -> [Span] = {
    if trades.bought == 0.0 && trades.sold == 0.0 => return [(`nothing bought or sold on the market in ${trades.reports} reports`, "fg")]
    let side = (words, shares, value, style) => [(words + " ", "muted"), ("$" + amount_words(value), style), (`  ${amount_words(shares)} shares   `, "muted")]
    side("bought", trades.bought, trades.bought_value, "ok") + side("sold", trades.sold, trades.sold_value, "danger")
}

/// , and .: the filing before or after, kept on screen.
share fn move_in_filings(model: Model, step: Int) -> (Model, [Map]) = {
    let filed = filed_by(model, model.detail_symbol)
    if filed == () || len(filed.filings) == 0 => return (model, [])
    let at = clamp(model.market.filing_at + step, 0, len(filed.filings) - 1)
    let (line, rows) = (at + LINES_ABOVE, page_rows_shown(model))
    let scroll = if at == 0 => 0 else => clamp(model.market.scroll, max(0, line - rows + 1), line)
    ({ ...model, market: { ...model.market, filing_at: at, scroll: scroll } }, [])
}

/// The filing selected on the tab, or `()`.
share fn selected_filing(model: Model) -> Filing | () = {
    let filed = if model.detail_symbol == () => () else => filed_by(model, model.detail_symbol)
    if filed == () || len(filed.filings) == 0 => () else => filed.filings[clamp(model.market.filing_at, 0, len(filed.filings) - 1)]
}
