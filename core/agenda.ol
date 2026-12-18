//! agenda: days, weeks and months as the Agenda lays them out. A day is
//! its number since 1970-01-01. Pure.

use core.times { local_fields, date_to_day_number, month_name, weekday_names }

/// The stretches of time the Agenda shows.
share let AGENDA_SPANS = ["week", "month", "day"]

let SECONDS_A_DAY = 86400
let DAYS_A_WEEK = 7

/// The calendar fields of a day.
fn fields_of(day: Int) -> Any = local_fields(day * SECONDS_A_DAY, 0)

/// The Monday of the week `day` is in.
share fn monday_of(day: Int) -> Int = day - (fields_of(day).weekday + 6) % DAYS_A_WEEK

/// The first and the last day of the span `day` is in.
share fn span_days(span: String, day: Int) -> (Int, Int) = match span {
    "day" => (day, day),
    "week" => (monday_of(day), monday_of(day) + DAYS_A_WEEK - 1),
    _ => {
        let first_day = day - fields_of(day).day + 1
        (first_day, first_of_next_month(first_day) - 1)
    },
}

// Every month is over 31 days after its first.
fn first_of_next_month(first_day: Int) -> Int = first_day + 31 - fields_of(first_day + 31).day + 1

/// A day in the span before or after the one `day` is in.
share fn shifted_day(span: String, day: Int, step: Int) -> Int = {
    let (from, to) = span_days(span, day)
    if step == 0 => day else if span == "month" => (if step > 0 => to + 1 else => span_days(span, from - 1)[0]) else => day + step * (to - from + 1)
}

/// The weeks of the month `day` is in, Monday first, whole weeks.
share fn month_weeks(day: Int) -> [[Int]] = {
    let (from, to) = span_days("month", day)
    let start = monday_of(from)
    map(0..(to - start) / DAYS_A_WEEK + 1, (week) => map(0..DAYS_A_WEEK, (index) => start + week * DAYS_A_WEEK + index))
}

/// A day in words: `Fri 18 Dec`.
share fn day_title(day: Int) -> String = {
    let fields = fields_of(day)
    `${weekday_names()[fields.weekday]} ${fields.day} ${month_name(fields.month)}`
}

/// A span in words: `Fri 18 Dec 2026`, `14 Dec to 20 Dec 2026`, `Dec 2026`.
share fn span_title(span: String, day: Int) -> String = {
    let (from, to) = span_days(span, day)
    let (start, end) = (fields_of(from), fields_of(to))
    match span {
        "day" => `${day_title(day)} ${start.year}`,
        "week" => `${start.day} ${month_name(start.month)} to ${end.day} ${month_name(end.month)} ${end.year}`,
        _ => `${month_name(start.month)} ${start.year}`,
    }
}

/// The day of the month of a day.
share fn day_of_month(day: Int) -> Int = fields_of(day).day
