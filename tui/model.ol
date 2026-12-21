//! model: the dashboard's state and the rows each panel shows. The first
//! model comes from `boot` (what main.ol read from the store and the
//! settings before the first frame). Each panel's rows are worked out
//! when the data under them changes, not on every frame, so a key that
//! only moves the selection costs a lookup. Pure: no I/O.

use core.library { LibraryEntry }
use core.topics { Topic, TopicNote, FIRST_INDUSTRIES, title_text, has_words }
use core.feed { SET_APART_FOLDERS }
use core.history { History, new_history }
use core.item { Item, is_unread, newest_first }
use core.store { StoredFeed, StoredList, Todo }
use core.config { Config }
use core.providers.quotes { Quote, QuoteAlert, with_quote_defaults }
use tui.system_state { SystemState, new_system_state }
use tui.market_state { MarketPage, new_market_page }
use tui.theme { Palette, look_of, is_theme }
use core.weather { Weather }
use core.schedule { Slot }
use core.hn { Comment }
use core.html { Document }
use core.headlines { HEADLINE_HOURS, headlines_by_group, canonical_url, telling_words }
use core.todo { TODO_BUCKETS, todos_in_bucket, is_done }
use core.times { local_day_number }
use core.schedule { new_slot }
use core.calendar { Meeting }
use core.screens { Screen }
use core.notes { Note, title_of, holds_words }
use tui.notebook_state { Notebook, new_notebook, notes_by_name }

/// What main.ol reads before the first frame: the settings, the clock,
/// what the store holds, and the way to the network (`get`, a fixture's
/// in the tests).
share type Boot = {
    config: Config,
    config_problem: String | (),
    config_path: String | (),
    now: Int,
    items: [Item],
    lists: Map<String, StoredList>,
    feeds: [StoredFeed],
    quotes: Map<String, Quote>,
    todos: [Todo],
    notes: [Note] | (),
    meta: Map,
    offsets: Map<String, Int>,
    // the open store, or `()` with no store (the tests)
    store: Any,
    get: (String, Map) -> Result<Any, Any>,
    animate: Bool | (),
    // Heddle's accessible mode is on: say what is selected (tui/spoken.ol)
    speaks: Bool | (),
    // the palettes in ~/.config/ohmen/themes
    themes: [Palette] | (),
    // which machine's tools to read: macOS's, or Linux's (`()`: this one's)
    macos: Bool | (),
    // "first" opens the setup for want of settings, "again" because it was
    // asked for
    setup: String | (),
}


/// The agents in the status bar: who is connected and the last call, in
/// words, and when the last call known of was (`()` before the first look).
share type AgentsShown = { connected: String, doing: String, seen_ms: Int | () }

/// A message to `update`: a key's action, a task's answer, a timer's
/// tick, or one of Heddle's own (`resize`, `resumed`).
share type Message = {
    tag: String,
    arg: Any,
    result: Any,
    error: Any,
    key: Any,
    source: Any,
    // where a click landed in the node, from its top left
    at: (Int, Int) | (),
}

/// One row of a panel. `kind` says which fields it has: `item`, `quote`
/// and `todo` an `id`; `story` the ids and sources it gathers; `group`
/// and `divider` their `text`.
share type Row = {
    kind: String,
    id: String,
    text: String,
    count: Int | (),
    rank: Int,
    is_new: Bool,
    ids: [String],
    sources: Int,
    // on a topic, that only the article mentions it
    in_text: Bool,
    // what a row of the Markets panel's other tabs shows: a symbol's
    // values by column, a sector's widest move, a filing, a release
    data: Any,
}

/// What the reader shows: an article's page or a story's comments.
share type Reader = {
    kind: String,
    item_id: String,
    item: Item,
    lines: [ReaderLine],
    top: Int,
    current: Int,
    folded: [Int],
    comments: [Comment],
    document: Document | (),
    loading: Bool,
    // the newest comment when the thread was last read, or `()` on the
    // first read: those after it are new
    new_after: Int | (),
    error: String | (),
    return_mode: String,
    story: Any,
}

/// One line the reader shows, laid out to fit its column: a line of a
/// page (its `style`), or in a discussion a comment's header or text
/// (`comment` its index, -1 for the story's own text). `indent` is the
/// cells before a comment's line, its depth's.
share type ReaderLine = { text: String, style: String, comment: Int, is_header: Bool, depth: Int, indent: Int }

/// The text behind an item, kept in memory and in the store.
share type Reading = { item_id: String, kind: String, value: Any, fetched_at: Int, source: String }

/// A step `u` takes back: what a list was before.
share type UndoStep = { kind: String, before: Any, favourites_before: [String] | () }

/// An alert that went off: its words, the symbol, the price and when.
share type FiredAlert = { words: String, symbol: String, price: Float, time: Int, by_day: Bool, while_closed: Bool, found_at: Int }

/// The time given to a to-do: its minutes, the seconds passed, when the
/// clock was last read (`()` while it waits for the first reading), and
/// the note selected.
share type WorkTimer = { todo_id: String, minutes: Int, passed: Int, clock_at: Int | (), is_running: Bool, is_over: Bool, note_at: Int }

/// A Hacker News search shown in place of a tab: the words asked and
/// the story ids found, in rank order.
share type Search = { query: String, ids: [Int] }

/// How the Markets list is ordered within its groups: `"custom"` (the
/// order the symbols were added and the stars were moved into),
/// `"change"` (the day's biggest move up first) or `"name"`.
share let MARKET_SORTS = ["custom", "change", "name"]

/// The opening mark while it plays: the frame it is on.
share type Splash = { frame: Int }

/// A key that starts a sequence, and whether what may follow it shows.
share type Prefix = { chord: String, is_shown: Bool }

/// The dashboard's whole state.
share type Model = {
    config: Config,
    now: Int,
    offsets: Map<String, Int>,
    size: (Int, Int),
    items: Map<String, Item>,
    hn_lists: Map<String, [Int]>,
    hn_tab: String,
    search: Search | (),
    feeds: [StoredFeed],
    feed_folder: String,
    quotes: Map<String, Quote>,
    watchlist: [String],
    alerts: [QuoteAlert],
    alerts_met: [String],
    quote_range: String,
    // each symbol's quote over a range longer than a day, by `chart_key`
    charts: Map<String, Quote>,
    // the chart keys being fetched, and those that failed with why
    chart_loading: [String],
    chart_errors: Map<String, String>,
    // the point the chart's cursor is on, or `()` with no cursor
    chart_cursor: Int | (),
    // a symbol's page: how its chart is drawn and the data behind it
    market: MarketPage,
    market_sort: String,
    // the Markets panel's tab: "list", "overview", "table", "filings" or
    // a screen's ("screen:cheap"); the table's order, the screens saved,
    // and what the rows of a tab but the list were worked out from
    market_tab: String,
    table_sort: { column: String, is_reversed: Bool },
    screens: [Screen],
    market_rows_key: Any,
    // Today: its tab ("brief", "agenda" or "weather"), the Agenda's span
    // and a day in it (`()`: today), and what its rows were worked out from
    today_tab: String,
    agenda_span: String,
    agenda_day: Int | (),
    page_rows_key: Any,
    // the places added with :weather, the feeds starred, and the alerts
    // that went off, the latest first
    weather_places: [String],
    starred_feeds: [String],
    alerts_fired: [FiredAlert],
    // when the alerts were last checked before this start, until the time
    // in between has been looked up; whether it is being, and how often
    alerts_since: Int | (),
    alerts_asking: Bool,
    alerts_tries: Int,
    // the meetings of the calendars (tui/calendar.ol), what was told of
    // them and of the day's to-dos, and whether ohmen's window is in
    // front (`()` until the terminal says)
    meetings: [Meeting],
    // each story's newest comment and its count when last read (tui/reader.ol)
    comments_seen: Map<String, Map>,
    reminded: { meetings: [String], todo_day: Int },
    in_front: Bool | (),
    // Topics (tui/page_topics.ol): the tab, the topic open, when it was
    // last open before this, the industries, the notes by topic and when
    // each was looked at
    topics_tab: String,
    topic_name: String | (),
    topic_since: Int,
    // the items whose article mentions each topic, by its name, and what
    // that was worked out from
    topic_texts: Map<String, [String]>,
    topic_texts_key: Any,
    industries: [Topic],
    topic_notes: Map<String, [TopicNote]>,
    topic_looked: Map<String, Int>,
    // Saved (tui/page_saved.ol): what is kept about each item, the part
    // shown, and the articles being counted and tried already
    library: Map<String, LibraryEntry>,
    saved_show: String,
    measuring: [String],
    measure_tried: [String],
    // the paragraph picked in the reader to highlight
    marking: Int | (),
    // the System view's samples, history, table and dialogs
    system: SystemState,
    // the columns' shares (thousandths) where a gutter was dragged, by
    // layout and column count
    splits: Map<String, [Int]>,
    // a gutter being dragged: which, and when it last moved (ms)
    resizing: Map | (),
    // the actions menu while it is open: its title and entries
    menu: Map | (),
    // the row under the pointer: its place (a panel, or the System
    // page) and index
    hover: Map | (),
    // the search box while it is open (tui/find.ol's FindBox)
    find_box: Map | (),
    // the commands while they are open (tui/command_box.ol)
    command_box: Map | (),
    // the page of the help in a window too small for a tab, of how many
    help_page: Int,
    help_pages: Int,
    // the searches kept, the latest first
    searches: [String],
    // the theme chosen (config.toml's `theme`), what Heddle draws in now
    // (the chosen one, or the gallery's while it previews one), the
    // gallery while it is open, and the palettes in ~/.config/ohmen/themes
    theme_name: String,
    look: Map,
    gallery: Map | (),
    custom_themes: [Palette],
    // the list of views while they are chosen (tui/view_editor.ol's
    // ViewChoices), and the setup while it is open (tui/setup.ol's Setup)
    view_choices: Map | (),
    setup: Map | (),
    // the tab of the help on screen (tui/help.ol), or `()` while closed
    help: String | (),
    // Heddle's overlay while it is open: `"palette"`
    overlay: String | (),
    // the first key of a sequence while the second is awaited
    // (tui/prefix.ol), and how many were begun
    prefix: Prefix | (),
    prefix_count: Int,
    // the card of the tour on screen, or `()`
    tour: Int | (),
    todos: [Todo],
    // the to-dos as the clock last ticked, and the store's
    // `outside_writes` they were read at (tui/todo_look.ol)
    todos_ticked: [Todo],
    todos_writes: Int | (),
    // the agents using ohmen (tui/agents_shown.ol)
    agents: AgentsShown,
    // the notes and what is being written (tui/notebook.ol)
    notebook: Notebook,
    // the timer on a to-do, or `()`
    work: WorkTimer | (),
    weather: Weather | (),
    keywords: [String],
    slots: Map<String, Slot>,
    running: [String],
    failures: Map<String, String>,
    refreshed: Map<String, Int>,
    looked: Map<String, Int>,
    mode: String,
    layout: String,
    focus: String,
    selected: Map<String, Any>,
    // the filter's input while it is open
    filter: Map | (),
    filters: Map<String, String>,
    // the command line's input while it is open
    command: Map | (),
    // what the command line is for: a to-do's id, `"symbol"`, or `()` for a command
    command_purpose: String | (),
    reader: Reader | (),
    undo: [UndoStep],
    notice: String,
    // what a screen reader was last told (tui/spoken.ol)
    spoken: Map,
    rows: Map<String, [Row]>,
    at: Map<String, Int>,
    tops: Map<String, Int>,
    headline_words: Map<String, [String]>,
    feed_links: Map<String, String>,
    headline_key: String,
    detail_symbol: String | (),
    chart_symbol: String | (),
    favourites: [String],
    splash: Splash | (),
    history: History,
    quote_problems: Map<String, String>,
    symbol_choices: [Any],
    symbol_at: Int,
    symbol_query: String,
    symbol_pending: Any,
    discussions: Map<String, Any>,
    discussion_order: [String],
    recent: [Any],
    recent_at: Int,
    unread: Map<String, Any>,
    readings: Map<String, Reading>,
    reading_order: [String],
    prefetch_tried: [String],
    prefetching: Map<String, String>,
}

/// The panels, in the order they start in.
share let PANELS = ["notebook", "hn", "headlines", "feeds", "markets", "todos", "system"]

/// The pages that are a list over the whole window, as a panel zoomed:
/// the mode, the focus and the key of their rows are all the page's name.
share let PAGES = ["today", "topics"]

/// Is `mode` one of them?
share fn is_page(mode: String) -> Bool = contains(PAGES, mode)

/// Each panel's title.
share let PANEL_TITLES = #{ "notebook": "Notebook", "hn": "Hacker News", "headlines": "Headlines", "feeds": "Feeds", "markets": "Markets", "todos": "To-dos", "system": "System", "today": "Today", "topics": "Topics" }

/// The view key of a panel's list: what takes the focus.
share fn panel_key(panel: String) -> String = "panel:" + panel

/// What has the focus where `model` is, with no dialog or input open.
share fn home_key(model: Model) -> String = match model.mode {
    "system" => "system:page",
    "detail" => "detail",
    "notebook" => if model.notebook.editor == () => "panel:notebook" else => "note:" + model.notebook.editor.part,
    "reader" => "reader",
    "work" => "work",
    "recent" => "recent",
    _ => panel_key(model.focus),
}

/// The panel a view key belongs to, or `()`.
share fn panel_of_key(key: Any) -> String | () = {
    if key == () || !str.starts_with(show(key), "panel:") => return ()
    let name = str.substring(show(key), 6, str.length(show(key)))
    if contains(PANELS + PAGES, name) => name else => ()
}

// Row kinds a selection can rest on; the others (a group's heading, a
// divider) are skipped over.
let SELECTABLE_KINDS = ["item", "story", "quote", "todo", "filing", "event", "alert", "place", "topic", "company", "topic_note", "saved", "highlight", "symbol_note", "notebook_note", "linked_note", "meeting"]
let SECONDS_A_MINUTE = 60
let SECONDS_A_DAY = 86400

/// The first model, from what main.ol read before the first frame:
/// `boot` has `config`, `now`, `items`, `lists`, `feeds`, `quotes`,
/// `todos`, `meta` (`looked`, `alerts`, `keywords`, `watchlist`), and
/// `offsets` (each clock zone's offset from UTC).
share fn new_model(boot: Boot) -> Model = {
    let config = boot.config
    let meta = boot.meta ?? #{}
    let lists = boot.lists ?? #{}
    let theme_name = if is_theme(config.theme, boot.themes ?? []) => config.theme else => "auto"
    let model = {
        config: config,
        now: boot.now,
        offsets: boot.offsets ?? #{ "local": 0 },
        size: (120, 40),
        items: fold(boot.items ?? [], #{}, (items, item) => map_set(items, item.id, item)),
        hn_lists: fold(map_keys(lists), #{}, (by_tab, tab) => map_set(by_tab, tab, lists[tab].ids)),
        hn_tab: first(config.hn.tabs) ?? "top",
        search: (),
        feeds: boot.feeds ?? [],
        feed_folder: "",
        quotes: fold(map_keys(boot.quotes ?? #{}), #{}, (kept, symbol) => map_set(kept, symbol, with_quote_defaults(boot.quotes[symbol]))),
        watchlist: meta.watchlist ?? config.markets.watchlist,
        alerts: meta.alerts ?? [],
        // one that went off lately does not go off again as ohmen starts
        alerts_met: map(filter(meta.alerts_fired ?? [], (fired) => (fired.found_at ?? fired.time) > boot.now - SECONDS_A_DAY), (fired) => fired.words),
        quote_range: "1d",
        charts: #{},
        chart_loading: [],
        chart_errors: #{},
        chart_cursor: (),
        market: new_market_page(meta.market_views ?? #{}, notes_by_name(boot.notes ?? [], "symbol")),
        market_sort: meta.market_sort ?? "custom",
        market_tab: "list",
        table_sort: meta.table_sort ?? { column: "", is_reversed: false },
        screens: meta.screens ?? [],
        market_rows_key: (),
        today_tab: "brief",
        agenda_span: "week",
        agenda_day: (),
        page_rows_key: (),
        weather_places: meta.weather_places ?? [],
        starred_feeds: meta.starred_feeds ?? [],
        alerts_fired: meta.alerts_fired ?? [],
        alerts_since: meta.alerts_checked_at,
        meetings: meta.meetings ?? [],
        comments_seen: meta.comments_seen ?? #{},
        reminded: { meetings: [], todo_day: meta.todo_day_told ?? 0 },
        in_front: (),
        alerts_asking: false,
        alerts_tries: 0,
        topics_tab: "topics",
        topic_name: (),
        topic_since: 0,
        topic_texts: #{},
        topic_texts_key: (),
        industries: meta.topics ?? FIRST_INDUSTRIES,
        topic_notes: notes_by_name(boot.notes ?? [], "topic"),
        topic_looked: meta.topic_looked ?? #{},
        library: meta.library ?? #{},
        saved_show: "all",
        measuring: [],
        measure_tried: [],
        marking: (),
        system: new_system_state(meta.process_sort ?? "cpu"),
        splits: meta.splits ?? #{},
        resizing: (),
        menu: (),
        hover: (),
        find_box: (),
        command_box: (),
        help_page: 0,
        help_pages: 1,
        searches: meta.searches ?? [],
        theme_name: theme_name,
        look: look_of(theme_name, boot.themes ?? []),
        gallery: (),
        custom_themes: boot.themes ?? [],
        view_choices: (),
        setup: (),
        help: (),
        overlay: (),
        prefix: (),
        prefix_count: 0,
        tour: (),
        todos: boot.todos ?? [],
        todos_ticked: boot.todos ?? [],
        todos_writes: (),
        agents: { connected: "", doing: "", seen_ms: () },
        notebook: new_notebook(boot.notes ?? []),
        work: (),
        weather: meta.weather,
        keywords: col.unique(config.watch.keywords + (meta.keywords ?? [])),
        slots: first_slots(config, lists, boot.feeds ?? [], boot.quotes ?? #{}, boot.now),
        running: [],
        failures: #{},
        refreshed: initial_refresh_times(lists, boot.feeds ?? [], boot.quotes ?? #{}),
        looked: meta.looked ?? #{},
        mode: "dashboard",
        layout: config.layout,
        focus: "hn",
        selected: #{},
        filter: (),
        filters: #{},
        command: (),
        command_purpose: (),
        reader: (),
        undo: [],
        // A wrong setting is named until the next notice replaces it.
        notice: boot.config_problem ?? "",
        spoken: { place: "", lines: [], notice: "" },
        rows: #{},
        at: #{},
        headline_words: #{},
        feed_links: #{},
        headline_key: "",
        detail_symbol: (),
        chart_symbol: meta.chart_symbol,
        favourites: meta.favourites ?? config.markets.favourites ?? [],
        splash: (),
        history: new_history(),
        quote_problems: #{},
        symbol_choices: [],
        symbol_at: 0,
        symbol_query: "",
        symbol_pending: (),
        discussions: #{},
        discussion_order: [],
        recent: [],
        recent_at: 0,
        unread: #{},
        tops: #{},
        readings: #{},
        reading_order: [],
        prefetch_tried: [],
        prefetching: #{},
    }
    with_rows(model)
}

/// The slots of the schedule: one per source, each due when what the
/// store has is older than its pace.
share fn first_slots(config: Config, lists: Map<String, StoredList>, feeds: [StoredFeed], quotes: Map<String, Quote>, now: Int) -> Map<String, Slot> = {
    let hn_fetched = fold(map_values(lists), 0, (latest, list) => max(latest, list.fetched_at))
    let quotes_fetched = fold(map_values(quotes), 0, (latest, quote) => max(latest, quote.fetched_at ?? 0))
    let feed_due = fold(feeds, now + config.feeds.refresh_minutes * SECONDS_A_MINUTE, (soonest, feed) => min(soonest, feed.next_at))
    #{
        "hn": slot_due_after(config.hn.refresh_minutes * SECONDS_A_MINUTE, hn_fetched),
        "feeds": { ...new_slot(config.feeds.refresh_minutes * SECONDS_A_MINUTE), next_at: feed_due },
        "quotes": slot_due_after(config.markets.refresh_seconds, quotes_fetched),
        "weather": new_slot(config.weather.refresh_minutes * SECONDS_A_MINUTE),
        "zones": new_slot(3600),
        "calendars": new_slot(30 * SECONDS_A_MINUTE),
    }
}

let SECONDS_AN_HOUR = 3600

// How often the headlines are ranked again with nothing new.
let HEADLINE_CLOCK_SECONDS = 300

/// `model` with every panel's rows worked out again, and each panel's
/// selection kept on the thing it was on.
share fn with_rows(unworded: Model) -> Model = {
    let model = with_feed_links(with_headline_words(unworded))
    let rows = #{
        "hn": hn_rows(model),
        "headlines": if model.headline_key == headline_key(model) => model.rows.headlines ?? [] else => headline_rows(model),
        "feeds": feed_rows(model),
        // the other tabs' rows are worked out by tui/market_lists.ol
        "markets": if model.market_tab == "list" => market_rows(model) else => model.rows.markets ?? [],
        "todos": todo_rows(model),
        "notebook": notebook_rows(model),
        // The System panel is a summary, not a list; its view has its own table.
        "system": [],
        // a page's are worked out by its own file
        "today": model.rows.today ?? [],
        "topics": model.rows.topics ?? [],
    }
    let mut at = #{}
    for panel in PANELS + PAGES {
        at = map_set(at, panel, index_of_selection(rows[panel], model.selected[panel]))
    }
    let unread = #{
        "hn": count_unread(model, rows.hn),
        "feeds": count_unread(model, rows.feeds),
        "watched": count_watched(model),
        "folders": unread_by_folder(model),
    }
    { ...model, rows: rows, at: at, unread: unread, headline_key: headline_key(model) }
}

/// `model` with the Notebook's rows alone worked out again.
share fn with_notebook_rows(model: Model) -> Model = {
    let rows = notebook_rows(model)
    { ...model, rows: map_set(model.rows, "notebook", rows), at: map_set(model.at, "notebook", index_of_selection(rows, model.selected.notebook)) }
}

// The notes in their order, those that hold the filter's words.
fn notebook_rows(model: Model) -> [Row] =
    map(filter(model.notebook.notes, (note) => holds_words(note, model.filters.notebook ?? "")), (note) => { kind: "notebook_note", id: note.id, text: title_of(note) })

// What the headlines' rows depend on: the entries (how many, how many
// dismissed), the filter, the settings and the clock to five minutes.
// Ranking them is the dearest part of the rows, so they are worked out
// again only when this changes.
fn headline_key(model: Model) -> String = {
    let headline_ids = map_keys(model.headline_words)
    let dismissed = len(filter(headline_ids, (id) => (model.items[id] ?? { state: "" }).state == "dismissed"))
    show((len(headline_ids), dismissed, model.filters.headlines ?? "", model.now / HEADLINE_CLOCK_SECONDS, model.config.headlines))
}

/// The row a panel's selection is on, or `()` when it has none.
share fn selected_row(model: Model, panel: String) -> Row | () = {
    let rows = model.rows[panel] ?? []
    let index = model.at[panel] ?? 0
    if index >= 0 && index < len(rows) && contains(SELECTABLE_KINDS, rows[index].kind) => rows[index] else => ()
}

/// The symbol Markets' selection is on: a row's own, or whose filing it
/// is; `()` for neither.
share fn selected_symbol(model: Model) -> String | () = {
    let row = selected_row(model, "markets")
    if row == () => () else if row.kind == "filing" => row.text else => row.id
}

/// The row the Markets verbs act on: the symbol whose page is open, else
/// the selected one.
share fn market_row(model: Model) -> Row | () = if model.mode == "detail" => { kind: "quote", id: model.detail_symbol } else => selected_row(model, "markets")

/// The item a panel's selection is on (an HN story, a feed's entry, a
/// headline's lead), or `()`.
share fn selected_item(model: Model, panel: String) -> Item | () = {
    let row = selected_row(model, panel)
    if row == () || row.id == () => () else => model.items[row.id]
}

/// `model` with a panel's selection moved by `step` selectable rows
/// (`"top"`, `"bottom"`, or a number, a page being a number too).
share fn with_selection_moved(model: Model, panel: String, step: Int | String) -> Model = {
    let rows = model.rows[panel] ?? []
    let selectable = filter(0..len(rows), (index) => contains(SELECTABLE_KINDS, rows[index].kind))
    if len(selectable) == 0 => return model
    let current = model.at[panel] ?? 0
    let position = col.index_of(selectable, current) ?? 0
    let target = match step {
        "top" => 0,
        "bottom" => len(selectable) - 1,
        _ => clamp(position + step, 0, len(selectable) - 1),
    }
    with_selected_index(model, panel, selectable[target])
}

/// `model` with a panel's selection on row `index`.
share fn with_selected_index(model: Model, panel: String, index: Int) -> Model = {
    let rows = model.rows[panel] ?? []
    if index < 0 || index >= len(rows) => return model
    { ...model, selected: map_set(model.selected, panel, row_identity(rows[index])), at: map_set(model.at, panel, index) }
}

/// The unread items a panel shows.
share fn unread_count(model: Model, panel: String) -> Int = model.unread[panel] ?? 0

// Unread stories and entries that hold a watched word.
fn count_watched(model: Model) -> Int =
    if len(model.keywords) == 0 => 0
    else => len(filter(map_values(model.items), (item) => item.state == "unread" && (item.kind == "hn" || item.kind == "feed") && is_watched(model, item)))

fn count_unread(model: Model, rows: [Row]) -> Int =
    len(filter(rows, (row) => row.kind == "item" && is_unread(model.items[row.id] ?? { state: "read" })))

/// Today's day number where the reader is.
share fn today_of(model: Model) -> Int = local_day_number(model.now, model.offsets.local ?? 0)

/// Does the item's title hold one of the watched words or phrases?
share fn is_watched(model: Model, item: Item) -> Bool = {
    if len(model.keywords) == 0 => return false
    let text = title_text(item.title)
    any(model.keywords, (keyword) => has_words(text, keyword))
}

/// The feeds' folders, in the order the feeds were added.
share fn feed_folders(model: Model) -> [String] =
    col.unique(map(filter(model.feeds, (feed) => feed.kind == "feed"), (feed) => feed.folder)) |> filter((folder) => folder != "")

fn hn_rows(model: Model) -> [Row] = {
    let ids = if model.search != () => model.search.ids else => model.hn_lists[model.hn_tab] ?? []
    let looked = model.looked.hn ?? 0
    let mut rows = []
    for (index, id) in enumerate(ids) {
        let item = model.items["hn:" + to_string(id)]
        if item != () && item.state != "dismissed" && matches_filter(model, "hn", item) => {
            rows = rows + [{ kind: "item", id: item.id, rank: index + 1, is_new: looked > 0 && item.seen_at > looked }]
        }
    }
    rows
}

// An entry whose link is on the Hacker News list shown is left out of
// the feeds: it is read once, with its discussion.
fn feed_rows(model: Model) -> [Row] = {
    let folder = model.feed_folder
    let looked = model.looked.feeds ?? 0
    let on_hn = hn_links(model)
    let shown = map_values(model.items)
        |> filter((item) => item.kind == "feed" && item.state != "dismissed" && is_in_folder(item, folder) && matches_filter(model, "feeds", item))
        |> filter((item) => !map_has_key(on_hn, model.feed_links[item.id] ?? ""))
        |> newest_first
    let fresh = if looked == 0 => [] else => filter(shown, (item) => item.seen_at > looked)
    let earlier = if looked == 0 => shown else => filter(shown, (item) => item.seen_at <= looked)
    let item_row = (item) => { kind: "item", id: item.id }
    if len(fresh) == 0 || len(earlier) == 0 => map(shown, item_row)
    else => map(fresh, item_row) + [{ kind: "divider", text: "Seen before" }] + map(earlier, item_row)
}

fn is_in_folder(item: Item, folder: String) -> Bool = if folder == "" => !contains(SET_APART_FOLDERS, item.folder) else => item.folder == folder

// The links of the Hacker News stories shown, as a set.
fn hn_links(model: Model) -> Map<String, Bool> = {
    let ids = if model.search != () => model.search.ids else => model.hn_lists[model.hn_tab] ?? []
    fold(ids, #{}, (links, id) => {
        let item = model.items["hn:" + to_string(id)]
        if item == () || item.url == "" => links else => map_set(links, canonical_url(item.url), true)
    })
}

// Every feed entry's link without what does not change the page, worked
// out once an entry.
fn with_feed_links(model: Model) -> Model = {
    let known = model.feed_links
    let entries = filter(map_values(model.items), (item) => item.kind == "feed")
    let missing = filter(entries, (item) => !map_has_key(known, item.id))
    if len(missing) == 0 => return model
    { ...model, feed_links: fold(missing, known, (links, item) => map_set(links, item.id, canonical_url(item.url))) }
}

// Unread entries in each feed folder.
fn unread_by_folder(model: Model) -> Map<String, Int> =
    fold(map_values(model.items), #{}, (counts, item) =>
        if item.kind == "feed" && is_unread(item) => map_set(counts, item.folder, (counts[item.folder] ?? 0) + 1) else => counts)

// The telling words of every headline, worked out once an entry: they
// are most of what ranking the headlines costs.
fn with_headline_words(model: Model) -> Model = {
    let known = model.headline_words
    let oldest = model.now - HEADLINE_HOURS * SECONDS_AN_HOUR
    let headlines = filter(map_values(model.items), (item) => item.kind == "headline" && item.time >= oldest)
    let missing = filter(headlines, (item) => !map_has_key(known, item.id))
    if len(missing) == 0 && len(map_keys(known)) == len(headlines) => return model
    let kept = if len(map_keys(known)) == len(headlines) - len(missing) => known else => #{}
    let words = fold(if len(map_keys(kept)) == 0 => headlines else => missing, kept, (by_id, item) => map_set(by_id, item.id, telling_words(item.title)))
    { ...model, headline_words: words }
}

fn headline_rows(model: Model) -> [Row] = {
    if !model.config.headlines.enabled => return []
    let headlines = filter(map_values(model.items), (item) => item.kind == "headline" && matches_filter(model, "headlines", item))
    let words_of = (item) => model.headline_words[item.id] ?? telling_words(item.title)
    flatten(map(headlines_by_group(headlines, model.now, model.config.headlines.stories_a_group, words_of), (grouped) =>
        [{ kind: "group", text: grouped.group }] + map(grouped.stories, (story) => {
            kind: "story",
            id: story.lead.id,
            ids: map(story.items, (item) => item.id),
            sources: len(story.sources),
        })))
}

/// The key a chart of `symbol` over `range` is kept under.
share fn chart_key(symbol: String, range: String) -> String = symbol + " " + range

/// The quote `symbol`'s chart shows over `range`: the day's quote for a
/// day (fetched on its own when the symbol is not on the watchlist), else
/// the one fetched for the range, or `()`.
share fn chart_quote(model: Model, symbol: String | (), range: String) -> Quote | () =
    if symbol == () => ()
    else if range == "1d" => model.quotes[symbol] ?? model.charts[chart_key(symbol, range)]
    else => model.charts[chart_key(symbol, range)]

// The starred symbols under "Favourites", the rest under "Watchlist",
// each group in the order the sort says; a group with no symbols is left
// out.
fn market_rows(model: Model) -> [Row] = {
    let favourites = filter(model.favourites ?? [], (symbol) => contains(model.watchlist, symbol))
    let others = filter(model.watchlist, (symbol) => !contains(favourites, symbol))
    let group = (title, symbols) => if len(symbols) == 0 => [] else => [{ kind: "group", text: title, count: len(symbols) }] + map(sorted_symbols(model, symbols), (symbol) => { kind: "quote", id: symbol })
    group("Favourites", favourites) + group("Watchlist", others)
}

fn sorted_symbols(model: Model, symbols: [String]) -> [String] = match model.market_sort {
    "change" => col.sort_by(symbols, (symbol) => 0.0 - ((model.quotes[symbol] ?? { change_percent: 0.0 }).change_percent ?? 0.0)),
    "name" => col.sort_by(symbols, (symbol) => str.to_lower((model.quotes[symbol] ?? { name: symbol }).name ?? symbol)),
    _ => symbols,
}

fn todo_rows(model: Model) -> [Row] = {
    let today = today_of(model)
    let mut rows = []
    for bucket in TODO_BUCKETS {
        let todos = filter(todos_in_bucket(model.todos, bucket, today), (todo) => matches_text(model, "todos", todo.title + " " + str.join(todo.tags, " ")))
        if len(todos) > 0 => {
            rows = rows + [{ kind: "group", text: bucket_title(bucket), count: len(todos) }]
            rows = rows + map(todos, (todo) => { kind: "todo", id: todo.id })
        }
    }
    rows
}

fn bucket_title(bucket: String) -> String = match bucket {
    "today" => "Today",
    "upcoming" => "Upcoming",
    _ => "Someday",
}

fn matches_filter(model: Model, panel: String, item: Item) -> Bool = matches_text(model, panel, item.title + " " + item.source)

fn matches_text(model: Model, panel: String, text: String) -> Bool = {
    let wanted = model.filters[panel] ?? ""
    wanted == "" || str.contains(str.to_lower(text), str.to_lower(wanted))
}

fn row_identity(row: Row) -> String = row.id ?? row.text ?? ""

/// Where a list's selection is: on the row it was on, else the first.
share fn index_of_selection(rows: [Row], identity: String | ()) -> Int = {
    if identity != () => {
        for (index, row) in enumerate(rows) {
            if row_identity(row) == identity && contains(SELECTABLE_KINDS, row.kind) => return index
        }
    }
    for (index, row) in enumerate(rows) {
        if contains(SELECTABLE_KINDS, row.kind) => return index
    }
    0
}

fn slot_due_after(every: Int, fetched_at: Int) -> Slot = { ...new_slot(every), next_at: if fetched_at == 0 => 0 else => fetched_at + every }

fn initial_refresh_times(lists: Map<String, StoredList>, feeds: [StoredFeed], quotes: Map<String, Quote>) -> Map<String, Int> = {
    let hn_fetched = fold(map_values(lists), 0, (latest, list) => max(latest, list.fetched_at))
    let feeds_fetched = fold(feeds, 0, (latest, feed) => max(latest, feed.fetched_at))
    let quotes_fetched = fold(map_values(quotes), 0, (latest, quote) => max(latest, quote.fetched_at ?? 0))
    fold(map_keys(lists), #{ "hn": hn_fetched, "feeds": feeds_fetched, "quotes": quotes_fetched }, (all, tab) => map_set(all, "hn:" + tab, lists[tab].fetched_at))
}
