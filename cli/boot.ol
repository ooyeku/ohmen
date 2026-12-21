//! boot: what ohmen reads before the first frame. The settings file (when
//! there is none the dashboard opens its setup), the store (opened, its schema
//! brought up to date, old entries pruned, the starting feeds followed on
//! a first run), and everything cached in it, so the dashboard paints
//! from the cache at once and the network only brings it up to date.

use tui.theme { Palette, palette_from_toml, is_theme }
use core.store { data_folder, open_store, load_items_without_summaries, load_lists, load_feeds, load_quotes, load_todos, load_meta, save_meta, save_feed, new_stored_feed, prune_items, prune_readings, prune_market_data, STORE_FILE_NAME }
use core.note_files { notes_folder, load_notes, move_old_notes }
use core.config { Config, DEFAULT_FEEDS, RESEARCH_AND_RELEASES, config_from_text, default_config }
use core.headlines { DEFAULT_HEADLINE_SOURCES }
use sources.net { web_get }
use tui.model { Boot }

let CONFIG_FILE_NAME = "config.toml"
let FIRST_RUN_KEY = "followed_starting_feeds"
let RESEARCH_KEY = "followed_research_and_releases"

/// The settings as read: `problem` is why the defaults stand in, or `""`.
share type ConfigRead = { config: Config, problem: String }

/// The folder the settings live in: `$OHMEN_HOME` when set (tests and a
/// second profile), else `$XDG_CONFIG_HOME/ohmen`, else `~/.config/ohmen`.
share fn config_folder() -> String = {
    let home_override = unwrap_or(os.get_env("OHMEN_HOME"), "")
    if home_override != "" => return home_override
    let xdg = unwrap_or(os.get_env("XDG_CONFIG_HOME"), "")
    if xdg != "" => return fs.join([xdg, "ohmen"])
    fs.join([unwrap_or(os.get_env("HOME"), "."), ".config", "ohmen"])
}

/// The settings file's path.
share fn config_path() -> String = fs.join([config_folder(), CONFIG_FILE_NAME])

/// The settings, the defaults when there is no file (the setup writes
/// it, cli/boot.ol's `read_boot` asking for that); `{ config, problem }`, `problem` the reason the defaults stand in
/// (the file does not parse, a value is wrong) or `""`.
share fn read_config(path: String) -> ConfigRead = {
    if !fs.exists(path) => return { config: default_config(), problem: "" }
    match fs.read_file(path) {
        Err(why) => { config: default_config(), problem: `could not read ${path}: ${show(why)}` },
        Ok(text) => match config_from_text(text) {
            Ok(config) => { config: config, problem: "" },
            Err(why) => { config: default_config(), problem: why },
        },
    }
}

/// Open the store and read everything the first frame needs: answer the
/// boot record `ohmen_program` takes, or `Err` when the store cannot be
/// opened.
share fn read_boot() -> Result<Boot, String> = {
    let now = time.now_ms() / 1000
    let is_first_run = !fs.exists(config_path())
    let settings = read_config(config_path())
    let (themes, theme_problems) = read_custom_themes(fs.join([config_folder(), "themes"]))
    let store = open_store(fs.join([data_folder(), STORE_FILE_NAME]))?
    if is_first_run => leave_feeds_to_setup(store)? else => {
        follow_starting_feeds(store)?
        follow_research_and_releases(store)?
    }
    prune_items(store, now)?
    prune_readings(store, now)?
    prune_market_data(store, now)?
    let notes_problem = match move_old_notes(store, notes_folder(settings.config.notes_dir)) {
        Ok(_) => "",
        Err(why) => `could not move your notes to the notebook: ${show(why)}`,
    }
    Ok({
        ...boot_from(store, settings.config, now),
        config_problem: str.join(filter([settings.problem, notes_problem, unknown_theme_problem(settings.config.theme, themes)] + theme_problems, (problem) => problem != ""), "; "),
        themes: themes,
        setup: if is_first_run => "first" else => (),
    })
}

/// What the store holds at `now`, with nothing brought up to date or
/// dropped.
share fn boot_from(store: Any, config: Config, now: Int) -> Boot = {
    config: config,
    config_path: config_path(),
    now: now,
    items: load_items_without_summaries(store),
    lists: load_lists(store),
    feeds: load_feeds(store),
    quotes: load_quotes(store),
    todos: load_todos(store),
    notes: load_notes(store),
    meta: fold(KEPT_META, #{}, (meta, key) => map_set(meta, key, load_meta(store, key))),
    offsets: #{ "local": local_offset_seconds() },
    store: store,
    get: web_get,
}

// What ohmen keeps between runs in the store's meta table, read back at
// start: the watchlist and its stars, sorts, the pinned chart, the
// columns' sizes, and whether the tour was seen.
let KEPT_META = ["looked", "alerts", "alerts_checked_at", "keywords", "watchlist", "weather", "favourites", "market_sort", "process_sort", "chart_symbol", "splits", "tour_seen", "searches", "market_views", "table_sort", "screens", "alerts_fired", "weather_places", "starred_feeds", "topics", "topic_looked", "library", "meetings", "todo_day_told", "comments_seen"]

// The setting names a palette that isn't there: Auto stands in.
fn unknown_theme_problem(name: String, themes: [Palette]) -> String =
    if is_theme(name, themes) => "" else => `theme is ${name}: no such palette, nor themes/${name}.toml; Auto stands in`

/// The palettes in `folder` (one NAME.toml each), and what is wrong with
/// any that can't be read.
share fn read_custom_themes(folder: String) -> ([Palette], [String]) = {
    if !fs.exists(folder) => return ([], [])
    let paths = col.sort(filter(unwrap_or(fs.list_dir(folder), []), (path) => str.ends_with(path, ".toml")))
    fold(paths, ([], []), ((palettes, problems), path) => {
        let name = str.replace(fs.basename(path), ".toml", "")
        match fs.read_file(if str.contains(path, "/") => path else => fs.join([folder, path])) {
            Err(why) => (palettes, problems + [`could not read themes/${name}.toml: ${show(why)}`]),
            Ok(text) => match palette_from_toml(name, text) {
                Ok(palette) => (palettes + [palette], problems),
                Err(why) => (palettes, problems + [why]),
            },
        }
    })
}

// With settings but a new store, follow the starting feeds and the headline sources, so
// no panel is empty; never again after, so a feed the reader dropped
// stays dropped.
fn follow_starting_feeds(store: Any) -> Result<(), String> = {
    if load_meta(store, FIRST_RUN_KEY) == true => return Ok(())
    for feed in DEFAULT_FEEDS { save_feed(store, new_stored_feed({ url: feed.url, title: feed.title, folder: feed.folder, kind: "feed" }))? }
    for feed in DEFAULT_HEADLINE_SOURCES { save_feed(store, new_stored_feed({ url: feed.url, title: feed.title, folder: feed.folder, kind: "headline" }))? }
    save_meta(store, FIRST_RUN_KEY, true)?
    Ok(())
}

// With no settings the setup asks what to follow, so nothing is followed
// before it, nor at a later start.
fn leave_feeds_to_setup(store: Any) -> Result<(), String> = {
    save_meta(store, FIRST_RUN_KEY, true)?
    save_meta(store, RESEARCH_KEY, true)?
    Ok(())
}

// The Research and Releases folders came after the first stores, so they
// are followed once on their own, at the end of the list. A feed already
// followed keeps its title and folder.
fn follow_research_and_releases(store: Any) -> Result<(), String> = {
    if load_meta(store, RESEARCH_KEY) == true => return Ok(())
    let followed = map(load_feeds(store), (feed) => feed.url)
    for feed in filter(RESEARCH_AND_RELEASES, (each) => !contains(followed, each.url)) { save_feed(store, new_stored_feed({ ...feed, kind: "feed" }))? }
    save_meta(store, RESEARCH_KEY, true)?
    Ok(())
}

/// The machine's offset from UTC now, as its clock says it.
share fn local_offset_seconds() -> Int = match os.exec(["date", "+%z"]) {
    Ok(run) if run.code == 0 => {
        let text = str.trim(run.stdout)
        let sign = if str.starts_with(text, "-") => -1 else => 1
        let hours = unwrap_or(str.parse_int(str.substring(text, 1, 3)), 0)
        let minutes = unwrap_or(str.parse_int(str.substring(text, 3, 5)), 0)
        sign * (hours * 3600 + minutes * 60)
    },
    _ => 0,
}
