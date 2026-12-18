//! market_tabs: the tabs of a symbol's page, set into its frame's top
//! edge, and how far a page longer than the window is scrolled. 1 to 7
//! or a click pick one; each symbol comes back on the one it was left on.

use heddle { text_width }
use tui.frame { Span, TITLE_COLUMN, spans_width }
use tui.market_chart { page_layout, page_rows_shown }
use tui.market_needs { with_view }
use tui.model { Boot, Model, Message }

/// A tab: its name in the model, on the edge, and on a narrow one.
share type PageTab = { name: String, label: String, short: String }

/// The tabs, in the order of their digits.
share let PAGE_TABS: [PageTab] = [
    { name: "chart", label: "Chart", short: "Chart" },
    { name: "financials", label: "Financials", short: "Fin" },
    { name: "earnings", label: "Earnings", short: "Earn" },
    { name: "peers", label: "Peers", short: "Peers" },
    { name: "risk", label: "Risk", short: "Risk" },
    { name: "notes", label: "Notes", short: "Notes" },
    { name: "filings", label: "Filings", short: "Filed" },
]

// The edge's corner and end.
let EDGE_WIDTH = 6

/// The frame's title as spans, each with the tab a click on it picks or
/// `()`: the symbol, its name where there is room, the tabs.
share fn title_entries(model: Model, symbol: String, name: String, facts_width: Int) -> [(Span, String | ())] = {
    let room = model.size[0] - EDGE_WIDTH - facts_width
    let badge = [((" " + symbol + " ", { fg: "focus", reverse: true, bold: true }), ())]
    let named = if name == "" => [] else => [(("  " + name, { fg: "heading", bold: true }), ())]
    let candidates = [badge + named + tab_entries(model, false), badge + tab_entries(model, false), badge + tab_entries(model, true)]
    first(filter(candidates, (entries) => entries_width(entries) <= room)) ?? last(candidates)
}

/// The cells `entries` take.
share fn entries_width(entries: [(Span, String | ())]) -> Int = spans_width(map(entries, (entry) => entry[0]))

fn tab_entries(model: Model, is_short: Bool) -> [(Span, String | ())] = flatten(map(enumerate(PAGE_TABS), ((index, tab)) => {
    let chosen = tab.name == model.market.view.tab
    let words = if is_short => tab.short else => tab.label
    [((if is_short => " " else => "  ", ()), ()), ((to_string(index + 1) + " ", if chosen => "accent" else => "muted"), tab.name), ((words, if chosen => { fg: "fg", underline: true } else => "muted"), tab.name)]
}))

/// 1 to 7: that tab. A click on the frame's top edge picks the one under
/// it; a click elsewhere on the page picks none.
share fn pick_page_tab(boot: Boot, model: Model, message: Message, entries: [(Span, String | ())]) -> (Model, [Map]) = {
    if message.at == () => return (if message.arg < len(PAGE_TABS) => show_tab(boot, model, PAGE_TABS[message.arg].name) else => (model, []))
    if message.at[1] != 0 => return (model, [])
    let mut start = TITLE_COLUMN
    for (span, tab) in entries {
        let width = text_width(span[0])
        if tab != () && message.at[0] >= start && message.at[0] < start + width => return show_tab(boot, model, tab)
        start = start + width
    }
    (model, [])
}

fn show_tab(boot: Boot, model: Model, tab: String) -> (Model, [Map]) =
    with_view(boot, { ...model, market: { ...model.market, scroll: 0 } }, { tab: tab })

/// The page scrolled by `rows`, within what `row_count` rows allow.
share fn scroll_page(model: Model, rows: Int, row_count: Int) -> (Model, [Map]) = {
    let furthest = max(0, row_count - page_rows_shown(model))
    ({ ...model, market: { ...model.market, scroll: clamp(model.market.scroll + rows, 0, furthest) } }, [])
}
