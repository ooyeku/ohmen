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

use tui.setup { open_setup, setup_focus, go_to_step, next_step, previous_step, leave_setup, resume_setup, keep_setup, drop_setup, edit_setup_box, search_setup_box, on_setup_found, move_in_setup, enter_setup_box, pick_choice, drop_picked, toggle_interest, choose_opening, choose_look }
use tui.view_editor { open_view_editor, close_view_editor, keep_views, move_in_views, toggle_view, shift_view, drag_view, click_view }
use tui.prefix { start_prefix, show_prefix, close_prefix, message_after_prefix, begin_pause }
use core.topics { title_text }
use core.library { entry_of }
use tui.highlights { HIGHLIGHT_NOTE, start_marking, move_marking, stop_marking, toggle_highlight, keep_highlight_note, picked_note }
use tui.page_saved { next_show, on_measured, selected_saved, toggle_finished, set_tags, with_end_noted, with_saved_measured, with_entry, export_saved }
use tui.page_topics { open_topics, step_topic, step_topics_tab, keep_industry, change_selected, start_topic_note, topic_note_at, is_topic_purpose, keep_topic_words, drop_selected, drop_topic, export_topic, with_topics, with_topics_rows, with_texts_asked, on_texts_found, open_topic_of_this }
use tui.page_today { open_today, pick_today_tab, step_today_tab, next_agenda_span, shift_agenda, change_places, drop_place, with_today_rows, dated_item }
use heddle { task, clipboard, quit, focus, after, every, watch_file, read_file, input_state, input_edit, input_value }
use core.feed { feed_asked_for }
use core.store { Todo, save_item_states, save_todo, delete_todo, save_meta, save_feed, remove_feed, new_stored_feed }
use core.item { Item }
use core.todo { parse_todo, todo_toggled, todo_to_typed, todo_from_item, todos_after_done }
use core.times { date_words }
use core.providers.quotes { parse_alert, alert_words }
use sources.hacker_news { fetch_hn_search }
use sources.feeds { refresh_feeds }
use tui.model { Boot, Model, Message, Row, PANELS, new_model, with_rows, selected_row, selected_item, with_selection_moved, with_selected_index, panel_key, panel_of_key, feed_folders, home_key, is_page, market_row }
use tui.view { draw_ohmen, reader_body_rows, panel_title, panel_tab_entries, LEAST_SIZE }
use tui.frame { TITLE_COLUMN, framed_row_width }
use heddle { text_width }
use tui.plan { layout_panels, with_tops, body_rows, offered_layouts }
use tui.keys { OHMEN_KEYS }
use tui.theme { theme_named, pinned_background }
use tui.common { SECONDS_A_MINUTE, YAHOO_QUOTE_PAGE, open_url_effect, with_states, group_ids_by_state, with_undo, with_notice, with_notice_text, store_effect, next_in, strip_word, fetched_value }
use tui.fetching { read_clock, on_clock, due_effects, hn_effect, refresh_everything, on_hn_fetched, on_feeds_fetched, on_quotes_fetched, on_weather_fetched, on_zones_fetched, on_search_fetched, on_config_read, quotes_effect }
use tui.reader { open_reader, retry_reading, switch_reader, with_reader_lines, move_in_reader, step_thread, toggle_fold, scroll_reader, open_link, on_reading_stored, on_reading_fetched, after_prefetch, read_page_at, step_new_comment }
use tui.readings { prefetch_after_rest, prefetch_after_refresh, selection_moved, prefetch_selected, prefetch_idle, on_prefetched }
use tui.watchlist { change_watchlist, set_watchlist, remove_selected_symbol, toggle_favourite, move_favourite, pin_chart, ask_for_symbol, edit_symbol_box, search_symbol_box, move_in_choices, add_from_symbol_box, close_symbol_box, on_symbols_found }
use tui.work_timer { work_todo, open_work, toggle_work, change_minutes, finish_work, with_time_passed, move_in_todo_notes, delete_todo_note, keep_todo_note, note_to_change, is_todo_note, NEW_TODO_NOTE }
use tui.navigation { with_place_recorded, has_back, step_history, open_recent, move_in_recent, go_to_recent, restore_place }
use tui.market_actions { open_market_page, leave_market_page, step_range, set_range, step_symbol, move_cursor, cycle_sort, on_chart_fetched, with_charts_loading, toggle_measure, cycle_style, toggle_log, toggle_events, cycle_study, toggle_yearly, cycle_peer_sort, alert_started, open_explanation, close_explanation }
use tui.market_filings { move_in_filings, selected_filing }
use tui.market_lists { pick_market_tab, step_market_tab, with_market_rows, sort_table, reverse_table, columns_command, choose_columns, change_screens, filing_item, with_filing_known, is_readable_filing, browse_filing }
use tui.market_table { column_at, is_table_shown }
use core.providers.filings { Filing }
use sources.net { with_access }
use tui.market_page { page_title, with_tab_lines }
use tui.help { focus_under, open_help, pick_help_tab, step_help_tab, step_help_page, with_help_pages, close_help, pick_help_view }
use tui.market_export { export_page, on_exported }
use tui.market_notes { start_symbol_note, selected_note, move_in_notes }
use tui.meetings { on_calendars_fetched }
use tui.story_notes { open_note_about, open_quick_note_here, with_noted_story_kept }
use agents.activity { activity_folder, call_log }
use tui.agents_shown { look_at_agents, on_agents_quiet, on_agents_read }
use tui.todo_look { look_at_todos, on_todos_read }
use tui.notebook { open_notebook, open_note, start_note, open_day_note, open_quick_note, close_quick_note, close_note, with_no_quick, with_editor_left, with_editors_fitted, edit_title, edit_body, go_to_part, other_part, on_note_focused, click_note, drag_note, scroll_note, pin_note, delete_note_with_id, restore_note, copy_note, text_in_selection, url_in_hand, note_in_hand, selected_note_of, toggle_link, save_typed, on_note_saved, on_notes_read, look_at_folder, quit_with_notes, problem_at_quit }
use core.note_files { notes_folder }
use core.notes { link_parts }
use tui.market_tabs { pick_page_tab, scroll_page }
use tui.market_chart { page_rows_shown }
use tui.market_compare { open_picker, close_picker, edit_picker, search_picker, on_picker_found, move_in_picker, choose_in_picker }
use tui.command_box { open_commands, edit_commands, move_in_commands, close_commands, message_chosen }
use tui.spoken { with_spoken }
use tui.alerts { on_missed_found }
use tui.market_needs { with_needs_asked, with_needs_forgotten, with_symbol_shown, on_market_fetched }
use tui.market_chart { with_drawing }
use tui.tour { open_tour, next_card, previous_card, close_tour }
use tui.system_actions { with_filter_applied, on_system_tick, on_system_sampled, on_iostat_line, on_system_slow, move_process_selection, shown_processes, selected_index, with_selected_at, sort_processes, toggle_tree, open_process_detail, on_process_detail, ask_to_stop, send_stop, on_signalled, close_system_dialog }
use tui.system_page { table_rows, rows_above_table, sort_at_column, has_threads }
use tui.plan { panel_sizes, list_rows_in }
use sources.machine { IOSTAT_ARGV, is_macos }
use heddle { stream, message_of }
use tui.gallery { open_gallery, move_in_gallery, choose_theme, close_gallery, set_theme }
use tui.find { open_find, close_find, edit_find, on_found, move_in_find, open_found, narrow_to_panel }
use tui.pointer { press_gutter, drag_gutter, reset_split, nudge_split, open_menu, close_menu, menu_entry }

/// The opening mark: frames and the time between them (11 × 40 ms).
share let SPLASH_FRAMES = 11
share let SPLASH_FRAME_MS = 40

/// How often the scheduler looks at the clock.
share let TICK_MS = 15000

// The timer on a to-do counts in seconds while it is on screen.
let WORK_TICK_MS = 1000

/// The program for `boot`: `{ config, config_path, now, items, lists,
/// feeds, quotes, todos, meta, offsets, store, get }`.
share fn ohmen_program(boot: Boot) -> Map = {
    name: "ohmen",
    mode: "fullscreen",
    init: (args) => start(boot),
    update: if boot.speaks == true => (model, message) => update_and_say(boot, model, message) else => (model, message) => update(boot, model, message),
    view: draw_ohmen,
    subscriptions: (model) => subscriptions(boot, model),
    keys: OHMEN_KEYS,
    theme: theme_named(boot.config.theme, boot.themes ?? []),
    background: pinned_background(boot.config.theme, boot.themes ?? []),
    // the theme chosen, or the one the gallery previews
    theme_of: (model) => model.look,
    min_size: LEAST_SIZE,
    runtime_messages: true,
    handles: HANDLED_TAGS,
}

// Every tag `update` answers: the keys' and the effects'.
let HANDLED_TAGS = [
    "move", "page", "read", "open", "save", "dismiss", "make_todo", "copy", "mark", "toggle", "tab",
    "reader.move", "reader.page", "reader.edge", "reader.thread", "reader.new", "reader.fold", "reader.switch", "reader.link", "back", "forward", "history.recent", "splash.frame", "splash.skip",
    "market.favourite", "market.move", "market.add", "market.remove", "market.pin", "market.sort", "feed.add",
    "range.step", "range.set", "symbol.step", "chart.cursor", "chart.measure", "chart.style", "chart.log", "chart.events", "chart.study", "chart.explain", "page.tab", "page.scroll", "page.page", "page.yearly", "peers.sort", "page.export", "page.exported", "prefix.start", "prefix.pause", "prefix.show", "prefix.key", "prefix.close", "setup.open", "setup.step", "setup.next", "setup.back", "setup.leave", "setup.resume", "setup.keep", "setup.drop", "setup.edit", "setup.query", "setup.found", "setup.move", "setup.enter", "setup.pick", "setup.drop_picked", "setup.toggle", "setup.opening", "setup.theme", "view.at", "help.view", "views.open", "views.move", "views.toggle", "views.shift", "views.drag", "views.pick", "views.keep", "views.close", "go", "topics.of_this", "topics.open", "topics.step", "topics.add", "topics.change", "topics.drop", "topics.note", "note.about", "notebook.open", "notebook.new", "note.quick", "note.day", "note.title", "note.type", "note.edit", "note.part", "note.close", "note.click", "note.drag", "note.wheel", "note.pin", "note.rename", "note.copy", "note.copied", "note.copy_or_quit", "note.follow", "note.link", "note.save", "note.saved", "notes.read", "notes.changed", "saved.show", "saved.measured", "mark.start", "mark.move", "mark.keep", "mark.note", "mark.stop", "today.open", "today.add", "today.drop", "agenda.span", "agenda.shift", "feed.star", "table.reverse", "table.columns", "screen.new", "filing.move", "filing.open", "filing.todo", "alert.new", "note.new", "note.change", "note.delete", "note.move", "picker.open", "picker.edit", "picker.query", "picker.found", "picker.move", "picker.choose", "picker.close", "panel.click", "tour.next", "tour.previous", "tour.close", "tour.open", "help.open", "help.tab", "help.step", "help.more", "help.close", "heddle.overlay",
    "system.open", "system.tick", "system.sampled", "system.slow", "system.iostat", "system.iostat.done", "system.move", "system.page", "system.sort", "system.tree",
    "system.detail", "system.detail.fetched", "system.stop", "system.stop.confirm", "system.signalled", "system.dialog.close", "system.click", "system.wheel", "dialog.close", "pointer.hover", "find.open", "find.edit", "find.found", "find.move", "find.pick", "find.narrow", "find.close", "commands.open", "commands.edit", "commands.move", "commands.run", "commands.close", "themes.open", "themes.move", "themes.pick", "themes.close", "menu.open", "menu.pick", "menu.close", "split", "split.drag", "symbols.found", "symbols.query", "choice.move", "config.saved",
    "input.enter", "input.escape", "filter.start", "filter.edit", "command.open", "command.edit",
    "todo.add", "todo.edit", "work.open", "work.tick", "work.toggle", "work.note", "work.note.change", "work.note.delete", "work.move", "work.minutes", "work.done", "refresh", "undo", "zoom", "layout.next", "quit", "quit.saved",
    "topics.texts", "alerts.missed", "tick", "now", "todos.read", "agents.changed", "agents.read", "agents.quiet", "hn.fetched", "feeds.fetched", "quotes.fetched", "weather.fetched", "zones.fetched", "calendars.fetched", "notified",
    "reading.stored", "reading.fetched", "reading.prefetched", "prefetch.rest", "prefetch.idle", "search.fetched", "detail.fetched", "market.fetched", "stored", "opened", "copied",
    "notice.clear", "config.changed", "config.read", "heddle.resize", "heddle.focused", "heddle.terminal_focus", "heddle.motion", "resumed",
]

// The fetches start at once; the mark plays over them when `boot`
// asks for it, and the panels take focus when it ends.
// A first run with a store opens the tour once the mark is over.
fn start(boot: Boot) -> (Model, [Map]) = {
    let first_run = boot.store != () && (boot.meta ?? #{}).tour_seen != true
    let fresh = { ...new_model(boot), tour: if first_run => 0 else => () }
    // Today is a page of its own, with the overview behind it.
    let model = if boot.config.layout == "today" => with_place_recorded(open_today({ ...fresh, layout: "overview" }, "brief")[0]) else => on_a_shown_panel(boot, fresh)
    let (scheduled, due) = due_effects(boot, if boot.setup == () => model else => start_in_setup(boot, model))
    let (looking, look_effects) = look_at_folder(boot, scheduled)
    let effects = due + look_effects + look_at_agents(boot)
    if boot.animate != true => return (looking, effects + [focus(first_focus(looking))])
    ({ ...looking, splash: { frame: 0 } }, effects + [focus("splash"), after(SPLASH_FRAME_MS, { tag: "splash.frame" })])
}

// The layout's own first panel when Hacker News isn't in it, or with
// every panel hidden the first view.
fn on_a_shown_panel(boot: Boot, model: Model) -> Model =
    if contains(layout_panels(model.layout, model.config.views), model.focus) => model else => switch_layout(boot, model, model.layout)[0]

// The setup's end: when it closed on choices kept, or on a first run
// either way, ohmen goes to the view it opens on, asks for what is due
// and says where the keys are.
fn after_setup(boot: Boot, before: Model, result: (Model, [Map])) -> (Model, [Map]) = {
    let (model, effects) = result
    if model.setup != () => return (model, effects)
    let is_kept = model.config != before.config || model.feeds != before.feeds || model.industries != before.industries
    if !before.setup.is_first && !is_kept => return (model, effects)
    let (landed, land_effects) = if model.config.layout == "today" => open_today({ ...model, layout: "overview" }, "brief") else => switch_layout(boot, model, model.config.layout)
    let (scheduled, due) = due_effects(boot, landed)
    let (noticed, notice_effects) = with_notice(scheduled, "Press ? for the keys")
    let new_symbols = filter(model.watchlist, (symbol) => !contains(before.watchlist, symbol))
    (noticed, effects + land_effects + due + notice_effects + (if len(new_symbols) == 0 => [] else => [quotes_effect(boot, noticed, new_symbols)]))
}

// The program opened on its setup. On a first run there is no topic
// either until an interest brings it, unless the store kept some.
fn start_in_setup(boot: Boot, model: Model) -> Model = {
    let is_first = boot.setup == "first"
    let bare = if is_first && (boot.meta ?? #{}).topics == () => { ...model, industries: [] } else => model
    open_setup(bare, is_first)[0]
}

// Enter on a symbol's note: it, in the Notebook.
fn open_symbol_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let note = selected_note(model)
    if note == () => (model, []) else => open_note(boot, model, note.id)
}

// d or x on a note: of the Notebook, or of the symbol whose page is open.
fn delete_chosen_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let note = if model.mode == "detail" => selected_note(model) else => selected_note_of(model)
    if note == () => (model, []) else => delete_note_with_id(boot, model, note.id)
}

// What a note is about opened: the story, the symbol's page, the topic;
// for a note about nothing the link it holds, in the browser.
fn follow_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    if model.notebook.quick != () => return with_notice(model, "Esc goes back to where you were")
    let note = note_in_hand(model)
    if note == () => return (model, [])
    let (kind, name) = link_parts(note.link)
    let item = model.items[name]
    let url = if note.url != "" => note.url else => url_in_hand(model)
    match kind {
        "symbol" => open_symbol(model, name),
        "topic" => open_topics(boot, model, "topic:" + name),
        "item" => if item != () => open_reader(boot, model, item) else if url == "" => with_notice(model, "That story is no longer kept") else => (model, [open_url_effect(model, url)]),
        _ => if url == "" => with_notice(model, "No link in this note") else => (model, [open_url_effect(model, url)]),
    }
}

// Quit with every note written; a second ctrl+c does not wait.
fn copy_or_quit(boot: Boot, model: Model) -> (Model, [Map]) = {
    if text_in_selection(model) != "" => copy_note(model)
    else if model.notebook.is_quitting => (model, [quit()])
    else => quit_after_saving(boot, model)
}

// A tab of a symbol's page scrolled, as far as its lines go.
fn scroll_tab(model: Model, rows: Int) -> (Model, [Map]) = scroll_page(model, rows, if model.market.view.tab == "chart" => 0 else => len(model.market.lines))

// What takes the focus when the dashboard first shows: the tour's card
// while it is open, else the focused panel.
fn first_focus(model: Model) -> String = if model.setup != () => setup_focus(model) else if model.tour != () => "tour:next" else => panel_key(model.focus)

// A frame of the opening mark, or its end. Nothing is scheduled after
// the last frame: once it is over it costs nothing.
fn step_splash(model: Model) -> (Model, [Map]) = {
    if model.splash == () => return (model, [])
    let frame = model.splash.frame + 1
    if frame >= SPLASH_FRAMES => end_splash(model)
    else => ({ ...model, splash: { frame: frame } }, [after(SPLASH_FRAME_MS, { tag: "splash.frame" })])
}

fn end_splash(model: Model) -> (Model, [Map]) = ({ ...model, splash: () }, [focus(first_focus(model))])

fn subscriptions(boot: Boot, model: Model) -> [Map] = {
    let seconds = if model.mode == "work" && model.work != () && model.work.is_running => [every(WORK_TICK_MS, "work.tick")] else => []
    let ticking = [every(TICK_MS, "tick")] + seconds + system_subscriptions(boot, model)
    let notes = if boot.store == () => [] else => [watch_file(notes_folder(model.config.notes_dir), "notes.changed"), watch_file(activity_folder(), "agents.changed"), watch_file(call_log(activity_folder()), "agents.changed")]
    ticking + notes + (if boot.config_path == () => [] else => [watch_file(boot.config_path, "config.changed")])
}

// The machine is sampled every second while the System view or its
// panel shows. On macOS iostat's line each second is the clock: it brings
// the CPU and asks for the rest, so a second costs two turns, not three.
// While neither shows, a light sample every ten seconds keeps the
// graphs' minute, so they are full when the view opens.
fn system_subscriptions(boot: Boot, model: Model) -> [Map] = {
    if !system_showing(model) => return [every(SYSTEM_HIDDEN_SAMPLE_MS, "system.tick")]
    if boot.macos ?? is_macos() => [stream("system.iostat", IOSTAT_ARGV)] else => [every(SYSTEM_SAMPLE_MS, "system.tick")]
}

let SYSTEM_SAMPLE_MS = 1000
let SYSTEM_HIDDEN_SAMPLE_MS = 10000

fn system_showing(model: Model) -> Bool =
    model.splash == () && (model.mode == "system" || ((model.mode == "dashboard" || model.mode == "zoom") && panel_sizes(model).system != ()))

// Back, forward and the recent places move through history; every
// other message is answered and the place it leaves on screen recorded.
// Every turn ends with each list's first row kept, from the same plan
// the view draws by. A selection that moved asks for its reading to be
// fetched ahead once it rests; a refresh that brought stories, for the
// first unread ones'.
fn update(opened: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    // the sources that ask for a key or a name get them from the settings
    let boot = { ...opened, get: with_access(opened.get, model.config.markets.sec_contact, model.config.markets.fred_key) }
    let (answered, effects) = answer_waiting(boot, model, message)
    let (asking, market_effects) = with_needs_asked(boot, answered)
    let (wanting, saved_effects) = with_saved_measured(boot, asking)
    let (searching, text_effects) = with_texts_asked(boot, wanting)
    let needed = market_effects + saved_effects + text_effects
    let changed = with_topics_rows(with_today_rows(with_market_rows(with_tab_lines(with_drawing(with_charts_loading(searching, effects + needed))))))
    let resting = if model.config.ui.prefetch && selection_moved(model, changed) => [prefetch_after_rest()] else => []
    let refreshed = if (message.tag == "hn.fetched" || message.tag == "feeds.fetched") && model.config.ui.prefetch => [prefetch_after_refresh()] else => []
    (with_tops(with_help_pages(if changed.mode == "system" => with_filter_applied(changed) else => changed)), effects + needed + resting + refreshed)
}

// The same turn for a screen reader, which hears what changed.
fn update_and_say(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let (changed, effects) = update(boot, model, message)
    let (said, spoken) = with_spoken(changed, draw_ohmen(changed))
    (said, effects + spoken)
}

// While a sequence's second key is awaited, that key does what it does
// after the first, and any other key or a click ends the wait first.
fn answer_waiting(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    if model.prefix == () || (message.source != "key" && message.source != "mouse") => return answer(boot, model, message)
    if message.tag == "prefix.close" => return close_prefix(model)
    let meant = if message.tag == "prefix.key" => message_after_prefix(model, message.arg) else => message
    let (closed, close_effects) = close_prefix(model)
    if meant == () => return (closed, close_effects)
    let (changed, effects) = answer(boot, closed, meant)
    // a click, or what the key opened, has its own say on the focus
    (changed, (if message.source == "mouse" => [focus(home_key(changed))] else => close_effects) + effects)
}

fn answer(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = if model.splash != () => splash_update(boot, model, message) else => match message.tag {
    "back" => go_back(boot, model),
    "heddle.motion" => (model, []),
    "heddle.overlay" => ({ ...model, overlay: message.arg }, []),
    "forward" => step_history(boot, model, 1),
    "history.recent" => open_recent(model),
    _ => {
        let (changed, effects) = if model.mode == "recent" => in_recent(boot, model, message) else => route(boot, model, message)
        // a note left for another place is closed, and written
        let left = with_editor_left(changed)
        let (settled, save_effects) = if left.notebook.editor == changed.notebook.editor => (changed, []) else => save_typed(boot, left)
        (with_place_recorded(with_hidden_zoomed(settled)), effects + save_effects)
    },
}

// While the mark plays, a key or a click ends it (and does nothing
// else); everything else is answered as usual underneath.
fn splash_update(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    if message.tag == "splash.frame" => return step_splash(model)
    if message.tag == "heddle.motion" && message.arg == "reduced" => return end_splash(model)
    if message.source == "key" || message.source == "mouse" || message.tag == "splash.skip" => return end_splash(model)
    let (changed, effects) = route(boot, model, message)
    (changed, effects)
}

// The recent places list takes the list keys for itself.
fn in_recent(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = match message.tag {
    "move" => (move_in_recent(model, message.arg), []),
    "page" => (move_in_recent(model, message.arg * page_rows(model)), []),
    "read" => go_to_recent(boot, model),
    "heddle.focused" => (model, []),
    _ => route(boot, model, message),
}

fn route(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = match message.tag {
    "move" => (with_selection_moved(model, model.focus, message.arg), []),
    "page" => (with_selection_moved(model, model.focus, message.arg * page_rows(model)), []),
    "read" => read_selected(boot, model),
    "open" => open_current(boot, model),
    "save" => toggle_saved(boot, model),
    "dismiss" => dismiss_selected(boot, model),
    "make_todo" => make_todo_from_current(boot, model),
    "copy" => copy_current(model),
    "mark" => {
        let saved = selected_saved(model)
        if saved == () => toggle_read(boot, model) else => toggle_finished(boot, model, saved)
    },
    "toggle" => if is_on_todo(model) => toggle_todo_done(boot, model) else => (with_selection_moved(model, model.focus, page_rows(model)), []),
    "tab" => step_tab(boot, model, message.arg),
    "market.favourite" => toggle_favourite(boot, model),
    "market.move" => move_favourite(boot, model, message.arg),
    "market.add" => ask_for_symbol(model),
    "market.remove" => after_removal(remove_selected_symbol(boot, model)),
    "market.pin" => pin_chart(boot, model),
    "market.sort" => cycle_sort(boot, model),
    "range.step" => step_range(boot, model, message.arg),
    "range.set" => set_range(boot, model, message),
    "symbol.step" => step_symbol(boot, model, message.arg),
    "chart.cursor" => move_cursor(model, message),
    "chart.measure" => toggle_measure(model),
    "chart.style" => cycle_style(boot, model),
    "chart.log" => toggle_log(boot, model),
    "chart.events" => toggle_events(boot, model),
    "chart.study" => cycle_study(boot, model),
    "page.tab" => pick_page_tab(boot, model, message, page_title(model, model.detail_symbol ?? "")),
    "page.scroll" => scroll_tab(model, message.arg),
    "page.page" => scroll_tab(model, message.arg * (page_rows_shown(model) - 1)),
    "page.yearly" => toggle_yearly(boot, model),
    "peers.sort" => cycle_peer_sort(boot, model),
    "page.export" => if model.mode == "topics" => (if model.topics_tab == "saved" => export_saved(model) else => export_topic(model)) else => export_page(boot, model),
    "page.exported" => on_exported(model, message),
    "prefix.start" => start_prefix(model, message.arg),
    "prefix.pause" => (model, begin_pause(model, message.arg)),
    "prefix.show" => (show_prefix(model, message.arg), []),
    "prefix.key" => (model, []),
    "prefix.close" => close_prefix(model),
    "go" => go_to_view(boot, model, message.arg),
    "view.at" => if message.arg >= len(model.config.views) => (model, []) else => go_to_view(boot, model, model.config.views[message.arg]),
    "setup.open" => open_setup(model),
    "setup.step" => if model.setup == () => (model, []) else => go_to_step(model, message.arg),
    "setup.next" => after_setup(boot, model, next_step(boot, model)),
    "setup.back" => previous_step(model),
    "setup.leave" => after_setup(boot, model, leave_setup(boot, model)),
    "setup.resume" => resume_setup(model),
    "setup.keep" => after_setup(boot, model, keep_setup(boot, model)),
    "setup.drop" => after_setup(boot, model, drop_setup(boot, model)),
    "setup.edit" => edit_setup_box(model, message.arg),
    "setup.query" => search_setup_box(boot, model, message.arg),
    "setup.found" => on_setup_found(model, message),
    "setup.move" => (move_in_setup(model, message.arg), []),
    "setup.enter" => enter_setup_box(model),
    "setup.pick" => pick_choice(model, message.arg),
    "setup.drop_picked" => drop_picked(model, message.arg),
    "setup.toggle" => (toggle_interest(model, message.arg), []),
    "setup.opening" => (choose_opening(model, if typeof(message.arg) == "Bool" => message.arg else => ()), []),
    "setup.theme" => (choose_look(model, message.arg), []),
    "commands.open" => if model.command != () || model.filter != () => (model, []) else => open_commands(model),
    "commands.edit" => edit_commands(model, message.arg),
    "commands.move" => move_in_commands(model, message.arg),
    "commands.close" => close_commands(model),
    "commands.run" => run_chosen(boot, model, message.arg),
    "views.open" => open_view_editor(model),
    "views.move" => (move_in_views(model, message.arg), []),
    "views.toggle" => (toggle_view(model), []),
    "views.shift" => (shift_view(model, message.arg), []),
    "views.drag" => (drag_view(model, message.arg), []),
    "views.pick" => (click_view(model, message), []),
    "views.keep" => {
        let (kept, effects) = keep_views(boot, model)
        let (moved, move_effects) = off_hidden_panel(boot, kept)
        (moved, effects + move_effects)
    },
    "views.close" => close_view_editor(model),
    "topics.of_this" => open_topic_of_this(boot, model),
    "topics.open" => open_topics(boot, model, message.arg),
    "topics.texts" => on_texts_found(model, message),
    "alerts.missed" => on_missed_found(boot, model, message),
    "topics.step" => step_topic(boot, model, message.arg),
    "topics.add" => open_command_line(model, "topic ", ()),
    "topics.change" => change_on_topics(boot, model),
    "topics.drop" => drop_selected(boot, model),
    "topics.note" => start_topic_note(boot, model),
    "notebook.open" => open_notebook(model),
    "notebook.new" => start_note(model),
    "note.quick" => open_quick_note_here(boot, model),
    "note.about" => open_note_about(boot, model),
    "note.day" => open_day_note(boot, model),
    "note.title" => edit_title(boot, model, message.arg),
    "note.type" => edit_body(boot, model, "insert", message.arg),
    "note.edit" => edit_body(boot, model, message.arg),
    "note.part" => go_to_part(model, if message.arg == () => other_part(model) else => message.arg),
    "note.close" => if model.notebook.quick != () => close_quick_note(boot, model, focus_under(with_no_quick(model))) else => close_note(boot, model),
    "note.click" => click_note(boot, model, message),
    "note.drag" => drag_note(model, message),
    "note.wheel" => scroll_note(model, message.arg),
    "note.pin" => pin_note(boot, model),
    "note.rename" => {
        let note = selected_note_of(model)
        if note == () => (model, []) else => open_note(boot, model, note.id, "title")
    },
    "note.copy" => copy_note(model),
    "note.copied" => with_notice(model, if message.error == () => "Copied" else => "Could not copy: " + show(message.error)),
    "note.copy_or_quit" => copy_or_quit(boot, model),
    "note.follow" => follow_note(boot, model),
    "note.link" => toggle_link(boot, model),
    "note.save" => save_typed(boot, model),
    "note.saved" => after_files(boot, with_story_kept(boot, on_note_saved(boot, model, message), message)),
    "notes.read" => after_files(boot, on_notes_read(boot, model, message)),
    "notes.changed" => look_at_folder(boot, model),
    "saved.show" => next_show(model),
    "saved.measured" => on_measured(boot, model, message),
    "mark.start" => start_marking(model),
    "mark.move" => move_marking(model, message.arg, reader_body_rows(model)),
    "mark.keep" => toggle_highlight(boot, model),
    "mark.note" => open_command_line(model, picked_note(model), HIGHLIGHT_NOTE),
    "mark.stop" => stop_marking(model),
    "today.open" => open_today(model, message.arg),
    "today.add" => open_command_line(model, if model.today_tab == "weather" => "weather " else => "add todo ", ()),
    "today.drop" => drop_place(boot, model),
    "agenda.span" => next_agenda_span(model),
    "agenda.shift" => if message.arg == 0 && model.config.views[0] != "today" && (model.today_tab != "agenda" || model.agenda_day == ()) => go_to_view(boot, model, model.config.views[0]) else => shift_agenda(model, message.arg),
    "feed.star" => star_feed(boot, model),
    "table.reverse" => reverse_table(boot, model),
    "table.columns" => open_command_line(model, columns_command(model), ()),
    "screen.new" => open_command_line(model, "screen ", ()),
    "filing.move" => move_in_filings(model, message.arg),
    "filing.open" => open_filing(boot, model, model.detail_symbol, selected_filing(model)),
    "filing.todo" => make_todo_of_filing(boot, model),
    "alert.new" => if model.mode != "detail" => (model, []) else => open_command_line(model, alert_started(model), ()),
    "note.new" => if model.mode != "detail" => (model, []) else => start_symbol_note(boot, model),
    "note.change" => open_symbol_note(boot, model),
    "note.delete" => delete_chosen_note(boot, model),
    "note.move" => move_in_notes(model, message.arg),
    "chart.explain" => open_explanation(model),
    "picker.open" => open_picker(model, message.arg),
    "picker.edit" => edit_picker(model, message.arg),
    "picker.query" => search_picker(boot, model, message.arg),
    "picker.found" => on_picker_found(model, message),
    "picker.move" => move_in_picker(model, message.arg),
    "picker.choose" => choose_in_picker(boot, model, message.arg),
    "picker.close" => close_picker(model),
    "panel.click" => click_panel(boot, model, message),
    "tour.next" => next_card(boot, model),
    "tour.previous" => previous_card(model),
    "tour.close" => close_tour(boot, model),
    "tour.open" => open_tour(model),
    "help.open" => open_help(model),
    "help.tab" => pick_help_tab(model, message.arg),
    "help.view" => pick_help_view(model, message.arg),
    "help.step" => step_help_tab(model, message.arg),
    "help.more" => step_help_page(model, message.arg),
    "help.close" => close_help(model),
    "system.open" => open_system_view(boot, model),
    "system.tick" => on_system_tick(boot, model, system_showing(model)),
    "system.sampled" => on_system_sampled(model, message),
    "system.slow" => on_system_slow(model, message),
    "system.iostat" => {
        let (read, effects) = on_iostat_line(model, show_line(message.arg))
        let (ticked, sampling) = on_system_tick(boot, read, true)
        (ticked, effects + sampling)
    },
    "system.iostat.done" => (model, []),
    "system.move" => move_process_selection(model, message.arg, table_rows(system_page_size(model))),
    "system.page" => move_process_selection(model, message.arg * table_rows(system_page_size(model)), table_rows(system_page_size(model))),
    "system.sort" => save_process_sort(boot, sort_processes(model, message.arg)),
    "system.tree" => toggle_tree(model),
    "system.detail" => open_process_detail(model),
    "system.detail.fetched" => on_process_detail(model, message),
    "system.stop" => ask_to_stop(model),
    "system.stop.confirm" => send_stop(model),
    "system.signalled" => on_signalled(model, message),
    "system.dialog.close" => close_system_dialog(model),
    "dialog.close" => if model.menu != () => close_menu(model) else if model.market.is_explaining => close_explanation(model) else => close_system_dialog(model),
    "menu.open" => open_menu(select_under_pointer(model, message)),
    "find.open" => open_find(model),
    "find.edit" => edit_find(boot, model, message.arg),
    "find.found" => on_found(model, message),
    "find.move" => move_in_find(model, message.arg),
    "find.pick" => open_found(boot, model, message.arg, (opened, target) => if target.item != () => open_reader(boot, opened, target.item) else => open_market_page(boot, opened)),
    "find.narrow" => narrow_to_panel(model),
    "find.close" => close_find(model),
    "themes.open" => open_gallery(model),
    "themes.move" => move_in_gallery(model, message.arg),
    "themes.pick" => choose_theme(boot, model, message.arg),
    "themes.close" => close_gallery(model),
    "pointer.hover" => hover(model, message),
    "menu.pick" => pick_from_menu(boot, model, message.arg),
    "menu.close" => close_menu(model),
    "split" => match message.arg {
        "press" => press_gutter(boot, model, message),
        "reset" => reset_split(boot, model),
        step => nudge_split(boot, model, step),
    },
    "split.drag" => drag_gutter(boot, model, message),
    "system.click" => click_system(model, message),
    "system.wheel" => move_process_selection(model, message.arg, table_rows(system_page_size(model))),
    "symbols.found" => on_symbols_found(boot, model, message),
    "symbols.query" => search_symbol_box(boot, model, message.arg),
    "choice.move" => (move_in_choices(model, message.arg), []),
    "config.saved" => (if message.error == () => model else => with_notice_text(model, "could not write config.toml: " + show(message.error)), []),
    "reader.move" => with_end_noted(boot, move_in_reader(model, message.arg), reader_body_rows(model)),
    "reader.page" => with_end_noted(boot, scroll_reader(model, message.arg * reader_body_rows(model)), reader_body_rows(model)),
    "reader.edge" => with_end_noted(boot, scroll_reader(model, if message.arg == "top" => -1000000 else => 1000000), reader_body_rows(model)),
    "reader.thread" => (step_thread(model, message.arg), []),
    "reader.new" => step_new_comment(model, message.arg),
    "reader.fold" => (toggle_fold(model), []),
    "reader.switch" => switch_reader(boot, model),
    "reader.link" => open_link(boot, model, message.arg),
    "input.enter" => if model.command != () => run_command_line(boot, model) else => keep_filter(model),
    "input.escape" => if model.command_purpose == "symbol" => (close_symbol_box(model), [focus(panel_key(model.focus))])
        else if model.command != () => close_command_line(model)
        else => clear_filter(model),
    "filter.start" => start_filter(model),
    "filter.edit" => edit_filter(model, message.arg),
    "command.open" => open_command_line(model, "", ()),
    "command.edit" => if model.command_purpose == "symbol" => edit_symbol_box(model, message.arg) else => ({ ...model, command: input_edit(model.command, message.arg) }, []),
    "todo.add" => open_command_line(model, "add todo ", ()),
    "feed.add" => open_command_line(model, "add feed ", ()),
    "todo.edit" => edit_selected_todo(model),
    "work.open" => open_work(model, selected_todo(model)),
    "work.toggle" => toggle_work(model),
    "work.move" => move_in_todo_notes(model, message.arg),
    "work.minutes" => change_minutes(model, message.arg),
    "work.note" => open_command_line(model, "", NEW_TODO_NOTE),
    "work.note.change" => {
        let note = note_to_change(model)
        if note == () => (model, []) else => open_command_line(model, note[1], note[0])
    },
    "work.note.delete" => delete_todo_note(boot, model),
    "work.done" => {
        let (finished, effects) = finish_work(boot, model)
        let (left, leave_effects) = go_back(boot, finished)
        (left, effects + leave_effects)
    },
    "refresh" => retry_reading(boot, model) ?? refresh_everything(boot, with_needs_forgotten(model)),
    "undo" => undo_last(boot, model),
    // The System panel zooms to the System view, and z there comes back.
    "zoom" => if model.mode == "system" || model.mode == "notebook" || is_page(model.mode) => go_back(boot, model)
        else if model.focus == "notebook" => open_notebook(model)
        else if model.focus == "system" && model.mode != "zoom" => open_system_view(boot, model)
        else if model.mode == "zoom" && !contains(model.config.views, model.focus) => switch_layout(boot, model, model.layout)
        else => ({ ...model, mode: if model.mode == "zoom" => "dashboard" else => "zoom" }, [focus(panel_key(model.focus))]),
    "layout.next" => switch_layout(boot, model, next_in(offered_layouts(model.config.views), model.layout)),
    "quit" => quit_after_saving(boot, model),
    "quit.saved" => on_quit_saved(model, message),
    "tick" => (model, [task("now", read_clock)]),
    "work.tick" => (model, [task("now", read_clock)]),
    "now" => {
        let (timed, timer_effects) = with_time_passed(model, message.result)
        let (clocked, effects) = on_clock(boot, timed, message.result)
        let (looking, look_effects) = look_at_folder(boot, clocked)
        let (watching, todo_effects) = look_at_todos(boot, looking)
        (watching, timer_effects + effects + look_effects + todo_effects + look_at_agents(boot))
    },
    "todos.read" => on_todos_read(model, message),
    "agents.changed" => (model, look_at_agents(boot)),
    "agents.read" => {
        let (told, effects, calls) = on_agents_read(model, message)
        // what an agent just wrote shows now, before the next tick
        let (watching, todo_effects) = if any(calls, (call) => str.ends_with(call.tool, "_todo")) => look_at_todos(boot, told) else => (told, [])
        let (looking, look_effects) = if any(calls, (call) => call.tool == "write_note" || call.tool == "add_to_note") => look_at_folder(boot, watching) else => (watching, [])
        (looking, effects + todo_effects + look_effects)
    },
    "agents.quiet" => (on_agents_quiet(model), []),
    "hn.fetched" => on_hn_fetched(boot, model, message),
    "feeds.fetched" => on_feeds_fetched(model, message),
    "quotes.fetched" => on_quotes_fetched(boot, model, message),
    "weather.fetched" => on_weather_fetched(boot, model, message),
    "zones.fetched" => on_zones_fetched(model, message),
    "calendars.fetched" => on_calendars_fetched(boot, model, message),
    "notified" => (model, []),
    "reading.stored" => on_reading_stored(boot, model, message),
    "reading.fetched" => on_reading_fetched(boot, model, message),
    "reading.prefetched" => {
        let waited = (model.prefetching ?? #{})[message.key ?? "prefetch.rest"]
        let (kept, effects) = on_prefetched(model, message)
        let (shown, reader_effects) = after_prefetch(boot, kept, waited)
        (shown, effects + reader_effects)
    },
    "prefetch.rest" => prefetch_selected(boot, model),
    "prefetch.idle" => prefetch_idle(boot, model),
    "search.fetched" => on_search_fetched(model, message),
    "detail.fetched" => on_chart_fetched(model, message),
    "market.fetched" => on_market_fetched(model, message),
    "stored" => (if message.error == () => model else => with_notice_text(model, "could not save: " + show(message.error)), []),
    "opened" => (if message.error == () => model else => with_notice_text(model, "could not open the link: " + show(message.error)), []),
    "copied" => with_notice(model, if message.error == () => "Copied the link" else => "Could not copy: " + show(message.error)),
    "notice.clear" => ({ ...model, notice: "" }, []),
    "config.changed" => (model, if boot.config_path == () => [] else => [read_file("config.read", boot.config_path)]),
    "config.read" => {
        let (read, effects) = on_config_read(boot, model, message)
        let (moved, move_effects) = if read.config.views == model.config.views => (read, []) else => off_hidden_panel(boot, read)
        (moved, effects + move_effects)
    },
    "heddle.resize" => (with_editors_fitted(with_reader_lines({ ...model, size: message.arg })), []),
    "heddle.focused" => on_focus_moved(boot, on_note_focused(model, message.key), message.key),
    "heddle.terminal_focus" => if message.arg == false => save_typed(boot, { ...model, in_front: false }) else => look_at_folder(boot, { ...model, in_front: true }),
    _ => (model, []),
}

fn page_rows(model: Model) -> Int = max(1, model.size[1] / 2)

fn read_selected(boot: Boot, model: Model) -> (Model, [Map]) = match model.focus {
    "todos" => {
        let todo = selected_todo(model)
        if todo == () => (model, [])
        else if todo.link != "" && model.items[todo.link] != () => open_reader(boot, model, model.items[todo.link])
        else => edit_selected_todo(model)
    },
    "markets" => {
        let row = selected_row(model, "markets")
        if row != () && row.kind == "filing" => open_filing(boot, model, row.text, row.data) else => open_market_page(boot, model)
    },
    "system" => open_system_view(boot, model),
    "notebook" => {
        let note = selected_note_of(model)
        if note == () => start_note(model) else => open_note(boot, model, note.id)
    },
    _ => open_row(boot, model, selected_row(model, model.focus)),
}

// Enter on a row of a panel or a page: what it is about.
fn open_row(boot: Boot, model: Model, row: Row | ()) -> (Model, [Map]) = {
    if row == () => return (model, [])
    match row.kind {
        "todo" => read_selected(boot, { ...model, focus: "todos", selected: map_set(model.selected, "todos", row.id) }),
        "filing" => open_filing(boot, model, row.text, row.data),
        "quote" => open_symbol(model, row.id),
        "company" => open_symbol(model, row.id),
        "topic" => open_topics(boot, model, "topic:" + row.text),
        "topic_note" => open_note(boot, model, row.data.id),
        "notebook_note" => open_note(boot, model, row.id),
        "highlight" => open_row(boot, model, { kind: "item", id: row.data.item_id }),
        "symbol_note" => open_note(boot, model, row.data.id),
        "linked_note" => open_note(boot, model, row.id),
        "alert" => open_symbol(model, row.id),
        "event" => if row.data.symbol == "" => (model, []) else => open_symbol(model, row.data.symbol),
        "meeting" => if row.data.link == "" => with_notice(model, if row.data.location == "" => "No link to join on this one" else => "At " + row.data.location) else => (model, [open_url_effect(model, row.data.link)]),
        "place" => if model.today_tab == "weather" => (model, []) else => open_today(model, "weather"),
        _ => {
            let item = model.items[row.id]
            if item == () => (model, []) else => open_reader(boot, model, item)
        },
    }
}

// A symbol's page from a page that is no list of symbols.
fn open_symbol(model: Model, symbol: String) -> (Model, [Map]) =
    (with_symbol_shown({ ...model, focus: "markets", selected: map_set(model.selected, "markets", symbol) }, symbol), [focus("detail")])

// e on Topics: the note opened, the industry's words, or a saved item's tags.
fn change_on_topics(boot: Boot, model: Model) -> (Model, [Map]) = {
    let note_id = topic_note_at(model)
    if note_id != () => return open_note(boot, model, note_id)
    let saved = selected_saved(model)
    if saved != () => return open_command_line(model, "tag " + str.join(entry_of(model.library, saved.id).tags, " "), ())
    let change = change_selected(model)
    if change == () => with_notice(model, "A watched word has nothing to change: d drops it") else => open_command_line(model, change[1], change[0])
}

// The to-do verbs work in the panel and on a page's to-dos.
fn is_on_todo(model: Model) -> Bool = {
    let row = if is_page(model.focus) => selected_row(model, model.focus) else => ()
    model.focus == "todos" || row != () && row.kind == "todo"
}

fn open_current(boot: Boot, model: Model) -> (Model, [Map]) = {
    let linked = linked_row(model)
    if linked != () => return (model, [open_url_effect(model, market_link(linked))])
    let item = current_item(model)
    if item == () => return (model, [])
    let url = if is_on_todo(model) && model.mode != "reader" => (selected_todo(model) ?? { url: "" }).url else => item.url
    if url == "" => return (model, [])
    let (read_model, effects) = with_states(boot, model, [item.id], (known) => if known.state == "unread" => "read" else => known.state, false)
    (read_model, effects + [open_url_effect(model, url)])
}

// Where a row of Markets leads: a filing's own page, else the symbol's on
// Yahoo.
fn market_link(row: Row) -> String = if row.kind == "filing" => row.data.url else => YAHOO_QUOTE_PAGE + row.id

// The row of a symbol or a filing the verbs are on, or `()`.
fn linked_row(model: Model) -> Row | () = {
    let row = if model.mode == "reader" => () else if model.focus == "markets" => market_row(model) else if is_page(model.focus) => selected_row(model, model.focus) else => ()
    if row != () && contains(["quote", "company", "alert", "filing"], row.kind) => row else => ()
}

// A filing in the reader, or in the browser when the SEC would not give
// it to the reader.
fn open_filing(boot: Boot, model: Model, symbol: String, filing: Filing | ()) -> (Model, [Map]) = {
    if filing == () => return (model, [])
    if !is_readable_filing(model, filing) => return browse_filing(model, filing)
    let item = filing_item(symbol, filing, model.now)
    open_reader(boot, with_filing_known(model, item), item)
}

fn make_todo_of_filing(boot: Boot, model: Model) -> (Model, [Map]) = {
    let filing = selected_filing(model)
    if filing == () => (model, []) else => add_todo_of(boot, model, filing_item(model.detail_symbol, filing, model.now))
}

fn copy_current(model: Model) -> (Model, [Map]) = {
    let item = current_item(model)
    let linked = linked_row(model)
    let url = if linked != () => market_link(linked) else if item != () => item.url else => ""
    if url == "" => (model, []) else => (model, [clipboard(url, "copied")])
}

// The item the verbs act on: the reader's when it is open, else the
// focused panel's selection (a to-do's linked item).
fn current_item(model: Model) -> Item | () = {
    if model.mode == "reader" && model.reader != () => return model.items[model.reader.item_id] ?? model.reader.item
    if is_on_todo(model) => {
        let todo = selected_todo(model)
        return if todo == () => () else => (model.items[todo.link] ?? (if todo.url == "" => () else => { id: todo.id, url: todo.url, title: todo.title, state: "read" }))
    }
    let row = selected_row(model, model.focus)
    if row != () && row.kind == "filing" => filing_item(row.text, row.data, model.now) else => selected_item(model, model.focus)
}

fn selected_ids(model: Model) -> [String] = {
    let row = selected_row(model, model.focus)
    if model.mode == "reader" && model.reader != () => [model.reader.item_id]
    else if row == () => []
    else if row.ids != () => row.ids
    else if row.id != () && model.items[row.id] != () => [row.id]
    else => []
}

fn toggle_saved(boot: Boot, model: Model) -> (Model, [Map]) = {
    let ids = selected_ids(model)
    if len(ids) == 0 => return (model, [])
    let saving = (model.items[ids[0]] ?? { state: "" }).state != "saved"
    let (changed, effects) = with_states(boot, model, ids, (known) => if saving => "saved" else => "read", true)
    let (kept, kept_effects) = if saving => with_entry(boot, changed, ids[0], { saved_at: model.now }) else => (changed, [])
    let (noticed, notice_effects) = with_notice(kept, if saving => "Saved" else => "Unsaved")
    (noticed, effects + kept_effects + notice_effects)
}

fn toggle_read(boot: Boot, model: Model) -> (Model, [Map]) = {
    let ids = selected_ids(model)
    if len(ids) == 0 => return (model, [])
    let marking_read = (model.items[ids[0]] ?? { state: "" }).state == "unread"
    with_states(boot, model, ids, (known) => if marking_read => "read" else => "unread", true)
}

fn dismiss_selected(boot: Boot, model: Model) -> (Model, [Map]) = match model.focus {
    "todos" => toggle_todo_done(boot, model),
    "markets" => {
        let row = selected_row(model, "markets")
        if row == () || !contains(model.watchlist, row.id) => (model, [])
        else => {
            let remembered = with_undo(model, { kind: "watchlist", before: model.watchlist })
            set_watchlist(boot, remembered, filter(model.watchlist, (symbol) => symbol != row.id), `Removed ${row.id} · u to undo`)
        }
    },
    _ => {
        if is_on_todo(model) => return toggle_todo_done(boot, model)
        let ids = selected_ids(model)
        if len(ids) == 0 => (model, [])
        else => {
            let (changed, effects) = with_states(boot, model, ids, (known) => "dismissed", true)
            let (noticed, notice_effects) = with_notice(changed, "Dismissed · u to undo")
            (noticed, effects + notice_effects)
        }
    },
}

fn selected_todo(model: Model) -> Todo | () = {
    if model.mode == "work" => return work_todo(model)
    let row = selected_row(model, if is_page(model.focus) => model.focus else => "todos")
    if row == () => () else => first(filter(model.todos, (todo) => todo.id == row.id))
}

fn toggle_todo_done(boot: Boot, model: Model) -> (Model, [Map]) = {
    let todo = selected_todo(model)
    if todo == () => return (model, [])
    let changed_todos = todos_after_done(todo, model.now, today_number(model), model.now * 1000 + len(model.todos))
    let toggled = changed_todos[0]
    let remembered = with_undo(model, { kind: "todos", before: model.todos })
    let changed = with_rows({ ...remembered, todos: map(model.todos, (each) => if each.id == todo.id => toggled else => each) + drop(changed_todos, 1) })
    let next_words = if len(changed_todos) > 1 => `, next ${date_words(changed_todos[1].due)}` else => ""
    let (noticed, effects) = with_notice(changed, if toggled.done_at > 0 => `Done: ${todo.title}${next_words} · u to undo` else => `Open again: ${todo.title}`)
    (noticed, effects + flatten(map(changed_todos, (each) => store_effect(boot, (store) => save_todo(store, each)))))
}

fn make_todo_from_current(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = if model.mode == "reader" => () else => selected_row(model, model.focus)
    if row != () && contains(["event", "alert", "meeting"], row.kind) => {
        let (dated, due) = dated_item(row, model.now)
        return add_todo_of(boot, model, dated, due)
    }
    let item = current_item(model)
    if item == () || is_on_todo(model) && model.mode != "reader" => (model, []) else => add_todo_of(boot, model, item)
}

fn add_todo_of(boot: Boot, model: Model, item: Item, due: String = "") -> (Model, [Map]) = {
    let todo = { ...todo_from_item(item, 0, model.now * 1000 + len(model.todos)), due: due }
    let remembered = with_undo(model, { kind: "todos", before: model.todos })
    let changed = with_rows({ ...remembered, todos: model.todos + [todo] })
    let (noticed, effects) = with_notice(changed, "Made a to-do · u to undo")
    (noticed, effects + store_effect(boot, (store) => save_todo(store, todo)))
}

fn edit_selected_todo(model: Model) -> (Model, [Map]) = {
    if !is_on_todo(model) => return (model, [])
    let todo = selected_todo(model)
    if todo == () => (model, []) else => open_command_line(model, "edit " + todo_to_typed(todo), todo.id)
}

fn add_todo(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = match parse_todo(typed, today_number(model), model.now * 1000 + len(model.todos)) {
    Err(why) => with_notice(model, why),
    Ok(todo) => {
        let remembered = with_undo(model, { kind: "todos", before: model.todos })
        let changed = with_rows({ ...remembered, todos: model.todos + [todo] })
        let (noticed, effects) = with_notice(changed, `Added: ${todo.title}`)
        (noticed, effects + store_effect(boot, (store) => save_todo(store, todo)))
    },
}

fn replace_todo(boot: Boot, model: Model, id: String, typed: String) -> (Model, [Map]) = {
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

fn today_number(model: Model) -> Int = (model.now + (model.offsets.local ?? 0)) / 86400

fn step_tab(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = match model.focus {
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
    "markets" => step_market_tab(model, step),
    "today" => step_today_tab(model, step),
    "topics" => step_topics_tab(boot, model, step),
    _ => (model, []),
}

// A command chosen in the box: the box closes, then it runs as its key
// would. What it opens has its own say on the focus.
fn run_chosen(boot: Boot, model: Model, index: Any) -> (Model, [Map]) = {
    let chosen = message_chosen(model.command_box, index)
    if chosen == () => return (model, [])
    let (closed, close_effects) = close_commands(model)
    let (changed, effects) = answer(boot, closed, chosen)
    (changed, close_effects + effects)
}

// A view by its digit or a click on its name in the strip.
fn go_to_view(boot: Boot, model: Model, name: String) -> (Model, [Map]) = match name {
    "today" => open_today(model, "brief"),
    "topics" => open_topics(boot, model, "topics"),
    "notebook" => open_notebook(model),
    _ => if contains(PANELS, name) => focus_panel(boot, { ...model, reader: (), command: (), filter: () }, name) else => (model, []),
}

// A hidden panel has the window to itself.
fn focus_panel(boot: Boot, model: Model, panel: String) -> (Model, [Map]) = {
    let views = model.config.views
    if !contains(views, panel) => return ({ ...model, focus: panel, mode: "zoom" }, [focus(panel_key(panel))])
    let shown = if model.mode == "zoom" || model.size[0] < 100 => PANELS else => layout_panels(model.layout, views)
    if !contains(shown, panel) => return switch_layout(boot, { ...model, focus: panel }, "overview")
    ({ ...model, focus: panel, mode: if model.mode == "zoom" => "zoom" else => "dashboard" }, [focus(panel_key(panel))])
}

// The dashboard in a layout. With every panel hidden there is none: the
// first view stands for it.
fn switch_layout(boot: Boot, model: Model, layout: String) -> (Model, [Map]) = {
    let panels = layout_panels(layout, model.config.views)
    if len(panels) == 0 => return go_to_view(boot, { ...model, layout: layout }, model.config.views[0])
    let panel = if contains(panels, model.focus) => model.focus else => panels[0]
    // The Markets layout opens on the pinned chart.
    let pinned = layout == "markets" && model.chart_symbol != () && contains(model.watchlist, model.chart_symbol)
    let selected = if pinned => map_set(model.selected, "markets", model.chart_symbol) else => model.selected
    (with_rows({ ...model, layout: layout, mode: "dashboard", focus: panel, selected: selected }), [focus(panel_key(panel))])
}

// The panel in hand was just hidden: the dashboard, on one that shows.
fn off_hidden_panel(boot: Boot, model: Model) -> (Model, [Map]) =
    if (model.mode == "dashboard" || model.mode == "zoom") && !contains(model.config.views, model.focus) => switch_layout(boot, model, model.layout) else => (model, [])

// A hidden panel opened from elsewhere (a search, a to-do, a place gone
// back to) has no room on the dashboard, so it shows zoomed.
fn with_hidden_zoomed(model: Model) -> Model =
    if model.mode != "dashboard" || contains(model.config.views, model.focus) || contains(layout_panels(model.layout, model.config.views), model.focus) => model else => { ...model, mode: if model.focus == "notebook" => "notebook" else => "zoom" }

fn on_focus_moved(boot: Boot, model: Model, key: Any) -> (Model, [Map]) = {
    let panel = panel_of_key(key)
    if panel == () || panel == model.focus => return (model, [])
    // Leaving a panel is looking at it: what arrives after is new.
    let looked = map_set(model.looked, model.focus, model.now)
    let changed = { ...model, focus: panel, looked: looked }
    (changed, store_effect(boot, (store) => save_meta(store, "looked", looked)))
}

// Back clears a kept filter first, then steps back through history;
// with no history it leaves whatever is open for the dashboard. A
// symbol's page goes back to the list, wherever it was opened from.
fn go_back(boot: Boot, model: Model) -> (Model, [Map]) = {
    if model.mode == "dashboard" && len(model.filters[model.focus] ?? "") > 0 => return clear_filter(model)
    if model.mode == "detail" => {
        // to the page it was opened from, else to the list
        let origin = last(filter(model.history.back, (place) => place.view != "detail"))
        return if origin != () && is_page(origin.view) => restore_place(boot, model, origin) else => leave_market_page(model)
    }
    if contains(["system", "notebook"], model.mode) && len(model.filters[model.focus] ?? "") > 0 => return clear_filter(model)
    if has_back(model) => return step_history(boot, model, -1)
    match model.mode {
        "reader" => ({ ...model, mode: model.reader.return_mode ?? "dashboard", reader: () }, [focus(panel_key(model.focus))]),
        "dashboard" => (model, []),
        _ => switch_layout(boot, { ...model, reader: () }, model.layout),
    }
}

// A symbol removed from its page: the page moves to the symbol now
// selected, or back to the list when none is left.
fn after_removal(removed: (Model, [Map])) -> (Model, [Map]) = {
    let (model, effects) = removed
    if model.mode != "detail" => return removed
    let row = selected_row(model, "markets")
    if row == () => {
        let (left, leave_effects) = leave_market_page(model)
        return (left, effects + leave_effects)
    }
    (with_symbol_shown(model, row.id, true), effects)
}

// A click in a panel: on its top edge, the tab under it; on a row, that
// row selected, or opened when it was selected already.
fn click_panel(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let panel = panel_of_key(message.key)
    if panel == () || message.at == () => return (model, [])
    let (x, y) = message.at
    let focused = { ...model, focus: panel }
    if y == 0 => return click_tab(boot, focused, panel, x - TITLE_COLUMN)
    // under the Notebook's list on the dashboard is the note selected
    if panel == "notebook" && y > list_rows_in(model, panel, panel_height(model, panel)) => return read_selected(boot, focused)
    let index = ((model.tops ?? #{})[panel] ?? 0) + y - 1
    let rows = model.rows[panel] ?? []
    if index < 0 || index >= len(rows) => return (focused, [])
    if rows[index].kind == "columns" => {
        // the table's headings sort it; the frame's edge and space come first
        let column = column_at(model, framed_row_width(panel_width(model, panel)) - TABLE_MARKER, x - 2 - TABLE_MARKER)
        return if column == () => (focused, []) else => sort_table(boot, focused, column)
    }
    if index == model.at[panel] && model.focus == panel => return read_selected(boot, focused)
    (with_selected_index(focused, panel, index), [])
}

// The cells a list's marker takes before its rows.
let TABLE_MARKER = 2

fn panel_height(model: Model, panel: String) -> Int = (panel_sizes(model)[panel] ?? (0, model.size[1]))[1]
fn panel_width(model: Model, panel: String) -> Int = (panel_sizes(model)[panel] ?? (model.size[0], 0))[0]

fn click_tab(boot: Boot, model: Model, panel: String, column: Int) -> (Model, [Map]) = {
    let title_width = sum(map(panel_title(model, panel, true), (span) => text_width(span[0])))
    let mut start = title_width
    for (span, tab) in panel_tab_entries(model, panel, panel_width(model, panel)) {
        let width = text_width(span[0])
        if tab != () && column >= start && column < start + width => return pick_tab(boot, model, panel, tab)
        start = start + width
    }
    (model, [])
}

fn pick_tab(boot: Boot, model: Model, panel: String, tab: String) -> (Model, [Map]) = match panel {
    "hn" => {
        let switched = with_rows({ ...model, hn_tab: tab, search: () })
        let fetched_at = model.refreshed["hn:" + tab] ?? 0
        if fetched_at + model.config.hn.refresh_minutes * SECONDS_A_MINUTE > model.now || contains(model.running, "hn") => (switched, [])
        else => ({ ...switched, running: switched.running + ["hn"] }, [hn_effect(boot, switched, tab)])
    },
    "feeds" => (with_rows({ ...model, feed_folder: tab }), []),
    "markets" => pick_market_tab(model, tab),
    "today" => pick_today_tab(model, tab),
    "topics" => open_topics(boot, model, tab),
    _ => (model, []),
}

// The System view, the whole window: sampled at once, then every second.
fn open_system_view(boot: Boot, model: Model) -> (Model, [Map]) = {
    let (opened, effects) = on_system_tick(boot, { ...model, mode: "system", focus: "system", filter: (), command: () }, true)
    (opened, effects + [focus("system:page")])
}

// A stream's line, as text.
fn show_line(line: Any) -> String = if typeof(line) == "String" => line else => show(line)

// A sort chosen in the System view is kept for next time.
fn save_process_sort(boot: Boot, sorted: (Model, [Map])) -> (Model, [Map]) = {
    let (model, effects) = sorted
    (model, effects + store_effect(boot, (store) => save_meta(store, "process_sort", model.system.sort)))
}

// An entry picked from the actions menu: the menu closes and the entry's
// key is answered as if pressed.
fn pick_from_menu(boot: Boot, model: Model, index: Any) -> (Model, [Map]) = {
    let entry = menu_entry(model, index)
    let (closed, effects) = close_menu(model)
    if entry == () => return (closed, effects)
    let (picked, picked_effects) = answer(boot, closed, message_of(entry.msg))
    (picked, effects + picked_effects)
}

// The System page's size: the window less the top and bottom bars.
fn system_page_size(model: Model) -> (Int, Int) = (model.size[0], body_rows(model))

// A click in the System view: on the table's heading it sorts by that
// column, on a row it selects it, and on the selected row it opens its
// detail.
// The row under a right press selected, its panel focused: the menu
// that follows is for it. From a key, the selection stays.
fn select_under_pointer(model: Model, message: Message) -> Model = {
    if message.at == () => return model
    if message.key == "system:page" => {
        let index = process_index_at(model, message.at[1])
        let entries = shown_processes(model)
        return if index == () => model else => with_selected_at(model, entries, index, table_rows(system_page_size(model)))[0]
    }
    let panel = panel_of_key(message.key)
    if panel == () => return model
    let index = row_index_at(model, panel, message.at[1])
    let focused = { ...model, focus: panel }
    if index == () => focused else => with_selected_index(focused, panel, index)
}

// The row of `panel`'s list at the frame's line `y`, or `()`.
fn row_index_at(model: Model, panel: String, y: Int) -> Int | () = {
    let index = ((model.tops ?? #{})[panel] ?? 0) + y - 1
    if y < 1 || y > list_rows_in(model, panel, panel_height(model, panel)) || index >= len(model.rows[panel] ?? []) => () else => index
}

// The process at the System page's line `y`, or `()`.
fn process_index_at(model: Model, y: Int) -> Int | () = {
    let page = system_page_size(model)
    let heading_y = rows_above_table(page) + 1
    let entries = shown_processes(model)
    let index = clamp(model.system.top, 0, max(0, len(entries) - table_rows(page))) + y - heading_y - 1
    if y <= heading_y || index >= len(entries) => () else => index
}

// The pointer over a list: its row lit. Moving within a row changes
// nothing, so draws nothing.
fn hover(model: Model, message: Message) -> (Model, [Map]) = {
    let over = if message.arg != "over" || message.at == () => ()
        else if message.key == "system:page" => {
            let index = process_index_at(model, message.at[1])
            if index == () => () else => { place: "system:page", index: index }
        }
        else => {
            let panel = panel_of_key(message.key)
            let index = if panel == () => () else => row_index_at(model, panel, message.at[1])
            if index == () => () else => { place: panel, index: index }
        }
    if over == model.hover => (model, []) else => ({ ...model, hover: over }, [])
}

fn click_system(model: Model, message: Message) -> (Model, [Map]) = {
    if message.at == () => return (model, [])
    let (x, y) = message.at
    let page = system_page_size(model)
    let inner_width = model.size[0] - 4
    let heading_y = rows_above_table(page) + 1
    let table_x = x - 2
    if y == heading_y => {
        let letter = sort_at_column(inner_width, has_threads(model), table_x)
        return if letter == () => (model, []) else => sort_processes(model, letter)
    }
    let entries = shown_processes(model)
    let rows = table_rows(page)
    let index = clamp(model.system.top, 0, max(0, len(entries) - rows)) + y - heading_y - 1
    if y <= heading_y || index >= len(entries) => return (model, [])
    if index == selected_index(model, entries) => return open_process_detail(model)
    (with_selected_at(model, entries, index, rows), [])
}

fn start_filter(model: Model) -> (Model, [Map]) = {
    if model.mode == "reader" => return (model, [])
    ({ ...model, filter: input_state(model.filters[model.focus] ?? "") }, [focus("filter")])
}

fn edit_filter(model: Model, edit: String | Map) -> (Model, [Map]) = {
    let state = input_edit(model.filter, edit)
    (with_rows({ ...model, filter: state, filters: map_set(model.filters, model.focus, input_value(state)) }), [])
}

fn keep_filter(model: Model) -> (Model, [Map]) = ({ ...model, filter: () }, [focus(home_key(model))])

fn clear_filter(model: Model) -> (Model, [Map]) = (with_rows({ ...model, filter: (), filters: map_set(model.filters, model.focus, "") }), [focus(home_key(model))])

fn open_command_line(model: Model, text_value: String, purpose: String | ()) -> (Model, [Map]) = ({ ...model, command: input_state(text_value), command_purpose: purpose }, [focus("command")])

fn close_command_line(model: Model) -> (Model, [Map]) = ({ ...model, command: (), command_purpose: () }, [focus(home_key(model))])

fn run_command_line(boot: Boot, model: Model) -> (Model, [Map]) = {
    let typed = str.trim(input_value(model.command))
    let purpose = model.command_purpose
    let (closed, close_effects) = close_command_line(model)
    if purpose == "symbol" => return add_from_symbol_box(boot, model)
    let (done, effects) = if is_todo_note(purpose) => keep_todo_note(boot, closed, purpose, typed)
        else if is_topic_purpose(purpose) => keep_topic_words(boot, closed, purpose, typed)
        else if purpose == HIGHLIGHT_NOTE => keep_highlight_note(boot, closed, typed)
        else if purpose != () => replace_todo(boot, closed, purpose, strip_word(typed, "edit"))
        else => run_command(boot, closed, typed)
    (done, close_effects + effects)
}

// The commands `:` takes.
fn run_command(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = {
    let words = str.words(typed)
    let verb = str.to_lower(first(words) ?? "")
    let rest = str.join(skip(words, 1), " ")
    match verb {
        "" => (model, []),
        "hn" => if rest == "" => (with_rows({ ...model, search: () }), [])
            else => ({ ...model, running: col.unique(model.running + ["search"]) }, [task("search.fetched", () => fetch_hn_search(boot.get, rest, model.now), { key: "search" })]),
        "add" => add_something(boot, model, skip(words, 1)),
        "edit" => edit_selected_todo(model),
        "watch" => add_watch(boot, model, rest),
        "topic" => change_topics(boot, model, rest),
        "saved" => open_topics(boot, model, "saved"),
        "note" => if str.starts_with(rest, "http") => note_on_page(boot, model, rest) else => open_quick_note(boot, model, rest),
        "read" => read_page_at(boot, model, rest),
        "notes" => open_notebook(model),
        "tag" => set_tags(boot, model, skip(words, 1)),
        "unwatch" => remove_watch(boot, model, rest),
        "export" => export_page(boot, model),
        "columns" => choose_columns(boot, model, skip(words, 1)),
        "screen" => change_screens(boot, model, rest),
        "quote" => change_watchlist(boot, model, skip(words, 1)),
        "feed" => change_feeds(boot, model, skip(words, 1)),
        "layout" => if rest == "today" => open_today(model, "brief") else if contains(["overview", "reading", "markets", "focus"], rest) => switch_layout(boot, model, rest) else => with_notice(model, "layouts: overview, reading, markets, focus, today"),
        "weather" => change_places(boot, model, rest),
        "today" => open_today(model, "brief"),
        "refresh" => refresh_everything(boot, with_needs_forgotten(model)),
        "open" => open_link(boot, model, unwrap_or(str.parse_int(rest), 0)),
        "tour" => open_tour(model),
        "views" => open_view_editor(model),
        "setup" => open_setup(model),
        "theme" => if rest == "" => open_gallery(model) else => set_theme(boot, model, rest),
        "q" => quit_after_saving(boot, model),
        "quit" => quit_after_saving(boot, model),
        _ => with_notice(model, `${verb}? try hn, add, watch, unwatch, topic, saved, tag, note, notes, read, quote, columns, screen, feed, today, weather, layout, refresh, open, tour, theme, views, setup, quit`),
    }
}

// :add symbol NVDA, :add todo <words>, :add feed <url> [folder]; :add
// with no kind named is a to-do.
fn add_something(boot: Boot, model: Model, words: [String]) -> (Model, [Map]) = {
    let kind = str.to_lower(first(words) ?? "")
    let rest = skip(words, 1)
    match kind {
        "symbol" => if len(rest) == 0 => ask_for_symbol(model) else => change_watchlist(boot, model, ["add"] + rest),
        "todo" => add_todo(boot, model, str.join(rest, " ")),
        "feed" => if len(rest) == 0 => open_command_line(model, "add feed ", ()) else => change_feeds(boot, model, ["add"] + rest),
        _ => add_todo(boot, model, str.join(words, " ")),
    }
}

// `:topic rust` or `:topic large language models` watches for it, `:topic
// CX / CRM: crm, salesforce; SAP CRM` follows an industry, `:topic remove
// rust` drops one; `:topic` alone opens the page.
fn change_topics(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = {
    if typed == "" => return open_topics(boot, model, "topics")
    if str.starts_with(typed, "remove ") => return drop_topic(boot, model, str.trim(str.replace(typed, "remove ", "")))
    if str.contains(typed, ":") => return keep_industry(boot, model, typed)
    let (watching, effects) = add_keyword(boot, model, typed)
    let (opened, open_effects) = open_topics(boot, watching, "topic:" + (last(watching.keywords) ?? typed))
    (opened, effects + open_effects)
}

// The words a price alert has second.
let ALERT_WORDS = ["move", "above", "below"]

fn add_keyword(boot: Boot, model: Model, words: String) -> (Model, [Map]) = {
    let keyword = str.trim(title_text(words))
    if keyword == "" => return with_notice(model, "Type a word or a phrase")
    let keywords = filter(model.keywords, (known) => known != keyword) + [keyword]
    let (noticed, effects) = with_notice(with_rows({ ...model, keywords: keywords }), `Watching for "${words}"`)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "keywords", keywords)))
}

fn add_watch(boot: Boot, model: Model, words: String) -> (Model, [Map]) = {
    if words == "" => return with_notice(model, "watch a word (:watch rust) or a price (:watch NVDA move 5%)")
    if !contains(ALERT_WORDS, str.to_lower(first(skip(str.words(words), 1)) ?? "")) => return add_keyword(boot, model, words)
    match parse_alert(words) {
        Err(why) => with_notice(model, why),
        Ok(alert) => {
            let alerts = filter(model.alerts, (existing) => existing != alert) + [alert]
            let (noticed, effects) = with_notice({ ...model, alerts: alerts }, `Alert set: ${alert_words(alert)}`)
            (noticed, effects + store_effect(boot, (store) => save_meta(store, "alerts", alerts)))
        },
    }
}

fn remove_watch(boot: Boot, model: Model, words: String) -> (Model, [Map]) = {
    let lowered = str.to_lower(words)
    let keywords = filter(model.keywords, (keyword) => keyword != lowered)
    let alerts = filter(model.alerts, (alert) => str.to_lower(alert.symbol) != lowered && str.to_lower(alert_words(alert)) != lowered)
    let changed = with_rows({ ...model, keywords: keywords, alerts: alerts })
    let (noticed, effects) = with_notice(changed, `Stopped watching ${words}`)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "keywords", keywords)) + store_effect(boot, (store) => save_meta(store, "alerts", alerts)))
}

fn change_feeds(boot: Boot, model: Model, words: [String]) -> (Model, [Map]) = {
    let action = str.to_lower(first(words) ?? "")
    match action {
        "add" => {
            if len(words) < 2 => return with_notice(model, ":feed add <url> [folder], :feed add owner/project, :feed add arxiv <category or words>")
            let feed = new_stored_feed(feed_asked_for(skip(words, 1)))
            let changed = { ...model, feeds: filter(model.feeds, (known) => known.url != feed.url) + [feed], running: col.unique(model.running + ["feeds"]) }
            let (noticed, effects) = with_notice(changed, `Following ${str.join(skip(words, 1), " ")}`)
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

// f in Feeds: the selected post's feed starred, or not any more.
fn star_feed(boot: Boot, model: Model) -> (Model, [Map]) = {
    let item = selected_item(model, "feeds")
    if item == () => return (model, [])
    let url = feed_url_of(item.id)
    let is_starred = contains(model.starred_feeds, url)
    let starred = if is_starred => filter(model.starred_feeds, (each) => each != url) else => model.starred_feeds + [url]
    let (noticed, effects) = with_notice({ ...model, starred_feeds: starred }, if is_starred => `${item.source} is no longer starred` else => `Starred ${item.source}: its new posts are in Today`)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "starred_feeds", starred)))
}

fn feed_url_of(item_id: String) -> String = {
    let without_prefix = str.substring(item_id, 5, str.length(item_id))
    first(str.split(without_prefix, "#")) ?? ""
}

fn undo_last(boot: Boot, model: Model) -> (Model, [Map]) = {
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
        "watchlist" => set_watchlist(boot, rest, step.before, "Undone", step.favourites_before),
        "note" => restore_note(boot, rest, step.before),
        "topics" => with_topics(boot, rest, step.before, "Undone"),
        _ => (rest, []),
    }
}

fn quit_after_saving(boot: Boot, model: Model) -> (Model, [Map]) = {
    let looked = map_set(model.looked, model.focus, model.now)
    if boot.store == () => (model, [quit()]) else => quit_with_notes(boot, model, () => save_meta(boot.store, "looked", looked))
}

// The last writes are done. A note that could not be written keeps ohmen
// open once, to say so; the next q quits.
fn on_quit_saved(model: Model, message: Message) -> (Model, [Map]) = {
    let problem = problem_at_quit(model, message)
    if problem == "" => return (model, [quit()])
    with_notice({ ...model, notebook: { ...model.notebook, problem: problem } }, `Could not save a note: ${problem}. q again quits without it`)
}

// :note <address>: the page in the reader, and a note about it over it.
fn note_on_page(boot: Boot, model: Model, address: String) -> (Model, [Map]) = {
    let (reading, effects) = read_page_at(boot, model, address)
    if reading.mode != "reader" => return (reading, effects)
    let (noting, note_effects) = open_note_about(boot, reading)
    (noting, effects + note_effects)
}

// A note written: the story it is about kept as saved.
fn with_story_kept(boot: Boot, answered: (Model, [Map]), message: Message) -> (Model, [Map]) = match fetched_value(message, ["id"]) {
    Err(_) => answered,
    Ok(written) => {
        let (model, effects) = answered
        let (kept, kept_effects) = with_noted_story_kept(boot, model, written.id)
        (kept, effects + kept_effects)
    },
}

// The files are free again: what waited for them goes on.
fn after_files(boot: Boot, answered: (Model, [Map])) -> (Model, [Map]) = {
    let (model, effects) = answered
    if !model.notebook.is_quitting || model.notebook.is_busy => return answered
    let (quitting, quit_effects) = quit_after_saving(boot, model)
    (quitting, effects + quit_effects)
}
