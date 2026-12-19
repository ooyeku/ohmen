//! view_strip: the line under the top bar with every view and its key:
//! in the order of the settings. The one on screen is lit, and a
//! click goes to any of them. On a symbol's page and in the reader the
//! digits are the page's own, so there the names stand alone.

use heddle { row, rich }
use tui.frame { Span, spans_width }
use tui.view_editor { views_chosen }
use tui.view_names { view_named, digit_of_view }
use tui.model { Model, is_page }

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

/// The line, in full names, short ones, those closer together, or digits with only the view on
/// screen named, as `width` allows; with no digits to show, the view on
/// screen alone. A hidden view on screen is named at the end. While the
/// views are being chosen the line shows how they would be.
share fn draw_view_strip(model: Model, width: Int) -> Map = {
    let shown = view_shown(model)
    let views = if model.view_choices == () => model.config.views else => views_chosen(model.view_choices)
    let has_digits = model.mode != "detail" && model.mode != "reader"
    let names = if contains(views, shown) || model.view_choices != () => views else => views + [shown]
    let pieces_of = (some, title_of) => map(some, (name) => (name, view_spans(if has_digits => digit_of_view(views, name) else => "", title_of(name), name == shown)))
    let full = pieces_of(names, (name) => view_named(name).title)
    let short = pieces_of(names, (name) => view_named(name).short)
    // the same a space apart, for a window of 80
    let tight = map(short, ((name, spans)) => (name, take(spans, len(spans) - 1)))
    let narrowest = if has_digits => pieces_of(names, (name) => if name == shown => view_named(name).short else => "")
        else => pieces_of([shown], (name) => view_named(name).short)
    let fitting = first(filter([full, short, tight], (pieces) => sum(map(pieces, (piece) => spans_width(piece[1]))) <= width)) ?? narrowest
    row(map(fitting, ((name, spans)) => rich(spans, { key: "views:" + name, width: spans_width(spans), on_click: "go:" + name })), { key: "views", height: 1, width: width })
}

fn view_spans(digit: String, title: String, is_shown: Bool) -> [Span] = {
    let digit_words = if digit == "" || title == "" => digit else => digit + " "
    [(" ", ()), (digit_words, if is_shown => "accent" else => "muted"), (title, if is_shown => { fg: "focus", bold: true } else => "muted"), (" ", ())]
}
