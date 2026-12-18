//! market_state: what a symbol's page keeps: how its chart is drawn, the
//! data fetched for it, and the chart as last laid out. How it changes is
//! tui/market_actions.ol; how it is drawn, tui/market_page.ol.

use core.market_data { KeptData, data_key }
use tui.chart_drawing { ChartDrawing }

/// How a symbol's chart is drawn, remembered a symbol: the price's
/// style, whether the scale is logarithmic, and whether the axis marks
/// what happened.
share type MarketView = { style: String, is_log: Bool, shows_events: Bool }

/// The price's styles, in the order k goes through them.
share let CHART_STYLES = ["line", "candles", "bars"]

/// A chart as first seen.
share let FIRST_VIEW: MarketView = { style: "line", is_log: false, shows_events: true }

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
    anchor: Int | (),
    drawing: ChartDrawing | (),
    drawing_key: Any,
}

/// The page before any symbol is opened.
share fn new_market_page(views: Map<String, Map>) -> MarketPage =
    { view: FIRST_VIEW, views: views, data: #{}, loading: [], errors: #{}, asked: #{}, anchor: (), drawing: (), drawing_key: () }

/// The view `symbol` was left in, over the one a symbol starts with.
share fn view_of(page: MarketPage, symbol: String) -> MarketView = { ...FIRST_VIEW, ...(page.views[symbol] ?? {}) }

/// What is held of one kind for a symbol, or `()`.
share fn data_of(page: MarketPage, kind: String, symbol: String) -> Any = (page.data[data_key(kind, symbol)] ?? { value: () }).value
