//! setup: ohmen set up in five steps, opened by itself when there is no
//! config.toml and by `g o`, `:setup` or `ohmen setup` later. City,
//! interests, stocks, views, look: each starts from what there is, so
//! any can be passed over. Nothing changes until the end, except that
//! the line of views and the theme show as they are chosen. Esc asks
//! whether to keep what was chosen so far. The end changes the model and
//! writes the settings that changed into config.toml, the rest of the
//! file kept; a file that was there is written only after asking.
//! Drawn by tui/setup_page.ol.

use heddle { task, focus, after, input_state, input_edit, input_value }
use core.config { Config, Clock, wants_weather, config_text_updated }
use core.interests { InterestChoice, interest_choices, interest_changes }
use core.store { save_feed, remove_feed, new_stored_feed, save_meta }
use core.weather { FoundPlace }
use fetch.markets { fetch_symbol_search, fetch_places }
use tui.common { store_effect, fetched_value }
use tui.gallery { theme_entries }
use tui.model { Boot, Model, Message, home_key, with_rows }
use tui.settings { settings_effect }
use tui.theme { look_of }
use tui.view_editor { VIEW_LIST_KEY, choices_for, views_chosen }

/// The steps, in order.
share let SETUP_STEPS = ["City", "Interests", "Stocks", "Views", "Look"]
share let CITY_STEP = 0
share let INTERESTS_STEP = 1
share let STOCKS_STEP = 2
share let VIEWS_STEP = 3
share let LOOK_STEP = 4

/// A symbol picked, and its name when the search gave one.
share type PickedStock = { symbol: String, name: String }

/// The setup while it is open. `box` is the line typed into, `choices`
/// what its search found for `query`; `picked_at` the line selected of
/// those picked. `home` gives the weather and the first clock, `clocks`
/// are the others. `asking` is the question in front of the step:
/// "leave", "write" or `""`.
share type Setup = {
    step: Int,
    is_first: Bool,
    asking: String,
    box: Map,
    query: String,
    choices: [Map],
    choice_at: Int,
    is_looking: Bool,
    is_entered: Bool,
    problem: String,
    picked_at: Int,
    home: FoundPlace | (),
    home_before: FoundPlace | (),
    clocks: [Clock],
    interests: [InterestChoice],
    interest_at: Int,
    stocks: [PickedStock],
    opens_today: Bool,
    theme: String,
}

// The top bar has room for three clocks: home's and two more.
let MOST_OTHER_CLOCKS = 2
let MOST_CHOICES = 8
// How long typing pauses before the search.
let SEARCH_PAUSE_MS = 250
let LOCAL_CLOCK = { label: "Local", zone: "local" }

// ── opening and moving ──────────────────────────────────────────────

/// The setup opened on what there is now. `is_first`: there are no
/// settings yet.
share fn open_setup(model: Model, is_first: Bool = false) -> (Model, [Map]) = {
    let home = home_of(model.config)
    let setup = {
        step: CITY_STEP, is_first: is_first, asking: "", ...EMPTY_BOX, picked_at: 0,
        home: home, home_before: home, clocks: skip(model.config.clocks, 1),
        interests: interest_choices(map(model.feeds, (feed) => feed.url), model.industries, is_first), interest_at: 0,
        stocks: map(model.watchlist, (symbol) => { symbol: symbol, name: "" }),
        opens_today: model.config.layout == "today", theme: model.theme_name,
    }
    let opened = { ...model, setup: setup, view_choices: choices_for(model.config.views), tour: (), help: () }
    (opened, [focus(setup_focus(opened))])
}

let EMPTY_BOX = { box: input_state(""), query: "", choices: [], choice_at: 0, is_looking: false, is_entered: false, problem: "" }

fn home_of(config: Config) -> FoundPlace | () = {
    if !wants_weather(config) => return ()
    let place = config.weather
    { name: if place.place == "" => "Home" else => place.place, region: "", country: "", country_code: "", latitude: place.latitude, longitude: place.longitude, zone: (first(config.clocks) ?? LOCAL_CLOCK).zone }
}

/// The view key with the focus in the setup.
share fn setup_focus(model: Model) -> String = if model.setup.asking != "" => "setup:ask" else => match model.setup.step {
    0 => "setup:box",
    1 => "setup:interests",
    2 => "setup:box",
    3 => VIEW_LIST_KEY,
    _ => "setup:look",
}

/// The key contexts of what has the focus in the setup, outermost first.
share fn setup_contexts(model: Model) -> [String] = if model.setup.asking != "" => ["dialog", "setup:ask"] else => ["dialog", "setup"] + (match model.setup.step {
    0 => [box_context(model.setup)],
    1 => ["setup:interests"],
    2 => [box_context(model.setup)],
    3 => ["views"],
    _ => ["setup:look"],
})

/// The box's own context while something is typed, another while it is
/// empty and the keys go to what is picked.
share fn box_context(setup: Setup) -> String = if typed_in(setup) == "" => "setup:picked" else => "setup:box"

/// What is typed in the box.
share fn typed_in(setup: Setup) -> String = str.trim(input_value(setup.box))

fn with_setup(model: Model, changes: Map) -> (Model, [Map]) = {
    let changed = { ...model, setup: { ...model.setup, ...changes } }
    (changed, [focus(setup_focus(changed))])
}

/// A step opened, by a click on its name.
share fn go_to_step(model: Model, step: Int) -> (Model, [Map]) =
    with_setup(model, { ...EMPTY_BOX, step: clamp(step, 0, len(SETUP_STEPS) - 1), picked_at: 0, asking: "" })

/// Next: the step after, or from the last one the end. Settings that
/// were there before are written only after asking.
share fn next_step(boot: Boot, model: Model) -> (Model, [Map]) =
    if model.setup.step < len(SETUP_STEPS) - 1 => go_to_step(model, model.setup.step + 1)
    else if model.setup.is_first || !is_setup_changed(model) => keep_setup(boot, model)
    else => with_setup(model, { asking: "write" })

/// Back: the step before.
share fn previous_step(model: Model) -> (Model, [Map]) = go_to_step(model, model.setup.step - 1)

/// Esc: asks whether to keep what was chosen, when there is anything to
/// ask about.
share fn leave_setup(boot: Boot, model: Model) -> (Model, [Map]) =
    if model.setup.is_first || is_setup_changed(model) => with_setup(model, { asking: "leave" }) else => drop_setup(boot, model)

/// The question put away, the step back.
share fn resume_setup(model: Model) -> (Model, [Map]) = with_setup(model, { asking: "" })

// ── the city and the stocks: a box that searches ────────────────────

/// A keystroke in the box: the words change now, the search waits for a
/// pause. Backspace with nothing typed drops the line selected below.
share fn edit_setup_box(model: Model, edit: Map | String) -> (Model, [Map]) = {
    let setup = model.setup
    if input_value(setup.box) == "" && is_backspace(edit) => return drop_picked(model, setup.picked_at)
    let typed = { ...setup, box: input_edit(setup.box, edit), problem: "", is_entered: false }
    let words = typed_in(typed)
    if words == typed_in(setup) => return ({ ...model, setup: typed }, [])
    let asked = { ...model, setup: { ...typed, choices: if words == "" => [] else => setup.choices, choice_at: 0, is_looking: words != "" } }
    (asked, if words == "" => [] else => [after(SEARCH_PAUSE_MS, { tag: "setup.query", arg: words })])
}

fn is_backspace(edit: Map | String) -> Bool = (if typeof(edit) == "String" => edit else => edit.op) == "backspace"

/// The pause is over: search, if the box still says the same.
share fn search_setup_box(boot: Boot, model: Model, words: String) -> (Model, [Map]) = {
    if model.setup == () || typed_in(model.setup) != words => return (model, [])
    let is_city = model.setup.step == CITY_STEP
    (model, [task("setup.found", () => if is_city => fetch_places(boot.get, words) else => fetch_symbol_search(boot.get, words), { key: "setup" })])
}

/// What the search found; Enter pressed before it came takes the first.
share fn on_setup_found(model: Model, message: Message) -> (Model, [Map]) = {
    if model.setup == () => return (model, [])
    match fetched_value(message, ["query", "matches"]) {
        Err(why) => ({ ...model, setup: { ...model.setup, is_looking: false, is_entered: false, choices: [], problem: "The search did not answer: " + why } }, []),
        Ok(answer) => {
            if answer.query != typed_in(model.setup) => return (model, [])
            let matches = take(answer.matches, MOST_CHOICES)
            let found = { ...model, setup: { ...model.setup, query: answer.query, choices: matches, choice_at: 0, is_looking: false, is_entered: false, problem: if len(matches) == 0 => `Nothing found for "${answer.query}".` else => "" } }
            if model.setup.is_entered && len(matches) > 0 => pick_choice(found, 0) else => (found, [])
        },
    }
}

/// Up and down: among what was found, or with nothing typed what is
/// picked.
share fn move_in_setup(model: Model, step: Int) -> Model = {
    let setup = model.setup
    if setup.step == INTERESTS_STEP => return { ...model, setup: { ...setup, interest_at: clamp(setup.interest_at + step, 0, len(setup.interests) - 1) } }
    if setup.step == LOOK_STEP => return choose_look(model, theme_place(model) + step)
    if typed_in(setup) != "" => { ...model, setup: { ...setup, choice_at: clamp(setup.choice_at + step, 0, max(0, len(setup.choices) - 1)) } }
    else => { ...model, setup: { ...setup, picked_at: clamp(setup.picked_at + step, 0, max(0, picked_count(setup) - 1)) } }
}

/// How many lines are picked on this step.
share fn picked_count(setup: Setup) -> Int =
    if setup.step == STOCKS_STEP => len(setup.stocks) else => (if setup.home == () => 0 else => 1) + len(setup.clocks)

/// Enter with something typed: the choice selected is picked, or the
/// first one as soon as it is found.
share fn enter_setup_box(model: Model) -> (Model, [Map]) = {
    let setup = model.setup
    if setup.is_looking || setup.query != typed_in(setup) => (if setup.problem != "" => model else => { ...model, setup: { ...setup, is_entered: true } }, [])
    else => pick_choice(model, setup.choice_at)
}

/// A choice picked (Enter or a click): the box is empty again.
share fn pick_choice(model: Model, index: Int) -> (Model, [Map]) = {
    let setup = model.setup
    let choice = first(skip(setup.choices, index))
    if choice == () => return (model, [])
    if setup.step == STOCKS_STEP => {
        let others = filter(setup.stocks, (stock) => stock.symbol != choice.symbol)
        return with_setup(model, { ...EMPTY_BOX, stocks: others + [{ symbol: choice.symbol, name: choice.name }], picked_at: len(others) })
    }
    if setup.home == () => return with_setup(model, { ...EMPTY_BOX, home: choice, picked_at: 0 })
    if len(setup.clocks) >= MOST_OTHER_CLOCKS => return with_setup(model, { ...EMPTY_BOX, problem: "The top bar has room for three clocks." })
    with_setup(model, { ...EMPTY_BOX, clocks: setup.clocks + [{ label: choice.name, zone: choice.zone }], picked_at: len(setup.clocks) + 1 })
}

/// A line of those picked dropped: Backspace on an empty box, or a click.
share fn drop_picked(model: Model, index: Int) -> (Model, [Map]) = {
    let setup = model.setup
    let without = (values, place) => take(values, place) + skip(values, place + 1)
    let left = max(0, min(index, picked_count(setup) - 2))
    if setup.step == STOCKS_STEP => return with_setup(model, { stocks: without(setup.stocks, index), picked_at: left, problem: "" })
    if setup.home != () && index == 0 => return with_setup(model, { home: (), picked_at: 0, problem: "" })
    with_setup(model, { clocks: without(setup.clocks, index - (if setup.home == () => 0 else => 1)), picked_at: left, problem: "" })
}

// ── the interests and the look ──────────────────────────────────────

/// Space, or a click: an interest ticked or not.
share fn toggle_interest(model: Model, index: Int | ()) -> Model = {
    let at = index ?? model.setup.interest_at
    let interest = model.setup.interests[at]
    { ...model, setup: { ...model.setup, interest_at: at, interests: col.set(model.setup.interests, at, { ...interest, is_on: !interest.is_on }) } }
}

/// ← and →, or a click: open on Today, or on the dashboard.
share fn choose_opening(model: Model, opens_today: Bool | ()) -> Model =
    { ...model, setup: { ...model.setup, opens_today: opens_today ?? !model.setup.opens_today } }

/// Where the theme chosen is in the list of themes.
share fn theme_place(model: Model) -> Int = first(filter(0..len(theme_entries(model.custom_themes)), (index) => theme_entries(model.custom_themes)[index].name == model.setup.theme)) ?? 0

/// A theme chosen: the whole screen takes it on.
share fn choose_look(model: Model, index: Int) -> Model = {
    let entries = theme_entries(model.custom_themes)
    let name = entries[clamp(index, 0, len(entries) - 1)].name
    if name == model.setup.theme => model else => { ...model, setup: { ...model.setup, theme: name }, look: look_of(name, model.custom_themes) }
}

// ── the end ─────────────────────────────────────────────────────────

// The settings as they are, the watchlist and the theme in them.
fn settings_now(model: Model) -> Config =
    { ...model.config, theme: model.theme_name, markets: { ...model.config.markets, watchlist: model.watchlist, favourites: model.favourites } }

// The settings as chosen. What was not touched is left as it is.
fn settings_chosen(model: Model) -> Config = {
    let (setup, now) = (model.setup, settings_now(model))
    let (home, is_moved) = (setup.home, setup.home != setup.home_before)
    let weather = if !is_moved => now.weather
        else if home == () => { ...now.weather, place: "", latitude: 0.0, longitude: 0.0 }
        else => { ...now.weather, place: home.name, latitude: home.latitude, longitude: home.longitude, units: if !setup.is_first => now.weather.units else if home.country_code == "US" => "fahrenheit" else => "celsius" }
    let home_clock = if !is_moved => first(now.clocks) ?? LOCAL_CLOCK else if home == () => LOCAL_CLOCK else => { label: home.name, zone: home.zone }
    let clocks = if !is_moved && setup.clocks == skip(now.clocks, 1) => now.clocks else => [home_clock] + setup.clocks
    let watchlist = map(setup.stocks, (stock) => stock.symbol)
    {
        ...now, weather: weather, clocks: clocks, views: views_chosen(model.view_choices), theme: setup.theme,
        layout: if setup.opens_today => "today" else if now.layout == "today" => "overview" else => now.layout,
        markets: { ...now.markets, watchlist: watchlist, favourites: filter(now.markets.favourites, (symbol) => contains(watchlist, symbol)) },
    }
}

/// Whether anything was chosen that isn't so already.
share fn is_setup_changed(model: Model) -> Bool =
    settings_chosen(model) != settings_now(model) || any(model.setup.interests, (interest) => interest.is_on != interest.was_on)

/// What was chosen kept: in the model, the store and config.toml. The
/// feeds and the weather are due at once (tui/app.ol asks for them).
share fn keep_setup(boot: Boot, model: Model) -> (Model, [Map]) = {
    let (setup, now, chosen) = (model.setup, settings_now(model), settings_chosen(model))
    let changes = interest_changes(setup.interests, map(model.feeds, (feed) => feed.url), model.industries, setup.is_first)
    let added = map(changes.added, (feed) => new_stored_feed(feed))
    let due = fold(["feeds", "weather", "zones"], model.slots, (slots, name) => map_set(slots, name, { ...slots[name], next_at: 0 }))
    let kept = with_rows({
        ...closed(model), config: chosen, theme_name: chosen.theme, look: look_of(chosen.theme, model.custom_themes),
        watchlist: chosen.markets.watchlist, favourites: chosen.markets.favourites, industries: changes.industries, page_rows_key: (),
        feeds: filter(model.feeds, (feed) => !contains(changes.dropped, feed.url)) + added,
        items: without_feeds(model.items, changes.dropped), slots: due,
    })
    let stored = store_effect(boot, (store) => {
        for url in changes.dropped { remove_feed(store, url)? }
        for feed in added { save_feed(store, feed)? }
        for (key, value) in [("topics", changes.industries), ("watchlist", kept.watchlist), ("favourites", kept.favourites), ("tour_seen", true)] { save_meta(store, key, value)? }
        Ok(())
    })
    let written = if chosen == now && !setup.is_first => [] else => settings_effect(boot, (text) => config_text_updated(text, now, chosen))
    (kept, stored + written)
}

/// The setup closed with nothing kept. On a first run the settings are
/// written with their defaults, so it isn't opened again.
share fn drop_setup(boot: Boot, model: Model) -> (Model, [Map]) = {
    let dropped = { ...closed(model), look: look_of(model.theme_name, model.custom_themes), slots: map_set(model.slots, "feeds", { ...model.slots.feeds, next_at: if model.setup.is_first => 0 else => model.slots.feeds.next_at }) }
    (dropped, [focus(home_key(dropped))] + (if model.setup.is_first => settings_effect(boot, (text) => text) + store_effect(boot, (store) => save_meta(store, "tour_seen", true)) else => []))
}

fn closed(model: Model) -> Model = { ...model, setup: (), view_choices: () }

// The items without the entries of the feeds dropped, unless saved.
fn without_feeds(items: Map, urls: [String]) -> Map = {
    if len(urls) == 0 => return items
    let prefixes = map(urls, (url) => "feed:" + url + "#")
    fold(map_keys(items), items, (kept, id) => if items[id].state != "saved" && any(prefixes, (prefix) => str.starts_with(id, prefix)) => map_remove(kept, id) else => kept)
}
