//! fetching: the one scheduler and what each source's answer does to
//! the model.

use tui.theme { look_of, is_theme }
use heddle { task, focus, every }
use core.item { merge_fetched_item }
use core.hn { hn_id_of }
use core.store { save_meta }
use core.schedule { slot_after_success, slot_after_failure, due_names, slot_with_pace }
use core.providers.quotes { alert_words, is_alert_met }
use core.config { Config, config_from_text, wants_weather }
use fetch.hacker_news { fetch_hn_tab }
use fetch.feeds { refresh_feeds }
use fetch.markets { fetch_quotes, fetch_weather, zone_offsets }
use tui.model { Boot, Model, Message, with_rows, panel_key }
use tui.common { SECONDS_A_MINUTE, SECONDS_AN_HOUR, fetched_value, with_notice, store_effect, filter_failures }

let MOST_FIRED_KEPT = 50

share fn read_clock() -> Int = time.now_ms() / 1000

/// The clock read: whatever is due starts. The model moves only when
/// something starts or the minute turns, since nothing on screen is
/// finer than a minute: an idle tick draws no frame.
share fn on_clock(boot: Boot, model: Model, now: Any) -> (Model, [Map]) = {
    if typeof(now) != "Int" => return (model, [])
    let (scheduled, effects) = due_effects(boot, { ...model, now: now })
    if len(effects) == 0 && now / SECONDS_A_MINUTE == model.now / SECONDS_A_MINUTE => (model, []) else => (scheduled, effects)
}

// Everything the schedule says is due at the model's moment, marked
// running so it is not started twice.
share fn due_effects(boot: Boot, model: Model) -> (Model, [Map]) = {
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

fn source_effects(boot: Boot, model: Model, name: String) -> [Map] = match name {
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

share fn hn_effect(boot: Boot, model: Model, tab: String) -> Map = {
    let count = model.config.hn.stories
    task("hn.fetched", () => fetch_hn_tab(boot.store, boot.get, tab, count, model.now), { key: "hn" })
}

share fn quotes_effect(boot: Boot, model: Model, symbols: [String]) -> Map = task("quotes.fetched", () => fetch_quotes(boot.store, boot.get, symbols, model.now), { key: "quotes:" + str.join(symbols, ",") })

share fn refresh_everything(boot: Boot, model: Model) -> (Model, [Map]) = {
    let slots = fold(map_keys(model.slots), model.slots, (all, name) => map_set(all, name, { ...all[name], next_at: 0 }))
    let feeds = map(model.feeds, (feed) => { ...feed, next_at: 0 })
    let (scheduled, effects) = due_effects(boot, { ...model, slots: slots, feeds: feeds })
    let (noticed, notice_effects) = with_notice(scheduled, if len(effects) == 0 => "Already refreshing" else => "Refreshing")
    (noticed, effects + notice_effects)
}

share fn on_hn_fetched(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let running = filter(model.running, (name) => name != "hn")
    match fetched_value(message, ["tab", "ids", "stories"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "hn", slot_after_failure(model.slots.hn, "hn", model.now, why)), failures: map_set(model.failures, "Hacker News", why) }, []),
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

share fn on_feeds_fetched(model: Model, message: Message) -> (Model, [Map]) = {
    let running = filter(model.running, (name) => name != "feeds")
    match fetched_value(message, ["feeds", "items", "failures"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "feeds", slot_after_failure(model.slots.feeds, "feeds", model.now, why)), failures: map_set(model.failures, "Feeds", why) }, []),
        Ok(answer) => {
            let by_url = fold(answer.feeds, #{}, (all, feed) => map_set(all, feed.url, feed))
            let feeds = map(model.feeds, (feed) => by_url[feed.url] ?? feed)
            let items = fold(answer.items, model.items, (all, item) => map_set(all, item.id, merge_fetched_item(all[item.id], item)))
            let failures = fold(filter(feeds, (feed) => feed.failures > 0), filter_failures(model.failures, (name) => !str.starts_with(name, "feed ") && name != "Feeds"), (all, feed) =>
                map_set(all, "feed " + (if feed.title == "" => feed.url else => feed.title), feed.error))
            let any_answered = len(answer.failures) < len(answer.feeds)
            let next_due = fold(feeds, model.now + model.config.feeds.refresh_minutes * SECONDS_A_MINUTE, (soonest, feed) => min(soonest, feed.next_at))
            let changed = {
                ...model,
                feeds: feeds,
                items: items,
                running: running,
                failures: failures,
                slots: map_set(model.slots, "feeds", { ...model.slots.feeds, failures: 0, next_at: next_due }),
                refreshed: if any_answered => map_set(model.refreshed, "feeds", model.now) else => model.refreshed,
            }
            (with_rows(changed), [])
        },
    }
}

share fn on_quotes_fetched(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let running = filter(model.running, (name) => name != "quotes")
    match fetched_value(message, ["quotes"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "quotes", slot_after_failure(model.slots.quotes, "quotes", model.now, why)), failures: map_set(model.failures, "Markets", why) }, []),
        Ok(answer) => {
            let none_came = len(answer.quotes) == 0 && len(answer.failures) > 0
            let quotes = fold(answer.quotes, model.quotes, (all, quote) => map_set(all, quote.symbol, quote))
            let any_open = any(answer.quotes, (quote) => quote.market_state != "closed")
            let pace = if any_open => model.config.markets.refresh_seconds else => SECONDS_AN_HOUR
            let slot = if none_came => slot_after_failure(model.slots.quotes, "quotes", model.now, answer.failures[0][1]) else => slot_after_success({ ...model.slots.quotes, every: pace }, "quotes", model.now)
            let newly_met = filter(model.alerts, (alert) => quotes[alert.symbol] != () && is_alert_met(alert, quotes[alert.symbol]) && !contains(model.alerts_met, alert_words(alert)))
            let failures = if len(answer.failures) == 0 => map_remove(model.failures, "Markets")
                else => map_set(model.failures, "Markets", if none_came => answer.failures[0][1] else => "no quote for " + str.join(map(answer.failures, (pair) => pair[0]), ", "))
            // A symbol that failed and has no quote yet is shown as a
            // problem in its row, never left loading.
            let answered = fold(answer.quotes, model.quote_problems ?? #{}, (all, quote) => map_remove(all, quote.symbol))
            let problems = fold(filter(answer.failures, (pair) => quotes[pair[0]] == ()), answered, (all, pair) => map_set(all, pair[0], pair[1]))
            let changed = with_rows({
                ...model,
                quotes: quotes,
                running: running,
                slots: map_set(model.slots, "quotes", slot),
                failures: failures,
                quote_problems: problems,
                alerts_met: model.alerts_met + map(newly_met, alert_words),
                refreshed: if none_came => model.refreshed else => map_set(model.refreshed, "quotes", model.now),
            })
            if len(newly_met) == 0 => return (changed, [])
            let fired = map(newly_met, (alert) => { words: alert_words(alert), symbol: alert.symbol, price: quotes[alert.symbol].price, time: model.now })
            let all_fired = take(fired + model.alerts_fired, MOST_FIRED_KEPT)
            let (noticed, effects) = with_notice({ ...changed, alerts_fired: all_fired }, "Alert: " + str.join(map(newly_met, alert_words), "; "))
            (noticed, effects + store_effect(boot, (store) => save_meta(store, "alerts_fired", all_fired)))
        },
    }
}

share fn on_weather_fetched(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let running = filter(model.running, (name) => name != "weather")
    match fetched_value(message, ["temperature"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "weather", slot_after_failure(model.slots.weather, "weather", model.now, why)), failures: map_set(model.failures, "Weather", why) }, []),
        Ok(weather) => (
            { ...model, weather: weather, running: running, slots: map_set(model.slots, "weather", slot_after_success(model.slots.weather, "weather", model.now)), failures: map_remove(model.failures, "Weather") },
            store_effect(boot, (store) => save_meta(store, "weather", weather))
        ),
    }
}

share fn on_zones_fetched(model: Model, message: Message) -> (Model, [Map]) = {
    let running = filter(model.running, (name) => name != "zones")
    let offsets = if message.error == () && typeof(message.result) == "Map" => map_merge(model.offsets, message.result) else => model.offsets
    ({ ...model, offsets: offsets, running: running, slots: map_set(model.slots, "zones", slot_after_success(model.slots.zones, "zones", model.now)) }, [])
}

share fn on_search_fetched(model: Model, message: Message) -> (Model, [Map]) = {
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

/// config.toml changed by hand: a watchlist or favourites it now names
/// differently win over the kept ones.
fn with_config_markets(model: Model, config: Config) -> Model = {
    let watchlist = if config.markets.watchlist != model.config.markets.watchlist => config.markets.watchlist else => model.watchlist
    let favourites = if config.markets.favourites != model.config.markets.favourites => config.markets.favourites else => model.favourites
    { ...model, watchlist: watchlist, favourites: filter(favourites, (symbol) => contains(watchlist, symbol)) }
}

// A theme the file changed is drawn at once; the gallery's preview, while
// it is open, stays on screen until it closes.
fn with_config_theme(model: Model, config: Config) -> Model = {
    if config.theme == model.config.theme || config.theme == model.theme_name || !is_theme(config.theme, model.custom_themes) => return model
    let chosen = { ...model, theme_name: config.theme }
    if model.gallery != () => chosen else => { ...chosen, look: look_of(config.theme, model.custom_themes) }
}

share fn on_config_read(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    if message.error != () => return with_notice(model, "could not read config.toml: " + show(message.error))
    match config_from_text(show(message.result)) {
        Err(why) => with_notice(model, why),
        // what ohmen wrote itself is already in the model, and said
        Ok(config) => if config == model.config && model.notice != "" => (model, []) else => {
            let slots = model.slots
                |> map_set("hn", slot_with_pace(model.slots.hn, config.hn.refresh_minutes * SECONDS_A_MINUTE, model.now))
                |> map_set("quotes", slot_with_pace(model.slots.quotes, config.markets.refresh_seconds, model.now))
                |> map_set("weather", { ...slot_with_pace(model.slots.weather, config.weather.refresh_minutes * SECONDS_A_MINUTE, model.now), next_at: 0 })
                |> map_set("zones", { ...model.slots.zones, next_at: 0 })
            let changed = with_rows({ ...with_config_theme(with_config_markets(model, config), config), config: config, slots: slots, keywords: col.unique(config.watch.keywords + model.keywords) })
            let (scheduled, effects) = due_effects(boot, changed)
            let (noticed, notice_effects) = with_notice(scheduled, "Settings reloaded")
            // Symbols the file added are fetched now, not at the next tick.
            let added = filter(changed.watchlist, (symbol) => !contains(model.watchlist, symbol))
            let fetch_added = if len(added) == 0 => [] else => [quotes_effect(boot, changed, added)]
            (noticed, effects + notice_effects + fetch_added)
        },
    }
}
