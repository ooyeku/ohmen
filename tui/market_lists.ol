//! market_lists: the Markets panel's tabs. List is the watchlist as it
//! always was (tui/model.ol has its rows). Overview is the market on one
//! list: the indices, rates and currencies, the sectors by the day's
//! move, the day's movers and the economic figures due. Table is the
//! watchlist in columns (tui/market_table.ol), with a tab more for each
//! screen saved. Filings is what the companies on the list filed with
//! the SEC lately. [ and ] go through them, as does a click.

use heddle { pad_left, pad_right, truncate, task }
use core.config { config_text_with_list }
use core.overview { NamedSymbol, OVERVIEW_INDICES, OVERVIEW_RATES, OVERVIEW_SECTORS, MOVER_LISTS }
use core.item { Item, new_item, age_words }
use core.providers.filings { Filing }
use core.providers.quotes { price_words, signed_percent_words }
use core.screens { SCREEN_USAGE, parse_screen }
use core.store { save_meta }
use core.times { date_to_day_number, relative_day_words }
use tui.chart_drawing { direction_style }
use tui.common { with_notice, store_effect, next_in, open_url_effect }
use tui.frame { Span, spans_with_right }
use tui.market_state { data_of }
use tui.market_table { TableColumn, COLUMN_NAMES, chosen_columns, table_rows, heading_row, symbol_row, quote_note, screen_tab, is_table_shown, is_company_symbol }
use tui.model { Boot, Model, Row, chart_quote, index_of_selection, today_of, with_rows }

/// The panel's own tabs: each with its name and what it is called.
let OWN_TABS = [("list", "List"), ("overview", "Overview"), ("table", "Table"), ("filings", "Filings")]
let FILED_WITHIN_SECONDS = 30 * 86400
let MOST_SHOWN_FILINGS = 80
let LABEL_WIDTH = 20

/// Every tab with its name, the screens' after the table they screen.
share fn market_tabs(model: Model) -> [(String, String)] = {
    let screens = map(model.screens, (screen) => (screen_tab(screen.name), screen.name))
    take(OWN_TABS, 3) + screens + skip(OWN_TABS, 3)
}

/// A tab picked.
share fn pick_market_tab(model: Model, tab: String) -> (Model, [Map]) = {
    let picked = { ...model, market_tab: tab, market_rows_key: () }
    (if tab == "list" => with_rows(picked) else => picked, [])
}

/// [ and ]: the tab before or after.
share fn step_market_tab(model: Model, step: Int) -> (Model, [Map]) = pick_market_tab(model, next_in(map(market_tabs(model), (tab) => tab[0]), model.market_tab, step))

// ── the rows ────────────────────────────────────────────────────────

/// `model` with the rows of the tab on the panel, worked out again only
/// when something they are read from changed.
share fn with_market_rows(model: Model) -> Model = {
    let key = [model.market_tab, model.table_sort, model.screens, model.watchlist, model.quotes, model.charts, model.market.answers, model.market.errors, model.now / 60, model.config.markets, model.filters.markets]
    // The list's own rows come with every other panel's.
    if model.market_tab == "list" || key == model.market_rows_key => return model
    let rows = match model.market_tab {
        "overview" => overview_rows(model),
        "filings" => filing_rows(model),
        _ => table_rows(model, filter(model.watchlist, (symbol) => is_wanted(model, symbol))),
    }
    { ...model, market_rows_key: key, rows: map_set(model.rows, "markets", rows), at: map_set(model.at, "markets", index_of_selection(rows, model.selected.markets)) }
}

fn is_wanted(model: Model, words: String) -> Bool = str.contains(str.to_lower(words), str.to_lower(model.filters.markets ?? ""))

fn named_rows(title: String, symbols: [NamedSymbol]) -> [Row] =
    [{ kind: "group", text: title }] + map(symbols, (named) => { kind: "quote", id: named.symbol, text: named.label })

fn overview_rows(model: Model) -> [Row] = {
    let move_of = (symbol) => (chart_quote(model, symbol, "1d") ?? { change_percent: 0.0 }).change_percent
    let sectors = col.sort_by(OVERVIEW_SECTORS, (sector) => 0.0 - move_of(sector.symbol))
    let widest = fold(sectors, 0.0, (most, sector) => math.max(most, math.abs(move_of(sector.symbol))))
    let movers = flatten(map(MOVER_LISTS, ((list, title)) => {
        let quotes = data_of(model.market, "movers", list) ?? []
        if len(quotes) == 0 => [] else => [{ kind: "group", text: title }] + map(quotes, (quote) => { kind: "quote", id: quote.symbol, text: quote.name })
    }))
    named_rows("Indices", OVERVIEW_INDICES) + named_rows("Rates, currencies, commodities", OVERVIEW_RATES)
        + [{ kind: "group", text: "Sectors, by the day's move" }] + map(sectors, (sector) => { kind: "quote", id: sector.symbol, text: sector.label, data: widest })
        + movers + release_rows(model)
}

// The economic figures due, or how to have them.
fn release_rows(model: Model) -> [Row] = {
    let heading = { kind: "group", text: "Economic figures due" }
    if model.config.markets.fred_key == "" => return [heading, { kind: "note", text: "Put a free FRED key in config.toml (fred_key) to see them." }]
    let releases = releases_ahead(model)
    if len(releases) == 0 => [heading, { kind: "note", text: if model.market.errors["releases US"] == () => "None in the next weeks." else => "FRED: " + model.market.errors["releases US"] }]
    else => [heading] + map(releases, (release) => { kind: "release", text: release.label, data: release })
}

/// The economic figures due from today on, soonest first.
share fn releases_ahead(model: Model) -> [Map] = filter(data_of(model.market, "releases", "US") ?? [], (release) => (date_to_day_number(release.date) ?? 0) >= today_of(model))

/// A filing and whose it is.
share type SymbolFiling = { symbol: String, filing: Filing }

/// What the companies on the watchlist filed since `from`, newest first.
share fn filings_since(model: Model, symbols: [String], from: Int) -> [SymbolFiling] = {
    let filed = flatten(map(symbols, (symbol) => {
        let known = data_of(model.market, "filings", symbol)
        if known == () => [] else => map(filter(known.filings, (filing) => filing.moment >= from), (filing) => { symbol: symbol, filing: filing })
    }))
    col.sort_by(filed, (each) => 0 - each.filing.moment)
}

fn filing_rows(model: Model) -> [Row] = {
    let companies = filter(model.watchlist, is_company_symbol)
    let filed = filter(filings_since(model, companies, model.now - FILED_WITHIN_SECONDS), (each) => is_wanted(model, each.symbol + " " + each.filing.form + " " + each.filing.words))
    if len(filed) > 0 => return map(take(filed, MOST_SHOWN_FILINGS), (each) => { kind: "filing", id: each.filing.id, text: each.symbol, data: each.filing })
    let awaited = any(companies, (symbol) => data_of(model.market, "filings", symbol) == () && model.market.errors["filings " + symbol] == ())
    [{ kind: "note", text: if len(companies) == 0 => "No companies on your list." else if awaited => "Fetching what they filed…" else => "Nothing filed in the last 30 days." }]
}

// ── drawing ─────────────────────────────────────────────────────────

// Past this a label is too far from its figure to read across.
let WIDEST_ROW = 100

/// A row of the panel on any tab but the list.
share fn market_tab_row(model: Model, entry: Row, row_width: Int) -> [Span] = {
    let width = if is_table_shown(model) => row_width else => min(row_width, WIDEST_ROW)
    tab_row(model, entry, width)
}

fn tab_row(model: Model, entry: Row, width: Int) -> [Span] = match entry.kind {
    "group" => [(entry.text, { fg: "heading", bold: true })],
    "note" => [(truncate(entry.text, width), "muted")],
    "columns" => heading_row(model, width),
    "quote" => if is_table_shown(model) => symbol_row(model, entry, width) else => overview_row(model, entry, width),
    "filing" => filing_row(model, entry, width),
    "release" => release_row(model, entry, width),
    _ => [("", ())],
}

let PRICE_WIDTH = 11
let PERCENT_WIDTH = 9
let BAR_CELLS = 12
let SYMBOL_FROM = 60

/// A symbol by its label: the price, the move in percent and, for a
/// sector, its bar.
share fn overview_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let quote = chart_quote(model, entry.id, "1d")
    let symbol = if width >= SYMBOL_FROM => [(pad_left(entry.id, 11), "muted")] else => []
    if quote == () => return spans_with_right([("  " + entry.text, "fg")], [(quote_note(model, entry.id), "muted")], width)
    let style = direction_style(quote.change)
    let bar = if entry.data == () => [] else => [("  " + move_bar(quote.change_percent, entry.data), style)]
    spans_with_right([("  " + entry.text, "fg")], symbol + [(pad_left(price_words(quote.price), PRICE_WIDTH), "fg"), (pad_left(signed_percent_words(quote.change_percent), PERCENT_WIDTH), style)] + bar, width)
}

// A sector's move as a bar either side of a middle line, against the
// widest of the day.
fn move_bar(percent: Float, widest: Float) -> String = {
    let half = BAR_CELLS / 2
    let cells = if widest <= 0.0 => 0 else => clamp(to_int(math.round(math.abs(percent) / widest * to_float(half))), 0, half)
    let drawn = str.repeat("█", cells)
    if percent < 0.0 => pad_left(drawn, half) + "│" + str.repeat(" ", half) else => str.repeat(" ", half) + "│" + pad_right(drawn, half)
}

fn filing_row(model: Model, entry: Row, width: Int) -> [Span] =
    spans_with_right([("  ", ()), (pad_right(entry.text, 8), { fg: "fg", bold: true }), (pad_right(entry.data.form, 9), "muted"), (entry.data.words, "fg")], [(pad_left(age_words(entry.data.moment, model.now), 5), "muted")], width)

fn release_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let day = date_to_day_number(entry.data.date)
    let reading = if entry.data.reading == "" => [] else => [("last " + entry.data.reading + "  ", "muted")]
    spans_with_right([("  " + entry.text, "fg")], reading + [(pad_left(if day == () => entry.data.date else => relative_day_words(day, today_of(model)), 10), "fg")], width)
}

// ── sorting, columns and screens ────────────────────────────────────

/// s on the table: sorted by the next column, as added after the last.
share fn cycle_table_sort(boot: Boot, model: Model) -> (Model, [Map]) =
    sort_table(boot, model, next_in([""] + map(chosen_columns(model), (column) => column.name), model.table_sort.column))

/// The table sorted by `column`; by the one it is sorted by already, the
/// other way round.
share fn sort_table(boot: Boot, model: Model, column: String) -> (Model, [Map]) =
    keep_sort(boot, model, { column: column, is_reversed: column != "" && column == model.table_sort.column && !model.table_sort.is_reversed })

/// S on the table: the other way round.
share fn reverse_table(boot: Boot, model: Model) -> (Model, [Map]) =
    if !is_table_shown(model) || model.table_sort.column == "" => (model, []) else => sort_table(boot, model, model.table_sort.column)

fn keep_sort(boot: Boot, model: Model, sort: Map) -> (Model, [Map]) = ({ ...model, table_sort: sort }, store_effect(boot, (store) => save_meta(store, "table_sort", sort)))

/// c: the command line with the columns chosen, to change.
share fn columns_command(model: Model) -> String = "columns " + str.join(map(chosen_columns(model), (column) => column.name), " ")

/// `:columns last percent pe`: the table's columns, written to the
/// settings too.
share fn choose_columns(boot: Boot, model: Model, names: [String]) -> (Model, [Map]) = {
    let unknown = filter(names, (name) => !contains(COLUMN_NAMES, name))
    if len(names) == 0 || len(unknown) > 0 => return with_notice(model, "columns: " + str.join(COLUMN_NAMES, " "))
    let config = { ...model.config, markets: { ...model.config.markets, columns: names } }
    let shown = if is_table_shown(model) => model.market_tab else => "table"
    let writing = if boot.config_path == () => [] else => [task("config.saved", () => write_columns(boot.config_path, names))]
    ({ ...model, config: config, market_tab: shown }, writing)
}

fn write_columns(path: String, names: [String]) -> Result<(), String> = {
    let text = fs.read_file(path)?
    let changed = config_text_with_list(text, "markets", "columns", names)
    if changed == text => Ok(()) else => fs.write_file(path, changed)
}

/// `:screen cheap pe < 20 and month > 0` saves a screen and shows it,
/// `:screen remove cheap` drops it.
share fn change_screens(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = {
    let words = str.words(typed)
    if len(words) == 2 && words[0] == "remove" => {
        let kept = filter(model.screens, (screen) => screen.name != words[1])
        if len(kept) == len(model.screens) => return with_notice(model, `No screen is called ${words[1]}`)
        return keep_screens(boot, { ...model, market_tab: "table" }, kept, `Dropped the screen ${words[1]}`)
    }
    match parse_screen(typed, COLUMN_NAMES) {
        Err(why) => with_notice(model, if typed == "" => "a screen: " + SCREEN_USAGE else => why),
        Ok(screen) => keep_screens(boot, { ...model, market_tab: screen_tab(screen.name) }, filter(model.screens, (each) => each.name != screen.name) + [screen], `Saved the screen ${screen.name}`),
    }
}

fn keep_screens(boot: Boot, model: Model, screens: [Map], words: String) -> (Model, [Map]) = {
    let (noticed, effects) = with_notice({ ...model, screens: screens }, words)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "screens", screens)))
}

// ── a filing opened ─────────────────────────────────────────────────

/// A filing as an item, so the reader, saving and to-dos take it.
share fn filing_item(symbol: String, filing: Filing, now: Int) -> Item =
    new_item({ id: "filing:" + filing.id, kind: "filing", title: `${symbol} ${filing.form}: ${filing.words}`, url: filing.url, source: "SEC", time: filing.moment, seen_at: now })

/// `model` knowing a filing as an item.
share fn with_filing_known(model: Model, item: Item) -> Model = if model.items[item.id] != () => model else => { ...model, items: map_set(model.items, item.id, item) }

/// Can the reader show it? Only with the contact the SEC asks for, and
/// a page at that.
share fn is_readable_filing(model: Model, filing: Filing) -> Bool = model.config.markets.sec_contact != "" && str.contains(filing.url, ".htm")

/// The filing in the browser.
share fn browse_filing(model: Model, filing: Filing) -> (Model, [Map]) = {
    let (noticed, effects) = with_notice(model, "Opened in the browser. With sec_contact set in config.toml filings open here")
    (noticed, effects + [open_url_effect(model, filing.url)])
}
