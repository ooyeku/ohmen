//! rows: each panel's rows as spans, `width` cells wide. Titles take
//! what the numbers leave and are cut with an ellipsis; numbers are
//! right-aligned in columns of a fixed width so they line up down the
//! panel; what is secondary (a source, an age) is muted.

use heddle { text_width, truncate, pad_right, pad_left }
use core.item { Item, age_words, short_count }
use core.hn { is_rising }
use core.providers.quotes { price_words, signed_words, signed_percent_words, volume_words, block_sparkline, is_stale, is_alert_met }
use core.times { relative_day_words, date_to_day_number }
use core.todo { is_overdue }
use tui.model { Model, Row, today_of, is_watched }
use tui.freshness { problem_words }
use tui.frame { Span, spans_with_right, pad_center_with, wrap_plain }

let SOURCE_WIDTH = 16
let FAVOURITE_MARK = "★"

/// A row of `panel` as spans.
share fn row_content(model: Model, panel: String, entry: Row, width: Int) -> [Span] = match entry.kind {
    "divider" => [(pad_center_with(` ${entry.text} `, width, "─"), "border")],
    "group" => if panel == "markets" => market_heading(entry, width)
        else => spans_with_right([(entry.text, { fg: "heading", bold: true })], [(if entry.count == () => "" else => to_string(entry.count), "muted")], width),
    "item" => if panel == "hn" => hn_row(model, entry, width) else => feed_row(model, entry, width),
    "story" => story_row(model, entry, width),
    "quote" => quote_row(model, entry.id, width),
    "todo" => todo_row(model, entry.id, width),
    _ => [("", ())],
}

/// What a panel says when it has no rows.
share fn empty_words(model: Model, panel: String) -> String = problem_words(model, panel) ?? match panel {
    "hn" => if model.search != () => "No stories match."
        else if contains(model.running, "hn") => "Fetching stories…"
        else => "No stories yet. Press r to refresh.",
    "feeds" => if len(model.feeds) == 0 => "No feeds yet. Press a to add one, or g o to pick some."
        else if contains(model.running, "feeds") => "Fetching feeds…"
        else => "Nothing new.",
    "headlines" => if !model.config.headlines.enabled => "Headlines are off in config.toml."
        else if !any(model.feeds, (feed) => feed.kind == "headline") => "No headline sources yet. Press g o to pick some." else => "Headlines arrive with the next refresh.",
    "markets" => "No symbols yet. Press a to add one.",
    "todos" => "Nothing due. Press a to add one.",
    "notebook" => if (model.filters.notebook ?? "") == "" => "No notes yet. ctrl+n writes one, from any view." else => "No note has those words.",
    _ => "",
}

fn hn_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let item = model.items[entry.id]
    let rank = (pad_left(to_string(entry.rank), 3) + " ", "muted")
    let rising = is_rising(item, model.now)
    let points = (pad_left(short_count(item.score) + (if rising => "↑" else => " "), 6), if rising => { fg: "fg", bold: true } else => "muted")
    let seen = model.comments_seen[item.id]
    let more = if seen == () || item.comments <= (seen.count ?? 0) => "" else => "+" + short_count(item.comments - seen.count)
    let comments = if more == "" => (pad_left(short_count(item.comments), 5), "muted") else => (pad_left(more, 5), "accent")
    let age = (pad_left(age_words(item.time, model.now), 5), "muted")
    let source = if width >= 76 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    let right = noted(model, item) + source + [points] + (if width >= 44 => [comments] else => []) + [age]
    let marker = if entry.is_new => ("•", "accent") else => (" ", ())
    spans_with_right([rank, marker, (" " + item.title, title_style(model, item))], right, width)
}

fn feed_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let item = model.items[entry.id]
    let marker = if item.state == "unread" => ("• ", "accent") else if item.state == "saved" => ("+ ", "muted") else => ("  ", ())
    let source = if width >= 56 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    spans_with_right([marker, (item.title, title_style(model, item))], noted(model, item) + source + [(pad_left(age_words(item.time, model.now), 5), "muted")], width)
}

fn story_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let item = model.items[entry.id]
    let also = if entry.sources > 1 => `+${entry.sources - 1}` else => ""
    let source = if width >= 56 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    spans_with_right([("  ", ()), (item.title, title_style(model, item))], noted(model, item) + source + [(pad_left(also, 4), "muted")], width)
}

/// What marks a story with a note about it.
share let NOTE_MARK = "✎"

// The mark, at the head of a row's right side, on a story with a note.
fn noted(model: Model, item: Item) -> [Span] =
    if any(model.notebook.notes, (note) => note.link == "item:" + item.id) => [(" " + NOTE_MARK, "accent")] else => []

fn title_style(model: Model, item: Item) -> Any =
    if is_watched(model, item) => { fg: "fg", bold: true }
    else if item.state == "unread" => "fg"
    else => "muted"

// The Markets list's columns, right of the symbol and its name: each
// with its heading, its width, and the row width it shows from. The
// narrower the panel, the fewer; the day's move in percent always shows.
let MARKET_COLUMNS = [
    { name: "last", heading: "Last", width: 11, shown_from: 34 },
    { name: "change", heading: "Chg", width: 9, shown_from: 62 },
    { name: "percent", heading: "Chg%", width: 9, shown_from: 0 },
    { name: "day", heading: "Day range", width: 13, shown_from: 74 },
    { name: "trend", heading: "Today", width: 11, shown_from: 52 },
    { name: "volume", heading: "Volume", width: 8, shown_from: 96 },
]
let STATE_WIDTH = 4
let SYMBOL_WIDTH = 9
let LEAST_NAME_WIDTH = 6
let NAME_GAP = 2

fn market_columns(width: Int) -> [Map] = filter(MARKET_COLUMNS, (spec) => width >= spec.shown_from)

// A group's heading in Markets: its name and count, and over the columns
// their headings, so the figures under them need no labels.
fn market_heading(entry: Row, width: Int) -> [Span] = {
    let headings = map(market_columns(width), (spec) => (pad_left(spec.heading, spec.width), "muted"))
    spans_with_right([(entry.text, { fg: "heading", bold: true }), ("  " + to_string(entry.count ?? 0), "muted")], headings + [(str.repeat(" ", STATE_WIDTH), ())], width)
}

/// A bar across `width` cells from `low` to `high` with a mark where
/// `value` is: the day's range, the year's.
share fn range_bar(low: Float, high: Float, value: Float, width: Int, style: Any) -> [Span] = {
    let cells = max(3, width)
    let place = if high <= low => cells / 2 else => clamp(to_int(math.round((value - low) / (high - low) * to_float(cells - 1))), 0, cells - 1)
    [(str.repeat("─", place), "muted"), ("●", style), (str.repeat("─", cells - place - 1), "muted")]
}

fn quote_row(model: Model, symbol: String, width: Int) -> [Span] = {
    let quote = model.quotes[symbol]
    let favourite = contains(model.favourites ?? [], symbol)
    let star = if favourite => (FAVOURITE_MARK + " ", "accent") else => ("  ", ())
    let ticker = (pad_right(truncate(symbol, SYMBOL_WIDTH - 1), SYMBOL_WIDTH), { fg: "fg", bold: true })
    let columns = market_columns(width)
    let columns_width = fold(columns, STATE_WIDTH, (total, spec) => total + spec.width)
    let name_width = width - 2 - SYMBOL_WIDTH - columns_width - NAME_GAP
    if quote == () => {
        let problem = (model.quote_problems ?? #{})[symbol]
        let state = if problem != () => ("no quote: " + problem, "warn") else => ("loading…", "muted")
        return spans_with_right([star, ticker], [state], width)
    }
    let name = if name_width < LEAST_NAME_WIDTH => [] else => [(pad_right(truncate(quote.name, name_width), name_width), "muted")]
    let stale = is_stale(quote, model.now, model.config.markets.stale_seconds)
    let direction = if stale => "muted" else if quote.change > 0.0 => "ok" else if quote.change < 0.0 => "danger" else => "muted"
    let alerted = any(model.alerts, (alert) => alert.symbol == symbol && is_alert_met(alert, quote))
    let cells = flatten(map(columns, (spec) => market_cell(quote, spec, direction, stale)))
    let state = if stale => [(pad_left("old", STATE_WIDTH), "muted")] else if alerted => [(pad_left("!", STATE_WIDTH), "warn")] else => [(str.repeat(" ", STATE_WIDTH), ())]
    spans_with_right([star, ticker] + name, cells + state, width)
}

fn market_cell(quote: Any, spec: Map, direction: String, stale: Bool) -> [Span] = match spec.name {
    "last" => [(pad_left(price_words(quote.price), spec.width), if stale => "muted" else => "fg")],
    "change" => [(pad_left(signed_words(quote.change), spec.width), direction)],
    "percent" => [(pad_left(signed_percent_words(quote.change_percent), spec.width), direction)],
    "day" => [("  ", ())] + range_bar(quote.day_low, quote.day_high, quote.price, spec.width - 2, direction),
    "trend" => [("  ", ()), (block_sparkline(quote.points, spec.width - 2), direction)],
    "volume" => [(pad_left(if (quote.volume ?? 0) == 0 => "" else => volume_words(quote.volume), spec.width), "muted")],
    _ => [],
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
    let repeats = if (todo.repeat ?? "") == "" => [] else => [((if width < 60 => "↻" else => "↻ " + str.replace(todo.repeat, "every ", "")) + "  ", "muted")]
    let done = todo.done_at > 0
    let box = if done => ("✓ ", "muted") else => ("○ ", "muted")
    spans_with_right([box, (todo.title + linked, if done => "muted" else => "fg")], priority + tags + repeats + due, width)
}

/// `words` in muted lines of at most `width` cells, broken at spaces.
share fn muted_lines(words: String, width: Int) -> [[Span]] = map(wrap_plain(words, width), (line) => [(line, "muted")])
