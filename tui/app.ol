//! app: ohmen as a Heddle program. `ohmen_program(boot)` takes what
//! main.ol read before the first frame (the cache, the settings, the
//! clock) and answers the program: the first model, an arm for every
//! message, the subscriptions (a tick that drives the one scheduler, the
//! settings file watched) and the view.
//!
//! Fetching and writing are effects: a fetcher runs on a task with the
//! store and a `get` from `boot`, and answers with what it fetched; the
//! model takes it in and the panels' rows are worked out again. With no
//! store in `boot` (a test) nothing is written, and a test answers the
//! fetchers' tags itself.

use heddle { task, cmd, clipboard, quit, focus, after, every, watch_file, read_file, input_state, input_edit, input_value }
use core.item { Item, merge_fetched_item, item_with_state }
use core.hn { hn_id_of, discussion_url, visible_comments, thread_lines, next_top_level, previous_top_level }
use core.html { document_lines, html_to_document, html_to_plain_text }
use core.store { load_summary, save_item_states, save_todo, delete_todo, save_meta, save_feed, remove_feed, new_stored_feed, save_items }
use core.todo { parse_todo, todo_toggled, todo_to_typed, todo_from_item }
use core.schedule { slot_after_success, slot_after_failure, due_names, new_slot, slot_with_pace }
use core.providers.quotes { parse_alert, alert_words, is_alert_met, QUOTE_RANGES }
use core.config { config_from_text, wants_weather }
use fetch.hacker_news { fetch_hn_tab, fetch_discussion, fetch_hn_search }
use fetch.feeds { refresh_feeds, fetch_article }
use fetch.markets { fetch_quotes, fetch_weather, zone_offsets }
use tui.model { PANELS, PANEL_TITLES, new_model, with_rows, selected_row, selected_item, with_selection_moved, panel_key, panel_of_key, feed_folders }
use tui.view { draw_ohmen, layout_panels, reader_measure, reader_body_rows, LEAST_SIZE }
use tui.keys { OHMEN_KEYS }
use tui.theme { theme_named }

/// How often the scheduler looks at the clock.
share let TICK_MS = 15000

let NOTICE_MS = 5000
let SECONDS_A_MINUTE = 60
let SECONDS_AN_HOUR = 3600
// An article's summary shorter than this is a teaser: the page itself
// is fetched for the reader.
let LEAST_SUMMARY_CHARACTERS = 600
let MOST_UNDO_STEPS = 50
let YAHOO_QUOTE_PAGE = "https://finance.yahoo.com/quote/"

/// The program for `boot`: `{ config, config_path, now, items, lists,
/// feeds, quotes, todos, meta, offsets, store, get }`.
share fn ohmen_program(boot) = {
    name: "ohmen",
    mode: "fullscreen",
    init: (args) => start(boot),
    update: (model, message) => update(boot, model, message),
    view: draw_ohmen,
    subscriptions: (model) => subscriptions(boot, model),
    keys: OHMEN_KEYS,
    theme: theme_named(boot.config.theme),
    min_size: LEAST_SIZE,
    runtime_messages: true,
    handles: HANDLED_TAGS,
}

// Every tag `update` answers: the keys' and the effects'.
let HANDLED_TAGS = [
    "move", "page", "read", "open", "save", "dismiss", "make_todo", "copy", "mark", "toggle", "tab",
    "reader.move", "reader.page", "reader.edge", "reader.thread", "reader.fold", "reader.switch", "reader.link", "back",
    "input.enter", "input.escape", "focus_panel", "filter.start", "filter.edit", "command.open", "command.edit",
    "todo.add", "todo.edit", "refresh", "undo", "zoom", "layout.next", "quit", "quit.saved",
    "tick", "now", "hn.fetched", "feeds.fetched", "quotes.fetched", "weather.fetched", "zones.fetched",
    "discussion.fetched", "article.fetched", "summary.loaded", "search.fetched", "detail.fetched", "stored", "opened", "copied",
    "notice.clear", "config.changed", "config.read", "heddle.resize", "heddle.focused", "heddle.terminal_focus",
]

fn start(boot) = {
    let model = new_model(boot)
    let (scheduled, effects) = due_effects(boot, model)
    (scheduled, effects + [focus(panel_key(model.focus))])
}

fn subscriptions(boot, model) = {
    let ticking = [every(TICK_MS, "tick")]
    if boot.config_path == () => ticking else => ticking + [watch_file(boot.config_path, "config.changed")]
}

fn update(boot, model, message) = match message.tag {
    "move" => (with_selection_moved(model, model.focus, message.arg), []),
    "page" => (with_selection_moved(model, model.focus, message.arg * page_rows(model)), []),
    "read" => read_selected(boot, model),
    "open" => open_current(boot, model),
    "save" => toggle_saved(boot, model),
    "dismiss" => dismiss_selected(boot, model),
    "make_todo" => make_todo_from_current(boot, model),
    "copy" => copy_current(model),
    "mark" => toggle_read(boot, model),
    "toggle" => if model.focus == "todos" => toggle_todo_done(boot, model) else => (with_selection_moved(model, model.focus, page_rows(model)), []),
    "tab" => step_tab(boot, model, message.arg),
    "reader.move" => (move_in_reader(model, message.arg), []),
    "reader.page" => (scroll_reader(model, message.arg * reader_body_rows(model)), []),
    "reader.edge" => (scroll_reader(model, if message.arg == "top" => -1000000 else => 1000000), []),
    "reader.thread" => (step_thread(model, message.arg), []),
    "reader.fold" => (toggle_fold(model), []),
    "reader.switch" => switch_reader(boot, model),
    "reader.link" => open_link(boot, model, message.arg),
    "back" => go_back(model),
    "input.enter" => if model.command != () => run_command_line(boot, model) else => keep_filter(model),
    "input.escape" => if model.command != () => close_command_line(model) else => clear_filter(model),
    "focus_panel" => focus_panel(model, message.arg),
    "filter.start" => start_filter(model),
    "filter.edit" => edit_filter(model, message.arg),
    "command.open" => open_command_line(model, "", ()),
    "command.edit" => ({ ...model, command: input_edit(model.command, message.arg) }, []),
    "todo.add" => open_command_line(model, "add ", ()),
    "todo.edit" => edit_selected_todo(model),
    "refresh" => refresh_everything(boot, model),
    "undo" => undo_last(boot, model),
    "zoom" => ({ ...model, mode: if model.mode == "zoom" => "dashboard" else => "zoom" }, [focus(panel_key(model.focus))]),
    "layout.next" => switch_layout(model, next_in(["overview", "reading", "markets", "focus"], model.layout)),
    "quit" => quit_after_saving(boot, model),
    "quit.saved" => (model, [quit()]),
    "tick" => (model, [task("now", read_clock)]),
    "now" => on_clock(boot, model, message.result),
    "hn.fetched" => on_hn_fetched(boot, model, message),
    "feeds.fetched" => on_feeds_fetched(model, message),
    "quotes.fetched" => on_quotes_fetched(model, message),
    "weather.fetched" => on_weather_fetched(boot, model, message),
    "zones.fetched" => on_zones_fetched(model, message),
    "discussion.fetched" => on_discussion_fetched(model, message),
    "article.fetched" => on_article_fetched(model, message),
    "summary.loaded" => on_summary_loaded(boot, model, message),
    "search.fetched" => on_search_fetched(model, message),
    "detail.fetched" => on_detail_fetched(model, message),
    "stored" => (if message.error == () => model else => with_notice_text(model, "could not save: " + show(message.error)), []),
    "opened" => (if message.error == () => model else => with_notice_text(model, "could not open the link: " + show(message.error)), []),
    "copied" => with_notice(model, if message.error == () => "Copied the link" else => "Could not copy: " + show(message.error)),
    "notice.clear" => ({ ...model, notice: "" }, []),
    "config.changed" => (model, if boot.config_path == () => [] else => [read_file("config.read", boot.config_path)]),
    "config.read" => on_config_read(boot, model, message),
    "heddle.resize" => (with_reader_lines({ ...model, size: message.arg }), []),
    "heddle.focused" => on_focus_moved(boot, model, message.key),
    _ => (model, []),
}

// ── reading the list ─────────────────────────────────────────────────

fn page_rows(model) = max(1, model.size[1] / 2)

fn read_selected(boot, model) = match model.focus {
    "todos" => {
        let todo = selected_todo(model)
        if todo == () => (model, [])
        else if todo.link != "" && model.items[todo.link] != () => open_reader(boot, model, model.items[todo.link])
        else => edit_selected_todo(model)
    },
    "markets" => switch_layout(model, "markets"),
    _ => {
        let item = selected_item(model, model.focus)
        if item == () => (model, []) else => open_reader(boot, model, item)
    },
}

fn open_current(boot, model) = {
    if model.focus == "markets" && model.mode != "reader" => {
        let row = selected_row(model, "markets")
        return if row == () => (model, []) else => (model, [open_url_effect(model, YAHOO_QUOTE_PAGE + row.id)])
    }
    let item = current_item(model)
    if item == () => return (model, [])
    let url = if model.focus == "todos" && model.mode != "reader" => (selected_todo(model) ?? { url: "" }).url else => item.url
    if url == "" => return (model, [])
    let (read_model, effects) = with_states(boot, model, [item.id], (known) => if known.state == "unread" => "read" else => known.state, false)
    (read_model, effects + [open_url_effect(model, url)])
}

fn open_url_effect(model, url) = {
    let opener = if model.config.open_command != "" => str.words(model.config.open_command)
        else if os.os_type() == "macos" => ["open"]
        else => ["xdg-open"]
    cmd("opened", opener + [url], { timeout_ms: 10000 })
}

fn copy_current(model) = {
    let item = current_item(model)
    let url = if item != () => item.url
        else if model.focus == "markets" && selected_row(model, "markets") != () => YAHOO_QUOTE_PAGE + selected_row(model, "markets").id
        else => ""
    if url == "" => (model, []) else => (model, [clipboard(url, "copied")])
}

// The item the verbs act on: the reader's when it is open, else the
// focused panel's selection (a to-do's linked item).
fn current_item(model) = {
    if model.mode == "reader" && model.reader != () => return model.items[model.reader.item_id] ?? model.reader.item
    if model.focus == "todos" => {
        let todo = selected_todo(model)
        return if todo == () => () else => (model.items[todo.link] ?? (if todo.url == "" => () else => { id: todo.id, url: todo.url, title: todo.title, state: "read" }))
    }
    selected_item(model, model.focus)
}

fn selected_ids(model) = {
    let row = selected_row(model, model.focus)
    if model.mode == "reader" && model.reader != () => [model.reader.item_id]
    else if row == () => []
    else if row.ids != () => row.ids
    else if row.id != () && model.items[row.id] != () => [row.id]
    else => []
}

fn toggle_saved(boot, model) = {
    let ids = selected_ids(model)
    if len(ids) == 0 => return (model, [])
    let saving = (model.items[ids[0]] ?? { state: "" }).state != "saved"
    let (changed, effects) = with_states(boot, model, ids, (known) => if saving => "saved" else => "read", true)
    let (noticed, notice_effects) = with_notice(changed, if saving => "Saved" else => "Unsaved")
    (noticed, effects + notice_effects)
}

fn toggle_read(boot, model) = {
    let ids = selected_ids(model)
    if len(ids) == 0 => return (model, [])
    let marking_read = (model.items[ids[0]] ?? { state: "" }).state == "unread"
    with_states(boot, model, ids, (known) => if marking_read => "read" else => "unread", true)
}

fn dismiss_selected(boot, model) = match model.focus {
    "todos" => toggle_todo_done(boot, model),
    "markets" => {
        let row = selected_row(model, "markets")
        if row == () => (model, [])
        else => {
            let remembered = with_undo(model, { kind: "watchlist", before: model.watchlist })
            set_watchlist(boot, remembered, filter(model.watchlist, (symbol) => symbol != row.id), `Removed ${row.id} · u to undo`)
        }
    },
    _ => {
        let ids = selected_ids(model)
        if len(ids) == 0 => (model, [])
        else => {
            let (changed, effects) = with_states(boot, model, ids, (known) => "dismissed", true)
            let (noticed, notice_effects) = with_notice(changed, "Dismissed · u to undo")
            (noticed, effects + notice_effects)
        }
    },
}

// `model` with the items' states set by `state_of(item)`, written to the
// store, and (with `undoable`) the old states kept for `u`.
fn with_states(boot, model, ids, state_of, undoable) = {
    let known_ids = filter(ids, (id) => model.items[id] != ())
    if len(known_ids) == 0 => return (model, [])
    let before = fold(known_ids, #{}, (states, id) => map_set(states, id, model.items[id].state))
    let items = fold(known_ids, model.items, (all, id) => map_set(all, id, item_with_state(all[id], state_of(all[id]))))
    let changed = with_rows({ ...model, items: items })
    let remembered = if undoable => with_undo(changed, { kind: "states", before: before }) else => changed
    let by_state = group_ids_by_state(known_ids, items)
    let writes = map(map_keys(by_state), (state) => store_effect(boot, (store) => save_item_states(store, by_state[state], state)))
    // An item only a search found is not in the store yet: write it first.
    let searched = filter(known_ids, (id) => items[id].folder == "search")
    let search_writes = if len(searched) == 0 => [] else => store_effect(boot, (store) => save_items(store, map(searched, (id) => items[id])))
    (remembered, search_writes + flatten(writes))
}

fn group_ids_by_state(ids, items) = fold(ids, #{}, (groups, id) => map_set(groups, items[id].state, (groups[items[id].state] ?? []) + [id]))

// ── to-dos ───────────────────────────────────────────────────────────

fn selected_todo(model) = {
    let row = selected_row(model, "todos")
    if row == () => () else => first(filter(model.todos, (todo) => todo.id == row.id))
}

fn toggle_todo_done(boot, model) = {
    let todo = selected_todo(model)
    if todo == () => return (model, [])
    let toggled = todo_toggled(todo, model.now)
    let remembered = with_undo(model, { kind: "todos", before: model.todos })
    let changed = with_rows({ ...remembered, todos: map(model.todos, (each) => if each.id == todo.id => toggled else => each) })
    let (noticed, effects) = with_notice(changed, if toggled.done_at > 0 => `Done: ${todo.title} · u to undo` else => `Open again: ${todo.title}`)
    (noticed, effects + store_effect(boot, (store) => save_todo(store, toggled)))
}

fn make_todo_from_current(boot, model) = {
    let item = current_item(model)
    if item == () || model.focus == "todos" && model.mode != "reader" => return (model, [])
    let todo = todo_from_item(item, 0, model.now * 1000 + len(model.todos))
    let remembered = with_undo(model, { kind: "todos", before: model.todos })
    let changed = with_rows({ ...remembered, todos: model.todos + [todo] })
    let (noticed, effects) = with_notice(changed, "Made a to-do · u to undo")
    (noticed, effects + store_effect(boot, (store) => save_todo(store, todo)))
}

fn edit_selected_todo(model) = {
    if model.focus != "todos" => return (model, [])
    let todo = selected_todo(model)
    if todo == () => (model, []) else => open_command_line(model, "edit " + todo_to_typed(todo), todo.id)
}

fn add_todo(boot, model, typed) = match parse_todo(typed, today_number(model), model.now * 1000 + len(model.todos)) {
    Err(why) => with_notice(model, why),
    Ok(todo) => {
        let remembered = with_undo(model, { kind: "todos", before: model.todos })
        let changed = with_rows({ ...remembered, todos: model.todos + [todo] })
        let (noticed, effects) = with_notice(changed, `Added: ${todo.title}`)
        (noticed, effects + store_effect(boot, (store) => save_todo(store, todo)))
    },
}

fn replace_todo(boot, model, id, typed) = {
    let old = first(filter(model.todos, (todo) => todo.id == id))
    if old == () => return (model, [])
    match parse_todo(typed, today_number(model), 0) {
        Err(why) => with_notice(model, why),
        Ok(parsed) => {
            let todo = { ...old, title: parsed.title, due: parsed.due, priority: parsed.priority, tags: parsed.tags }
            let remembered = with_undo(model, { kind: "todos", before: model.todos })
            let changed = with_rows({ ...remembered, todos: map(model.todos, (each) => if each.id == id => todo else => each) })
            (changed, store_effect(boot, (store) => save_todo(store, todo)))
        },
    }
}

fn today_number(model) = (model.now + (model.offsets.local ?? 0)) / 86400

// ── tabs, panels, layouts ────────────────────────────────────────────

fn step_tab(boot, model, step) = match model.focus {
    "hn" => {
        let tabs = model.config.hn.tabs
        let tab = if model.search != () => model.hn_tab else => next_in(tabs, model.hn_tab, step)
        let switched = with_rows({ ...model, hn_tab: tab, search: () })
        let fetched_at = model.refreshed["hn:" + tab] ?? 0
        if fetched_at + model.config.hn.refresh_minutes * SECONDS_A_MINUTE > model.now || contains(model.running, "hn") => (switched, [])
        else => ({ ...switched, running: switched.running + ["hn"] }, [hn_effect(boot, switched, tab)])
    },
    "feeds" => {
        let folders = [""] + feed_folders(model)
        (with_rows({ ...model, feed_folder: next_in(folders, model.feed_folder, step) }), [])
    },
    "markets" => {
        let range = next_in(QUOTE_RANGES, model.quote_range, step)
        let row = selected_row(model, "markets")
        let changed = { ...model, quote_range: range, detail: () }
        if row == () || range == "1d" => (changed, [])
        else => (changed, [task("detail.fetched", () => fetch_quotes((), boot.get, [row.id], model.now, range), { key: "detail" })])
    },
    _ => (model, []),
}

fn focus_panel(model, panel) = {
    let shown = if model.mode == "zoom" || model.size[0] < 100 => PANELS else => layout_panels(model.layout)
    if !contains(shown, panel) => return switch_layout({ ...model, focus: panel }, "overview")
    ({ ...model, focus: panel }, [focus(panel_key(panel))])
}

fn switch_layout(model, layout) = {
    let panels = layout_panels(layout)
    let panel = if contains(panels, model.focus) => model.focus else => first(panels) ?? "hn"
    ({ ...model, layout: layout, mode: "dashboard", focus: panel }, [focus(panel_key(panel))])
}

fn on_focus_moved(boot, model, key) = {
    let panel = panel_of_key(key)
    if panel == () || panel == model.focus => return (model, [])
    // Leaving a panel is looking at it: what arrives after is new.
    let looked = map_set(model.looked, model.focus, model.now)
    let changed = { ...model, focus: panel, looked: looked }
    (changed, store_effect(boot, (store) => save_meta(store, "looked", looked)))
}

fn go_back(model) = match model.mode {
    "reader" => ({ ...model, mode: model.reader.return_mode ?? "dashboard", reader: () }, [focus(panel_key(model.focus))]),
    "zoom" => ({ ...model, mode: "dashboard" }, [focus(panel_key(model.focus))]),
    _ => clear_filter(model),
}

// ── filter and command line ──────────────────────────────────────────

fn start_filter(model) = {
    if model.mode == "reader" => return (model, [])
    ({ ...model, filter: input_state(model.filters[model.focus] ?? "") }, [focus("filter")])
}

fn edit_filter(model, edit) = {
    let state = input_edit(model.filter, edit)
    (with_rows({ ...model, filter: state, filters: map_set(model.filters, model.focus, input_value(state)) }), [])
}

fn keep_filter(model) = ({ ...model, filter: () }, [focus(panel_key(model.focus))])

fn clear_filter(model) = (with_rows({ ...model, filter: (), filters: map_set(model.filters, model.focus, "") }), [focus(panel_key(model.focus))])

fn open_command_line(model, text_value, purpose) = ({ ...model, command: input_state(text_value), command_purpose: purpose }, [focus("command")])

fn close_command_line(model) = ({ ...model, command: (), command_purpose: () }, [focus(if model.mode == "reader" => "reader" else => panel_key(model.focus))])

fn run_command_line(boot, model) = {
    let typed = str.trim(input_value(model.command))
    let purpose = model.command_purpose
    let (closed, close_effects) = close_command_line(model)
    let (done, effects) = if purpose != () => replace_todo(boot, closed, purpose, strip_word(typed, "edit")) else => run_command(boot, closed, typed)
    (done, close_effects + effects)
}

// The commands `:` takes.
fn run_command(boot, model, typed) = {
    let words = str.words(typed)
    let verb = str.to_lower(first(words) ?? "")
    let rest = str.join(skip(words, 1), " ")
    match verb {
        "" => (model, []),
        "hn" => if rest == "" => (with_rows({ ...model, search: () }), [])
            else => ({ ...model, running: col.unique(model.running + ["search"]) }, [task("search.fetched", () => fetch_hn_search(boot.get, rest, model.now), { key: "search" })]),
        "add" => add_todo(boot, model, rest),
        "edit" => edit_selected_todo(model),
        "watch" => add_watch(boot, model, rest),
        "unwatch" => remove_watch(boot, model, rest),
        "quote" => change_watchlist(boot, model, skip(words, 1)),
        "feed" => change_feeds(boot, model, skip(words, 1)),
        "layout" => if contains(["overview", "reading", "markets", "focus"], rest) => switch_layout(model, rest) else => with_notice(model, "layouts: overview, reading, markets, focus"),
        "refresh" => refresh_everything(boot, model),
        "open" => open_link(boot, model, unwrap_or(str.parse_int(rest), 0)),
        "q" => quit_after_saving(boot, model),
        "quit" => quit_after_saving(boot, model),
        _ => with_notice(model, `${verb}? try hn, add, watch, unwatch, quote, feed, layout, refresh, open, quit`),
    }
}

fn add_watch(boot, model, words) = {
    if words == "" => return with_notice(model, "watch a word (:watch rust) or a price (:watch NVDA move 5%)")
    if len(str.words(words)) == 1 => {
        let keywords = col.unique(model.keywords + [str.to_lower(words)])
        let changed = with_rows({ ...model, keywords: keywords })
        let (noticed, effects) = with_notice(changed, `Watching for "${words}"`)
        return (noticed, effects + store_effect(boot, (store) => save_meta(store, "keywords", keywords)))
    }
    match parse_alert(words) {
        Err(why) => with_notice(model, why),
        Ok(alert) => {
            let alerts = filter(model.alerts, (existing) => existing != alert) + [alert]
            let (noticed, effects) = with_notice({ ...model, alerts: alerts }, `Alert set: ${alert_words(alert)}`)
            (noticed, effects + store_effect(boot, (store) => save_meta(store, "alerts", alerts)))
        },
    }
}

fn remove_watch(boot, model, words) = {
    let lowered = str.to_lower(words)
    let keywords = filter(model.keywords, (keyword) => keyword != lowered)
    let alerts = filter(model.alerts, (alert) => str.to_lower(alert.symbol) != lowered && str.to_lower(alert_words(alert)) != lowered)
    let changed = with_rows({ ...model, keywords: keywords, alerts: alerts })
    let (noticed, effects) = with_notice(changed, `Stopped watching ${words}`)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "keywords", keywords)) + store_effect(boot, (store) => save_meta(store, "alerts", alerts)))
}

fn change_watchlist(boot, model, words) = {
    let action = str.to_lower(first(words) ?? "")
    let symbols = map(skip(words, 1), str.to_upper)
    if len(symbols) == 0 => return with_notice(model, ":quote add AAPL  or  :quote remove AAPL")
    let remembered = with_undo(model, { kind: "watchlist", before: model.watchlist })
    match action {
        "add" => {
            let (changed, effects) = set_watchlist(boot, remembered, col.unique(model.watchlist + symbols), `Added ${str.join(symbols, ", ")}`)
            (changed, effects + [quotes_effect(boot, changed, symbols)])
        },
        "remove" => set_watchlist(boot, remembered, filter(model.watchlist, (symbol) => !contains(symbols, symbol)), `Removed ${str.join(symbols, ", ")}`),
        _ => with_notice(model, ":quote add AAPL  or  :quote remove AAPL"),
    }
}

fn set_watchlist(boot, model, watchlist, words) = {
    let changed = with_rows({ ...model, watchlist: watchlist })
    let (noticed, effects) = with_notice(changed, words)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "watchlist", watchlist)))
}

fn change_feeds(boot, model, words) = {
    let action = str.to_lower(first(words) ?? "")
    match action {
        "add" => {
            if len(words) < 2 => return with_notice(model, ":feed add <url> [folder]")
            let feed = new_stored_feed({ url: words[1], folder: str.join(skip(words, 2), " ") })
            let changed = { ...model, feeds: filter(model.feeds, (known) => known.url != feed.url) + [feed], running: col.unique(model.running + ["feeds"]) }
            let (noticed, effects) = with_notice(changed, `Following ${words[1]}`)
            (noticed, effects + store_effect(boot, (store) => save_feed(store, feed)) + [
                task("feeds.fetched", () => refresh_feeds(boot.store, boot.get, [feed], model.config.feeds.refresh_minutes * SECONDS_A_MINUTE, model.now), { key: "feeds:" + feed.url }),
            ])
        },
        "remove" => {
            let item = selected_item(model, "feeds")
            let target = if len(words) > 1 => words[1] else if item == () => "" else => feed_url_of(item.id)
            if target == "" => return with_notice(model, ":feed remove <url>, or select one of its entries")
            let items = fold(map_keys(model.items), model.items, (all, id) => if str.starts_with(id, "feed:" + target + "#") && all[id].state != "saved" => map_remove(all, id) else => all)
            let changed = with_rows({ ...model, feeds: filter(model.feeds, (feed) => feed.url != target), items: items })
            let (noticed, effects) = with_notice(changed, `Stopped following ${target}`)
            (noticed, effects + store_effect(boot, (store) => remove_feed(store, target)))
        },
        _ => with_notice(model, ":feed add <url> [folder]  or  :feed remove [url]"),
    }
}

fn feed_url_of(item_id) = {
    let without_prefix = str.substring(item_id, 5, str.length(item_id))
    first(str.split(without_prefix, "#")) ?? ""
}

// ── the reader ───────────────────────────────────────────────────────

fn open_reader(boot, model, item) = {
    let kind = if item.kind == "hn" => "discussion" else => "article"
    let (read_model, effects) = with_states(boot, model, [item.id], (known) => if known.state == "unread" => "read" else => known.state, false)
    let reader = {
        kind: kind, item_id: item.id, item: item, lines: [], top: 0, current: 0,
        comments: [], folded: [], document: (), loading: true, error: (), return_mode: model.mode,
    }
    let opened = { ...read_model, mode: "reader", reader: reader, command: (), filter: () }
    let (loaded, load_effects) = load_reader(boot, opened)
    (loaded, effects + load_effects + [focus("reader")])
}

fn load_reader(boot, model) = {
    let reader = model.reader
    let item = model.items[reader.item_id] ?? reader.item
    // Items come from the store without their summaries; the reader asks
    // for the one it shows.
    if item.summary == "" && boot.store != () && reader.summary_asked != true => {
        let asking = { ...model, reader: { ...reader, summary_asked: true, loading: true } }
        return (asking, [task("summary.loaded", () => Ok({ id: item.id, summary: load_summary(boot.store, item.id) }), { key: "reader" })])
    }
    if reader.kind == "discussion" => {
        let id = hn_id_of(item.id)
        let story_text = if item.summary == "" => () else => html_to_document(item.summary)
        let waiting = with_reader_lines({ ...model, reader: { ...reader, document: story_text, loading: true } })
        return (waiting, [task("discussion.fetched", () => fetch_discussion(boot.get, id), { key: "reader" })])
    }
    let summary = html_to_document(item.summary)
    let summary_length = str.length(html_to_plain_text(item.summary))
    let shown = with_reader_lines({ ...model, reader: { ...reader, document: summary, loading: summary_length < LEAST_SUMMARY_CHARACTERS } })
    if summary_length >= LEAST_SUMMARY_CHARACTERS || item.url == "" => (shown, [])
    else => (shown, [task("article.fetched", () => fetch_article(boot.get, item.url), { key: "reader" })])
}

fn switch_reader(boot, model) = {
    let reader = model.reader
    if reader == () => return (model, [])
    let item = model.items[reader.item_id] ?? reader.item
    if item.kind != "hn" => return (model, [])
    let kind = if reader.kind == "discussion" => "article" else => "discussion"
    if kind == "article" => {
        let switched = with_reader_lines({ ...model, reader: { ...reader, kind: "article", document: (), lines: [], top: 0, loading: true, error: () } })
        return (switched, [task("article.fetched", () => fetch_article(boot.get, item.url), { key: "reader" })])
    }
    load_reader(boot, { ...model, reader: { ...reader, kind: "discussion", top: 0, current: 0, lines: [], loading: true, error: () } })
}

// `model` with the reader's lines laid out again at the window's width.
fn with_reader_lines(model) = {
    let reader = model.reader
    if reader == () => return model
    let measure = reader_measure(model.size[0])
    let document_part = if reader.document == () => [] else => document_lines(reader.document, measure)
    let lines = if reader.kind == "discussion" => {
        let comments = visible_comments(reader.comments, reader.folded)
        let story_part = if len(document_part) == 0 => [] else => map(document_part, (line) => { ...line, comment: -1, is_header: false, depth: 0 }) + [{ text: "", style: "fg", comment: -1, is_header: false, depth: 0 }]
        story_part + thread_lines(comments, reader.folded, measure, model.now)
    } else => document_part
    { ...model, reader: { ...reader, lines: lines } }
}

fn move_in_reader(model, step) = {
    let reader = model.reader
    if reader == () => return model
    if reader.kind != "discussion" || len(reader.comments) == 0 => return scroll_reader(model, step)
    let comments = visible_comments(reader.comments, reader.folded)
    let current = clamp(reader.current + step, 0, max(0, len(comments) - 1))
    show_comment({ ...model, reader: { ...reader, current: current } })
}

fn step_thread(model, step) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return model
    let comments = visible_comments(reader.comments, reader.folded)
    if len(comments) == 0 => return model
    let current = if step > 0 => next_top_level(comments, reader.current) else => previous_top_level(comments, reader.current)
    show_comment({ ...model, reader: { ...reader, current: current } })
}

fn toggle_fold(model) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return model
    let comments = visible_comments(reader.comments, reader.folded)
    if reader.current >= len(comments) => return model
    let comment = comments[reader.current]
    let folded = if contains(reader.folded, comment.id) => filter(reader.folded, (id) => id != comment.id) else => reader.folded + [comment.id]
    show_comment(with_reader_lines({ ...model, reader: { ...reader, folded: folded } }))
}

// Scroll so the current comment's header is on screen, a few lines
// below the top when the reader had to move.
fn show_comment(model) = {
    let reader = model.reader
    let header_line = first(filter(0..len(reader.lines), (index) => reader.lines[index].is_header && reader.lines[index].comment == reader.current)) ?? 0
    let rows = reader_body_rows(model)
    let top = if header_line < reader.top || header_line >= reader.top + rows - 2 => max(0, header_line - 2) else => reader.top
    { ...model, reader: { ...reader, top: top } }
}

fn scroll_reader(model, step) = {
    let reader = model.reader
    if reader == () => return model
    let most = max(0, len(reader.lines) - reader_body_rows(model))
    { ...model, reader: { ...reader, top: clamp(reader.top + step, 0, most) } }
}

fn open_link(boot, model, number) = {
    let reader = model.reader
    if reader == () || reader.document == () => return (model, [])
    let links = reader.document.links
    if number < 1 || number > len(links) => with_notice(model, `There is no link ${number}`)
    else => (model, [open_url_effect(model, links[number - 1])])
}

fn on_discussion_fetched(model, message) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return (model, [])
    match fetched_value(message, ["comments"]) {
        Err(why) => ({ ...model, reader: { ...reader, loading: false, error: why } }, []),
        Ok(answer) => (with_reader_lines({ ...model, reader: { ...reader, comments: answer.comments, loading: false, error: () } }), []),
    }
}

fn on_article_fetched(model, message) = {
    let reader = model.reader
    if reader == () || reader.kind != "article" => return (model, [])
    match fetched_value(message, ["document"]) {
        Err(why) => ({ ...model, reader: { ...reader, loading: false, error: why } }, []),
        Ok(answer) => {
            let known_length = if reader.document == () => 0 else => len(reader.document.blocks)
            let better = len(answer.document.blocks) > known_length
            (with_reader_lines({ ...model, reader: { ...reader, document: if better => answer.document else => reader.document, loading: false, error: () } }), [])
        },
    }
}

fn on_summary_loaded(boot, model, message) = {
    let reader = model.reader
    let answer = match fetched_value(message, ["id", "summary"]) { Ok(value) => value, Err(why) => { id: (), summary: "" } }
    if reader == () || answer.id != reader.item_id => return (model, [])
    let item = model.items[answer.id]
    let items = if item == () || answer.summary == "" => model.items else => map_set(model.items, answer.id, { ...item, summary: answer.summary })
    load_reader(boot, { ...model, items: items })
}

// ── fetching ─────────────────────────────────────────────────────────

fn read_clock() = time.now_ms() / 1000

fn on_clock(boot, model, now) = {
    if typeof(now) != "Int" => return (model, [])
    due_effects(boot, { ...model, now: now })
}

// Everything the schedule says is due at the model's moment, marked
// running so it is not started twice.
fn due_effects(boot, model) = {
    let due = filter(due_names(model.slots, model.now), (name) => !contains(model.running, name))
    let mut running = model.running
    let mut effects = []
    for name in due {
        let wanted = source_effects(boot, model, name)
        if len(wanted) > 0 => {
            running = running + [name]
            effects = effects + wanted
        }
    }
    ({ ...model, running: running }, effects)
}

fn source_effects(boot, model, name) = match name {
    "hn" => [hn_effect(boot, model, model.hn_tab)],
    "feeds" => {
        let due = filter(model.feeds, (feed) => feed.next_at <= model.now && (feed.kind == "feed" || model.config.headlines.enabled))
        let kinds = col.unique(map(due, (feed) => feed.kind))
        map(kinds, (kind) => {
            let every = if kind == "headline" => model.config.headlines.refresh_minutes else => model.config.feeds.refresh_minutes
            let feeds = filter(due, (feed) => feed.kind == kind)
            task("feeds.fetched", () => refresh_feeds(boot.store, boot.get, feeds, every * SECONDS_A_MINUTE, model.now), { key: "feeds:" + kind })
        })
    },
    "quotes" => if len(model.watchlist) == 0 => [] else => [quotes_effect(boot, model, model.watchlist)],
    "weather" => if !wants_weather(model.config) => [] else => {
        let place = model.config.weather
        [task("weather.fetched", () => fetch_weather(boot.get, place.latitude, place.longitude, place.units, model.now), { key: "weather" })]
    },
    "zones" => {
        let zones = map(model.config.clocks, (clock) => clock.zone)
        [task("zones.fetched", () => zone_offsets(zones), { key: "zones" })]
    },
    _ => [],
}

fn hn_effect(boot, model, tab) = {
    let count = model.config.hn.stories
    task("hn.fetched", () => fetch_hn_tab(boot.store, boot.get, tab, count, model.now), { key: "hn" })
}

fn quotes_effect(boot, model, symbols) = task("quotes.fetched", () => fetch_quotes(boot.store, boot.get, symbols, model.now), { key: "quotes:" + str.join(symbols, ",") })

fn refresh_everything(boot, model) = {
    let slots = fold(map_keys(model.slots), model.slots, (all, name) => map_set(all, name, { ...all[name], next_at: 0 }))
    let feeds = map(model.feeds, (feed) => { ...feed, next_at: 0 })
    let (scheduled, effects) = due_effects(boot, { ...model, slots: slots, feeds: feeds })
    let (noticed, notice_effects) = with_notice(scheduled, if len(effects) == 0 => "Already refreshing" else => "Refreshing")
    (noticed, effects + notice_effects)
}

// A task's answer as a Result: its value (itself a Result from a
// fetcher), or the error the task raised.
// A fetcher's answer, or why there is none. `fields` are what the answer
// must carry: anything else (a fetcher that changed, a bad stub) is an
// error the panel shows, never a raise.
fn fetched_value(message, fields: [String] = []) = {
    if message.error != () => return Err(show(message.error))
    let value = match message.result {
        Ok(inner) => inner,
        Err(why) => return Err(show(why)),
        inner => inner,
    }
    if len(fields) > 0 && !has_fields(value, fields) => return Err("the answer was not understood")
    Ok(value)
}

fn has_fields(value, fields: [String]) =
    typeof(value) == "Object" && all(fields, (field) => map_has_key(value, field))

fn on_hn_fetched(boot, model, message) = {
    let running = filter(model.running, (name) => name != "hn")
    match fetched_value(message, ["tab", "ids", "stories"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "hn", slot_after_failure(model.slots.hn, "hn", model.now)), failures: map_set(model.failures, "Hacker News", why) }, []),
        Ok(answer) => {
            let items = fold(answer.stories, model.items, (all, story) => map_set(all, story.id, merge_fetched_item(all[story.id], story)))
            let changed = {
                ...model,
                items: items,
                hn_lists: map_set(model.hn_lists, answer.tab, answer.ids),
                running: running,
                slots: map_set(model.slots, "hn", slot_after_success(model.slots.hn, "hn", model.now)),
                failures: map_remove(model.failures, "Hacker News"),
                refreshed: map_set(map_set(model.refreshed, "hn", model.now), "hn:" + answer.tab, model.now),
            }
            (with_rows(changed), [])
        },
    }
}

fn on_feeds_fetched(model, message) = {
    let running = filter(model.running, (name) => name != "feeds")
    match fetched_value(message, ["feeds", "items", "failures"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "feeds", slot_after_failure(model.slots.feeds, "feeds", model.now)), failures: map_set(model.failures, "Feeds", why) }, []),
        Ok(answer) => {
            let by_url = fold(answer.feeds, #{}, (all, feed) => map_set(all, feed.url, feed))
            let feeds = map(model.feeds, (feed) => by_url[feed.url] ?? feed)
            let items = fold(answer.items, model.items, (all, item) => map_set(all, item.id, merge_fetched_item(all[item.id], item)))
            let failed_titles = map(filter(feeds, (feed) => feed.failures > 0), (feed) => "feed " + (if feed.title == "" => feed.url else => feed.title))
            let failures = fold(failed_titles, filter_failures(model.failures, (name) => !str.starts_with(name, "feed ") && name != "Feeds"), (all, name) => map_set(all, name, "failing"))
            let next_due = fold(feeds, model.now + model.config.feeds.refresh_minutes * SECONDS_A_MINUTE, (soonest, feed) => min(soonest, feed.next_at))
            let changed = {
                ...model,
                feeds: feeds,
                items: items,
                running: running,
                failures: failures,
                slots: map_set(model.slots, "feeds", { ...model.slots.feeds, failures: 0, next_at: next_due }),
                refreshed: map_set(model.refreshed, "feeds", model.now),
            }
            (with_rows(changed), [])
        },
    }
}

fn on_quotes_fetched(model, message) = {
    let running = filter(model.running, (name) => name != "quotes")
    match fetched_value(message, ["quotes"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "quotes", slot_after_failure(model.slots.quotes, "quotes", model.now)), failures: map_set(model.failures, "Markets", why) }, []),
        Ok(answer) => {
            let quotes = fold(answer.quotes, model.quotes, (all, quote) => map_set(all, quote.symbol, quote))
            let any_open = any(answer.quotes, (quote) => quote.market_state != "closed")
            let pace = if any_open || len(answer.quotes) == 0 => model.config.markets.refresh_seconds else => SECONDS_AN_HOUR
            let slot = slot_after_success({ ...model.slots.quotes, every: pace }, "quotes", model.now)
            let newly_met = filter(model.alerts, (alert) => quotes[alert.symbol] != () && is_alert_met(alert, quotes[alert.symbol]) && !contains(model.alerts_met, alert_words(alert)))
            let failures = if len(answer.failures) == 0 => map_remove(model.failures, "Markets") else => map_set(model.failures, "Markets", str.join(map(answer.failures, (pair) => pair[0]), ", ") + " failed")
            let changed = with_rows({
                ...model,
                quotes: quotes,
                running: running,
                slots: map_set(model.slots, "quotes", slot),
                failures: failures,
                alerts_met: model.alerts_met + map(newly_met, alert_words),
                refreshed: map_set(model.refreshed, "quotes", model.now),
            })
            if len(newly_met) == 0 => (changed, []) else => with_notice(changed, "Alert: " + str.join(map(newly_met, alert_words), "; "))
        },
    }
}

fn on_detail_fetched(model, message) = match fetched_value(message, ["quotes"]) {
    Ok(answer) if len(answer.quotes) > 0 => {
        let quote = answer.quotes[0]
        if quote.range != model.quote_range => (model, []) else => ({ ...model, detail: { symbol: quote.symbol, quote: quote } }, [])
    },
    _ => with_notice(model, "Could not fetch that range"),
}

fn on_weather_fetched(boot, model, message) = {
    let running = filter(model.running, (name) => name != "weather")
    match fetched_value(message, ["temperature"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "weather", slot_after_failure(model.slots.weather, "weather", model.now)), failures: map_set(model.failures, "Weather", why) }, []),
        Ok(weather) => (
            { ...model, weather: weather, running: running, slots: map_set(model.slots, "weather", slot_after_success(model.slots.weather, "weather", model.now)), failures: map_remove(model.failures, "Weather") },
            store_effect(boot, (store) => save_meta(store, "weather", weather))
        ),
    }
}

fn on_zones_fetched(model, message) = {
    let running = filter(model.running, (name) => name != "zones")
    let offsets = if message.error == () && typeof(message.result) == "Map" => map_merge(model.offsets, message.result) else => model.offsets
    ({ ...model, offsets: offsets, running: running, slots: map_set(model.slots, "zones", slot_after_success(model.slots.zones, "zones", model.now)) }, [])
}

fn on_search_fetched(model, message) = {
    let running = filter(model.running, (name) => name != "search")
    match fetched_value(message, ["query", "stories"]) {
        Err(why) => with_notice({ ...model, running: running }, "Search failed: " + why),
        Ok(answer) => {
            let items = fold(answer.stories, model.items, (all, story) => if all[story.id] == () => map_set(all, story.id, story) else => all)
            let ids = filter(map(answer.stories, (story) => hn_id_of(story.id)), (id) => id != ())
            let searched = with_rows({ ...model, items: items, search: { query: answer.query, ids: ids }, running: running, focus: "hn", selected: map_remove(model.selected, "hn") })
            (searched, [focus(panel_key("hn"))])
        },
    }
}

fn on_config_read(boot, model, message) = {
    if message.error != () => return with_notice(model, "could not read config.toml: " + show(message.error))
    match config_from_text(show(message.result)) {
        Err(why) => with_notice(model, why),
        Ok(config) => {
            let slots = model.slots
                |> map_set("hn", slot_with_pace(model.slots.hn, config.hn.refresh_minutes * SECONDS_A_MINUTE, model.now))
                |> map_set("quotes", slot_with_pace(model.slots.quotes, config.markets.refresh_seconds, model.now))
                |> map_set("weather", { ...slot_with_pace(model.slots.weather, config.weather.refresh_minutes * SECONDS_A_MINUTE, model.now), next_at: 0 })
                |> map_set("zones", { ...model.slots.zones, next_at: 0 })
            let changed = with_rows({ ...model, config: config, slots: slots, keywords: col.unique(config.watch.keywords + model.keywords) })
            let (scheduled, effects) = due_effects(boot, changed)
            let (noticed, notice_effects) = with_notice(scheduled, "Settings reloaded")
            (noticed, effects + notice_effects)
        },
    }
}

// ── undo, notices, the store ─────────────────────────────────────────

fn with_undo(model, step) = { ...model, undo: take([step] + model.undo, MOST_UNDO_STEPS) }

fn undo_last(boot, model) = {
    let step = first(model.undo)
    if step == () => return with_notice(model, "Nothing to undo")
    let rest = { ...model, undo: skip(model.undo, 1) }
    match step.kind {
        "states" => {
            let ids = map_keys(step.before)
            let items = fold(ids, rest.items, (all, id) => if all[id] == () => all else => map_set(all, id, { ...all[id], state: step.before[id] }))
            let by_state = group_ids_by_state(ids, items)
            let writes = map(map_keys(by_state), (state) => store_effect(boot, (store) => save_item_states(store, by_state[state], state)))
            let (noticed, effects) = with_notice(with_rows({ ...rest, items: items }), "Undone")
            (noticed, effects + flatten(writes))
        },
        "todos" => {
            let before_ids = map(step.before, (todo) => todo.id)
            let gone = filter(rest.todos, (todo) => !contains(before_ids, todo.id))
            let writes = map(step.before, (todo) => store_effect(boot, (store) => save_todo(store, todo))) + map(gone, (todo) => store_effect(boot, (store) => delete_todo(store, todo.id)))
            let (noticed, effects) = with_notice(with_rows({ ...rest, todos: step.before }), "Undone")
            (noticed, effects + flatten(writes))
        },
        "watchlist" => set_watchlist(boot, rest, step.before, "Undone"),
        _ => (rest, []),
    }
}

fn with_notice(model, words) = ({ ...model, notice: words }, [after(NOTICE_MS, { tag: "notice.clear" })])

fn with_notice_text(model, words) = { ...model, notice: words }

// A write to the store, on a task; nothing at all when there is no store.
fn store_effect(boot, write) = if boot.store == () => [] else => [task("stored", () => write(boot.store))]

fn quit_after_saving(boot, model) = {
    let looked = map_set(model.looked, model.focus, model.now)
    if boot.store == () => (model, [quit()])
    else => (model, [task("quit.saved", () => save_meta(boot.store, "looked", looked))])
}

fn filter_failures(failures, keep) = fold(map_keys(failures), #{}, (all, name) => if keep(name) => map_set(all, name, failures[name]) else => all)

fn next_in(values, current, step = 1) = {
    if len(values) == 0 => return current
    let index = col.index_of(values, current) ?? 0
    values[(index + step + len(values)) % len(values)]
}

fn strip_word(text_value, word) = if str.starts_with(text_value, word + " ") => str.substring(text_value, str.length(word) + 1, str.length(text_value)) else => text_value
