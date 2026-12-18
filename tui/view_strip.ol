//! view_strip: the line under the top bar with every view and its key:
//! Today, the six panels and Topics. The one on screen is lit, and a
//! click goes to any of them. On a symbol's page and in the reader the
//! digits are the page's own, so there the names stand alone.

use heddle { row, rich }
use tui.frame { Span, spans_width }
use tui.keys { VIEW_DIGITS }
use tui.model { Model, is_page }

/// A view: its name in the program, what it is called, and what it is
/// called where there is less room.
share type NamedView = { name: String, title: String, short: String }

/// Every view, in the order of its digit.
share let VIEWS: [NamedView] = [
    { name: "today", title: "Today", short: "Today" },
    { name: "hn", title: "Hacker News", short: "HN" },
    { name: "headlines", title: "Headlines", short: "Headlines" },
    { name: "feeds", title: "Feeds", short: "Feeds" },
    { name: "markets", title: "Markets", short: "Markets" },
    { name: "todos", title: "To-dos", short: "To-dos" },
    { name: "system", title: "System", short: "System" },
    { name: "topics", title: "Topics", short: "Topics" },
]

/// The view on screen; for the reader, the one what is read came from.
share fn view_shown(model: Model) -> String = match model.mode {
    "detail" => "markets",
    "work" => "todos",
    "reader" => {
        let item = model.items[model.reader.item_id] ?? model.reader.item
        if is_page(model.reader.return_mode) => model.reader.return_mode
        else if item.kind == "hn" => "hn" else if item.kind == "headline" => "headlines" else if item.kind == "filing" => "markets" else => "feeds"
    },
    _ => model.focus,
}

/// The line, in full names, short ones, or digits with only the view on
/// screen named, as `width` allows; with no digits to show, the view on
/// screen alone.
share fn draw_view_strip(model: Model, width: Int) -> Map = {
    let shown = view_shown(model)
    let has_digits = model.mode != "detail" && model.mode != "reader"
    let pieces_of = (views, title_of) => map(views, (view) => (view.name, view_spans(view, title_of(view), view.name == shown, has_digits)))
    let narrowest = if has_digits => pieces_of(VIEWS, (view) => if view.name == shown => view.short else => "")
        else => pieces_of(filter(VIEWS, (view) => view.name == shown), (view) => view.short)
    let choices = [pieces_of(VIEWS, (view) => view.title), pieces_of(VIEWS, (view) => view.short), narrowest]
    let fitting = first(filter(choices, (pieces) => sum(map(pieces, (piece) => spans_width(piece[1]))) <= width)) ?? narrowest
    row(map(fitting, ((name, spans)) => rich(spans, { key: "views:" + name, width: spans_width(spans), on_click: "go:" + name })), { key: "views", height: 1, width: width })
}

fn view_spans(view: NamedView, title: String, is_shown: Bool, has_digits: Bool) -> [Span] = {
    let digit = if has_digits => VIEW_DIGITS[view.name] + (if title == "" => "" else => " ") else => ""
    [(" ", ()), (digit, if is_shown => "accent" else => "muted"), (title, if is_shown => { fg: "focus", bold: true } else => "muted"), (" ", ())]
}
