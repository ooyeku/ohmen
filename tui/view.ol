//! view: what the window shows. The dashboard is planned in cells from
//! the terminal's size (three columns from 160 wide, two from 100, one
//! panel with a strip of tabs below that), so each panel knows its width
//! and lays out its own rows: titles truncated with an ellipsis, the
//! facts on the right, a column dropped before a title is squeezed. The
//! reader is one centred column at a reading measure.

use heddle { column, row, text, rich, list_view, input, box, text_width, truncate, pad_right, pad_left }
use core.item { age_words, short_count, domain_of }
use core.hn { HN_TABS, is_rising }
use core.providers.quotes { price_words, signed_percent_words, braille_chart, is_stale, signed_words, QUOTE_RANGES, alert_words, is_alert_met }
use core.weather { weather_words }
use core.times { clock_words, day_words, relative_day_words, date_to_day_number }
use core.todo { is_overdue }
use core.html { READING_MEASURE }
use tui.model { PANELS, PANEL_TITLES, panel_key, unread_count, today_of, is_watched, feed_folders, selected_row }

/// The widest the dashboard is drawn at three columns, and at two.
share let THREE_COLUMNS_FROM = 160
share let TWO_COLUMNS_FROM = 100

/// The smallest terminal ohmen draws in.
share let LEAST_SIZE = (40, 12)

// Rows the top bar, the gap under it and the status bar take.
let CHROME_ROWS = 3
let COLUMN_GAP = 3
let SIDE_MARGIN = 1
// A list keeps two cells for the selection's marker and one for its
// scroll bar.
let LIST_CHROME_COLUMNS = 3
let SOURCE_WIDTH = 16
let SPARKLINE_WIDTH = 14
let CHART_ROWS = 10
// A stacked panel's header and two rows of its list.
let LEAST_PANEL_ROWS = 3

// Each layout's panels: by column when there is room for columns.
let LAYOUT_PANELS = #{
    "overview": [["hn"], ["headlines", "feeds"], ["markets", "todos"]],
    "reading": [["hn"], ["feeds"]],
    "markets": [["markets"], ["chart"]],
    "focus": [["todos"], ["headlines"]],
}

/// The whole window.
share fn draw_ohmen(model) = {
    let (width, height) = model.size
    match model.mode {
        "reader" => draw_reader(model, width, height),
        _ => draw_dashboard(model, width, height),
    }
}

/// The panels a layout shows, in the order Tab walks them.
share fn layout_panels(layout: String) -> [String] =
    flatten(LAYOUT_PANELS[layout] ?? LAYOUT_PANELS.overview) |> filter((panel) => contains(PANELS, panel))

fn draw_dashboard(model, width, height) = {
    let body_height = max(1, height - CHROME_ROWS)
    let body_width = max(1, width - 2 * SIDE_MARGIN)
    let body = if model.mode == "zoom" => draw_panel(model, model.focus, body_width, body_height)
        else => draw_columns(model, body_width, body_height)
    column([
        top_bar(model, width),
        text("gap", ""),
        box({ key: "body", dir: "row", pad: [0, SIDE_MARGIN], height: body_height }, [body]),
        bottom_line(model, width),
    ])
}

fn draw_columns(model, width, height) = {
    let columns = LAYOUT_PANELS[model.layout] ?? LAYOUT_PANELS.overview
    let count = if width >= THREE_COLUMNS_FROM => 3 else if width >= TWO_COLUMNS_FROM => 2 else => 1
    if count == 1 => return narrow_view(model, width, height)
    let regrouped = regroup_columns(columns, count)
    let widths = column_widths(len(regrouped), width)
    let drawn = map(enumerate(regrouped), ((index, panels)) => stack_panels(model, panels, widths[index], height))
    row(drawn, { gap: COLUMN_GAP, width: "fill", height: height })
}

// Three columns folded into two: the third's panels go under the second.
fn regroup_columns(columns, count) =
    if len(columns) <= count => columns
    else => take(columns, count - 1) + [flatten(skip(columns, count - 1))]

fn column_widths(count, width) = {
    let usable = width - COLUMN_GAP * (count - 1)
    match count {
        3 => {
            let first_width = usable * 40 / 100
            let second_width = usable * 33 / 100
            [first_width, second_width, usable - first_width - second_width]
        },
        2 => {
            let first_width = usable * 55 / 100
            [first_width, usable - first_width]
        },
        _ => [usable],
    }
}

// Panels one above another in a column: markets as tall as its symbols,
// the rest sharing what is left, a blank row between.
fn stack_panels(model, every_panel, width, height) = {
    let panels = panels_that_fit(every_panel, model.focus, height)
    let gaps = len(panels) - 1
    let fixed = map(panels, (panel) => if panel == "markets" && len(panels) > 1 => min(len(model.watchlist) + 2, height / 2) else => 0)
    let fixed_total = sum(fixed)
    let flexible = len(filter(fixed, (rows) => rows == 0))
    let share_each = if flexible == 0 => 0 else => (height - gaps - fixed_total) / flexible
    let mut heights = map(fixed, (rows) => if rows > 0 => rows else => share_each)
    // The last flexible panel takes the rows the division left over.
    let leftover = height - gaps - sum(heights)
    let last_flexible = last(filter(0..len(panels), (index) => fixed[index] == 0))
    if last_flexible != () => { heights = col.set(heights, last_flexible, heights[last_flexible] + leftover) }
    let drawn = map(enumerate(panels), ((index, panel)) => draw_panel(model, panel, width, max(2, heights[index])))
    column(drawn, { gap: 1, width: width, height: height })
}

// A column too short for all its panels keeps the focused one and as
// many of the rest, in order, as have room for a header and two rows;
// the others are still a digit away.
fn panels_that_fit(panels, focus, height) = {
    let room = max(1, (height + 1) / (LEAST_PANEL_ROWS + 1))
    if len(panels) <= room => return panels
    let others = take(filter(panels, (panel) => panel != focus), if contains(panels, focus) => room - 1 else => room)
    filter(panels, (panel) => panel == focus || contains(others, panel))
}

// Under 100 columns: one panel at a time, a strip of the layout's panels
// above it.
fn narrow_view(model, width, height) = {
    let panels = layout_panels(model.layout)
    let strip = flatten(map(enumerate(PANELS), ((index, panel)) => {
        let style = if panel == model.focus => { fg: "focus", bold: true } else => "muted"
        [(`${index + 1} ${PANEL_TITLES[panel]}`, style), ("  ", ())]
    }))
    let shown = if contains(PANELS, model.focus) => model.focus else => first(panels) ?? "hn"
    column([
        rich(strip, { key: "strip", truncate: "end" }),
        draw_panel(model, shown, width, max(2, height - 2)),
    ], { gap: 1, width: width, height: height })
}

fn draw_panel(model, panel, width, height) = {
    if panel == "chart" => return draw_chart_panel(model, width, height)
    let focused = model.focus == panel
    let rows = model.rows[panel] ?? []
    let content_width = max(8, width - LIST_CHROME_COLUMNS)
    let list = list_view(panel_key(panel), (), model.at[panel] ?? 0, {
        count: len(rows),
        row: (index) => row_content(model, panel, rows[index], content_width),
        empty: empty_words(model, panel),
        label: PANEL_TITLES[panel],
        width: width,
        height: max(1, height - 1),
    })
    column([panel_header(model, panel, width, focused), list], { width: width, height: height })
}

fn panel_header(model, panel, width, focused) = {
    let title_style = if focused => { fg: "focus", bold: true } else => { fg: "heading", bold: true }
    let tabs = panel_tabs(model, panel)
    let right = panel_facts(model, panel)
    let left = [(PANEL_TITLES[panel], title_style)] + tabs
    rich(spans_with_right(left, [(right, "muted")], width), { key: "header:" + panel, truncate: "end" })
}

fn panel_tabs(model, panel) = match panel {
    "hn" => if model.search != () => [("  search: ", "muted"), (model.search.query, "fg")]
        else => flatten(map(filter(HN_TABS, (tab) => contains(model.config.hn.tabs, tab[0])), (tab) =>
            [("  ", ()), (tab[1], if tab[0] == model.hn_tab => { fg: "fg", underline: true } else => "muted")])),
    "feeds" => {
        let folders = [""] + feed_folders(model)
        if len(folders) == 1 => []
        else => flatten(map(folders, (folder) => {
            let style = if folder == model.feed_folder => { fg: "fg", underline: true } else => "muted"
            let unread = if folder == "" => 0 else => (model.unread.folders ?? #{})[folder] ?? 0
            let count = if unread == 0 => [] else => [(" " + short_count(unread), "accent")]
            [("  ", ()), (if folder == "" => "All" else => folder, style)] + count
        }))
    },
    _ => [],
}

fn panel_facts(model, panel) = {
    let filter_text = model.filters[panel] ?? ""
    let filtered = if filter_text == "" => "" else => `/${filter_text}  `
    let facts = match panel {
        "hn" => unread_words(unread_count(model, panel)),
        "feeds" => unread_words(unread_count(model, panel)),
        "headlines" => "",
        "markets" => market_words(model),
        "todos" => open_todo_words(model),
        _ => "",
    }
    filtered + facts
}

fn unread_words(count) = if count == 0 => "" else => `${count} unread`

fn open_todo_words(model) = {
    let today = today_of(model)
    let late = len(filter(model.todos, (todo) => is_overdue(todo, today)))
    if late > 0 => `${late} late` else => ""
}

fn market_words(model) = {
    let first_quote = first(filter(map(model.watchlist, (symbol) => model.quotes[symbol]), (quote) => quote != ()))
    if first_quote == () => "" else => match first_quote.market_state {
        "open" => "open",
        "pre" => "pre-market",
        "post" => "after hours",
        _ => "closed",
    }
}

fn empty_words(model, panel) = match panel {
    "hn" => if model.search != () => "No stories match." else if contains(model.running, "hn") => "Fetching stories…" else => "No stories yet. r refreshes.",
    "feeds" => if len(model.feeds) == 0 => "No feeds. :feed add <url>, or ohmen import feeds.opml" else if contains(model.running, "feeds") => "Fetching feeds…" else => "Nothing new.",
    "headlines" => if !model.config.headlines.enabled => "Headlines are off in config.toml." else => "Headlines arrive with the next refresh.",
    "markets" => "No symbols. :quote add AAPL",
    "todos" => "Nothing to do. a adds a to-do.",
    _ => "",
}

fn row_content(model, panel, entry, width) = match entry.kind {
    "divider" => [(pad_center_with(` ${entry.text} `, width, "─"), "muted")],
    "group" => spans_with_right([(entry.text, { fg: "heading", bold: true })], [(if entry.count == () => "" else => to_string(entry.count), "muted")], width),
    "item" => if panel == "hn" => hn_row(model, entry, width) else => feed_row(model, entry, width),
    "story" => story_row(model, entry, width),
    "quote" => quote_row(model, entry.id, width),
    "todo" => todo_row(model, entry.id, width),
    _ => [("", ())],
}

fn hn_row(model, entry, width) = {
    let item = model.items[entry.id]
    let rank = pad_left(to_string(entry.rank), 3) + " "
    let rising = is_rising(item, model.now)
    let points = [(pad_left(short_count(item.score) + (if rising => "↑" else => " "), 6), if rising => { fg: "fg", bold: true } else => "muted")]
    let comments = [(pad_left(short_count(item.comments), 5), "muted")]
    let age = [(pad_left(age_words(item.time, model.now), 4), "muted")]
    let source = if width >= 70 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    let right = source + points + (if width >= 40 => comments else => []) + age
    let marker = if entry.is_new => [("•", "accent")] else => [(" ", ())]
    spans_with_right([(rank, "muted")] + marker + [(" " + item.title, title_style(model, item))], right, width)
}

fn feed_row(model, entry, width) = {
    let item = model.items[entry.id]
    let unread = item.state == "unread"
    let marker = if unread => ("• ", "accent") else if item.state == "saved" => ("+ ", "muted") else => ("  ", ())
    let source = if width >= 50 => [(pad_left(truncate(item.source, SOURCE_WIDTH), SOURCE_WIDTH + 2), "muted")] else => []
    spans_with_right([marker, (item.title, title_style(model, item))], source + [(pad_left(age_words(item.time, model.now), 5), "muted")], width)
}

fn story_row(model, entry, width) = {
    let item = model.items[entry.id]
    let also = if entry.sources > 1 => `+${entry.sources - 1}` else => ""
    let source = if width >= 50 => [(pad_left(truncate(item.source, 14), 16), "muted")] else => []
    spans_with_right([(item.title, title_style(model, item))], source + [(pad_left(also, 4), "muted")], width)
}

fn title_style(model, item) =
    if is_watched(model, item) => { fg: "fg", bold: true }
    else if item.state == "unread" => "fg"
    else => "muted"

fn quote_row(model, symbol, width) = {
    let quote = model.quotes[symbol]
    let name = (pad_right(truncate(symbol, 9), 10), { fg: "fg", bold: true })
    if quote == () => return spans_with_right([name], [("—", "muted")], width)
    let stale = is_stale(quote, model.now, model.config.markets.stale_seconds)
    let direction = if stale => "muted" else if quote.change > 0.0 => "ok" else if quote.change < 0.0 => "danger" else => "muted"
    let alerted = any(model.alerts, (alert) => alert.symbol == symbol && is_alert_met(alert, quote))
    let price = (pad_left(price_words(quote.price), 11), if stale => "muted" else => "fg")
    let change = (pad_left(signed_percent_words(quote.change_percent), 9), direction)
    let chart = if width >= 48 => [("  " + first(braille_chart(quote.points, SPARKLINE_WIDTH, 1)), "muted")] else => []
    let state = if stale => [(" stale", "muted")] else if alerted => [(" !", "warn")] else => [("  ", ())]
    spans_with_right([name], [price, change] + chart + state, width)
}

fn todo_row(model, id, width) = {
    let todo = first(filter(model.todos, (candidate) => candidate.id == id))
    if todo == () => return [("", ())]
    let today = today_of(model)
    let due_day = date_to_day_number(todo.due)
    let due = if due_day == () => [] else => [(relative_day_words(due_day, today) + " ", if is_overdue(todo, today) => "warn" else => "muted")]
    let priority = if todo.priority == "high" => [("!high ", { fg: "fg", bold: true })] else if todo.priority == "low" => [("low ", "muted")] else => []
    let tags = if len(todo.tags) == 0 || width < 40 => [] else => [(str.join(map(todo.tags, (tag) => "#" + tag), " "), "muted")]
    let linked = if todo.link == "" => "" else => " ↗"
    spans_with_right([("○ ", "muted"), (todo.title + linked, "fg")], due + priority + tags, width)
}

// The chart beside the markets: the selected symbol over a range, its
// day's facts, and the ranges `[` and `]` step through.
fn draw_chart_panel(model, width, height) = {
    let row_entry = selected_row(model, "markets")
    let symbol = if row_entry == () => () else => row_entry.id
    let detail = if model.detail != () && model.detail.symbol == symbol => model.detail.quote else => (if symbol == () => () else => model.quotes[symbol])
    if detail == () => return column([text("chart:title", "Chart", { style: { fg: "heading", bold: true }, truncate: "end" }), text("chart:empty", "Pick a symbol in Markets.", { style: "muted", truncate: "end" })], { width: width, height: height })
    let ranges = flatten(map(QUOTE_RANGES, (range) => [(range, if range == model.quote_range => { fg: "fg", underline: true } else => "muted"), ("  ", ())]))
    let chart_rows = clamp(height - 8, 3, CHART_ROWS * 2)
    let lines = braille_chart(detail.points, max(10, width - 2), chart_rows)
    let direction = if detail.change > 0.0 => "ok" else if detail.change < 0.0 => "danger" else => "muted"
    let as_of = `as of ${clock_words(detail.quote_time, model.offsets.local ?? 0)}`
    let facts = [
        rich([(detail.name, { fg: "heading", bold: true }), ("  " + detail.exchange, "muted")], { key: "chart:name", truncate: "end" }),
        rich([(price_words(detail.price) + " " + detail.currency + "  ", "fg"), (signed_words(detail.change) + "  " + signed_percent_words(detail.change_percent), direction), ("  " + as_of, "muted")], { key: "chart:price", truncate: "end" }),
        rich(ranges, { key: "chart:ranges", truncate: "end" }),
    ]
    let chart = map(enumerate(lines), ((index, line)) => text("chart:line:" + to_string(index), line, { style: direction, truncate: "end" }))
    let ranges_line = `day ${price_words(detail.day_low)}–${price_words(detail.day_high)}   52w ${price_words(detail.year_low)}–${price_words(detail.year_high)}`
    column(facts + [text("chart:gap", "")] + chart + [text("chart:range", ranges_line, { style: "muted", truncate: "end" })], { width: width, height: height })
}

fn top_bar(model, width) = {
    let local = model.offsets.local ?? 0
    let clocks = flatten(map(model.config.clocks, (clock) => {
        let offset = model.offsets[clock.zone] ?? local
        let label = if clock.zone == "local" => "" else => clock.label + " "
        [("   " + label, "muted"), (clock_words(model.now, offset), "fg")]
    }))
    let left = [(" ohmen", { fg: "heading", bold: true }), ("   " + day_words(model.now, local), "muted")] + clocks
    let weather = if model.weather == () => "" else => {
        let place = if model.config.weather.place == "" => "" else => model.config.weather.place + "  "
        place + weather_words(model.weather) + " "
    }
    rich(spans_with_right(left, [(weather, "muted")], width), { key: "top", truncate: "end" })
}

// The last line: an input while one is open, else the status.
fn bottom_line(model, width) = {
    if model.command != () => return row([text("command:prompt", ":", { style: "accent", width: 2 }), input("command", model.command, { on_edit: "command.edit", label: "Command" })], { height: 1, pad: [0, 1] })
    if model.filter != () => return row([text("filter:prompt", "/", { style: "accent", width: 2 }), input("filter", model.filter, { on_edit: "filter.edit", label: "Filter " + PANEL_TITLES[model.focus] })], { height: 1, pad: [0, 1] })
    rich(spans_with_right(status_spans(model), [(hint_words(model), "muted")], width), { key: "status", truncate: "end" })
}

fn status_spans(model) = {
    if model.notice != "" => return [(" " + model.notice, "fg")]
    let refreshing = if len(model.running) > 0 => [(" refreshing", "muted")] else => {
        let latest = fold(map_values(model.refreshed), 0, max)
        if latest == 0 => [(" not refreshed yet", "muted")] else => [(` updated ${age_words(latest, model.now)} ago`, "muted")]
    }
    let failing = len(map_keys(model.failures))
    let failing_words = if failing == 0 => [] else => [(` · ${failing} failing`, "warn")]
    let unread = unread_count(model, "hn") + unread_count(model, "feeds")
    let unread_words_list = if unread == 0 => [] else => [(` · ${unread} unread`, "muted")]
    let watched = model.unread.watched ?? 0
    let watched_words = if watched == 0 => [] else => [(` · ${watched} watched`, "muted")]
    refreshing + failing_words + unread_words_list + watched_words
}

fn hint_words(model) = match model.mode {
    "zoom" => "esc back  ? keys ",
    "reader" => "esc back  o open  ? keys ",
    _ => "? keys  : command  q quit ",
}

/// The reader: the story's title and facts, then its lines from `top`,
/// in a centred column.
fn draw_reader(model, width, height) = {
    let reader = model.reader
    let measure = reader_measure(width)
    let margin = max(1, (width - measure) / 2)
    let header = reader_header(model, reader, measure)
    let body_rows = max(1, height - CHROME_ROWS - len(header) - 1)
    let lines = reader.lines ?? []
    let shown = take(skip(lines, reader.top ?? 0), body_rows)
    let body = if reader.loading && len(lines) == 0 => [text("reader:loading", "Loading…", { style: "muted", truncate: "end" })]
        else if reader.error != () && len(lines) == 0 => [text("reader:error", "Could not load: " + reader.error, { style: "warn", truncate: "end" })]
        else => map(enumerate(shown), ((index, line)) => reader_line(reader, line, (reader.top ?? 0) + index, measure))
    let page = column(header + [text("reader:gap", "")] + body, { width: measure })
    column([
        top_bar(model, width),
        text("gap", ""),
        box({ key: "reader", focusable: true, context: "reader", dir: "row", pad: [0, margin], height: max(1, height - CHROME_ROWS), label: "Reader" }, [page]),
        bottom_line(model, width),
    ])
}

/// The reading column's width for a window `width` wide.
share fn reader_measure(width: Int) -> Int = min(READING_MEASURE + 8, max(20, width - 4))

/// The rows the reader's text has at a window `height` tall.
share fn reader_body_rows(model) -> Int = {
    let (width, height) = model.size
    let header_rows = len(reader_header(model, model.reader, reader_measure(width)))
    max(1, height - CHROME_ROWS - header_rows - 1)
}

fn reader_header(model, reader, measure) = {
    let item = model.items[reader.item_id] ?? reader.item
    if item == () => return []
    let title_lines = take(wrap_plain(item.title, measure), 3)
    let what = if reader.kind == "discussion" => `${item.comments} comments` else => item.source
    let facts = [what, if item.author == "" => () else => "by " + item.author, age_words(item.time, model.now) + " ago", if item.kind == "hn" => `${item.score} points` else => ()]
        |> filter((fact) => fact != ())
    let url_line = domain_of(item.url)
    let switch_hint = if item.kind == "hn" => (if reader.kind == "discussion" => "  c article" else => "  c comments") else => ""
    map(enumerate(title_lines), ((index, line)) => text("reader:title:" + to_string(index), line, { style: { fg: "heading", bold: true }, truncate: "end" }))
        + [rich([(str.join(facts, " · "), "muted"), ("   " + url_line + switch_hint, "muted")], { key: "reader:facts", truncate: "end" })]
}

fn reader_line(reader, line, index, measure) = {
    let key = "reader:line:" + to_string(index)
    if reader.kind != "discussion" => return text(key, line.text, { style: line.style, truncate: "end" })
    let indent = str.repeat("  ", min(line.depth, 12))
    let is_current = line.comment == reader.current
    if line.is_header => rich([(indent, ()), (if is_current => "› " else => "  ", "accent"), (line.text, if is_current => { fg: "focus", bold: true } else => "muted")], { key: key, truncate: "end" })
    else => rich([(indent + "  ", ()), (line.text, "fg")], { key: key, truncate: "end" })
}

fn wrap_plain(text_value, width) = {
    let mut lines = []
    let mut line = ""
    for word in str.words(text_value) {
        let candidate = if line == "" => word else => line + " " + word
        if text_width(candidate) <= width || line == "" => { line = candidate } else => {
            lines = lines + [line]
            line = word
        }
    }
    if line == "" => lines else => lines + [line]
}

// `left` and `right` on one line of `width` cells: the left truncated
// with an ellipsis to leave the right its room, the gap filled.
fn spans_with_right(left, right, width) = {
    let right_width = sum(map(right, (span) => text_width(span[0])))
    let room = max(0, width - right_width - (if right_width > 0 => 1 else => 0))
    let mut kept = []
    let mut used = 0
    for (piece, style) in left {
        let piece_width = text_width(piece)
        if used + piece_width <= room => {
            kept = kept + [(piece, style)]
            used = used + piece_width
        } else if used < room => {
            let cut = truncate(piece, room - used)
            kept = kept + [(cut, style)]
            used = used + text_width(cut)
        }
    }
    let gap = max(0, width - used - right_width)
    kept + [(str.repeat(" ", gap), ())] + right
}

fn pad_center_with(label, width, fill) = {
    let room = max(0, width - text_width(label))
    let left_side = room / 2
    str.repeat(fill, left_side) + label + str.repeat(fill, room - left_side)
}
