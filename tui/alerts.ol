//! alerts: the price alerts checked as quotes come, and once at the start
//! against the prices of the time ohmen was closed.

use heddle { task }
use core.store { save_meta }
use core.times { moment_words, day_words }
use core.crossings { first_crossing }
use core.providers.quotes { QuoteAlert, alert_words, is_alert_met }
use sources.market_source { fetch_bars_since }
use tui.model { Boot, Model, Message, FiredAlert }
use tui.common { SECONDS_A_MINUTE, fetched_value, with_notice, store_effect }
use tui.desktop { desktop_notice }

let SECONDS_A_DAY = 86400
let MOST_FIRED_KEPT = 50
// Closed for less than this, there is nothing to look up.
let SHORTEST_CLOSED = 30 * SECONDS_A_MINUTE
// How often the prices of the closed time are asked for before ohmen
// says it could not check.
let MOST_TRIES = 3

/// When an alert was told: as it went off, or at the next start.
share fn told_at(fired: FiredAlert) -> Int = fired.found_at ?? fired.time

/// "14:30", "Tue 15 Dec 14:30", or the day alone when only that is known.
share fn fired_words(model: Model, fired: FiredAlert) -> String =
    if fired.by_day == true => day_words(fired.time, model.offsets.local) else => moment_words(fired.time, model.now, model.offsets.local)

/// New quotes against the alerts. The first ones after a start wait for
/// the closed time to be looked up, so an alert is told with the time it
/// went off.
share fn check_alerts(boot: Boot, model: Model) -> (Model, [Map]) = {
    let since = model.alerts_since
    if since == () || len(model.alerts) == 0 || model.now - since < SHORTEST_CLOSED => return told(boot, { ...model, alerts_since: () }, met_now(model))
    if model.alerts_asking => return (model, [])
    let (get, now, alerts, fired) = (boot.get, model.now, model.alerts, model.alerts_fired)
    ({ ...model, alerts_asking: true }, [task("alerts.missed", () => find_missed(get, alerts, fired, since, now), { key: "alerts.missed" })])
}

// The alerts that went off since `since`, and why any could not be
// checked. One told within a day before does not go off again.
fn find_missed(get: Any, alerts: [QuoteAlert], fired: [FiredAlert], since: Int, now: Int) -> Map = {
    let symbols = col.unique(map(alerts, (alert) => alert.symbol))
    let answers = fold(symbols, #{}, (all, symbol) => map_set(all, symbol, fetch_bars_since(get, symbol, since, now)))
    let missed = flatten(map(alerts, (alert) => match answers[alert.symbol] {
        Err(_) => [],
        Ok(found) => {
            let words = alert_words(alert)
            let last_told = fold(filter(fired, (each) => each.words == words), 0, (latest, each) => max(latest, told_at(each) + SECONDS_A_DAY))
            let crossing = first_crossing(alert, found.bars, max(since, last_told), found.step)
            if crossing == () => [] else => [{ words: words, symbol: alert.symbol, price: crossing.price, time: crossing.time, by_day: crossing.by_day, while_closed: true, found_at: now }]
        },
    }))
    let problems = flatten(map(symbols, (symbol) => match answers[symbol] { Err(why) => [show(why)], Ok(_) => [] }))
    { missed: missed, problem: first(problems) ?? "" }
}

/// The closed time looked up: what went off then is told, then the check
/// the quotes were waiting for. When prices did not come they are asked
/// for again with the next quotes, MOST_TRIES times.
share fn on_missed_found(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let answer = match fetched_value(message, ["missed"]) {
        Ok(found) => found,
        Err(why) => { missed: [], problem: why },
    }
    let tries = model.alerts_tries + 1
    let is_over = answer.problem == "" || tries >= MOST_TRIES
    let asked = { ...model, alerts_asking: false, alerts_tries: tries, alerts_since: if is_over => () else => model.alerts_since }
    let missed_words = map(answer.missed, (fired) => fired.words)
    let (checked, effects) = told(boot, asked, answer.missed + filter(met_now(asked), (fired) => !contains(missed_words, fired.words)))
    if answer.problem == "" || !is_over || len(answer.missed) > 0 => return (checked, effects)
    let (noticed, notice_effects) = with_notice(checked, `Alerts for the time ohmen was closed could not be checked: ${answer.problem}`)
    (noticed, effects + notice_effects)
}

// The alerts the quotes meet now that have not been told.
fn met_now(model: Model) -> [FiredAlert] = {
    let met = filter(model.alerts, (alert) => model.quotes[alert.symbol] != () && is_alert_met(alert, model.quotes[alert.symbol]) && !contains(model.alerts_met, alert_words(alert)))
    map(met, (alert) => { words: alert_words(alert), symbol: alert.symbol, price: model.quotes[alert.symbol].price, time: model.now, by_day: false, while_closed: false, found_at: model.now })
}

// Alerts told: a notice, kept for Today, and not told again. The time of
// the check is kept for the next start, once the closed time is settled.
fn told(boot: Boot, model: Model, fired: [FiredAlert]) -> (Model, [Map]) = {
    let now = model.now
    let checked = if model.alerts_since != () => [] else => store_effect(boot, (store) => save_meta(store, "alerts_checked_at", now))
    if len(fired) == 0 => return (model, checked)
    let all_fired = take(fired + model.alerts_fired, MOST_FIRED_KEPT)
    let changed = { ...model, alerts_fired: all_fired, alerts_met: model.alerts_met + map(fired, (each) => each.words) }
    let words = map(fired, (each) => if each.while_closed == true => `${each.words} while closed, ${fired_words(model, each)}` else => each.words)
    let (noticed, effects) = with_notice(changed, "Alert: " + str.join(words, "; "))
    let title = if len(fired) == 1 => "Price alert: " + fired[0].symbol else => `${len(fired)} price alerts`
    (noticed, effects + checked + desktop_notice(model, title, str.join(words, "; ")) + store_effect(boot, (store) => save_meta(store, "alerts_fired", all_fired)))
}
