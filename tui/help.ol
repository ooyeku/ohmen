//! help: what ? shows: the keys of one view at a time, under a row of
//! tabs, opening on the view it was pressed in. The views' tabs have
//! the views' own numbers. Every line comes from the key table, so the
//! help cannot name a key that isn't there. A binding the view's own keys
//! shadow is left out, as is a list's verb the panel does nothing with.

use tui.setup { setup_focus }
use tui.view_editor { VIEW_LIST_KEY }
use tui.view_names { view_named, digit_of_view, hidden_views }
use tui.common { next_in }
use heddle { dialog, column, box, rich, text, viewport, pad_right, text_width, focus, BUILTIN_KEYS }
use tui.frame { Span, wrap_plain }
use tui.hints { chord_sign }
use tui.keys { OHMEN_KEYS }
use tui.model { Model, home_key }

/// A tab: its key, its name in the model and what it is called.
share type HelpTab = { digit: String, name: String, label: String }

/// The tabs, in the order ← and → go through them: the views in their
/// order under their digits, the hidden ones with none, then the rest.
share fn help_tabs(views: [String]) -> [HelpTab] =
    map(views + hidden_views(views), (name) => { digit: digit_of_view(views, name), name: name, label: view_named(name).title }) + OTHER_TABS

let OTHER_TABS: [HelpTab] = [
    { digit: "r", name: "reader", label: "Reader" },
    { digit: "s", name: "symbol", label: "Symbol" },
    { digit: "c", name: "chart", label: "Chart" },
    { digit: "e", name: "general", label: "Everywhere" },
    { digit: "i", name: "dialogs", label: "Dialogs" },
]

/// Keys under a title (`""` for none): `(keys, what they do)`.
share type HelpGroup = { title: String, rows: [([String], String)] }

// The verbs of a list each panel answers; the rest of them do nothing
// there, or its own keys do it.
let STORY_VERBS = ["move", "page", "read", "open", "save", "dismiss", "make_todo", "copy", "mark", "menu.open", "note.about"]
let LIST_VERBS = #{
    "hn": STORY_VERBS + ["tab"],
    "headlines": STORY_VERBS,
    "feeds": STORY_VERBS + ["tab"],
    "markets": ["move", "page", "open", "copy", "menu.open", "tab"],
    "today": STORY_VERBS + ["tab"],
    "topics": filter(STORY_VERBS, (verb) => verb != "mark") + ["tab"],
    "todos": ["move", "page", "open", "dismiss", "copy", "menu.open"],
    "notebook": ["move", "page", "menu.open"],
}

// A run of digits that do one thing is one line.
let DIGIT_WORDS = #{
    "view.at": "Go to a view: the line under the clock numbers them",
    "page.tab": "The page's tabs: Chart, Financials, Earnings, Peers, Risk, Notes, Filings",
    "reader.link": "Open that numbered link",
}

// The symbol page's tabs that have keys of their own.
let PAGE_GROUPS = [("financials", "On Financials"), ("peers", "On Peers"), ("notes", "On Notes"), ("filings", "On Filings")]

// ── which tab ───────────────────────────────────────────────────────

/// The tab for where `model` is: the dialog that is open, else the page,
/// else the focused panel.
share fn help_tab_of(model: Model) -> String =
    if model.setup != () || model.tour != () || model.view_choices != () || model.gallery != () || model.find_box != () || model.command_box != () || model.market.picker != () => "dialogs"
    else => match model.mode {
        "reader" => "reader",
        "detail" => if model.market.view.tab == "chart" => "chart" else => "symbol",
        "system" => "system",
        "recent" => "general",
        _ => model.focus,
    }

/// ?: the help, on the tab for where you are.
share fn open_help(model: Model) -> (Model, [Map]) =
    if model.splash != () => (model, []) else => show_help_tab(model, help_tab_of(model))

fn show_help_tab(model: Model, name: String) -> (Model, [Map]) = ({ ...model, help: name, help_page: 0 }, [focus(body_key(name))])

// Each tab's lines are a region of their own, so each starts at its top.
fn body_key(name: String) -> String = "help:body:" + name

/// A tab's key, or a click on it: that tab.
share fn pick_help_tab(model: Model, name: String) -> (Model, [Map]) =
    if model.help == () || !any(help_tabs(model.config.views), (tab) => tab.name == name) => (model, []) else => show_help_tab(model, name)

/// A digit: the tab of the view that has it.
share fn pick_help_view(model: Model, place: Int) -> (Model, [Map]) =
    if place >= len(model.config.views) => (model, []) else => pick_help_tab(model, model.config.views[place])

/// ← and →, or Tab: the tab before or after, around the ends.
share fn step_help_tab(model: Model, step: Int) -> (Model, [Map]) =
    if model.help == () => (model, []) else => pick_help_tab(model, next_in(map(help_tabs(model.config.views), (tab) => tab.name), model.help, step))

/// Space and b in a small window: the tab's next page of keys, around to
/// the first, or the one before.
share fn step_help_page(model: Model, step: Int) -> (Model, [Map]) =
    if model.help == () => (model, []) else => ({ ...model, help_page: (model.help_page + step + model.help_pages) % model.help_pages }, [])

/// How many pages the tab on screen takes in this window.
share fn with_help_pages(model: Model) -> Model = {
    if model.help == () => return model
    let count = len(pages_shown(model, model.size[0], model.size[1]))
    if count == model.help_pages => model else => { ...model, help_pages: count, help_page: min(model.help_page, count - 1) }
}

/// Esc or ?: the help closed, and the focus back where it was.
share fn close_help(model: Model) -> (Model, [Map]) = ({ ...model, help: () }, [focus(focus_under({ ...model, help: () }))])

/// What has the focus under the help or the quick note.
share fn focus_under(model: Model) -> String =
    if model.help != () => body_key(model.help)
    else if model.setup != () => setup_focus(model)
    else if model.tour != () => "tour:next"
    else if model.view_choices != () => VIEW_LIST_KEY
    else if model.gallery != () => "gallery:list"
    else if model.menu != () => "menu:entry:0"
    else if model.market.is_explaining => "explain:action:0"
    else if model.find_box != () => "find"
    else if model.command_box != () => "commands"
    else if model.market.picker != () => "picker"
    else if model.command != () => "command"
    else if model.filter != () => "filter"
    else if model.system.stopping != () => "system:stop:action:1"
    else if model.system.detail_pid != () => "system:detail:action:0"
    else => home_key(model)

// ── what each tab lists ─────────────────────────────────────────────

/// A tab's keys in groups. `page_tab` is the page on screen (a symbol's
/// tab, or "work" for the timer), whose own keys come first.
share fn help_groups(name: String, page_tab: String = "") -> [HelpGroup] = filter(match name {
    "general" => [group("", general_bindings())],
    "dialogs" => [
        group("Search", keys_in("find")), group("Commands (ctrl+p)", keys_in("commands")), group("The command line and filters", keys_in("input")), group("Comparing, and picking peers", keys_in("picker")),
        group("Themes", keys_in("themes")), group("Choosing your views", keys_in("views") + keys_in("views:dialog")), group("The setup", keys_in("setup") + keys_in("setup:box") + keys_in("setup:picked") + keys_in("setup:interests") + keys_in("setup:look") + keys_in("setup:ask")), group("The tour", keys_in("tour")), group("After g, while the next key is awaited", keys_in("prefix")), group("Any other dialog", keys_in("dialog")), group("This help", keys_in("help")),
    ],
    "system" => [group("The System view", keys_in("system:page")), group("The panel", keys_in("system"))],
    "reader" => [group("", keys_in("reader")), group("Highlighting (v)", keys_in("reader:mark"))],
    "chart" => [group("On the chart", keys_in("detail:chart")), group("On every tab of the page", keys_in("detail"))],
    "symbol" => symbol_groups(page_tab),
    "notebook" => panel_groups(name) + [group("Writing a note", keys_in("note") + keys_in("note:title") + keys_in("note:body"))],
    "todos" => {
        let working = [group("Working on one (F)", keys_in("work"))]
        if page_tab == "work" => working + panel_groups(name) else => panel_groups(name) + working
    },
    _ => panel_groups(name),
}, (each) => len(each.rows) > 0)

fn symbol_groups(page_tab: String) -> [HelpGroup] = {
    let grouped = (wanted) => map(filter(PAGE_GROUPS, (entry) => (entry[0] == page_tab) == wanted), ((tab, title)) => group(title, keys_in("detail:" + tab)))
    grouped(true) + [group("On every tab of the page", keys_in("detail"))] + grouped(false)
}

// How to move in a panel, its own keys, then the other list keys it
// answers. Its own take a chord from the list's.
fn panel_groups(name: String) -> [HelpGroup] = {
    let own = keys_in(name)
    let taken = flatten(map(own, (binding) => binding.keys))
    let verbs = LIST_VERBS[name] ?? []
    let shared = filter(OHMEN_KEYS, (binding) => typeof(binding.when) == "Function" && contains(verbs, binding.msg.tag))
    let free = filter(map(shared, (binding) => { ...binding, keys: filter(binding.keys, (chord) => !contains(taken, chord)) }), (binding) => len(binding.keys) > 0)
    let is_move = (binding) => binding.msg.tag == "move"
    [group("", filter(free, is_move) + own + filter(free, (binding) => !is_move(binding)))]
}

fn keys_in(context: String) -> [Map] = filter(OHMEN_KEYS, (binding) => typeof(binding.when) == "String" && binding.when == context)

// The keys that work everywhere, Heddle's among them.
fn general_bindings() -> [Map] = {
    let own = filter(OHMEN_KEYS, (binding) => binding.when == () || binding.msg.tag == "back" && typeof(binding.when) == "Function")
    let taken = flatten(map(own, (binding) => binding.keys))
    let built_in = map(filter(BUILTIN_KEYS, (binding) => binding.when == () && !binding.hidden), (binding) => { ...binding, keys: filter(binding.keys, (chord) => !contains(taken, chord)), desc: BUILT_IN_WORDS[binding.id] ?? binding.desc })
    own + filter(built_in, (binding) => len(binding.keys) > 0)
}

// Heddle's own words say "control"; here Tab walks panels.
let BUILT_IN_WORDS = #{ "heddle.focus:1": "Next panel", "heddle.focus:-1": "Previous panel" }

// Bindings as lines: a run of digits as one, and two that say the same
// together.
fn group(title: String, bindings: [Map]) -> HelpGroup = {
    let rows = fold(bindings, [], (all, binding) => {
        let words = digit_words(binding)
        if binding.hidden && words == () => return all
        let described = words ?? binding.desc
        let place = first(filter(0..len(all), (index) => all[index][1] == described))
        if place == () => all + [(binding.keys, described)] else => col.set(all, place, (all[place][0] + binding.keys, described))
    })
    { title: title, rows: map(rows, ((keys, words)) => (if is_digit_run(keys) => [first(keys) + " to " + last(keys)] else => keys, words)) }
}

fn digit_words(binding: Map) -> String | () = if len(binding.keys) == 1 && is_digit(binding.keys[0]) => DIGIT_WORDS[binding.msg.tag] else => ()

fn is_digit(chord: String) -> Bool = str.length(chord) == 1 && str.contains("0123456789", chord)

fn is_digit_run(keys: [String]) -> Bool = len(keys) > 2 && all(keys, is_digit)

// ── drawing ─────────────────────────────────────────────────────────

let WIDEST = 96
let KEYS_WIDTH = 20
let KEYS_GAP = 2
let TAB_GAP = 2
// The dialog's edges and padding, and its scroll thumb's column.
let SIDE_CELLS = 6
let MOST_ROWS = 34
// The rows around the lines: the bars above and below the dialog, its
// edges, and the gaps inside it.
let ROWS_AROUND = 9
let HEADING = { fg: "heading", bold: true }

/// The help over the screen, or nothing while it is closed.
share fn draw_help(model: Model, width: Int, height: Int) -> [Map] = {
    if model.help == () => return []
    let room = room_of(width)
    let tabs = tab_rows(tabs_in(model.config.views, height), room)
    let rows = rows_of(height, tabs)
    let pages = pages_shown(model, width, height)
    let page = min(model.help_page, len(pages) - 1)
    let shown = if len(pages) == 1 => pages[0] else => pages[page] + map(len(pages[page])..(rows - 1), (index) => [("", ())]) + [[(`${page + 1} of ${len(pages)}`, "muted")]]
    let lines = map(enumerate(shown), ((index, spans)) => rich(spans, { key: "help:line:" + to_string(index), truncate: "end" }))
    let in_view = box({ key: "help:lines", height: rows, context: if len(pages) > 1 => "help:pages" else => "help" }, [viewport(body_key(model.help), column(lines, { key: "help:column" }), (), { label: "Keys" })])
    let body = if len(pages) > 1 => box({ key: "help:paged", height: rows, context: "help" }, [in_view]) else => in_view
    [dialog("Keys", column(map(enumerate(tabs), ((index, row)) => draw_tab_row(row, index, model.help)) + [text("help:gap", ""), body], { key: "help:page" }), [], { key: "help", width: min(WIDEST, width - 4), modal: true })]
}

fn room_of(width: Int) -> Int = min(WIDEST, width - 4) - SIDE_CELLS
fn rows_of(height: Int, tabs: [[HelpTab]]) -> Int = clamp(height - ROWS_AROUND - len(tabs), 3, MOST_ROWS)

/// The tab on screen as pages of lines: one, which scrolls when it has
/// to, or in a window with few rows as many as it takes, the keys the
/// bottom line offers first.
share fn pages_shown(model: Model, width: Int, height: Int) -> [[[Span]]] = {
    let room = room_of(width)
    let rows = rows_of(height, tab_rows(tabs_in(model.config.views, height), room))
    let groups = help_groups(model.help, if model.mode == "work" => "work" else => model.market.view.tab)
    let lines = help_lines(groups, room)
    if rows >= ROWS_TO_SCROLL || len(lines) <= rows => [lines] else => in_pages(map(useful_first(groups), in_short), room, rows - 1)
}

// The tabs by their short names in a window with few rows.
fn tabs_in(views: [String], height: Int) -> [HelpTab] = {
    let tabs = help_tabs(views)
    if height >= ROWS_TO_SCROLL + ROWS_AROUND => tabs else => map(tabs, (tab) => { ...tab, label: SHORT_LABELS[tab.name] ?? tab.label })
}

let SHORT_LABELS = #{ "hn": view_named("hn").short, "general": "All" }

// With this many rows a tab is one page.
let ROWS_TO_SCROLL = 20

// What the keys on the bottom line do, in the help's words.
let USEFUL_WORDS = map(filter(OHMEN_KEYS, (binding) => binding.hint != ()), (binding) => binding.desc)

// A group with what each key does up to its first comma or colon: the
// details have the larger window.
fn in_short(shown: HelpGroup) -> HelpGroup =
    { ...shown, rows: map(shown.rows, ((keys, words)) => (keys, fold([": ", ", ", "; ", " ("], words, (kept, mark) => first(str.split(kept, mark)) ?? kept))) }

fn useful_first(groups: [HelpGroup]) -> [HelpGroup] = {
    let is_useful = ((keys, words)) => contains(USEFUL_WORDS, words)
    let rest = map(groups, (shown) => { ...shown, rows: filter(shown.rows, (row) => !is_useful(row)) })
    filter([{ title: "", rows: flatten(map(groups, (shown) => filter(shown.rows, is_useful))) }] + rest, (shown) => len(shown.rows) > 0)
}

// Groups cut into pages of `rows` lines, never within a key's lines nor
// between a title and its first key.
fn in_pages(groups: [HelpGroup], width: Int, rows: Int) -> [[[Span]]] = {
    let blocks = flatten(map(groups, (shown) => map(enumerate(shown.rows), ((index, (keys, words))) =>
        (if index > 0 || shown.title == "" => [] else => [[(shown.title, HEADING)]]) + row_lines(keys, words, width))))
    fold(blocks, [[]], (pages, block) => {
        let current = last(pages)
        if len(current) > 0 && len(current) + len(block) > rows => pages + [block] else => take(pages, len(pages) - 1) + [current + block]
    })
}

// The tabs in rows that fit `room`.
fn tab_rows(tabs: [HelpTab], room: Int) -> [[HelpTab]] = fold(tabs, [[]], (rows, tab) => {
    let current = last(rows)
    let taken = sum([0] + map(current, (earlier) => tab_width(earlier) + TAB_GAP))
    if len(current) > 0 && taken + tab_width(tab) > room => rows + [[tab]] else => take(rows, len(rows) - 1) + [current + [tab]]
})

fn tab_key_words(tab: HelpTab) -> String = if tab.digit == "" => "" else => tab.digit + " "
fn tab_width(tab: HelpTab) -> Int = text_width(tab_key_words(tab) + tab.label)

fn draw_tab_row(tabs: [HelpTab], row_index: Int, shown: String) -> Map =
    box({ key: "help:tabs:" + to_string(row_index), dir: "row", gap: TAB_GAP, height: 1 }, map(tabs, (tab) => {
        let is_shown = tab.name == shown
        rich([(tab_key_words(tab), if is_shown => "accent" else => "muted"), (tab.label, if is_shown => { fg: "fg", bold: true, underline: true } else => "muted")], { key: "help:tab:" + tab.name, width: tab_width(tab), on_click: "help.tab:" + tab.name })
    }))

/// Groups as lines `width` cells wide: the keys in a column, what they
/// do beside it, both wrapped under themselves.
share fn help_lines(groups: [HelpGroup], width: Int) -> [[Span]] = flatten(map(enumerate(groups), ((index, shown)) => {
    let gap = if index == 0 => [] else => [[("", ())]]
    let title = if shown.title == "" => [] else => [[(shown.title, HEADING)]]
    gap + title + flatten(map(shown.rows, ((keys, words)) => row_lines(keys, words, width)))
}))

fn row_lines(keys: [String], words: String, width: Int) -> [[Span]] = {
    let key_lines = chord_lines(map(keys, chord_sign))
    let word_lines = wrap_plain(words, width - KEYS_WIDTH - KEYS_GAP)
    map(0..max(len(key_lines), len(word_lines)), (index) => [(pad_right(line_at(key_lines, index), KEYS_WIDTH + KEYS_GAP), "accent"), (line_at(word_lines, index), "fg")])
}

fn line_at(lines: [String], index: Int) -> String = if index < len(lines) => lines[index] else => ""

// Chords two spaces apart, in lines of the keys' column.
fn chord_lines(chords: [String]) -> [String] = fold(chords, [], (lines, chord) => {
    let longer = if len(lines) == 0 => chord else => last(lines) + "  " + chord
    if len(lines) > 0 && text_width(longer) <= KEYS_WIDTH => take(lines, len(lines) - 1) + [longer] else => lines + [chord]
})
