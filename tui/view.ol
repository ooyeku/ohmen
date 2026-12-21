//! view: what the window shows. The dashboard is planned in cells from
//! the terminal's size (three columns from 160 wide, two from 100, one
//! panel with a strip of tabs below that); each panel is framed, its
//! title in the top edge, and lays out its own rows. The top bar carries
//! the mark, the time and where you are; the bottom line the status or
//! an input. The reader is one centred column at a reading measure.

use tui.agents_shown { agent_spans }
use tui.setup_page { draw_setup }
use tui.view_editor { draw_view_editor }
use tui.command_box { commands_found, command_facts }
use tui.view_names { digit_of_view }
use tui.freshness { source_state, state_spans, trouble_words }
use tui.prefix { with_prefix_panel, listening_for_key }
use tui.view_strip { draw_view_strip }
use tui.highlights { marked_lines, picked_note }
use tui.page_topics { TOPICS_TABS, topics_row, is_topic_purpose }
use tui.page_today { TODAY_TABS, today_row, today_facts }
use heddle { column, row, text, rich, input, box, memo, list_view, text_width, input_value, button, dialog, truncate }
use core.item { age_words, short_count, domain_of }
use core.search { SEARCH_GROUPS, group_of }
use tui.gallery { theme_entries }
use core.hn { HN_TABS }
use core.weather { weather_words }
use core.times { clock_words, day_words }
use core.todo { is_overdue }
use core.html { READING_MEASURE }
use tui.note_view { note_row, note_peek, draw_note_pane, draw_quick_note }
use tui.model { Model, Reader, ReaderLine, PANELS, PANEL_TITLES, panel_key, unread_count, today_of, feed_folders, selected_row, selected_symbol, is_page }
use tui.frame { joined_spans, lines_around, lit_if, framed, focused_title, framed_row_width, spans_with_right, truncate_spans, spans_width, wrap_plain }
use tui.notebook { note_of_editor }
use tui.notebook_state { notes_on_item, noted_items }
use core.notes { title_of }
use tui.plan { list_rows_in, note_list_width, plan_columns, layout_panels, suggestion_rows, body_rows, FRAME_ROWS, CHROME_ROWS, COLUMN_GAP, TWO_COLUMNS_FROM, LEAST_PANEL_ROWS }
use tui.rows { row_content, empty_words, NOTE_MARK }
use tui.chart_panel { draw_chart_panel }
use tui.market_dialogs { draw_market_dialogs }
use tui.market_lists { market_tabs, market_tab_row }
use tui.market_page { draw_market_page }
use tui.help { draw_help }
use tui.hints { Hint, hints_for, hints_key, hint_spans, kept_hints, spans_of_hint, HINT_GAP_WORDS }
use tui.tour { draw_tour }
use tui.work_timer { draw_work, work_todo, is_todo_note, seconds_left }
use tui.system_page { draw_system_page, system_panel_lines }
use core.brand { MARK_SIGN, MARK_NAME, SIGN_LINES, logo_spans, logo_width }

/// The smallest terminal ohmen draws in.
share let LEAST_SIZE = (40, 12)

let CRUMB_SEPARATOR = "  ›  "
let MOST_CRUMB_WIDTH = 48

/// The layouts' names as the top bar says them.
share let LAYOUT_TITLES = #{ "overview": "Overview", "reading": "Reading", "markets": "Markets", "focus": "Focus" }

/// The whole window.
share fn draw_ohmen(model: Model) -> Map = {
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
fn draw_splash(model: Model, width: Int, height: Int) -> Map = {
    let logo_columns = logo_width()
    let revealed = (model.splash.frame + 1) * logo_columns / SPLASH_DRAWING_FRAMES
    let lines = logo_spans(revealed)
    let left = max(0, (width - logo_columns) / 2)
    let top = max(0, (height - len(lines) - 2) / 2)
    let drawn = map(enumerate(lines), ((index, spans)) => rich([(str.repeat(" ", left), ())] + spans, { key: "splash:" + to_string(index), truncate: "end" }))
    let tagline = rich([(str.repeat(" ", left + len(SIGN_LINES[0]) + 3), ()), ("notes, news, markets and to-dos", "muted")], { key: "splash:tagline", truncate: "end" })
    box({ key: "splash", focusable: true, on_text: "splash.skip", label: "ohmen", width: "fill", height: height, pad: [top, 0, 0, 0] }, drawn + [text("splash:gap", ""), tagline])
}

/// Where the window is, as the top bar's trail says it: the layout or
/// the panel, then what is open in it.
share fn place_words(model: Model) -> [String] = match model.mode {
    "reader" => {
        let reader = model.reader
        let item = model.items[reader.item_id] ?? reader.item
        let panel = PANEL_TITLES[if item.kind == "hn" => "hn" else if item.kind == "headline" => "headlines" else if item.kind == "filing" => "markets" else => "feeds"]
        let what = if reader.kind == "discussion" => "Comments" else => "Article"
        [panel, item.title, what]
    },
    "zoom" => [PANEL_TITLES[model.focus] ?? "", "Zoomed"],
    "detail" => ["Markets", model.detail_symbol ?? ""],
    "system" => ["System"],
    "notebook" => ["Notebook"] + (if model.notebook.editor == () => [] else => [title_of(note_of_editor(model, model.notebook.editor))]),
    "today" => ["Today", (first(filter(TODAY_TABS, (tab) => tab[0] == model.today_tab)) ?? ("", ""))[1]],
    "topics" => if model.topics_tab == "saved" => ["Topics", "Saved"] else if model.topic_name == () => ["Topics"] else => ["Topics", model.topic_name],
    "work" => ["To-dos", (work_todo(model) ?? { title: "" }).title],
    "recent" => ["Recent"],
    _ => {
        let layout = LAYOUT_TITLES[model.layout] ?? "Overview"
        let search = if model.search != () && model.focus == "hn" => ["Search: " + model.search.query] else => []
        let panel = PANEL_TITLES[model.focus] ?? ""
        (if panel == layout => [layout] else => [layout, panel]) + search
    },
}

fn draw_dashboard(model: Model, width: Int, height: Int) -> Map = {
    let suggestion_height = suggestion_rows(model)
    let suggestions = if suggestion_height == 0 => [] else => [symbol_suggestions(model, width, suggestion_height)]
    let body_height = body_rows(model)
    let body = match model.mode {
        "detail" => draw_market_page(model, model.detail_symbol ?? "", (width, body_height)),
        "system" => column(draw_system_page(model, (width, body_height)), { key: "system:place" }),
        "recent" => draw_recent(model, width, body_height),
        "work" => draw_work(model, (width, body_height)),
        "notebook" => draw_notebook(model, width, body_height),
        _ => draw_columns(model, width, body_height),
    }
    column([
        top_bar(model, width),
        draw_view_strip(model, width),
    ] + (if body_height == 0 => [] else => [with_prefix_panel(model, box({ key: "body", dir: "row", width: "fill", height: body_height }, [body]), width, body_height)]) + suggestions + [
        listening_for_key(model, bottom_line(model, width)),
    ] + draw_tour(model) + draw_menu(model, width) + draw_find(model, width, height) + draw_commands(model, width, height) + draw_gallery(model, width, height) + draw_view_editor(model, width, height) + draw_setup(model, width, height) + draw_market_dialogs(model, width, height) + draw_help(model, width, height) + draw_quick_note(model))
}

// The symbol box's suggestions, framed under the panels: symbol, name,
// where it trades and what it is, the chosen one marked.
fn symbol_suggestions(model: Model, width: Int, rows: Int) -> Map = {
    let choices = model.symbol_choices ?? []
    let typed = str.trim(input_value(model.command))
    let row_width = framed_row_width(width) - MARKER_WIDTH
    let lines = if len(choices) == 0 => [rich([(if typed == "" => "Type a company, fund or symbol" else => "Searching…", "muted")], { key: "suggestion:none", truncate: "end" })]
        else => map(choices, (choice) => {
            let left = [(str.pad_end(choice.symbol, 10, " "), { fg: "fg", bold: true }), (choice.name, "fg")]
            spans_with_right(left, [(choice.exchange + "  " + choice.kind, "muted")], row_width)
        })
    let body = if len(choices) == 0 => column(lines, { width: "fill" }) else => focused_list("suggestions:rows", len(lines), (index) => lines[index], model.symbol_at ?? 0, [lines, model.look.name])
    framed("suggestions", focused_title("Add a symbol"), [], (width, rows), true, body)
}

fn draw_columns(model: Model, width: Int, height: Int) -> Map = {
    let planned = plan_columns(model)
    let drawn = map(planned, (placed) => column(map(placed.panels, (spot) => draw_panel(model, spot.panel, placed.width, spot.height)), { width: placed.width, height: height }))
    row(if len(planned) > 1 => with_gutters(drawn, height) else => drawn, { width: "fill", height: height })
}

// The Notebook: the list beside the note, or in a narrow window one of
// them.
fn draw_notebook(model: Model, width: Int, height: Int) -> Map = {
    if width >= TWO_COLUMNS_FROM => row([draw_panel(model, "notebook", note_list_width(width), height), box({ key: "notebook:gap", width: COLUMN_GAP }, []), draw_note_pane(model)], { key: "notebook:place", width: "fill", height: height })
    else if model.notebook.editor != () => draw_note_pane(model)
    else => draw_panel(model, "notebook", width, height)
}

// Between columns, a gutter a cell wide: dragged, it moves the columns'
// edge (a drag that strays over a panel keeps moving it); clicked twice,
// it puts the edge back.
fn with_gutters(columns: [Map], height: Int) -> [Map] = flatten(map(enumerate(columns), ((index, drawn)) =>
    (if index == 0 => [] else => [box({ key: "gutter:" + to_string(index - 1), width: COLUMN_GAP, height: height, on_click: "split:press", on_drag: "split.drag" }, [])]) + [drawn]))

// The search box: the line, then the answers grouped by kind, each with
// what matched lit and its source and age at the right; while nothing is
// typed, the recent searches. A click on a line opens it.
fn draw_find(model: Model, width: Int, height: Int) -> [Map] = {
    let box = model.find_box
    if box == () => return []
    let box_width = min(FIND_WIDTH, width - 4)
    let line_width = box_width - 4
    let room = max(3, min(FIND_LINES, height - 8))
    let field = row([text("find:prompt", "/ ", { style: "accent", width: 2 }),
        input("find", box.input, { on_edit: "find.edit", label: "Search", context: "find" })], { key: "find:field", height: 1 })
    let typed = str.trim(box.query)
    let lines = if typed == "" => recent_lines(box, line_width)
        else if len(box.found) == 0 => [rich([(if box.waiting => "Searching…" else => "Nothing matches.", "muted")], { key: "find:none" })]
        else => found_lines(model, box, line_width, room)
    let tip = rich([("hn: feed: todo: note: $ ", KEY_WORDS_STYLE), ("narrow", "muted")], { key: "find:tip" })
    [dialog("Search", column([field, text("find:gap", "")] + take(lines, room + 2) + [text("find:gap2", ""), tip], { key: "find:body" }), [], { key: "find:box", width: box_width, modal: true })]
}

// Every command, as the search shows what it finds.
fn draw_commands(model: Model, width: Int, height: Int) -> [Map] = {
    let box = model.command_box
    if box == () => return []
    let box_width = min(FIND_WIDTH, width - 4)
    let room = max(3, min(FIND_LINES, height - 8))
    let found = commands_found(box)
    let start = max(0, min(box.at - room / 2, len(found) - room))
    let lines = map(enumerate(take(skip(found, start), room)), ((offset, command)) =>
        found_line(start + offset, start + offset == box.at, [(command.label, "fg")], [(command_facts(model, command), "muted")], box_width - 4, "commands", "commands.run"))
    let field = row([text("commands:prompt", "> ", { style: "accent", width: 2 }),
        input("commands", box.input, { on_edit: "commands.edit", label: "Command", context: "commands" })], { key: "commands:field", height: 1 })
    let shown = if len(found) == 0 => [rich([("No command has those words.", "muted")], { key: "commands:none" })] else => lines
    [dialog("Commands", column([field, text("commands:gap", "")] + shown, { key: "commands:body" }), [], { key: "commands:box", width: box_width, modal: true })]
}

let FIND_WIDTH = 96
let FIND_LINES = 16
let KEY_WORDS_STYLE = { fg: "accent" }

fn recent_lines(box: Map, width: Int) -> [Map] = {
    if len(box.recent) == 0 => return [rich([("Notes, stories, feeds, headlines, to-dos, symbols, topics and views, as you type.", "muted")], { key: "find:empty", wrap: true })]
    [rich([("Recent", { fg: "muted", bold: true })], { key: "find:recent" })] + map(enumerate(box.recent), ((index, words)) =>
        found_line(index, index == box.at, [(words, "fg")], [], width))
}

// The answers from the one selected back a few, so it stays in view,
// with a heading where the group changes.
fn found_lines(model: Model, box: Map, width: Int, room: Int) -> [Map] = {
    let start = max(0, min(box.at - room / 2, len(box.found) - room))
    let mut lines = []
    let mut group = ""
    for index in start..min(len(box.found), start + room) {
        let found = box.found[index]
        let heading = group_heading(found)
        if heading != group => {
            lines = lines + [rich([(heading, { fg: "muted", bold: true })], { key: "find:group:" + to_string(index) })]
            group = heading
        }
        lines = lines + [found_line(index, index == box.at, lit_title(found), found_facts(model, found), width)]
    }
    lines
}

fn group_heading(found: Map) -> String = (first(filter(SEARCH_GROUPS, (group) => group[0] == group_of(found))) ?? ("", ""))[1]

// The title with the runs that matched in the accent.
fn lit_title(found: Map) -> [(String, Any)] = {
    let characters = str.chars(found.candidate.title)
    let mut spans = []
    let mut at = 0
    for (start, end) in found.lit {
        if start > at => { spans = spans + [(str.join(take(drop(characters, at), start - at), ""), "fg")] }
        spans = spans + [(str.join(take(drop(characters, start), end - start), ""), { fg: "accent", bold: true })]
        at = end
    }
    if at < len(characters) => { spans = spans + [(str.join(drop(characters, at), ""), "fg")] }
    spans
}

// Where a found thing is from and how old: a story's source and age, a
// to-do's due day, a symbol's exchange.
fn found_facts(model: Model, found: Map) -> [(String, Any)] = {
    let candidate = found.candidate
    let item = model.items[candidate.ref]
    let words = match candidate.kind {
        "note" => "edited " + age_words(candidate.time, model.now) + " ago",
        "todo" => if candidate.state == "done" => "done" else => "to-do",
        "symbol" => candidate.words,
        "view" => view_facts(model, candidate.ref),
        "topic" => "topic",
        _ => (if item == () || item.source == "" => (if candidate.kind == "hn" => "Hacker News" else => "") else => item.source)
            + (if candidate.time > 0 => "  " + age_words(candidate.time, model.now) else => ""),
    }
    [(words, "muted")]
}

// A view found: its digit, or that it is hidden.
fn view_facts(model: Model, ref: String) -> String = {
    let name = if str.starts_with(ref, "panel:") => str.replace(ref, "panel:", "") else => str.substring(ref, 0, str.index_of(ref, ":") ?? 0)
    if name == "open" => "" else if contains(model.config.views, name) => digit_of_view(model.config.views, name) else => "hidden"
}

fn found_line(index: Int, selected: Bool, left: [(String, Any)], right: [(String, Any)], width: Int, box: String = "find", pick: String = "find.pick") -> Map = {
    let marker = [(if selected => "› " else => "  ", { fg: "focus", bold: true })]
    let spans = spans_with_right(truncate_spans(marker + left, width - spans_width(right) - 2), right, width)
    rich(if selected => map(spans, selected_span) else => spans, { key: `${box}:line:${index}`, on_click: `${pick}:${index}`, truncate: "end", width: width })
}

fn selected_span(span: (String, Any)) -> (String, Any) = {
    let (words, style) = span
    if style == () => (words, { bg: "selection" })
    else if typeof(style) == "String" => (words, { fg: style, bg: "selection" })
    else => (words, { ...style, bg: "selection" })
}

// The themes gallery: the list at the left, the selected theme's
// miniature at the right, its words under it. The screen behind already
// shows the selected theme.
fn draw_gallery(model: Model, width: Int, height: Int) -> [Map] = {
    let gallery = model.gallery
    if gallery == () => return []
    let entries = theme_entries(model.custom_themes)
    let list_width = 20
    let lines = map(enumerate(entries), ((index, entry)) => {
        let selected = index == gallery.at
        let marker = (if selected => "› " else => "  ", { fg: "focus", bold: true })
        let kept = if entry.name == model.theme_name => [(" ✓", "accent")] else => []
        let spans = spans_with_right([marker, (entry.title, if selected => { fg: "heading", bold: true } else => "fg")], kept, list_width)
        rich(if selected => map(spans, selected_span) else => spans, { key: "gallery:line:" + to_string(index), on_click: "themes.pick:" + to_string(index), width: list_width })
    })
    let entry = entries[gallery.at]
    let list = box({ key: "gallery:list", focusable: true, label: "Themes", context: "themes", dir: "column", width: list_width }, lines_around(lines, gallery.at, height - ROWS_AROUND_GALLERY))
    if width < PREVIEW_FROM => return [dialog("Themes", list, [], { key: "gallery", width: list_width + 4, modal: true })]
    let preview = column(miniature(entry.name, MINIATURE_WIDTH) + [text("gallery:gap", ""), text("gallery:words", entry.words, { style: "muted", wrap: true, width: MINIATURE_WIDTH })], { key: "gallery:preview", width: MINIATURE_WIDTH })
    [dialog("Themes", row([list, preview], { key: "gallery:body", gap: 3 }), [], { key: "gallery", width: min(width - 4, list_width + MINIATURE_WIDTH + 7), modal: true })]
}

let MINIATURE_WIDTH = 40
// The dialog's frame and the rows it leaves around itself.
let ROWS_AROUND_GALLERY = 6
// A narrower window has the list alone.
let PREVIEW_FROM = 72

// A small dashboard in theme `name`'s colours: a list with its selection
// and the row under the pointer, two prices up and down, a late to-do.
// Auto and Terminal have no colours of their own to show.
fn miniature(name: String, width: Int) -> [Map] = {
    if name == "auto" || name == "terminal" => return [rich([("The screen behind shows it.", "muted")], { key: "gallery:mini:none" })]
    let token = (part) => name + ":" + part
    let on_page = (spans) => map(spans, (span) => (span[0], if span[1] == () => { fg: token("fg") } else if typeof(span[1]) == "String" => { fg: token(span[1]) } else => span[1]))
    let line = (index, left, right, background) => {
        let filled = spans_with_right(left, right, width)
        rich(map(on_page(filled), (span) => (span[0], { ...span[1], bg: token(background) })), { key: "gallery:mini:" + to_string(index), width: width })
    }
    [
        line(0, [(" Hacker News", { fg: token("heading"), bold: true })], [("30 ", "muted")], "bg"),
        line(1, [("› ", { fg: token("accent"), bold: true }), ("A compiler in a weekend", { fg: token("heading"), bold: true })], [("214 ", "muted")], "selection"),
        line(2, [("  Notes on a small garden", "fg")], [("3h ", "muted")], "hover"),
        line(3, [("  Ask: what are you reading?", "fg")], [("5h ", "muted")], "bg"),
        line(4, [(" " + str.repeat("─", width - 2), "border")], [], "bg"),
        line(5, [("  AAPL  ", "fg"), ("182.40", "fg")], [("+1.24% ", "ok")], "bg"),
        line(6, [("  MSFT  ", "fg"), ("402.10", "fg")], [("−0.82% ", "danger")], "bg"),
        line(7, [("  Pay the rent", "fg")], [("overdue ", "warn")], "bg"),
    ]
}

// The actions menu: an entry a line, each with its key at the right,
// and Close. A click or Enter on an entry does what its key does.
fn draw_menu(model: Model, width: Int) -> [Map] = {
    if model.menu == () => return []
    let menu_width = min(MENU_WIDTH, width - 4)
    // the dialog's border and padding (4) and a button's brackets (4)
    let entry_width = menu_width - 8
    let entries = map(enumerate(model.menu.entries), ((index, entry)) => {
        let chord = CHORD_WORDS[entry.chord] ?? entry.chord
        let label = truncate(entry.label, entry_width - text_width(chord) - 2)
        button("menu:entry:" + to_string(index), label + str.repeat(" ", max(1, entry_width - text_width(label) - text_width(chord))) + chord, "menu.pick:" + to_string(index))
    })
    [dialog(truncate(model.menu.title, menu_width - 6), column(entries, { key: "menu:entries" }), [("Close", "menu.close")], { key: "menu", width: menu_width, modal: true })]
}

let MENU_WIDTH = 56
let CHORD_WORDS = #{ "enter": "↵", "space": "space" }

// A panel is built again only when something it shows changed: moving
// in one list leaves the others' trees as they were.
fn draw_panel(model: Model, panel: String, width: Int, height: Int) -> Map = memo(panel_key(panel) + ":memo", panel_inputs(model, panel, width, height), () => build_panel(model, panel, width, height))

// What a panel's drawing reads: what its rows show, the focus and where
// the list is.
share fn panel_inputs(model: Model, panel: String, width: Int, height: Int) -> [Any] =
    [panel_rows_key(model, panel, width, height), has_the_keys(model, panel), model.at[panel], (model.tops ?? #{})[panel]]

/// What a panel's rows show, and nothing of where the selection is: the
/// rows, the size, the row under the pointer (lit unless it is the
/// selected one), the theme, the clock to the minute and the parts of
/// the model the rows read. The focused list keeps the rows it drew
/// while this stays the same, so it must change whenever a row would.
share fn panel_rows_key(model: Model, panel: String, width: Int, height: Int) -> [Any] = [
    panel, width, height, model.rows[panel], lit_hover(model, panel), model.look.name,
    model.now / 60, model.items, model.quotes, model.todos, model.alerts, model.favourites, model.quote_problems,
    model.keywords, model.search, model.running, model.failures, model.refreshed, model.filters, model.unread, model.hn_tab, model.feed_folder,
    model.watchlist, model.config, model.market_sort, if panel == "markets" => [model.market_rows_key, model.chart_errors] else if is_page(panel) => model.page_rows_key else => (), if panel == "system" => model.system else => (), if panel == "notebook" => (model.notebook.notes, model.mode) else => noted_items(model.notebook.notes), if panel == "chart" => [model.charts, model.chart_symbol, model.selected.markets, model.quote_range] else => (),
]

// The row the pointer lights in `panel`: none on the selected row, which
// the selection already marks.
fn lit_hover(model: Model, panel: String) -> Int | () =
    if model.hover != () && model.hover.place == panel && model.hover.index != model.at[panel] => model.hover.index else => ()

// Is `panel` the one the keys go to? The Notebook's list is not while a
// note beside it is written.
fn has_the_keys(model: Model, panel: String) -> Bool = model.focus == panel && !(panel == "notebook" && model.mode == "notebook" && model.notebook.editor != ())

fn build_panel(model: Model, panel: String, width: Int, height: Int) -> Map = {
    let focused = has_the_keys(model, panel)
    if panel == "chart" => {
        let symbol = selected_symbol(model) ?? model.chart_symbol
        return draw_chart_panel(model, symbol, (width, height), false)
    }
    if panel == "system" => {
        let title = panel_title(model, panel, focused)
        let body = column(system_panel_lines(model, framed_row_width(width)), { key: "system:panel" })
        return framed(panel_key(panel), title, [], (width, height), focused, body, { context: panel, label: PANEL_TITLES[panel], on_click: "panel.click", on_drag: "split.drag", on_right_click: "menu.open", on_hover: "pointer.hover" })
    }
    let rows = model.rows[panel] ?? []
    let list_rows = list_rows_in(model, panel, height)
    let top = (model.tops ?? #{})[panel] ?? 0
    let at = model.at[panel] ?? 0
    let row_width = framed_row_width(width) - MARKER_WIDTH
    let hovered = if model.hover != () && model.hover.place == panel => model.hover.index else => ()
    let shown = if len(rows) == 0 => rich([(empty_words(model, panel), "muted")], { key: panel + ":empty", truncate: "end" })
        else if focused => focused_list(panel + ":rows", len(rows), (index) => lit_if(hovered == index && index != at, panel_row(model, panel, rows[index], row_width), row_width), at, panel_rows_key(model, panel, width, height))
        else => list_body(panel + ":rows", map(top..min(len(rows), top + list_rows), (index) => lit_if(hovered == index, [("  ", ())] + quieted(panel_row(model, panel, rows[index], row_width)), row_width + MARKER_WIDTH)), row_width + MARKER_WIDTH)
    let peek = if panel == "notebook" && model.mode != "notebook" => note_peek(model, framed_row_width(width), height - FRAME_ROWS - list_rows) else => []
    let body = if len(peek) == 0 => shown else => column([box({ key: "notebook:list", height: list_rows, width: "fill" }, [shown])] + map(enumerate(peek), ((index, spans)) => rich(spans, { key: "notebook:peek:" + to_string(index), width: framed_row_width(width), truncate: "end" })), { key: "notebook:stack", width: "fill" })
    let title = panel_title(model, panel, focused) + map(panel_tab_entries(model, panel, width), (entry) => entry[0])
    let options = { context: panel, label: PANEL_TITLES[panel], on_click: "panel.click", on_drag: "split.drag", on_right_click: "menu.open", on_hover: "pointer.hover" }
    framed(panel_key(panel), title, panel_facts(model, panel, max(0, width - spans_width(title) - FACTS_MARGIN)), (width, height), focused, body, options)
}

fn panel_row(model: Model, panel: String, entry: Row, width: Int) -> [(String, Any)] =
    if panel == "today" => today_row(model, entry, width)
    else if panel == "topics" => topics_row(model, entry, width)
    else if panel == "markets" && model.market_tab != "list" => market_tab_row(model, entry, width)
    else if panel == "notebook" => note_row(model, entry, width) else => row_content(model, panel, entry, width)

// The columns a list's marker takes: "› " on the selected row.
let MARKER_WIDTH = 2

// The focused panel's list: Heddle marks the selected row with "› " and
// the selection bar, keeps it in view the way `scrolled_top` does, and
// draws its scroll bar on the frame's right edge. It never takes the
// focus itself: the panel's box has it.
// Only the rows on screen are laid out: `line_at` is asked for them.
// `rows_key` changes whenever a row would: while it stays, Heddle keeps
// the rows it drew and a moved selection draws only the selected one.
fn focused_list(key: String, count: Int, line_at: (Int) -> [(String, Any)], at: Int, rows_key: Any) -> Map =
    list_view(key, (), at, { count: count, row: (index) => joined_spans(line_at(index)), rows_key: rows_key, scrollbar: "border", focusable: false, width: "fill", height: "fill" })

// A list's shown rows, a text node a row. The rows are laid out to the
// list's width already, so Heddle is not asked to cut them again; spans
// in one style are joined, so each is measured once.
// Each row is `width` wide, fitted already: Heddle doesn't measure it.
fn list_body(key: String, lines: [[(String, Any)]], width: Int) -> Map = column(map(enumerate(lines), ((index, line)) =>
    rich(joined_spans(line), { key: key + ":" + to_string(index), width: width, height: 1 })), { width: "fill" })


// A panel without the focus says its rows more quietly: text in the
// quiet colour, numbers and marks in theirs.
fn quieted(spans: [(String, Any)]) -> [(String, Any)] = map(spans, (span) => (span[0], quiet_style(span[1])))

fn quiet_style(style: Any) -> Any =
    if style == "fg" || style == "heading" => "quiet"
    else if style != () && typeof(style) != "String" && (style.fg == "fg" || style.fg == "heading") => { ...style, fg: "quiet", bold: false }
    else => style

/// A panel's own title, before its tabs: the digit that focuses it, then
/// its name; the focused one's lit, the digit in the same light. Cut
/// short, the title loses its end, never the digit.
share fn panel_title(model: Model, panel: String, focused: Bool) -> [(String, Any)] = {
    let digit = digit_of_view(model.config.views, panel)
    let words = PANEL_TITLES[panel]
    if focused => if digit == "" => focused_title(words) else => [(" " + digit + " ", { fg: "focus", reverse: true }), (words + " ", { fg: "focus", reverse: true, bold: true })]
    else => (if digit == "" => [] else => [(digit + " ", "muted")]) + [(words, { fg: "heading", bold: true })]
}

/// A panel's tabs in its top edge, `width` cells of it, each span with
/// the tab it picks (a Hacker News list, a feed folder) or `()`: a click
/// on one picks it. When they don't all fit, the first ones give way to
/// the chosen one, and `‹` says so.
share fn panel_tab_entries(model: Model, panel: String, width: Int) -> [TabEntry] = {
    let tabs = panel_tabs(model, panel)
    let room = width - spans_width(panel_title(model, panel, model.focus == panel)) - spans_width(panel_facts(model, panel, 0)) - TAB_EDGES
    let chosen = first(filter(0..len(tabs), (index) => any(tabs[index], (entry) => entry[1] == chosen_tab(model, panel)))) ?? 0
    let width_of = (from) => spans_width(map(flatten(skip(take(tabs, chosen + 1), from)), (entry) => entry[0])) + (if from > 0 => EARLIER_TABS_WIDTH else => 0)
    let from = first(filter(0..chosen + 1, (index) => width_of(index) <= room)) ?? chosen
    (if from == 0 => [] else => [((" ‹", "muted"), ())]) + flatten(skip(tabs, from))
}

/// A span of a panel's top edge and the tab a click on it picks.
share type TabEntry = ((String, Any), String | ())

// The corners and the strokes between the title and the facts.
let TAB_EDGES = 8
let EARLIER_TABS_WIDTH = 2

fn chosen_tab(model: Model, panel: String) -> String = match panel {
    "hn" => model.hn_tab,
    "markets" => model.market_tab,
    "today" => model.today_tab,
    "topics" => model.topics_tab,
    _ => model.feed_folder,
}

// Each tab as its spans.
fn panel_tabs(model: Model, panel: String) -> [[TabEntry]] = match panel {
    "hn" => if model.search != () => [[(("  search ", "muted"), ()), ((model.search.query, "fg"), ())]]
        else => map(filter(HN_TABS, (tab) => contains(model.config.hn.tabs, tab[0])), (tab) =>
            [(("  ", ()), ()), ((tab[1], if tab[0] == model.hn_tab => { fg: "fg", underline: true } else => "muted"), tab[0])]),
    "feeds" => {
        let folders = [""] + feed_folders(model)
        if len(folders) == 1 => []
        else => map(folders, (folder) => {
            let style = if folder == model.feed_folder => { fg: "fg", underline: true } else => "muted"
            let unread = if folder == "" => 0 else => (model.unread.folders ?? #{})[folder] ?? 0
            let count = if unread == 0 => [] else => [((" " + short_count(unread), "accent"), folder)]
            [(("  ", ()), ()), ((if folder == "" => "All" else => folder, style), folder)] + count
        })
    },
    "markets" => plain_tabs(market_tabs(model), model.market_tab),
    "today" => plain_tabs(TODAY_TABS, model.today_tab),
    "topics" => plain_tabs(TOPICS_TABS, model.topics_tab),
    _ => [],
}

fn plain_tabs(tabs: [(String, String)], chosen: String) -> [[TabEntry]] =
    map(tabs, ((tab, label)) => [(("  ", ()), ()), ((label, if tab == chosen => { fg: "fg", underline: true } else => "muted"), tab)])

fn panel_facts(model: Model, panel: String, width: Int) -> [(String, Any)] = {
    let filter_text = model.filters[panel] ?? ""
    let filtered = if filter_text == "" => [] else => [("/" + filter_text + "  ", "accent")]
    let facts = match panel {
        "hn" => unread_words(unread_count(model, panel)),
        "feeds" => unread_words(unread_count(model, panel)),
        "markets" => market_words(model, width),
        "todos" => late_words(model),
        "today" => today_facts(model),
        "topics" => if model.topics_tab == "saved" || model.topic_name == () => [] else => [(model.topic_name, { fg: "fg", bold: true })],
        _ => [],
    }
    let age = state_spans(model, source_state(model, panel))
    filtered + facts + (if len(facts) > 0 && len(age) > 0 => [(" · ", "border")] else => []) + age
}

fn unread_words(count: Int) -> [(String, Any)] = if count == 0 => [] else => [(short_count(count), "accent"), (" unread", "muted")]

fn late_words(model: Model) -> [(String, Any)] = {
    let today = today_of(model)
    let late = len(filter(model.todos, (todo) => is_overdue(todo, today)))
    if late > 0 => [(to_string(late) + " late", "warn")] else => []
}

// The sort when it is not the order the symbols were added in, and the
// markets' state: once when every exchange agrees ("open"), else each
// exchange's in `width` cells, as many as fit.
fn market_words(model: Model, width: Int) -> [(String, Any)] = {
    let quotes = filter(map(model.watchlist, (symbol) => model.quotes[symbol]), (quote) => quote != ())
    let sorted = if model.market_tab != "list" => [] else => match model.market_sort { "change" => [("by move  ", "accent")], "name" => [("by name  ", "accent")], _ => [] }
    let states = col.unique(map(quotes, (quote) => quote.market_state))
    if len(states) <= 1 => return sorted + map(states, (state) => (market_state_words(state), "muted"))
    let exchanges = col.unique(map(quotes, (quote) => quote.exchange))
    let named = map(exchanges, (exchange) => exchange + " " + market_state_words(first(filter(quotes, (quote) => quote.exchange == exchange)).market_state))
    let room = width - spans_width(sorted)
    let fitting = fold(named, [], (kept, words) => if text_width(str.join(kept + [words], " · ")) <= room => kept + [words] else => kept)
    sorted + (if len(fitting) == 0 => [] else => [(str.join(fitting, " · "), "muted")])
}

// Cells a panel's title keeps from its facts: the corners, the edge's
// strokes and the gaps around both.
let FACTS_MARGIN = 10

fn market_state_words(state: String) -> String = match state {
    "open" => "open",
    "pre" => "pre-market",
    "post" => "after hours",
    _ => "closed",
}

// The places visited, newest first, to go back to with Enter.
fn draw_recent(model: Model, width: Int, height: Int) -> Map = {
    let places = model.recent ?? []
    let at = model.recent_at ?? 0
    let row_width = framed_row_width(width) - MARKER_WIDTH
    let body = if len(places) == 0 => rich([("Nowhere yet. Places you open are listed here.", "muted")], { key: "recent:empty", truncate: "end" })
        else => focused_list("recent:rows", len(places), (index) => crumb_spans(places[index].words, row_width, "fg"), at, [places, row_width, model.look.name])
    framed("panel:recent", focused_title("Recent"), [("enter goes there", "muted")], (width, height), true, body, { context: "recent", label: "Recent" })
}

// A trail of place words, the last one in `last_style`, in `width`
// cells: the first and last words kept whole, the ones between cut to
// share what is left.
fn crumb_spans(words: [String], width: Int, last_style: Any) -> [(String, Any)] = {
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

fn truncate_words(word: String, width: Int) -> String = first(truncate_spans([(word, ())], width))[0]

// The top bar is built again only when what it shows changed: the
// minute, the weather, where you are.
fn top_bar(model: Model, width: Int) -> Map = memo("top:memo",
    [width, model.now / 60, model.offsets, model.config.clocks, model.config.weather.place, model.weather, place_words(model)],
    () => build_top_bar(model, width))

fn build_top_bar(model: Model, width: Int) -> Map = {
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
    let before_weather = mark + [("    " + day_words(model.now, local), "muted")] + clocks
    let left = before_weather + weather
    let room = max(0, width - spans_width(left) - 4)
    let crumbs = crumb_spans(place_words(model), min(room, width / 2), { fg: "fg", bold: true })
    let left_width = spans_width(left)
    let whole = spans_with_right(left, crumbs + [(" ", ())], width)
    if len(weather) == 0 || left_width + 4 > width => return rich(whole, { key: "top", truncate: "end", width: width })
    // the weather is a piece of its own, so a click on it opens its page
    row([
        rich(before_weather, { key: "top:left", width: spans_width(before_weather) }),
        rich(weather, { key: "top:weather", width: spans_width(weather), on_click: "today.open:weather" }),
        rich(spans_with_right([], crumbs + [(" ", ())], width - left_width), { key: "top:right", width: width - left_width, truncate: "end" }),
    ], { key: "top", height: 1, width: width })
}

// The last line: what is going on at the left, the keys that work where
// you are at the right. While an input is open it takes the line, its
// keys at the right of it. The status gives way first: the keys keep at
// least three fifths of the line.
//
// Built again only when the keys that work, the status or the input
// changed: working the keys out is most of what the line costs.
fn bottom_line(model: Model, width: Int) -> Map = memo("bottom:memo",
    [width, hints_key(model), status_spans(model), model.command, model.filter, model.command_purpose, model.focus],
    () => build_bottom_line(model, width))

fn build_bottom_line(model: Model, width: Int) -> Map = {
    let hints = hints_for(model)
    if model.command != () || model.filter != () => {
        let keys = hint_spans(hints, width / 2)
        let prompt = if model.command != () => command_prompt(model) else => "/ "
        let field = if model.command != () => input("command", model.command, { on_edit: "command.edit", label: "Command" })
            else => input("filter", model.filter, { on_edit: "filter.edit", label: "Filter " + (PANEL_TITLES[model.focus] ?? "") })
        return row([text("input:prompt", prompt, { style: "accent", width: text_width(prompt) }), field, rich(keys, { key: "input:keys", width: spans_width(keys) })], { height: 1, pad: [0, 1], gap: 2 })
    }
    let hints_shown = shown_hints(model, hints, width)
    let keys_width = spans_width(hint_spans(hints_shown, width))
    let status_room = max(0, width - keys_width - 1)
    let status = rich(if status_room < LEAST_STATUS => [] else => truncate_spans(status_spans(model), status_room - STATUS_GAP), { key: "status", truncate: "end", width: status_room })
    row([status] + hint_nodes(hints_shown) + [text("status:end", " ", { width: 1 })], { key: "bottom", height: 1, width: "fill" })
}

// Each hint a node of its own: a click on one sends what its key sends
// (Heddle's own keys, which a program can't send, aren't clickable).
fn hint_nodes(hints: [Hint]) -> [Map] = flatten(map(enumerate(hints), ((index, hint)) => {
    let gap = if index == 0 => [] else => [text("hint:gap:" + to_string(index), HINT_GAP_WORDS, { width: text_width(HINT_GAP_WORDS) })]
    let spans = spans_of_hint(hint)
    let props = { key: "hint:" + to_string(index), width: spans_width(spans) }
    gap + [rich(spans, if hint.msg == () => props else => { ...props, on_click: hint.msg })]
}))

// The hints the bottom line has room for beside the status.
fn shown_hints(model: Model, hints: [Hint], width: Int) -> [Hint] = {
    // the keys of a list that has its own matter more than the status
    let key_room = if model.view_choices != () || model.setup != () => width else => max(width * 3 / 5, width - spans_width(status_spans(model)) - STATUS_GAP)
    kept_hints(hints, key_room - 1)
}

let STATUS_GAP = 3
// Less room than this says nothing of the status.
let LEAST_STATUS = 12

fn command_prompt(model: Model) -> String = if is_todo_note(model.command_purpose) => "Note " else if is_topic_purpose(model.command_purpose) => "Topic " else => match model.command_purpose {
    "symbol" => "Add symbol ",
    "highlight-note" => "Note ",
    _ => ": ",
}

share fn status_spans(model: Model) -> [(String, Any)] = {
    if model.notice != "" => return [(" " + model.notice, "fg")]
    let trouble = trouble_words(model)
    let refreshing = if str.starts_with(trouble, "Offline") => [] else if len(model.running) > 0 && len(map_keys(model.failures)) == 0 => [(" Refreshing…", "muted")] else => {
        let latest = fold(map_values(model.refreshed), 0, (newest, moment) => max(newest, moment))
        if latest == 0 => [(" Not refreshed yet", "muted")]
        else if model.now - latest < 60 => [(" Updated just now", "muted")]
        else => [(` Updated ${age_words(latest, model.now)} ago`, "muted")]
    }
    let failing_words = if trouble == "" => [] else => (if len(refreshing) == 0 => [(" ", ())] else => [("  ·  ", "border")]) + [(trouble, "warn")]
    let unread = unread_count(model, "hn") + unread_count(model, "feeds")
    let unread_spans = if unread == 0 => [] else => [("  ·  ", "border"), (short_count(unread), "accent"), (" unread", "muted")]
    let watched = model.unread.watched ?? 0
    let watched_spans = if watched == 0 => [] else => [("  ·  ", "border"), (`${watched} watched`, "muted")]
    let timed = model.work != () && model.work.is_running && model.mode != "work"
    let timer_spans = if timed => [(` ${(seconds_left(model.work) + 59) / 60} min left  · `, "accent")] else => []
    let agents = agent_spans(model)
    let agent_part = if len(agents) == 0 => [] else => [("  ·  ", "border")] + agents
    // what an agent does is there to be seen: it goes first, where a
    // narrow bar still has it
    if model.agents.doing != "" => [(" ", ())] + agents + [("  · ", "border")] + timer_spans + refreshing + failing_words + unread_spans
    else => timer_spans + refreshing + failing_words + unread_spans + watched_spans + agent_part
}

// The reader: the page in a frame of its own at a reading measure,
// centred, its kind in the top edge and where it comes from beside it.
fn draw_reader(model: Model, width: Int, height: Int) -> Map = {
    let reader = model.reader
    let measure = reader_measure(width)
    let frame_width = min(width, measure + 4)
    let margin = max(0, (width - frame_width) / 2)
    let header = reader_header(model, reader, measure)
    let body_rows = reader_body_rows(model)
    let lines = reader.lines ?? []
    let top = reader.top ?? 0
    let shown = take(skip(lines, top), body_rows)
    let (highlighted, picked) = marked_lines(model)
    let body = if reader.loading && len(lines) == 0 => [text("reader:loading", "Fetching…", { style: "muted", truncate: "end" })]
        else if reader.error != () && len(lines) == 0 => [text("reader:error", `Could not load: ${reader.error}. r tries again, o opens the page.`, { style: "warn", wrap: true })]
        else => map(enumerate(shown), ((index, line)) => reader_line(reader, line, index, measure, highlighted[to_string(top + index)] == true, picked[to_string(top + index)] == true))
    let page = column(header + [text("reader:gap", reader_note(reader, len(lines)), { style: if reader.error == () => "muted" else => "warn", truncate: "end" })] + body, { width: "fill" })
    let kind_words = if reader.kind == "discussion" => "Comments" else => "Article"
    let item = model.items[reader.item_id] ?? reader.item
    let source = if model.marking != () => [(picked_words(model), "accent")] else if item == () => [] else => [(domain_of(item.url), "muted")]
    let facts = source + reading_position(top, body_rows, len(lines))
    let framed_page = framed("reader", focused_title(kind_words), facts, (frame_width, max(FRAME_ROWS + 1, height - CHROME_ROWS)), true, page,
        { context: if model.marking == () => "reader" else => "reader:mark", label: "Reader" })
    column([
        top_bar(model, width),
        draw_view_strip(model, width),
        with_prefix_panel(model, box({ key: "reader:place", dir: "row", pad: [0, margin], width: "fill", height: max(1, height - CHROME_ROWS) }, [framed_page]), width, max(1, height - CHROME_ROWS)),
        listening_for_key(model, bottom_line(model, width)),
    ] + draw_tour(model) + draw_help(model, width, height) + draw_quick_note(model))
}

// Over a page that shows in part: that the rest is coming, or why it
// isn't.
fn reader_note(reader: Reader, line_count: Int) -> String =
    if line_count == 0 => "" else if reader.loading => "Fetching the rest…" else if reader.error == () => "" else => `This is what ohmen has kept; the rest did not load: ${reader.error}. r tries again.`

// How far down a page that runs past the frame the reader is, as
// "· 40%"; nothing for a page that fits.
fn reading_position(top: Int, shown_rows: Int, line_count: Int) -> [(String, Any)] =
    if line_count <= shown_rows => []
    else => [(" · " + to_string(100 * min(top, line_count - shown_rows) / (line_count - shown_rows)) + "%", "muted")]

/// The reading column's width for a window `width` wide.
share fn reader_measure(width: Int) -> Int = min(READING_MEASURE + 8, max(10, width - 4))

/// The rows the reader's text has at a window `height` tall.
share fn reader_body_rows(model: Model) -> Int = {
    let (width, height) = model.size
    let header_rows = len(reader_header(model, model.reader, reader_measure(width)))
    max(1, height - CHROME_ROWS - FRAME_ROWS - header_rows - 1)
}

// The page's head: the title, then one line of where it comes from, who
// wrote it and when (with the score and comments of a story).
fn reader_header(model: Model, reader: Reader, measure: Int) -> [Map] = {
    let item = model.items[reader.item_id] ?? reader.item
    if item == () => return []
    let title_lines = take(wrap_plain(item.title, measure), 3)
    let source = if item.kind == "hn" => "Hacker News" else => item.source
    let facts = [source, if item.author == "" => () else => item.author, age_words(item.time, model.now) + " ago",
        if item.kind == "hn" => `${item.score} points · ${item.comments} comments` else => ()]
        |> filter((fact) => fact != () && fact != "")
    let switch_hint = if item.kind == "hn" => (if reader.kind == "discussion" => "c article" else => "c comments") else => ""
    map(enumerate(title_lines), ((index, line)) => text("reader:title:" + to_string(index), line, { style: { fg: "heading", bold: true }, truncate: "end" }))
        + [rich(spans_with_right([(str.join(facts, " · "), "muted")], [(switch_hint, "muted")], measure), { key: "reader:facts", truncate: "end" })]
        + reader_notes_line(model, item, measure)
}

// Under the facts, the notes about the page, by title; none, no line.
fn reader_notes_line(model: Model, item: Any, measure: Int) -> [Map] = {
    let notes = notes_on_item(model.notebook.notes, item.id)
    if len(notes) == 0 => return []
    let titles = str.join(map(notes, (note) => title_of(note)), " · ")
    let words = if len(notes) == 1 => "Your note: " else => `Your ${len(notes)} notes: `
    [rich(truncate_spans([(NOTE_MARK + " " + words, "muted"), (titles, "accent")], measure), { key: "reader:notes", truncate: "end" })]
}

// The note on the paragraph picked, or that one is being picked.
fn picked_words(model: Model) -> String = {
    let note = picked_note(model)
    if note == "" => "Highlighting" else => truncate(note, 50)
}

fn reader_line(reader: Reader, line: ReaderLine, index: Int, measure: Int, is_highlighted: Bool, is_picked: Bool) -> Map = {
    let key = "reader:line:" + to_string(index)
    // Highlighted lines are underlined, the paragraph picked is on the
    // selection's colour.
    if is_highlighted || is_picked => {
        let marked = if is_picked => { fg: "fg", bg: "selection", underline: is_highlighted } else => { fg: "fg", underline: true }
        return rich([(str.repeat(" ", line.indent + (if line.comment < 0 => 0 else => 2)), ()), (line.text, marked)], { key: key, truncate: "end" })
    }
    if line.comment < 0 => return text(key, line.text, { style: line.style, truncate: "end" })
    let indent = (str.repeat(" ", line.indent), ())
    let is_current = line.comment == reader.current
    if line.is_header => rich([indent, (if is_current => "› " else => "  ", "accent"), (line.text, if is_current => { fg: "focus", bold: true } else if line.style == "new" => "accent" else => "muted")], { key: key, truncate: "end" })
    else => rich([indent, ("  ", ()), (line.text, "fg")], { key: key, truncate: "end" })
}

