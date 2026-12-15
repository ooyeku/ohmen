//! view: what the window shows. The dashboard is planned in cells from
//! the terminal's size (three columns from 160 wide, two from 100, one
//! panel with a strip of tabs below that); each panel is framed, its
//! title in the top edge, and lays out its own rows. The top bar carries
//! the mark, the time and where you are; the bottom line the status or
//! an input. The reader is one centred column at a reading measure.

use heddle { column, row, text, rich, list_view, input, box, text_width, input_value }
use core.item { age_words, short_count, domain_of }
use core.hn { HN_TABS }
use core.weather { weather_words }
use core.times { clock_words, day_words }
use core.todo { is_overdue }
use core.html { READING_MEASURE }
use tui.model { PANELS, PANEL_TITLES, panel_key, unread_count, today_of, feed_folders, selected_row }
use tui.frame { framed, framed_body_width, framed_row_width, spans_with_right, truncate_spans, spans_width, wrap_plain, FRAME_ROWS }
use tui.rows { row_content, empty_words }
use tui.chart_panel { draw_chart_panel }
use core.brand { MARK_SIGN, MARK_NAME, SIGN_LINES, logo_spans, logo_width }

/// The widest the dashboard is drawn at three columns, and at two.
share let THREE_COLUMNS_FROM = 160
share let TWO_COLUMNS_FROM = 100

/// The smallest terminal ohmen draws in.
share let LEAST_SIZE = (40, 12)

// Rows the top bar, the gap under it and the status bar take.
let CHROME_ROWS = 3
let COLUMN_GAP = 1
// A stacked panel's frame and two rows of its list.
let LEAST_PANEL_ROWS = FRAME_ROWS + 2
let CRUMB_SEPARATOR = "  ›  "
let MOST_CRUMB_WIDTH = 48

// Each layout's panels: by column when there is room for columns.
let LAYOUT_PANELS = #{
    "overview": [["hn"], ["headlines", "feeds"], ["markets", "todos"]],
    "reading": [["hn"], ["feeds"]],
    "markets": [["markets"], ["chart"]],
    "focus": [["todos"], ["headlines"]],
}

/// The layouts' names as the top bar says them.
share let LAYOUT_TITLES = #{ "overview": "Overview", "reading": "Reading", "markets": "Markets", "focus": "Focus" }

/// The whole window.
share fn draw_ohmen(model) = {
    let (width, height) = model.size
    if model.splash != () => return draw_splash(model, width, height)
    match model.mode {
        "reader" => draw_reader(model, width, height),
        _ => draw_dashboard(model, width, height),
    }
}

// Frames of the opening mark that draw it; the rest hold it.
let SPLASH_DRAWING_FRAMES = 8

// The opening mark, drawn left to right over the first frames, centred.
// A focusable box takes any printable key to skip it.
fn draw_splash(model, width, height) = {
    let logo_columns = logo_width()
    let revealed = (model.splash.frame + 1) * logo_columns / SPLASH_DRAWING_FRAMES
    let lines = logo_spans(revealed)
    let left = max(0, (width - logo_columns) / 2)
    let top = max(0, (height - len(lines) - 2) / 2)
    let drawn = map(enumerate(lines), ((index, spans)) => rich([(str.repeat(" ", left), ())] + spans, { key: "splash:" + to_string(index), truncate: "end" }))
    let tagline = rich([(str.repeat(" ", left + len(SIGN_LINES[0]) + 3), ()), ("news, markets and to-dos", "muted")], { key: "splash:tagline", truncate: "end" })
    box({ key: "splash", focusable: true, on_text: "splash.skip", label: "ohmen", width: "fill", height: height, pad: [top, 0, 0, 0] }, drawn + [text("splash:gap", ""), tagline])
}

/// The panels a layout shows, in the order Tab walks them.
share fn layout_panels(layout: String) -> [String] =
    flatten(LAYOUT_PANELS[layout] ?? LAYOUT_PANELS.overview) |> filter((panel) => contains(PANELS, panel))

/// Where the window is, as the top bar's trail says it: the layout or
/// the panel, then what is open in it.
share fn place_words(model) -> [String] = match model.mode {
    "reader" => {
        let reader = model.reader
        let item = model.items[reader.item_id] ?? reader.item
        let panel = PANEL_TITLES[if item.kind == "hn" => "hn" else if item.kind == "headline" => "headlines" else => "feeds"]
        let what = if reader.kind == "discussion" => "Comments" else => "Article"
        [panel, item.title, what]
    },
    "zoom" => [PANEL_TITLES[model.focus] ?? "", "Zoomed"],
    "detail" => ["Markets", model.detail_symbol ?? ""],
    "recent" => ["Recent"],
    _ => {
        let layout = LAYOUT_TITLES[model.layout] ?? "Overview"
        let search = if model.search != () && model.focus == "hn" => ["Search: " + model.search.query] else => []
        let panel = PANEL_TITLES[model.focus] ?? ""
        (if panel == layout => [layout] else => [layout, panel]) + search
    },
}

fn draw_dashboard(model, width, height) = {
    let suggestion_rows = if model.command_purpose == "symbol" => suggestion_height(model, height) else => 0
    let suggestions = if suggestion_rows == 0 => [] else => [symbol_suggestions(model, width, suggestion_rows)]
    let body_height = max(0, height - CHROME_ROWS - suggestion_rows)
    let body = match model.mode {
        "zoom" => draw_panel(model, model.focus, width, body_height),
        "detail" => box({ key: "detail", focusable: true, context: "detail", label: "Chart", width: "fill", height: body_height }, [
            draw_chart_panel(model, model.detail_symbol, chart_quote(model, model.detail_symbol), (width, body_height), true),
        ]),
        "recent" => draw_recent(model, width, body_height),
        _ => draw_columns(model, width, body_height),
    }
    column([
        top_bar(model, width),
        text("gap", ""),
    ] + (if body_height == 0 => [] else => [box({ key: "body", dir: "row", width: "fill", height: body_height }, [body])]) + suggestions + [
        bottom_line(model, width),
    ])
}

// The symbol box's suggestions, framed above it: symbol, name, where it
// trades and what it is, the chosen one marked.
fn symbol_suggestions(model, width, rows) = {
    let every_choice = model.symbol_choices ?? []
    let visible = max(1, rows - FRAME_ROWS)
    let start = max(0, (model.symbol_at ?? 0) - visible + 1)
    let choices = take(skip(every_choice, start), visible)
    let typed = str.trim(input_value(model.command))
    let lines = if len(choices) == 0 => [rich([(if typed == "" => "Type a company, fund or symbol" else => "Searching…", "muted")], { key: "suggestion:none", truncate: "end" })]
        else => map(enumerate(choices), ((index, choice)) => {
            let chosen = index + start == (model.symbol_at ?? 0)
            let marker = if chosen => ("› ", "accent") else => ("  ", ())
            let left = [marker, (str.pad_end(choice.symbol, 10, " "), { fg: "fg", bold: true }), (choice.name, if chosen => "fg" else => "muted")]
            rich(spans_with_right(left, [(choice.exchange + "  " + choice.kind, "muted")], framed_row_width(width) + 2), { key: "suggestion:" + to_string(index), truncate: "end", style: if chosen => "selection" else => () })
        })
    framed("suggestions", [("Add a symbol", { fg: "focus", bold: true })], [("↑↓ choose   enter adds   esc closes", "muted")], (width, rows), true, false, column(lines, { width: "fill" }))
}

// The suggestions' rows: all of them when the panels keep room for a
// frame and two rows; else the whole body, the panels set aside.
fn suggestion_height(model, height) = {
    let available = max(FRAME_ROWS + 1, height - CHROME_ROWS)
    let wanted = max(1, len(model.symbol_choices ?? [])) + FRAME_ROWS
    // The narrow view's strip of panels takes a row of the body too.
    if available - wanted >= LEAST_PANEL_ROWS + 1 => wanted else => available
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
// the rest sharing what is left.
fn stack_panels(model, every_panel, width, height) = {
    let panels = panels_that_fit(every_panel, model.focus, height)
    let others_least = (len(panels) - 1) * LEAST_PANEL_ROWS
    let markets_rows = clamp(len(model.watchlist) + FRAME_ROWS, LEAST_PANEL_ROWS, max(LEAST_PANEL_ROWS, min(height / 2, height - others_least)))
    let fixed = map(panels, (panel) => if panel == "markets" && len(panels) > 1 => markets_rows else => 0)
    let fixed_total = sum(fixed)
    let flexible = len(filter(fixed, (rows) => rows == 0))
    let share_each = if flexible == 0 => 0 else => (height - fixed_total) / flexible
    let mut heights = map(fixed, (rows) => if rows > 0 => rows else => share_each)
    // The last flexible panel takes the rows the division left over.
    let leftover = height - sum(heights)
    let last_flexible = last(filter(0..len(panels), (index) => fixed[index] == 0))
    if last_flexible != () => { heights = col.set(heights, last_flexible, heights[last_flexible] + leftover) }
    let drawn = map(enumerate(panels), ((index, panel)) => draw_panel(model, panel, width, max(LEAST_PANEL_ROWS, heights[index])))
    column(drawn, { width: width, height: height })
}

// A column too short for all its panels keeps the focused one and as
// many of the rest, in order, as have room for a frame and two rows;
// the others are still a digit away.
fn panels_that_fit(panels, focus, height) = {
    let room = max(1, height / LEAST_PANEL_ROWS)
    if len(panels) <= room => return panels
    let others = take(filter(panels, (panel) => panel != focus), if contains(panels, focus) => room - 1 else => room)
    filter(panels, (panel) => panel == focus || contains(others, panel))
}

// Under 100 columns: one panel at a time, a strip of the panels above it.
fn narrow_view(model, width, height) = {
    let panels = layout_panels(model.layout)
    let strip = flatten(map(enumerate(PANELS), ((index, panel)) => {
        let chosen = panel == model.focus
        [(` ${index + 1} `, if chosen => { fg: "focus", bold: true } else => "muted"), (PANEL_TITLES[panel], if chosen => { fg: "focus", bold: true } else => "muted"), ("  ", ())]
    }))
    let shown = if contains(PANELS, model.focus) => model.focus else => first(panels) ?? "hn"
    column([
        rich(strip, { key: "strip", truncate: "end" }),
        draw_panel(model, shown, width, max(LEAST_PANEL_ROWS, height - 1)),
    ], { width: width, height: height })
}

fn draw_panel(model, panel, width, height) = {
    if panel == "chart" => {
        let row_entry = selected_row(model, "markets")
        let symbol = if row_entry == () => model.chart_symbol else => row_entry.id
        return draw_chart_panel(model, symbol, chart_quote(model, symbol), (width, height), false)
    }
    let focused = model.focus == panel
    let rows = model.rows[panel] ?? []
    let list_rows = max(1, height - FRAME_ROWS)
    let scrolls = len(rows) > list_rows
    let row_width = framed_row_width(width)
    let list = list_view(panel_key(panel), (), model.at[panel] ?? 0, {
        count: len(rows),
        row: (index) => row_content(model, panel, rows[index], row_width),
        empty: empty_words(model, panel),
        label: PANEL_TITLES[panel],
        width: framed_body_width(width, scrolls),
        height: list_rows,
    })
    let title = [(PANEL_TITLES[panel], { fg: if focused => "focus" else => "heading", bold: true })] + panel_tabs(model, panel)
    framed("panel:" + panel, title, panel_facts(model, panel), (width, height), focused, scrolls, list, panel)
}

// The quote a chart shows: the detail fetched for the chosen range, or
// the day's quote.
fn chart_quote(model, symbol) =
    if symbol == () => ()
    else if model.detail != () && model.detail.symbol == symbol => model.detail.quote
    else => model.quotes[symbol]

fn panel_tabs(model, panel) = match panel {
    "hn" => if model.search != () => [("  search ", "muted"), (model.search.query, "fg")]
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
    let filtered = if filter_text == "" => [] else => [("/" + filter_text + "  ", "accent")]
    let facts = match panel {
        "hn" => unread_words(unread_count(model, panel)),
        "feeds" => unread_words(unread_count(model, panel)),
        "markets" => market_words(model),
        "todos" => late_words(model),
        _ => [],
    }
    filtered + facts
}

fn unread_words(count) = if count == 0 => [] else => [(short_count(count), "accent"), (" unread", "muted")]

fn late_words(model) = {
    let today = today_of(model)
    let late = len(filter(model.todos, (todo) => is_overdue(todo, today)))
    if late > 0 => [(to_string(late) + " late", "warn")] else => []
}

fn market_words(model) = {
    let first_quote = first(filter(map(model.watchlist, (symbol) => model.quotes[symbol]), (quote) => quote != ()))
    if first_quote == () => [] else => [(match first_quote.market_state {
        "open" => "open",
        "pre" => "pre-market",
        "post" => "after hours",
        _ => "closed",
    }, "muted")]
}

// The places visited, newest first, to go back to with Enter.
fn draw_recent(model, width, height) = {
    let places = model.recent ?? []
    let list_rows = max(1, height - FRAME_ROWS)
    let scrolls = len(places) > list_rows
    let row_width = framed_row_width(width)
    let list = list_view("recent", (), model.recent_at ?? 0, {
        count: len(places),
        row: (index) => crumb_spans(places[index].words, row_width, "fg"),
        empty: "Nowhere yet. Places you open are listed here.",
        label: "Recent",
        width: framed_body_width(width, scrolls),
        height: list_rows,
    })
    framed("panel:recent", [("Recent", { fg: "focus", bold: true })], [("enter goes there", "muted")], (width, height), true, scrolls, list, "recent")
}

// A trail of place words, the last one in `last_style`, in `width`
// cells: the first and last words kept whole, the ones between cut to
// share what is left.
fn crumb_spans(words, width, last_style) = {
    let parts = filter(words, (word) => word != "")
    let separators = text_width(CRUMB_SEPARATOR) * max(0, len(parts) - 1)
    let ends = if len(parts) < 3 => 0 else => text_width(first(parts)) + text_width(last(parts))
    let middle_room = if len(parts) < 3 => MOST_CRUMB_WIDTH else => max(4, min(MOST_CRUMB_WIDTH, (width - separators - ends) / (len(parts) - 2)))
    let spans = flatten(map(enumerate(parts), ((index, word)) => {
        let is_last = index == len(parts) - 1
        let is_middle = index > 0 && !is_last
        let shown = if is_middle => truncate_words(word, middle_room) else => word
        (if index == 0 => [] else => [(CRUMB_SEPARATOR, "border")]) + [(shown, if is_last => last_style else => "muted")]
    }))
    truncate_spans(spans, width)
}

fn truncate_words(word, width) = first(truncate_spans([(word, ())], width))[0]

fn top_bar(model, width) = {
    let local = model.offsets.local ?? 0
    let clocks = flatten(map(model.config.clocks, (clock) => {
        let offset = model.offsets[clock.zone] ?? local
        let label = if clock.zone == "local" => "" else => clock.label + " "
        [("   " + label, "muted"), (clock_words(model.now, offset), "fg")]
    }))
    let weather = if model.weather == () => [] else => {
        let place = if model.config.weather.place == "" => "" else => model.config.weather.place + " "
        [("   " + place, "muted"), (weather_words(model.weather), "fg")]
    }
    let mark = [(" " + MARK_SIGN + " ", { fg: "accent", bold: true }), (MARK_NAME, { fg: "heading", bold: true })]
    let left = mark + [("    " + day_words(model.now, local), "muted")] + clocks + weather
    let room = max(0, width - spans_width(left) - 4)
    let crumbs = crumb_spans(place_words(model), min(room, width / 2), { fg: "fg", bold: true })
    rich(spans_with_right(left, crumbs + [(" ", ())], width), { key: "top", truncate: "end" })
}

// The last line: an input while one is open, else the status.
fn bottom_line(model, width) = {
    if model.command != () => return row([text("command:prompt", command_prompt(model), { style: "accent", width: text_width(command_prompt(model)) }), input("command", model.command, { on_edit: "command.edit", label: "Command" })], { height: 1, pad: [0, 1] })
    if model.filter != () => return row([text("filter:prompt", "/", { style: "accent", width: 2 }), input("filter", model.filter, { on_edit: "filter.edit", label: "Filter " + (PANEL_TITLES[model.focus] ?? "") })], { height: 1, pad: [0, 1] })
    rich(spans_with_right(status_spans(model), [(hint_words(model), "muted")], width), { key: "status", truncate: "end" })
}

fn command_prompt(model) = match model.command_purpose {
    "symbol" => "Add symbol ",
    _ => ": ",
}

fn status_spans(model) = {
    if model.notice != "" => return [(" " + model.notice, "fg")]
    let refreshing = if len(model.running) > 0 => [(" Refreshing…", "muted")] else => {
        let latest = fold(map_values(model.refreshed), 0, (newest, moment) => max(newest, moment))
        if latest == 0 => [(" Not refreshed yet", "muted")]
        else if model.now - latest < 60 => [(" Updated just now", "muted")]
        else => [(` Updated ${age_words(latest, model.now)} ago`, "muted")]
    }
    let failing = map_keys(model.failures)
    let failing_words = if len(failing) == 0 => [] else if len(failing) == 1 => [("  ·  ", "border"), (failing[0] + " failing", "warn")] else => [("  ·  ", "border"), (`${len(failing)} sources failing`, "warn")]
    let unread = unread_count(model, "hn") + unread_count(model, "feeds")
    let unread_spans = if unread == 0 => [] else => [("  ·  ", "border"), (to_string(unread), "accent"), (" unread", "muted")]
    let watched = model.unread.watched ?? 0
    let watched_spans = if watched == 0 => [] else => [("  ·  ", "border"), (`${watched} watched`, "muted")]
    refreshing + failing_words + unread_spans + watched_spans
}

fn hint_words(model) = match model.mode {
    "zoom" => "esc back   ? keys ",
    "detail" => "[ ] range   esc back ",
    "recent" => "enter open   esc back ",
    "reader" => "esc back   o open   ? keys ",
    _ => add_hint(model.focus) + "? keys   : command   g r recent   q quit ",
}

// What a adds in the focused panel, for the status bar.
fn add_hint(panel) = match panel {
    "markets" => "a add symbol   ",
    "todos" => "a add to-do   ",
    "feeds" => "a add feed   ",
    _ => "",
}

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
        box({ key: "reader", focusable: true, context: "reader", dir: "row", pad: [0, margin], width: "fill", height: max(1, height - CHROME_ROWS), label: "Reader" }, [page]),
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

