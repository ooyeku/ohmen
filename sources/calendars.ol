//! sources/calendars: the calendars of config.toml's `[[calendars]]`,
//! fetched from their iCal addresses and laid out as the meetings of
//! the days around now. A zone's offset on a day is asked of the
//! system's clock (`date` under `TZ`), once a day of the stretch, so a
//! meeting after a change of summer time is at its right hour.

use core.calendar { Meeting, parse_ics, meetings_between, zones_of }
use core.config { CalendarSource }
use sources.net { Response, body_of }

/// What came: the meetings of every calendar that answered, and each
/// one that did not as `(name, why)`.
share type CalendarsFetched = { meetings: [Meeting], failures: [(String, String)], from: Int, to: Int }

let SECONDS_A_DAY = 86400
/// The days laid out: from yesterday to this many ahead.
share let CALENDAR_DAYS_AHEAD = 45

/// Fetch each calendar side by side and lay out its meetings from the
/// day before `now` to CALENDAR_DAYS_AHEAD after it.
share fn fetch_calendars(get: (String, Map) -> Result<Response, String>, sources: [CalendarSource], now: Int) -> Result<CalendarsFetched, String> = {
    let today = now / SECONDS_A_DAY
    let (from, to) = (today - 1, today + CALENDAR_DAYS_AHEAD)
    let answers = par_map(sources, (source) => (source, match get(address_of(source.url), #{ "Accept": "text/calendar" }) {
        Ok(response) => body_of(response),
        Err(why) => Err(why),
    }))
    let read = map(filter(answers, (pair) => is_ok(pair[1])), (pair) => (pair[0], parse_ics(unwrap(pair[1]))))
    let zones = col.unique(flatten(map(read, (pair) => zones_of(pair[1]))) + ["local"])
    let offsets = zone_days(zones, from - 1, to + 1)
    let offset_at = (zone, moment) => offsets[zone + "@" + to_string(moment / SECONDS_A_DAY)] ?? offsets[zone + "@" + to_string(today)] ?? 0
    let meetings = flatten(map(read, ((source, events)) => meetings_between(events, source.name, from, to, offset_at)))
    let failures = map(filter(answers, (pair) => is_err(pair[1])), (pair) => (pair[0].name, match pair[1] {
        Err(why) => show(why),
        _ => "",
    }))
    Ok({ meetings: col.sort_by(meetings, (meeting) => meeting.start), failures: failures, from: from, to: to })
}

// webcal:// is https:// to anything but a calendar app.
fn address_of(url: String) -> String =
    if str.starts_with(url, "webcal://") => "https://" + str.substring(url, 9, str.length(url)) else => url

// Each zone's offset at noon UTC of each day, keyed `zone@day`. The
// clock is asked only where a zone's offset could have changed: at the
// ends of the stretch, and in halves between two that differ.
fn zone_days(zones: [String], from: Int, to: Int) -> Map<String, Int> = fold(zones, #{}, (all, zone) => {
    let ask = (day) => offset_on(zone, day * SECONDS_A_DAY + SECONDS_A_DAY / 2)
    fold(offsets_between(ask, from, to, ask(from), ask(to)), all, (kept, (day, offset)) => map_set(kept, zone + "@" + to_string(day), offset))
})

fn offsets_between(ask: (Int) -> Int, from: Int, to: Int, at_from: Int, at_to: Int) -> [(Int, Int)] = {
    if at_from == at_to => return map(from..to + 1, (day) => (day, at_from))
    if to - from <= 1 => return [(from, at_from), (to, at_to)]
    let middle = (from + to) / 2
    let at_middle = ask(middle)
    offsets_between(ask, from, middle, at_from, at_middle) + drop(offsets_between(ask, middle, to, at_middle, at_to), 1)
}

// A zone's offset from UTC at a moment, in seconds: BSD's `date -r`,
// else GNU's `date -d @`; 0 when neither answers.
fn offset_on(zone: String, moment: Int) -> Int = {
    let environment = if zone == "local" => #{} else => #{ "TZ": zone }
    let tries = [["date", "-r", to_string(moment), "+%z"], ["date", "-d", "@" + to_string(moment), "+%z"]]
    let answered = first(filter(map(tries, (command) => match os.exec(command, { env: environment }) {
        Ok(run) if run.code == 0 => offset_seconds(str.trim(run.stdout)),
        _ => (),
    }), (offset) => offset != ()))
    answered ?? 0
}

fn offset_seconds(text: String) -> Int | () = {
    if str.length(text) != 5 => return ()
    let sign = if str.starts_with(text, "-") => -1 else => 1
    let hours = unwrap_or(str.parse_int(str.substring(text, 1, 3)), 0)
    let minutes = unwrap_or(str.parse_int(str.substring(text, 3, 5)), 0)
    sign * (hours * 3600 + minutes * 60)
}
