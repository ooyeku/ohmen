//! rows: each panel's rows as spans, `width` cells wide. Titles take
//! what the numbers leave and are cut with an ellipsis; numbers are
//! right-aligned in columns of a fixed width so they line up down the
//! panel; what is secondary (a source, an age) is muted.

use heddle { text_width, truncate, pad_right, pad_left }
use core.item { Item, age_words, short_count }
use core.hn { is_rising }
use core.providers.quotes { price_words, signed_percent_words, block_sparkline, is_stale, is_alert_met }
use core.times { relative_day_words, date_to_day_number }
use core.todo { is_overdue }
use tui.model { Model, Row, today_of, is_watched }
use tui.frame { Span, spans_with_right, pad_center_with }

let SOURCE_WIDTH = 16
let SPARKLINE_WIDTH = 14
let FAVOURITE_MARK = "★"

/// A row of `panel` as spans.
share fn row_content(model: Model, panel: String, entry: Row, width: Int) -> [Span] = match entry.kind {
    "divider" => [(pad_center_with(` ${entry.text} `, width, "─"), "border")],
    "group" => spans_with_right([(entry.text, { fg: "heading", bold: true })], [(if entry.count == () => "" else => to_string(entry.count), "muted")], width),
    "item" => if panel == "hn" => hn_row(model, entry, width) else => feed_row(model, entry, width),
    "story" => story_row(model, entry, width),
    "quote" => quote_row(model, entry.id, width),
    "todo" => todo_row(model, entry.id, width),
    _ => [("", ())],
}

/// What a panel says when it has no rows.
share fn empty_words(model: Model, panel: String) -> String = match panel {
    "hn" => if model.search != () => "No stories match."
        else if contains(model.running, "hn") => "Fetching stories…"
        else => "No stories yet. Press r to refresh.",
    "feeds" => if len(model.feeds) == 0 => "No feeds yet. Add one with :feed add <url>."
        else if contains(model.running, "feeds") => "Fetching feeds…"
        else => "Nothing new.",
    "headlines" => if !model.config.headlines.enabled => "Headlines are off in config.toml." else => "Headlines arrive with the next refresh.",
    "markets" => "No symbols yet. Press a to add one.",
    "todos" => "Nothing due. Press a to add one.",
    _ => "",
}

fn hn_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let item = model.items[entry.id]
    let rank = (pad_left(to_string(entry.rank), 3) + " ", "muted")
    let rising = is_rising(item, model.now)
    let points = (pad_left(short_count(item.score) + (if rising => "↑" else => " "), 6), if rising => { fg: "fg", bold: true } else => "muted")
    let comments = (pad_left(short_count(item.comments), 5), "muted")
    let age = (pad_left(age_words(item.time, model.now), 5), "muted")
    let source = if width >= 76 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    let right = source + [points] + (if width >= 44 => [comments] else => []) + [age]
    let marker = if entry.is_new => ("•", "accent") else => (" ", ())
    spans_with_right([rank, marker, (" " + item.title, title_style(model, item))], right, width)
}

fn feed_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let item = model.items[entry.id]
    let marker = if item.state == "unread" => ("• ", "accent") else if item.state == "saved" => ("+ ", "muted") else => ("  ", ())
    let source = if width >= 56 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    spans_with_right([marker, (item.title, title_style(model, item))], source + [(pad_left(age_words(item.time, model.now), 5), "muted")], width)
}

fn story_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let item = model.items[entry.id]
    let also = if entry.sources > 1 => `+${entry.sources - 1}` else => ""
    let source = if width >= 56 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    spans_with_right([("  ", ()), (item.title, title_style(model, item))], source + [(pad_left(also, 4), "muted")], width)
}

fn title_style(model: Model, item: Item) -> Any =
    if is_watched(model, item) => { fg: "fg", bold: true }
    else if item.state == "unread" => "fg"
    else => "muted"

fn quote_row(model: Model, symbol: String, width: Int) -> [Span] = {
    let quote = model.quotes[symbol]
    let favourite = contains(model.favourites ?? [], symbol)
    let star = if favourite => (FAVOURITE_MARK + " ", "accent") else => ("  ", ())
    let name = (pad_right(truncate(symbol, 9), 10), { fg: "fg", bold: true })
    if quote == () => {
        let problem = (model.quote_problems ?? #{})[symbol]
        let state = if problem != () => ("no quote: " + problem, "warn") else => ("loading…", "muted")
        return spans_with_right([star, name], [state], width)
    }
    let stale = is_stale(quote, model.now, model.config.markets.stale_seconds)
    let direction = if stale => "muted" else if quote.change > 0.0 => "ok" else if quote.change < 0.0 => "danger" else => "muted"
    let alerted = any(model.alerts, (alert) => alert.symbol == symbol && is_alert_met(alert, quote))
    let price = (pad_left(price_words(quote.price), 11), if stale => "muted" else => "fg")
    let change = (pad_left(signed_percent_words(quote.change_percent), 9), direction)
    let sparkline = if width >= 52 => [("  ", ()), (block_sparkline(quote.points, SPARKLINE_WIDTH), direction)] else => []
    let state = if stale => [(" stale", "muted")] else if alerted => [("  !", "warn")] else => [("   ", ())]
    spans_with_right([star, name], [price, change] + sparkline + state, width)
}

fn todo_row(model: Model, id: String, width: Int) -> [Span] = {
    let todo = first(filter(model.todos, (candidate) => candidate.id == id))
    if todo == () => return [("", ())]
    let today = today_of(model)
    let due_day = date_to_day_number(todo.due)
    let due = if due_day == () => [] else => [(relative_day_words(due_day, today), if is_overdue(todo, today) => "warn" else => "muted")]
    let priority = if todo.priority == "high" => [("!high  ", { fg: "fg", bold: true })] else if todo.priority == "low" => [("low  ", "muted")] else => []
    let tags = if len(todo.tags) == 0 || width < 44 => [] else => [(str.join(map(todo.tags, (tag) => "#" + tag), " ") + "  ", "muted")]
    let linked = if todo.link == "" => "" else => " ↗"
    let done = todo.done_at > 0
    let box = if done => ("✓ ", "muted") else => ("○ ", "muted")
    spans_with_right([box, (todo.title + linked, if done => "muted" else => "fg")], priority + tags + due, width)
}
