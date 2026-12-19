//! times: reading the dates sources write and saying a moment as a clock
//! does. Feeds date their entries in RFC 822 (`Tue, 15 Dec 2026 14:05:00
//! GMT`, RSS) or RFC 3339 (`2026-12-15T14:05:00Z`, Atom and JSON Feed),
//! each with its own liberties. Every moment here is Unix seconds; a
//! place's time is a moment and an offset from UTC in seconds. Pure.

let MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
let MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
let WEEKDAY_NAMES = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
let SECONDS_AN_HOUR = 3600
let SECONDS_A_MINUTE = 60
let SECONDS_A_DAY = 86400

// The zone names RFC 822 allows, and the ones feeds use anyway.
let ZONE_OFFSETS = #{
    "gmt": 0, "ut": 0, "utc": 0, "z": 0,
    "est": -18000, "edt": -14400, "cst": -21600, "cdt": -18000,
    "mst": -25200, "mdt": -21600, "pst": -28800, "pdt": -25200,
    "bst": 3600, "cet": 3600, "cest": 7200, "ist": 19800, "jst": 32400, "aest": 36000,
}

let RFC822_PATTERN = "(?i)(\\d{1,2})\\s+([a-z]{3})[a-z]*\\.?\\s+(\\d{2,4})\\s+(\\d{1,2}):(\\d{2})(?::(\\d{2}))?\\s*([+-]\\d{4}|[a-z]+)?"
let RFC3339_PATTERN = "(\\d{4})-(\\d{2})-(\\d{2})(?:[T ](\\d{2}):(\\d{2})(?::(\\d{2}))?(?:\\.\\d+)?)?\\s*(Z|z|[+-]\\d{2}:?\\d{2})?"

/// The moment `text` names, in Unix seconds, read as RFC 822 or RFC 3339
/// (a date alone is its midnight UTC); `()` when it names none.
share fn parse_feed_time(text: String) -> Int | () = {
    let trimmed = str.trim(text)
    if trimmed == "" => return ()
    match re.captures(RFC3339_PATTERN, trimmed) {
        Ok(parts) if parts != () => moment_of(
            to_number(parts[1]), to_number(parts[2]), to_number(parts[3]),
            to_number(parts[4] ?? "0"), to_number(parts[5] ?? "0"), to_number(parts[6] ?? "0"),
            offset_of_zone(parts[7] ?? "Z")),
        _ => match re.captures(RFC822_PATTERN, trimmed) {
            Ok(parts) if parts != () => {
                let month = col.index_of(MONTHS, str.to_lower(parts[2]))
                if month == () => return ()
                moment_of(
                    full_year(to_number(parts[3])), month + 1, to_number(parts[1]),
                    to_number(parts[4]), to_number(parts[5]), to_number(parts[6] ?? "0"),
                    offset_of_zone(parts[7] ?? "GMT"))
            },
            _ => (),
        },
    }
}

/// The moment of a calendar date and time at `offset_seconds` from UTC,
/// in Unix seconds; `()` for a day the calendar has not.
share fn moment_of(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int, offset_seconds: Int = 0) -> Int | () = {
    match dates.date(year, month, day) {
        Ok(date) => {
            let day_number = unwrap(dates.epoch_day(date))
            day_number * SECONDS_A_DAY + hour * SECONDS_AN_HOUR + minute * SECONDS_A_MINUTE + second - offset_seconds
        },
        Err(_) => (),
    }
}

/// The offset from UTC, in seconds, that a zone written in a date says:
/// `Z`, `+02:00`, `-0500`, `EST`; 0 for a name it does not know.
share fn offset_of_zone(zone: String) -> Int = {
    let lowered = str.to_lower(str.trim(zone))
    if str.starts_with(lowered, "+") || str.starts_with(lowered, "-") => {
        let digits = str.replace(str.substring(lowered, 1, str.length(lowered)), ":", "")
        let hours = to_number(str.substring(digits, 0, 2))
        let minutes = to_number(str.substring(digits, 2, 4))
        let sign = if str.starts_with(lowered, "-") => -1 else => 1
        sign * (hours * SECONDS_AN_HOUR + minutes * SECONDS_A_MINUTE)
    } else => ZONE_OFFSETS[lowered] ?? 0
}

/// A moment's calendar fields at a place: month 1 to 12, weekday 0 for
/// Sunday, and the day number (days since 1970-01-01).
share type CalendarFields = { year: Int, month: Int, day: Int, hour: Int, minute: Int, weekday: Int, day_number: Int }

/// The calendar fields of a moment at a place: `{ year, month, day,
/// hour, minute, weekday }` (month 1–12, weekday 0 Sunday).
share fn local_fields(moment: Int, offset_seconds: Int) -> CalendarFields = {
    let local = moment + offset_seconds
    let day_number = floor_div(local, SECONDS_A_DAY)
    let seconds_into_day = local - day_number * SECONDS_A_DAY
    let date = unwrap(dates.from_epoch_day(day_number))
    {
        year: unwrap(dates.year(date)),
        month: unwrap(dates.month(date)),
        day: unwrap(dates.day(date)),
        hour: seconds_into_day / SECONDS_AN_HOUR,
        minute: (seconds_into_day % SECONDS_AN_HOUR) / SECONDS_A_MINUTE,
        weekday: (day_number + 4) % 7,
        day_number: day_number,
    }
}

/// A moment as a 24-hour clock shows it at a place: `09:05`.
share fn clock_words(moment: Int, offset_seconds: Int) -> String = {
    let fields = local_fields(moment, offset_seconds)
    `${two_digits(fields.hour)}:${two_digits(fields.minute)}`
}

/// A moment's day as a header says it at a place: `Tue 15 Dec`.
share fn day_words(moment: Int, offset_seconds: Int) -> String = {
    let fields = local_fields(moment, offset_seconds)
    `${WEEKDAY_NAMES[fields.weekday]} ${fields.day} ${MONTH_NAMES[fields.month - 1]}`
}

/// A moment as short as it can be said: the clock today (`09:05`), the
/// day before it otherwise (`Tue 15 Dec 09:05`).
share fn moment_words(moment: Int, now: Int, offset_seconds: Int) -> String = {
    let clock = clock_words(moment, offset_seconds)
    if local_day_number(moment, offset_seconds) == local_day_number(now, offset_seconds) => clock else => day_words(moment, offset_seconds) + " " + clock
}

/// The day number (days since 1970-01-01) of a moment at a place.
share fn local_day_number(moment: Int, offset_seconds: Int) -> Int =
    floor_div(moment + offset_seconds, SECONDS_A_DAY)

/// The ISO date (`2026-12-15`) of a day number.
share fn day_number_to_date(day_number: Int) -> String = to_string(unwrap(dates.from_epoch_day(day_number)))

/// An ISO date as the screen says it: `15 Dec 2026`; anything else as it
/// is.
share fn date_words(date: String) -> String = {
    let day_number = date_to_day_number(date)
    if day_number == () => return date
    let fields = local_fields(day_number * SECONDS_A_DAY, 0)
    `${fields.day} ${MONTH_NAMES[fields.month - 1]} ${fields.year}`
}

/// The day number of an ISO date, or `()` when it is none.
share fn date_to_day_number(date: String) -> Int | () = match dates.epoch_day(date) {
    Ok(day_number) => day_number,
    Err(_) => (),
}

/// A short name for a day relative to today: `today`, `tomorrow`,
/// `yesterday`, a weekday within the week ahead (`Fri`), else `18 Dec`.
share fn relative_day_words(day_number: Int, today: Int) -> String = {
    let ahead = day_number - today
    if ahead == 0 => "today"
    else if ahead == 1 => "tomorrow"
    else if ahead == -1 => "yesterday"
    else if ahead > 1 && ahead < 7 => WEEKDAY_NAMES[(day_number + 4) % 7]
    else => {
        let fields = local_fields(day_number * SECONDS_A_DAY, 0)
        `${fields.day} ${MONTH_NAMES[fields.month - 1]}`
    }
}

/// A month's short name, 1 for January.
share fn month_name(month: Int) -> String = MONTH_NAMES[month - 1]

/// Weekday names as they are written, Sunday first.
share fn weekday_names() -> [String] = WEEKDAY_NAMES

fn floor_div(value: Int, divisor: Int) -> Int = if value >= 0 => value / divisor else => -((divisor - 1 - value) / divisor)

fn two_digits(number: Int) -> String = if number < 10 => `0${number}` else => to_string(number)

fn full_year(year: Int) -> Int = if year < 100 => (if year < 70 => 2000 + year else => 1900 + year) else => year

fn to_number(text: String | ()) -> Int = unwrap_or(str.parse_int(text ?? "0"), 0)
