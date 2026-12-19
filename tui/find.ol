//! find: the search over everything ohmen holds, from `/`. The query
//! goes to the store's index in a task, so typing never waits on it; an
//! answer for words since changed is dropped. Enter opens what is
//! selected (a story in the reader, a to-do or a symbol in its panel) and
//! keeps the query among the recent ones, which show while the line is
//! empty. Tab narrows the panel to the query instead: the panel's own
//! filter.

use tui.setup { open_setup }
use tui.view_editor { open_view_editor }
use tui.plan { layout_panels }
use tui.page_topics { open_topics, topics_of }
use tui.page_today { open_today }
use heddle { task, focus, input_state, input_edit, input_value }
use core.search { Candidate, Found, SearchQuery, SEARCH_SCOPES, parse_search, fts_expression, ranked, in_scope, grouped }
use core.store { search_candidates, save_meta }
use core.notes { title_of }
use tui.notebook { open_notebook, open_note }
use tui.model { Boot, Model, Message, panel_key, with_rows, with_selected_index, home_key, is_page }
use tui.common { store_effect }

/// The search box: what is typed, the answer for it, the recent
/// searches (shown while nothing is typed) and the line selected.
share type FindBox = { input: Map, query: String, found: [Found], recent: [String], at: Int, waiting: Bool }

/// What opens a found story or symbol where it lives: the app's reader
/// and symbol page, given `{ panel, item }`.
share type Opener = (Model, Map) -> (Model, [Map])

// How many answers come back, and how many candidates the index gives
// to rank (the rest ranks too low to show).
let MOST_FOUND = 40
let MOST_CANDIDATES = 150
// How many searches are kept.
let MOST_RECENT = 8
// How many of one kind show.
let PER_GROUP = 6

/// The search box opened, empty, the recent searches under it.
share fn open_find(model: Model) -> (Model, [Map]) =
    ({ ...model, find_box: { input: input_state(""), query: "", found: [], recent: model.searches ?? [], at: 0, waiting: false } }, [focus("find")])

/// The search box closed, the focus back where it was.
share fn close_find(model: Model) -> (Model, [Map]) = ({ ...model, find_box: () }, [focus(home_key(model))])

/// A keystroke in the search box: the line changes now, the answer
/// follows from a task.
share fn edit_find(boot: Boot, model: Model, edit: Any) -> (Model, [Map]) = {
    let box = model.find_box
    if box == () => return (model, [])
    with_input(boot, model, input_edit(box.input, edit))
}

// The box with `input` as its line: asked again when the words changed.
fn with_input(boot: Boot, model: Model, input: Map) -> (Model, [Map]) = {
    let box = model.find_box
    let text = input_value(input)
    if text == box.query => return ({ ...model, find_box: { ...box, input: input } }, [])
    let typed = { ...box, input: input, query: text, at: 0 }
    if str.trim(text) == "" => return ({ ...model, find_box: { ...typed, found: [], waiting: false } }, [])
    ({ ...model, find_box: { ...typed, waiting: true } }, [find_effect(boot, model, text)])
}

// The task that answers `text`: from the store's index, or from what the
// model holds when there is no store.
fn find_effect(boot: Boot, model: Model, text: String) -> Map = {
    let query = parse_search(text)
    let store = boot.store
    let places = filter(page_candidates(model), (candidate) => in_scope(query, candidate.kind))
    task("find.found", () => {
        let kinds = if query.scope == () => () else => SEARCH_SCOPES[query.scope]
        let candidates = if store != () => search_candidates(store, query.words, fts_expression(query.words), MOST_CANDIDATES, kinds) else => held_candidates(model, query)
        { text: text, found: ranked(places + candidates, query, MOST_FOUND) }
    }, { key: "find" })
}

// The pages and the topics followed, by what one would call them. `ref`
// is the page's name and the tab to open.
fn page_candidates(model: Model) -> [Candidate] = {
    let place = (kind, ref, title, words) => { kind: kind, ref: ref, title: title, words: words, state: "", time: 0 }
    [
        place("view", "today:brief", "Today", "brief home morning day"),
        place("view", "today:agenda", "Agenda", "today calendar week month due"),
        place("view", "today:weather", "Weather", "today forecast rain"),
        place("view", "topics:topics", "Topics", "watched words industries industry follow"),
        place("view", "topics:saved", "Saved", "topics library reading queue later highlights"),
        place("view", "notebook:notebook", "Notebook", "notes journal write"),
        place("view", "panel:hn", "Hacker News", "front page stories comments"),
        place("view", "panel:headlines", "Headlines", "news world"),
        place("view", "panel:feeds", "Feeds", "blogs rss papers releases"),
        place("view", "panel:markets", "Markets", "stocks quotes watchlist"),
        place("view", "panel:todos", "To-dos", "todo tasks"),
        place("view", "panel:system", "System", "cpu memory machine processes"),
        place("view", "open:setup", "Set up ohmen", "settings city weather clock interests stocks theme start first run"),
        place("view", "open:views", "Choose your views", "hide show order panels settings customize"),
    ] + map(topics_of(model), (topic) => place("topic", "topics:topic:" + topic.name, topic.name, str.join(topic.words, " ")))
}

/// What the model holds, as candidates: its items, to-dos and symbols.
/// Without a store this is what search looks through.
share fn held_candidates(model: Model, query: SearchQuery) -> [Candidate] = {
    let items = map(map_values(model.items), (item) => { kind: item.kind, ref: item.id, title: item.title, words: item.source + " " + item.author + " " + item.folder, state: item.state, time: item.time })
    let todos = map(model.todos, (todo) => { kind: "todo", ref: todo.id, title: todo.title, words: str.join(todo.tags, " ") + " " + todo.due, state: if todo.done_at > 0 => "done" else => "", time: todo.created_at })
    let symbols = map(model.watchlist, (symbol) => {
        let quote = model.quotes[symbol]
        { kind: "symbol", ref: symbol, title: symbol + (if quote == () => "" else => " " + quote.name), words: if quote == () => "" else => quote.exchange, state: "", time: 0 }
    })
    let notes = map(model.notebook.notes, (note) => { kind: "note", ref: note.id, title: title_of(note), words: note.body, state: "", time: note.edited_at })
    filter(items + todos + symbols + notes, (candidate) => in_scope(query, candidate.kind))
}

/// The answer arrived: kept if it is for what is typed now.
share fn on_found(model: Model, message: Message) -> (Model, [Map]) = {
    let box = model.find_box
    let answer = message.result
    if box == () || typeof(answer) != "Object" || answer.text != box.query => return (model, [])
    // in the order they show: grouped by kind, saved things first
    let shown = flatten(map(grouped(answer.found, PER_GROUP), (group) => group[1]))
    ({ ...model, find_box: { ...box, found: shown, at: 0, waiting: false } }, [])
}

/// The selection moved `step` lines, through the answers or the recent
/// searches.
share fn move_in_find(model: Model, step: Int) -> (Model, [Map]) = {
    let box = model.find_box
    if box == () => return (model, [])
    let count = lines_of(box)
    if count == 0 => return (model, [])
    ({ ...model, find_box: { ...box, at: clamp(box.at + step, 0, count - 1) } }, [])
}

/// The lines the box offers: the answers, or the recent searches while
/// nothing is typed.
share fn lines_of(box: FindBox) -> Int = if str.trim(box.query) == "" => len(box.recent) else => len(box.found)

/// Enter, or a click on line `index` (`()` for the selected one): a
/// recent search is typed again; an answer opens, and the query is kept.
share fn open_found(boot: Boot, model: Model, index: Any, open_item: Opener) -> (Model, [Map]) = {
    let box = model.find_box
    if box == () => return (model, [])
    let at = if typeof(index) == "Int" => index else => box.at
    if str.trim(box.query) == "" => {
        if at >= len(box.recent) => return (model, [])
        return with_input(boot, model, input_state(box.recent[at]))
    }
    if at >= len(box.found) => return (model, [])
    let candidate = box.found[at].candidate
    let searches = take(col.unique([str.trim(box.query)] + (model.searches ?? [])), MOST_RECENT)
    let kept = store_effect(boot, (store) => save_meta(store, "searches", searches))
    let (closed, close_effects) = close_find({ ...model, searches: searches })
    let (opened, open_effects) = open_candidate(boot, closed, candidate, open_item)
    (opened, close_effects + kept + open_effects)
}

// A candidate opened where it lives: a story or an article in the
// reader, a to-do selected in its panel, a symbol's page.
fn open_candidate(boot: Boot, model: Model, candidate: Candidate, open_item: Opener) -> (Model, [Map]) = match candidate.kind {
    "todo" => selected_in(model, "todos", candidate.ref),
    "note" => open_note(boot, model, candidate.ref),
    "view" => open_page(boot, model, candidate.ref),
    "topic" => open_page(boot, model, candidate.ref),
    "symbol" => {
        let (chosen, effects) = selected_in(model, "markets", candidate.ref)
        let (opened, open_effects) = open_item(chosen, { panel: "markets" })
        (opened, effects + open_effects)
    },
    _ => {
        let item = model.items[candidate.ref]
        if item == () => return (model, [])
        let panel = PANEL_OF_KIND[candidate.kind] ?? "feeds"
        open_item({ ...model, focus: panel, mode: "dashboard" }, { panel: panel, item: item })
    },
}

// A page at the tab its candidate names: `today:agenda`.
fn open_page(boot: Boot, model: Model, ref: String) -> (Model, [Map]) = {
    let at = str.index_of(ref, ":")
    let tab = str.substring(ref, at + 1, str.length(ref))
    if ref == "notebook:notebook" => open_notebook(model)
    else if ref == "open:views" => open_view_editor(model)
    else if ref == "open:setup" => open_setup(model)
    else if str.starts_with(ref, "panel:") => {
        // on the dashboard as it is, or on the overview when it isn't there
        let layout = if contains(layout_panels(model.layout, model.config.views), tab) => model.layout else => "overview"
        ({ ...model, mode: "dashboard", layout: layout, focus: tab, reader: () }, [focus(panel_key(tab))])
    }
    else if str.starts_with(ref, "today:") => open_today(model, tab) else => open_topics(boot, model, tab)
}

let PANEL_OF_KIND = #{ "note": "notebook", "hn": "hn", "feed": "feeds", "headline": "headlines" }

// The row with `id` in `panel` selected, the panel focused; the panel's
// filter cleared when it hid the row.
fn selected_in(model: Model, panel: String, id: String) -> (Model, [Map]) = {
    let in_dashboard = { ...model, focus: panel, mode: "dashboard" }
    // the list has every symbol; the panel's other tabs may not
    let focused = if panel == "markets" && model.market_tab != "list" => with_rows({ ...in_dashboard, market_tab: "list", market_rows_key: () }) else => in_dashboard
    let index = row_index(focused, panel, id)
    let shown = if index == () => with_rows({ ...focused, filters: map_set(focused.filters, panel, "") }) else => focused
    let found_at = row_index(shown, panel, id)
    (if found_at == () => shown else => with_selected_index(shown, panel, found_at), [focus(panel_key(panel))])
}

fn row_index(model: Model, panel: String, id: String) -> Int | () = {
    let rows = model.rows[panel] ?? []
    first(filter(0..len(rows), (index) => rows[index].id == id))
}

/// Tab: the search box closes and its words become the focused panel's
/// filter (the selected answer's panel when there is one).
share fn narrow_to_panel(model: Model) -> (Model, [Map]) = {
    let box = model.find_box
    if box == () => return (model, [])
    let words = parse_search(box.query).words
    let candidate = if box.at < len(box.found) => box.found[box.at].candidate else => ()
    let panel = if candidate == () => model.focus else if candidate.kind == "todo" => "todos" else if candidate.kind == "symbol" => "markets" else => PANEL_OF_KIND[candidate.kind] ?? model.focus
    let narrowed = with_rows({ ...model, find_box: (), mode: if is_page(panel) => panel else if model.mode == "zoom" => "zoom" else => "dashboard", focus: panel, filters: map_set(model.filters, panel, words) })
    (narrowed, [focus(panel_key(panel))])
}
