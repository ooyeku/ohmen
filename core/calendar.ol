//! calendar: the events of iCalendar (.ics) files, and their meetings
//! over a stretch of days. A calendar's private address (Google's
//! "secret address in iCal format", Outlook's "publish a calendar",
//! Fastmail's or iCloud's shared link) is fetched by sources/calendars.ol;
//! this reads what came. Repeating events are laid out by their RRULE
//! (daily, weekly on given days, monthly on a date or the nth weekday,
//! yearly), less their EXDATEs, with moved ones (RECURRENCE-ID) in
//! their new place. Pure: a zone's offset at a moment is asked of
//! `offset_at`, which the caller answers.

use core.times { local_fields, moment_of, local_day_number }

/// A day's meeting, as the Agenda shows it. `start` and `end` are Unix
/// seconds; an all-day one has `day`, its day number, and starts at
/// that day's midnight UTC. `link` is where to join it, when it says.
share type Meeting = {
    id: String, title: String, start: Int, end: Int, all_day: Bool, day: Int,
    location: String, link: String, calendar: String,
}

/// An event as the file has it: its first time in its zone's clock
/// (`date` a day number, `time` seconds into the day), its length, and
/// how it repeats.
share type CalendarEvent = {
    uid: String, title: String, location: String, link: String,
    date: Int, time: Int, zone: String, all_day: Bool, length: Int,
    rule: Map | (), skipped: [Int], moved_from: Int | (), cancelled: Bool,
}

let SECONDS_A_DAY = 86400
// The most times one event is tried, however long it repeats.
let MOST_REPEATS = 3000
let DAY_CODES = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]

// Outlook writes Windows' names for zones.
let WINDOWS_ZONES = #{
    "eastern standard time": "America/New_York", "central standard time": "America/Chicago",
    "mountain standard time": "America/Denver", "pacific standard time": "America/Los_Angeles",
    "gmt standard time": "Europe/London", "w. europe standard time": "Europe/Berlin",
    "romance standard time": "Europe/Paris", "central europe standard time": "Europe/Budapest",
    "india standard time": "Asia/Kolkata", "tokyo standard time": "Asia/Tokyo",
    "aus eastern standard time": "Australia/Sydney", "utc": "UTC",
}

// ── reading the file ────────────────────────────────────────────────

/// The events of an .ics file's text. A line it cannot read is passed
/// over; an event with no start is left out.
share fn parse_ics(text: String) -> [CalendarEvent] = {
    let mut events = []
    let mut fields = ()
    for line in unfolded_lines(text) {
        if line == "BEGIN:VEVENT" => { fields = [] }
        else if line == "END:VEVENT" => {
            let event = if fields == () => () else => event_of(fields)
            if event != () => { events = events + [event] }
            fields = ()
        } else if fields != () => {
            let field = field_of(line)
            if field != () => { fields = fields + [field] }
        }
    }
    events
}

// A long line goes on in the next one that starts with a space or a tab.
fn unfolded_lines(text: String) -> [String] = {
    let mut lines = []
    for raw in str.split(str.replace(text, "\r\n", "\n"), "\n") {
        if (str.starts_with(raw, " ") || str.starts_with(raw, "\t")) && len(lines) > 0 => {
            lines = take(lines, len(lines) - 1) + [last(lines) + str.substring(raw, 1, str.length(raw))]
        } else => { lines = lines + [str.trim_end(raw)] }
    }
    lines
}

// `DTSTART;TZID=Europe/Berlin:20261221T093000` as its name, its
// parameters and its value.
fn field_of(line: String) -> Map | () = {
    let colon = str.index_of(line, ":")
    if colon == () => return ()
    let head = str.split(str.substring(line, 0, colon), ";")
    let params = fold(drop(head, 1), #{}, (all, param) => {
        let equals = str.index_of(param, "=")
        if equals == () => all else => map_set(all, str.to_upper(str.substring(param, 0, equals)), str.replace(str.substring(param, equals + 1, str.length(param)), "\"", ""))
    })
    { name: str.to_upper(head[0]), params: params, value: str.substring(line, colon + 1, str.length(line)) }
}

fn first_field(fields: [Map], name: String) -> Map | () = first(filter(fields, (field) => field.name == name))
fn field_text(fields: [Map], name: String) -> String = match first_field(fields, name) {
    () => "",
    field => unescaped(field.value),
}

fn unescaped(value: String) -> String =
    str.replace(str.replace(str.replace(str.replace(str.replace(value, "\\n", "\n"), "\\N", "\n"), "\\,", ","), "\\;", ";"), "\\\\", "\\")

fn event_of(fields: [Map]) -> CalendarEvent | () = {
    let start = first_field(fields, "DTSTART")
    if start == () => return ()
    let begins = stamp_of(start)
    if begins == () => return ()
    let ends = match first_field(fields, "DTEND") {
        () => (),
        field => stamp_of(field),
    }
    let length = if ends != () => seconds_between(begins, ends)
        else => duration_seconds(field_text(fields, "DURATION")) ?? (if begins.all_day => SECONDS_A_DAY else => 0)
    let moved = match first_field(fields, "RECURRENCE-ID") {
        () => (),
        field => match stamp_of(field) {
            () => (),
            stamp => stamp.date,
        },
    }
    let skipped = flatten(map(filter(fields, (field) => field.name == "EXDATE"), (field) =>
        flatten(map(str.split(field.value, ","), (one) => match stamp_of({ ...field, value: one }) {
            () => [],
            stamp => [stamp.date],
        }))))
    let location = field_text(fields, "LOCATION")
    let url = field_text(fields, "URL")
    {
        uid: field_text(fields, "UID"),
        title: str.trim(field_text(fields, "SUMMARY")),
        location: str.trim(location),
        link: meeting_link([url, location, field_text(fields, "DESCRIPTION")]),
        date: begins.date, time: begins.time, zone: begins.zone, all_day: begins.all_day,
        length: max(0, length),
        rule: match first_field(fields, "RRULE") {
            () => (),
            field => rule_of(field.value),
        },
        skipped: skipped,
        moved_from: moved,
        cancelled: str.to_upper(field_text(fields, "STATUS")) == "CANCELLED",
    }
}

// A date-time as its zone's clock has it: `{ date, time, zone, all_day }`,
// the zone `"UTC"` for one ending in Z, `"local"` for one with none.
fn stamp_of(field: Map) -> Map | () = {
    let value = str.trim(field.value)
    let all_day = field.params["VALUE"] == "DATE" || str.length(value) == 8
    let date = day_of_digits(str.substring(value, 0, 8))
    if date == () => return ()
    if all_day => return { date: date, time: 0, zone: "local", all_day: true }
    let clock = str.substring(value, 9, 15)
    let hours = unwrap_or(str.parse_int(str.substring(clock, 0, 2)), 0)
    let minutes = unwrap_or(str.parse_int(str.substring(clock, 2, 4)), 0)
    let seconds = unwrap_or(str.parse_int(str.substring(clock, 4, 6)), 0)
    let zone = if str.ends_with(value, "Z") => "UTC" else => zone_name(field.params["TZID"] ?? "local")
    { date: date, time: hours * 3600 + minutes * 60 + seconds, zone: zone, all_day: false }
}

fn day_of_digits(digits: String) -> Int | () = {
    if str.length(digits) != 8 => return ()
    let parts = map([(0, 4), (4, 6), (6, 8)], ((from, to)) => str.parse_int(str.substring(digits, from, to)))
    if any(parts, (part) => !is_ok(part)) => return ()
    match moment_of(unwrap(parts[0]), unwrap(parts[1]), unwrap(parts[2]), 0, 0, 0) {
        () => (),
        moment => moment / SECONDS_A_DAY,
    }
}

/// A zone as the system knows it: Windows' names made IANA ones, a
/// leading `/` (some servers write `/Europe/Berlin`) dropped.
share fn zone_name(zone: String) -> String = {
    let trimmed = if str.starts_with(zone, "/") => str.substring(zone, 1, str.length(zone)) else => zone
    WINDOWS_ZONES[str.to_lower(trimmed)] ?? trimmed
}

fn seconds_between(begins: Map, ends: Map) -> Int = (ends.date - begins.date) * SECONDS_A_DAY + ends.time - begins.time

/// `PT1H30M`, `P1D`, `P1W` in seconds, or `()`.
share fn duration_seconds(text: String) -> Int | () = match re.captures("^-?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$", str.trim(text)) {
    Ok(found) if found != () => {
        let number = (at) => unwrap_or(str.parse_int(found[at] ?? "0"), 0)
        number(1) * 7 * SECONDS_A_DAY + number(2) * SECONDS_A_DAY + number(3) * 3600 + number(4) * 60 + number(5)
    },
    _ => (),
}

// Where to join: a video call's address before any other.
fn meeting_link(texts: [String]) -> String = {
    let addresses = flatten(map(texts, (text) => unwrap_or(re.find_all("https?://[^\\s<>\"']+", text), [])))
    let calls = filter(addresses, (address) => any(["zoom.us/", "meet.google.com/", "teams.microsoft.com/", "teams.live.com/", "webex.com/", "whereby.com/", "meet.jit.si/"], (host) => str.contains(address, host)))
    first(calls) ?? first(addresses) ?? ""
}

// `FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;UNTIL=20270101T000000Z` as a map.
fn rule_of(text: String) -> Map | () = {
    let parts = fold(str.split(text, ";"), #{}, (all, part) => {
        let equals = str.index_of(part, "=")
        if equals == () => all else => map_set(all, str.to_upper(str.substring(part, 0, equals)), str.substring(part, equals + 1, str.length(part)))
    })
    let frequency = parts["FREQ"] ?? ""
    if !contains(["DAILY", "WEEKLY", "MONTHLY", "YEARLY"], frequency) => return ()
    let until = match parts["UNTIL"] {
        () => (),
        stamp => match stamp_of({ name: "UNTIL", params: #{}, value: stamp }) {
            () => (),
            read => read.date,
        },
    }
    {
        frequency: frequency,
        interval: max(1, unwrap_or(str.parse_int(parts["INTERVAL"] ?? "1"), 1)),
        count: match parts["COUNT"] {
            () => (),
            count => unwrap_or(str.parse_int(count), ()),
        },
        until: until,
        days: if parts["BYDAY"] == () => [] else => map(str.split(parts["BYDAY"], ","), day_code_of),
        month_days: if parts["BYMONTHDAY"] == () => [] else => map(str.split(parts["BYMONTHDAY"], ","), (day) => unwrap_or(str.parse_int(day), 0)),
    }
}

// `2TU` as `{ nth: 2, weekday: 2 }`; `FR` as `{ nth: 0, weekday: 5 }`.
fn day_code_of(code: String) -> Map = {
    let trimmed = str.trim(code)
    let at = str.length(trimmed) - 2
    let nth = if at <= 0 => 0 else => unwrap_or(str.parse_int(str.substring(trimmed, 0, at)), 0)
    { nth: nth, weekday: col.index_of(DAY_CODES, str.substring(trimmed, max(0, at), str.length(trimmed))) ?? -1 }
}

// ── laying them out ─────────────────────────────────────────────────

/// The meetings of `events` that touch the days `from` to `to` (day
/// numbers, both in), in time order. `offset_at(zone, moment)` is a
/// zone's offset from UTC in seconds at about that moment; `"local"` is
/// the machine's.
share fn meetings_between(events: [CalendarEvent], calendar: String, from: Int, to: Int, offset_at: (String, Int) -> Int) -> [Meeting] = {
    let live = filter(events, (event) => !event.cancelled)
    let moved = filter(live, (event) => event.moved_from != ())
    let moved_away = (event) => map(filter(moved, (other) => other.uid == event.uid), (other) => other.moved_from)
    let masters = filter(live, (event) => event.moved_from == ())
    let laid = flatten(map(masters, (event) => {
        let skipped = event.skipped + moved_away(event)
        map(filter(dates_of(event, from - 1, to), (date) => !contains(skipped, date)), (date) => meeting_on(event, date, calendar, offset_at))
    })) + map(moved, (event) => meeting_on(event, event.date, calendar, offset_at))
    let wanted = filter(laid, (meeting) => {
        let first_day = if meeting.all_day => meeting.day else => local_day_number(meeting.start, offset_at("local", meeting.start))
        first_day <= to && (if meeting.all_day => meeting.day + max(1, meeting.end - meeting.start) / SECONDS_A_DAY - 1 >= from else => local_day_number(max(meeting.start, meeting.end - 1), offset_at("local", meeting.end)) >= from)
    })
    let kept = fold(wanted, #{}, (all, meeting) => if all[meeting.id] == () => map_set(all, meeting.id, meeting) else => all)
    col.sort_by(map_values(kept), (meeting) => meeting.start)
}

/// The meetings on `day` (a day number) of a clock `offset` seconds from
/// UTC, all-day ones first.
share fn meetings_on_day(meetings: [Meeting], day: Int, offset: Int) -> [Meeting] =
    filter(meetings, (meeting) => if meeting.all_day => day >= meeting.day && day < meeting.day + max(1, (meeting.end - meeting.start) / SECONDS_A_DAY)
        else => local_day_number(meeting.start, offset) == day || (local_day_number(meeting.start, offset) < day && local_day_number(meeting.end - 1, offset) >= day))
        |> col.sort_by((meeting) => if meeting.all_day => 0 else => meeting.start)

fn meeting_on(event: CalendarEvent, date: Int, calendar: String, offset_at: (String, Int) -> Int) -> Meeting = {
    let wall = date * SECONDS_A_DAY + event.time
    let start = if event.all_day => wall else => wall - offset_at(event.zone, wall)
    {
        id: `${calendar}:${event.uid}:${date}`, title: if event.title == "" => "(no title)" else => event.title,
        start: start, end: start + event.length, all_day: event.all_day, day: date,
        location: event.location, link: event.link, calendar: calendar,
    }
}

/// The days (in the event's own clock) an event is on, up to `to`, from
/// `from` on.
share fn dates_of(event: CalendarEvent, from: Int, to: Int) -> [Int] = {
    let rule = event.rule
    if rule == () => return if event.date >= from - 31 && event.date <= to => [event.date] else => []
    let last_day = min(to, rule.until ?? to)
    let mut found = []
    let mut counted = 0
    let mut step = 0
    while step < MOST_REPEATS {
        let candidates = filter(period_dates(event, rule, step), (date) => date >= event.date)
        if len(candidates) == 0 && period_start(event, rule, step) > last_day => { step = MOST_REPEATS }
        for date in candidates {
            if date <= last_day && (rule.count == () || counted < rule.count) => {
                counted = counted + 1
                if date >= from => { found = found + [date] }
            }
        }
        if period_start(event, rule, step) > last_day || (rule.count != () && counted >= rule.count) => { step = MOST_REPEATS }
        step = step + 1
    }
    found
}

// The first day of the `step`th period of a rule.
fn period_start(event: CalendarEvent, rule: Map, step: Int) -> Int = match rule.frequency {
    "DAILY" => event.date + step * rule.interval,
    "WEEKLY" => monday_of(event.date) + step * rule.interval * 7,
    "MONTHLY" => {
        let (year, month) = month_after(event.date, step * rule.interval)
        first_of(year, month)
    },
    _ => {
        let fields = local_fields(event.date * SECONDS_A_DAY, 0)
        first_of(fields.year + step * rule.interval, 1)
    },
}

// The days of the `step`th period that the rule picks.
fn period_dates(event: CalendarEvent, rule: Map, step: Int) -> [Int] = {
    let start = period_start(event, rule, step)
    let fields = local_fields(event.date * SECONDS_A_DAY, 0)
    match rule.frequency {
        "DAILY" => [start],
        "WEEKLY" => if len(rule.days) == 0 => [start + (event.date - monday_of(event.date))]
            else => col.sort(map(rule.days, (code) => start + (code.weekday + 6) % 7)),
        "MONTHLY" => {
            let here = local_fields(start * SECONDS_A_DAY, 0)
            let days_in = days_in_month(here.year, here.month)
            if len(rule.days) > 0 => col.sort(flatten(map(rule.days, (code) => nth_weekdays(start, days_in, code))))
            else if len(rule.month_days) > 0 => col.sort(flatten(map(rule.month_days, (day) => {
                let picked = if day < 0 => days_in + day + 1 else => day
                if picked >= 1 && picked <= days_in => [start + picked - 1] else => []
            })))
            else => if fields.day <= days_in => [start + fields.day - 1] else => []
        },
        _ => {
            let here = local_fields(start * SECONDS_A_DAY, 0)
            match moment_of(here.year, fields.month, fields.day, 0, 0, 0) {
                () => [],
                moment => [moment / SECONDS_A_DAY],
            }
        },
    }
}

// The days of a month (its first `first`, `days_in` long) that are the
// code's weekday: all of them, or the nth (from the end when negative).
fn nth_weekdays(first: Int, days_in: Int, code: Map) -> [Int] = {
    let all = filter(first..first + days_in, (day) => (day + 4) % 7 == code.weekday)
    if code.nth == 0 => all
    else if code.nth > 0 => if code.nth <= len(all) => [all[code.nth - 1]] else => []
    else => if -code.nth <= len(all) => [all[len(all) + code.nth]] else => []
}

fn monday_of(day: Int) -> Int = day - (day + 3) % 7

fn month_after(day: Int, months: Int) -> (Int, Int) = {
    let fields = local_fields(day * SECONDS_A_DAY, 0)
    let index = fields.year * 12 + fields.month - 1 + months
    (index / 12, index % 12 + 1)
}

fn first_of(year: Int, month: Int) -> Int = (moment_of(year, month, 1, 0, 0, 0) ?? 0) / SECONDS_A_DAY

fn days_in_month(year: Int, month: Int) -> Int = {
    let (next_year, next_month) = if month == 12 => (year + 1, 1) else => (year, month + 1)
    first_of(next_year, next_month) - first_of(year, month)
}

/// The zones a calendar's events are written in.
share fn zones_of(events: [CalendarEvent]) -> [String] = col.unique(map(filter(events, (event) => !event.all_day), (event) => event.zone))
