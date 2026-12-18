//! market_table: the watchlist as a table: the columns chosen, each
//! symbol's value in them, the order they are sorted in and the screens
//! that leave some symbols out. s sorts by the next column, S turns the
//! order round, c chooses the columns, :screen saves a screen, which has
//! a tab of its own.

use heddle { pad_left, pad_right, truncate }
use core.company { next_report, amount_words }
use core.config { DEFAULT_TABLE_COLUMNS }
use core.factors { move_between }
use core.market_data { yearly_dividend }
use core.providers.quotes { price_words, signed_words, volume_words, block_sparkline }
use core.screens { Screen, meets_screen }
use core.times { local_day_number }
use tui.chart_drawing { direction_style }
use tui.frame { Span, spans_with_right }
use tui.market_company { page_quarters }
use tui.market_explain { signed_tenths }
use tui.market_peers { numbers_of }
use tui.market_state { data_of }
use tui.model { Model, Row, chart_quote }

let SECONDS_A_WEEK = 604800
let MARK_WIDTH = 2
let SYMBOL_WIDTH = 9
let TREND_CELLS = 9
let LEAST_NAME_WIDTH = 10
let WIDEST_NAME = 26

/// A column of the table: its name in config.toml, its heading, width
/// and wording, whether the least comes first, whether its number is a
/// move, coloured by its direction, and the data it is read from.
share type TableColumn = { name: String, label: String, width: Int, worded: (Float) -> String, is_least_first: Bool, is_move: Bool, kinds: [String] }

fn plain_tenths(value: Float) -> String = str.fixed(value, 1)
fn percent_tenths(value: Float) -> String = str.fixed(value, 1) + "%"
fn days_words(value: Float) -> String = `${to_int(value)}d`
fn volume_of(value: Float) -> String = volume_words(to_int(value))

/// What a company's ratios are read from.
share let REPORTED = ["profile", "financials", "history"]

/// Every column, in the order the help and the settings list them.
share let TABLE_COLUMNS: [TableColumn] = [
    { name: "last", label: "Last", width: 11, worded: price_words, is_least_first: false, is_move: false, kinds: [] },
    { name: "change", label: "Chg", width: 9, worded: signed_words, is_least_first: false, is_move: true, kinds: [] },
    { name: "percent", label: "Today", width: 8, worded: signed_tenths, is_least_first: false, is_move: true, kinds: [] },
    { name: "week", label: "1W", width: 8, worded: signed_tenths, is_least_first: false, is_move: true, kinds: ["history"] },
    { name: "month", label: "1M", width: 8, worded: signed_tenths, is_least_first: false, is_move: true, kinds: ["history"] },
    { name: "ytd", label: "YTD", width: 8, worded: signed_tenths, is_least_first: false, is_move: true, kinds: ["history"] },
    { name: "year", label: "1Y", width: 8, worded: signed_tenths, is_least_first: false, is_move: true, kinds: ["history"] },
    { name: "off_high", label: "Off high", width: 10, worded: signed_tenths, is_least_first: false, is_move: false, kinds: [] },
    { name: "volume", label: "Volume", width: 9, worded: volume_of, is_least_first: false, is_move: false, kinds: [] },
    { name: "trend", label: "Today", width: TREND_CELLS + 2, worded: plain_tenths, is_least_first: false, is_move: true, kinds: [] },
    { name: "cap", label: "Cap", width: 9, worded: amount_words, is_least_first: false, is_move: false, kinds: REPORTED },
    { name: "pe", label: "P/E", width: 7, worded: plain_tenths, is_least_first: true, is_move: false, kinds: REPORTED + ["earnings"] },
    { name: "ev", label: "EV/EBITDA", width: 11, worded: plain_tenths, is_least_first: true, is_move: false, kinds: REPORTED },
    { name: "growth", label: "Growth", width: 9, worded: signed_tenths, is_least_first: false, is_move: false, kinds: REPORTED },
    { name: "margin", label: "Margin", width: 8, worded: percent_tenths, is_least_first: false, is_move: false, kinds: REPORTED },
    { name: "yield", label: "Yield", width: 7, worded: percent_tenths, is_least_first: false, is_move: false, kinds: ["history"] },
    { name: "report", label: "Report", width: 8, worded: days_words, is_least_first: true, is_move: false, kinds: REPORTED + ["earnings"] },
]

/// The columns' names.
share let COLUMN_NAMES: [String] = map(TABLE_COLUMNS, (column) => column.name)

fn column_named(name: String) -> TableColumn | () = first(filter(TABLE_COLUMNS, (column) => column.name == name))

/// The columns chosen, in their order; the first ones when none is known.
share fn chosen_columns(model: Model) -> [TableColumn] = {
    let chosen = filter(map(col.unique(model.config.markets.columns), column_named), (column) => column != ())
    if len(chosen) > 0 => chosen else => map(DEFAULT_TABLE_COLUMNS, column_named)
}

let SCREEN_TAB = "screen:"

/// The tab of a screen.
share fn screen_tab(name: String) -> String = SCREEN_TAB + name

/// The screen whose tab is chosen, or `()`.
share fn screen_shown(model: Model) -> Screen | () = first(filter(model.screens, (screen) => screen_tab(screen.name) == model.market_tab))

/// Is the table on the panel, whole or through a screen?
share fn is_table_shown(model: Model) -> Bool = model.market_tab == "table" || str.starts_with(model.market_tab, SCREEN_TAB)

/// The kinds of data the table on screen reads.
share fn table_kinds(model: Model) -> [String] = {
    let screen = screen_shown(model)
    let screened = if screen == () => [] else => map(screen.conditions, (condition) => column_named(condition.column))
    col.unique(flatten(map(chosen_columns(model) + screened, (column) => column.kinds)))
}

/// Only a company reports: not an index, a currency, a future or a coin.
share fn is_company_symbol(symbol: String) -> Bool = !any(["^", "=", "-USD"], (mark) => str.contains(symbol, mark))

/// A symbol's values by column, `()` for one not known.
share fn table_values(model: Model, symbol: String) -> Map = {
    let quote = chart_quote(model, symbol, "1d")
    if quote == () => return #{}
    let history = data_of(model.market, "history", symbol)
    let numbers = numbers_of(model, symbol, symbol)
    let paid = if history == () => 0.0 else => yearly_dividend(history, model.now)
    let due = if is_company_symbol(symbol) => next_report(page_quarters(model, symbol), model.now) else => ()
    #{
        "last": quote.price, "change": quote.change, "percent": quote.change_percent, "trend": quote.change_percent,
        "volume": if quote.volume == 0 => () else => to_float(quote.volume),
        "off_high": if quote.year_high <= 0.0 => () else => (quote.price / quote.year_high - 1.0) * 100.0,
        "week": if history == () => () else => move_between(history, model.now - SECONDS_A_WEEK, model.now, quote.price),
        "month": numbers.month, "ytd": numbers.year_to_date, "year": numbers.year,
        "cap": numbers.size, "pe": numbers.earnings, "ev": numbers.enterprise, "growth": numbers.growth, "margin": numbers.margin,
        "yield": if paid == 0.0 || quote.price == 0.0 => () else => paid / quote.price * 100.0,
        "report": if due == () => () else => to_float(local_day_number(due, 0) - local_day_number(model.now, 0)),
    }
}

/// The table's rows: the headings, then a symbol a row.
share fn table_rows(model: Model, symbols: [String]) -> [Row] = {
    let screen = screen_shown(model)
    let valued = map(symbols, (symbol) => { kind: "quote", id: symbol, data: table_values(model, symbol) })
    let passing = if screen == () => valued else => filter(valued, (entry) => meets_screen(screen, entry.data))
    let heading = { kind: "columns", text: if screen == () => "" else => screen.words }
    let none = if len(passing) > 0 || screen == () => [] else => [{ kind: "note", text: `None of your symbols has ${screen.words} now.` }]
    [heading] + in_order(passing, model.table_sort) + none
}

// Best first, or the other way round; those with no value last.
fn in_order(rows: [Row], sort: Map) -> [Row] = {
    let column = column_named(sort.column)
    if column == () => return rows
    let known = filter(rows, (entry) => entry.data[column.name] != ())
    let least_first = column.is_least_first != sort.is_reversed
    col.sort_by(known, (entry) => if least_first => entry.data[column.name] else => 0.0 - entry.data[column.name]) + filter(rows, (entry) => entry.data[column.name] == ())
}

/// The columns that fit a row of `width` cells, the first ones first.
share fn fitting_columns(model: Model, width: Int) -> [TableColumn] = fold(chosen_columns(model), [], (kept, column) =>
    if MARK_WIDTH + SYMBOL_WIDTH + sum([0] + map(kept + [column], (each) => each.width)) <= width => kept + [column] else => kept)

fn name_room(columns: [TableColumn], width: Int) -> Int = {
    let left = width - MARK_WIDTH - SYMBOL_WIDTH - sum([0] + map(columns, (column) => column.width))
    if left < LEAST_NAME_WIDTH => 0 else => min(left, WIDEST_NAME)
}

/// The headings, the one sorted by lit.
share fn heading_row(model: Model, width: Int) -> [Span] = {
    let columns = fitting_columns(model, width)
    [(pad_right("", MARK_WIDTH + SYMBOL_WIDTH + name_room(columns, width)), ())] + map(columns, (column) =>
        (pad_left(column.label, column.width), if column.name == model.table_sort.column => { fg: "heading", bold: true } else => "muted"))
}

/// The column whose heading is at `cell` of the row, or `()`.
share fn column_at(model: Model, width: Int, cell: Int) -> String | () = {
    let columns = fitting_columns(model, width)
    let mut start = MARK_WIDTH + SYMBOL_WIDTH + name_room(columns, width)
    for column in columns {
        if cell >= start && cell < start + column.width => return column.name
        start = start + column.width
    }
    ()
}

/// A symbol's row.
share fn symbol_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let quote = chart_quote(model, entry.id, "1d")
    let columns = fitting_columns(model, width)
    let room = name_room(columns, width)
    let star = if contains(model.favourites, entry.id) => ("★ ", "accent") else => ("  ", ())
    let ticker = (pad_right(truncate(entry.id, SYMBOL_WIDTH - 1), SYMBOL_WIDTH), { fg: "fg", bold: true })
    if quote == () => return spans_with_right([star, ticker], [(quote_note(model, entry.id), "muted")], width)
    let name = if room == 0 => [] else => [(pad_right(truncate(quote.name, room - 1), room), "muted")]
    [star, ticker] + name + map(columns, (column) => {
        let value = entry.data[column.name]
        if column.name == "trend" => ("  " + pad_right(block_sparkline(quote.points, TREND_CELLS), TREND_CELLS), direction_style(quote.change))
        else if value == () => (pad_left("-", column.width), "muted")
        else => (pad_left(column.worded(value), column.width), if column.is_move => direction_style(value) else => "fg")
    })
}

/// Why a symbol has no price yet.
share fn quote_note(model: Model, symbol: String) -> String = {
    let problem = model.quote_problems[symbol] ?? model.chart_errors[symbol + " 1d"]
    if problem == () => "loading…" else => "no quote: " + problem
}
