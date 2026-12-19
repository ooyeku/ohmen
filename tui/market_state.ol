//! market_state: what a symbol's page keeps: how its chart is drawn, the
//! data fetched for it, and the chart as last laid out. How it changes is
//! tui/market_actions.ol; how it is drawn, tui/market_page.ol.

use core.market_data { KeptData, data_key }
use tui.chart_drawing { ChartDrawing }

/// How a symbol's chart is drawn, remembered a symbol: the price's
/// style, whether the scale is logarithmic, whether the axis marks what
/// happened, the study drawn (`""` for none) and the symbols beside it;
/// also the page's tab, whether its reports show by year, the peers
/// picked for it (`()` for Yahoo's) and the column they are sorted by.
share type MarketView = { style: String, is_log: Bool, shows_events: Bool, study: String, compares: [String], tab: String, is_yearly: Bool, peers: [String] | (), peer_sort: String }

/// The price's styles, in the order k goes through them.
share let CHART_STYLES = ["line", "candles", "bars"]

/// A chart as first seen.
share let FIRST_VIEW: MarketView = { style: "line", is_log: false, shows_events: true, study: "", compares: [], tab: "chart", is_yearly: false, peers: (), peer_sort: "size" }

/// The page's state. `views` are the symbols' remembered views, each with
/// the `range` it was left on;
/// `data`, `loading` and `errors` what was fetched for the page, by
/// `data_key`, and `asked` when; `anchor` the point a measure starts from, or `()`;
/// `drawing` the chart last laid out, for the inputs in `drawing_key`.
share type MarketPage = {
    view: MarketView,
    views: Map<String, Map>,
    data: Map<String, KeptData>,
    loading: [String],
    errors: Map<String, String>,
    asked: Map<String, Int>,
    // how often in a row each was asked again after a failure
    retries: Map<String, Int>,
    anchor: Int | (),
    // the compare picker while it is open (tui/market_compare.ol), and
    // whether w's answer shows
    picker: Map | (),
    is_explaining: Bool,
    // the first line shown of a tab longer than the window, and how many
    // answers have come, which tells what is drawn from them apart
    scroll: Int,
    answers: Int,
    // that tab's lines as last worked out, for the inputs in `lines_key`
    lines: [Any],
    lines_key: Any,
    // the notes by symbol (tui/market_notes.ol) and the one selected
    notes: Map<String, [Any]>,
    note_at: Int,
    // the filing selected on the Filings tab
    filing_at: Int,
    drawing: ChartDrawing | (),
    drawing_key: Any,
}

/// The page before any symbol is opened.
share fn new_market_page(views: Map<String, Map>, notes: Map<String, [Any]> = #{}) -> MarketPage =
    { view: FIRST_VIEW, views: views, data: #{}, loading: [], errors: #{}, asked: #{}, retries: #{}, anchor: (), picker: (), is_explaining: false, scroll: 0, answers: 0, lines: [], lines_key: (), notes: notes, note_at: 0, filing_at: 0, drawing: (), drawing_key: () }

/// The view `symbol` was left in, over the one a symbol starts with.
share fn view_of(page: MarketPage, symbol: String) -> MarketView = { ...FIRST_VIEW, ...(page.views[symbol] ?? {}) }

/// What is held of one kind for a symbol, or `()`.
share fn data_of(page: MarketPage, kind: String, symbol: String) -> Any = (page.data[data_key(kind, symbol)] ?? { value: () }).value

// How many of the peers Yahoo names are shown before any are picked.
let YAHOO_PEERS = 6

/// The companies a symbol is set beside: those picked, else Yahoo's.
share fn peers_of(page: MarketPage, symbol: String) -> [String] = page.view.peers ?? take(data_of(page, "peers", symbol) ?? [], YAHOO_PEERS)
