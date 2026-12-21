//! todo: to-dos written the way a person types them. `ship the parser fri
//! !high #work` is "ship the parser", due this Friday, high priority,
//! tagged work. To-dos fall into Today (due today or before), Upcoming
//! (due later) and Someday (no date). `every fri`, `every 2 weeks`,
//! `every month on 1` at the end makes one that repeats: done, it comes
//! back on its next day. Pure: the day is passed in.

use core.store { Todo }
use core.item { Item }
use core.times { day_number_to_date, date_to_day_number, weekday_names }

/// The buckets to-dos are shown in, in order.
share let TODO_BUCKETS = ["today", "upcoming", "someday"]

let ID_PREFIX = "todo:"
let DAYS_A_WEEK = 7
let MONDAY = 1
// What a phrase that names no day ("someday") answers.
let SOMEDAY = -1
let PRIORITY_WORDS = #{ "!high": "high", "!h": "high", "!!": "high", "!1": "high", "!low": "low", "!l": "low", "!3": "low", "!normal": "normal", "!2": "normal" }
let PRIORITY_ORDER = #{ "high": 0, "normal": 1, "low": 2 }
let TODAY_WORDS = ["today", "tod", "tonight", "eod"]
let TOMORROW_WORDS = ["tomorrow", "tmr", "tmrw"]
let SOMEDAY_WORDS = ["someday", "sometime", "later"]
let LONG_WEEKDAYS = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

/// A to-do read from what was typed, on day `today` (a day number),
/// made at `now_ms`. Priority (`!high`) and tags (`#work`) are taken from
/// anywhere; a date only from the words at the end (`fri`, `next week`,
/// `in 3 days`), so "fix the sat solver" keeps its words. The title is
/// what is left; `Err` when nothing is.
share fn parse_todo(typed: String, today: Int, now_ms: Int) -> Result<Todo, String> = {
    let mut words = []
    let mut priority = "normal"
    let mut tags = []
    for word in str.words(str.trim(typed)) {
        let lowered = str.to_lower(word)
        if PRIORITY_WORDS[lowered] != () => { priority = PRIORITY_WORDS[lowered] }
        else if str.starts_with(word, "#") && str.length(word) > 1 => { tags = tags + [str.substring(lowered, 1, str.length(lowered))] }
        else => { words = words + [word] }
    }
    let (dated_words, repeat) = words_and_trailing_repeat(words)
    let (title_words, typed_due) = words_and_trailing_date(dated_words, today)
    let title = str.join(title_words, " ")
    if title == "" => return Err("a to-do needs some words besides its date and tags")
    let due = if typed_due == "" && repeat != "" => day_number_to_date(first_repeat_day(repeat, today)) else => typed_due
    Ok({ id: ID_PREFIX + to_string(now_ms), title: title, due: due, priority: priority, tags: tags, created_at: now_ms / 1000, done_at: 0, link: "", url: "", notes: [], repeat: repeat })
}

// ── repeating ───────────────────────────────────────────────────────

let UNITS = #{ "day": "day", "days": "day", "week": "week", "weeks": "week", "month": "month", "months": "month", "year": "year", "years": "year" }
let SHORT_REPEATS = #{ "daily": "every day", "weekly": "every week", "monthly": "every month", "yearly": "every year", "weekdays": "every weekday" }

// The words with a repeat phrase at their end taken off, and that phrase
// as it is kept (`every 2 weeks`), or "" when they end in none.
fn words_and_trailing_repeat(words: [String]) -> ([String], String) = {
    let lowered = map(words, str.to_lower)
    let at = last(filter(0..len(lowered), (index) => lowered[index] == "every"))
    if at != () => {
        let rule = repeat_of(skip(lowered, at + 1))
        if rule != () => return (take(words, at), rule)
    }
    let ending = last(lowered) ?? ""
    if SHORT_REPEATS[ending] != () => (take(words, len(words) - 1), SHORT_REPEATS[ending]) else => (words, "")
}

// What follows `every`: `day`, `3 days`, `weekday`, `fri`, `mon wed`,
// `2 weeks`, `month`, `month on 15`, `year`; `()` for anything else.
fn repeat_of(phrase: [String]) -> String | () = {
    if len(phrase) == 0 => return ()
    let (count, rest) = match str.parse_int(phrase[0]) {
        Ok(number) if number > 0 => (number, skip(phrase, 1)),
        _ => (1, phrase),
    }
    if len(rest) == 0 => return ()
    let unit = UNITS[rest[0]]
    if unit != () => {
        let every = if count == 1 => "every " + unit else => `every ${count} ${unit}s`
        if unit == "month" && len(rest) == 3 && rest[1] == "on" => return match str.parse_int(str.replace(str.replace(str.replace(str.replace(rest[2], "st", ""), "nd", ""), "rd", ""), "th", "")) {
            Ok(day) if day >= 1 && day <= 31 => every + " on " + to_string(day),
            _ => (),
        }
        return if len(rest) == 1 => every else => ()
    }
    if count != 1 => return ()
    if len(rest) == 1 && (rest[0] == "weekday" || rest[0] == "weekdays") => return "every weekday"
    let days = map(rest, (word) => weekday_number(str.replace(word, ",", "")))
    if any(days, (day) => day == ()) => () else => "every " + str.join(map(col.sort(col.unique(days)), (day) => str.to_lower(weekday_names()[day])), " ")
}

// The first day of a repeat typed with no date: today for one counted
// in days, weeks, months or years, else its first day from today.
fn first_repeat_day(repeat: String, today: Int) -> Int = {
    let words = str.words(repeat)
    let counted = any(words, (word) => UNITS[word] != ()) && !contains(words, "on")
    if counted => today else => next_repeat_day(repeat, today - 1) ?? today
}

/// The first day after `after` (a day number) that a repeat falls on, or
/// `()` for one it cannot read. A repeat counted in days, weeks, months or
/// years steps from `after`.
share fn next_repeat_day(repeat: String, after: Int) -> Int | () = {
    let words = skip(str.words(repeat), 1)
    if len(words) == 0 => return ()
    let (count, rest) = match str.parse_int(words[0]) {
        Ok(number) => (number, skip(words, 1)),
        _ => (1, words),
    }
    let unit = UNITS[rest[0] ?? ""]
    if unit == "day" => return after + count
    if unit == "week" => return after + count * DAYS_A_WEEK
    if unit == "month" || unit == "year" => {
        let months = if unit == "year" => 12 * count else => count
        let wanted_day = if len(rest) == 3 => unwrap_or(str.parse_int(rest[2]), ()) else => ()
        return month_step_day(after, months, wanted_day)
    }
    if rest[0] == "weekday" => return first(filter((after + 1)..(after + 4), (day) => { let weekday = (day + 4) % DAYS_A_WEEK; weekday >= 1 && weekday <= 5 }))
    let weekdays = map(rest, weekday_number)
    if any(weekdays, (day) => day == ()) => () else => first(filter((after + 1)..(after + 1 + DAYS_A_WEEK), (day) => contains(weekdays, (day + 4) % DAYS_A_WEEK)))
}

// The day `months` after `after`'s month, on `wanted_day` (or `after`'s
// own day), the month's last day when it is shorter. With a wanted day
// still ahead this month, that day.
fn month_step_day(after: Int, months: Int, wanted_day: Int | ()) -> Int = {
    let date = unwrap(dates.from_epoch_day(after))
    let (year, month, day) = (unwrap(dates.year(date)), unwrap(dates.month(date)), unwrap(dates.day(date)))
    if wanted_day != () && wanted_day > day && wanted_day <= days_in(year, month) => return after + wanted_day - day
    let index = year * 12 + month - 1 + months
    let (to_year, to_month) = (index / 12, index % 12 + 1)
    let landing = min(wanted_day ?? day, days_in(to_year, to_month))
    unwrap(dates.epoch_day(unwrap(dates.date(to_year, to_month, landing))))
}

fn days_in(year: Int, month: Int) -> Int = {
    let next = if month == 12 => (year + 1, 1) else => (year, month + 1)
    unwrap(dates.epoch_day(unwrap(dates.date(next[0], next[1], 1)))) - unwrap(dates.epoch_day(unwrap(dates.date(year, month, 1))))
}

/// A to-do marked done at `now` on day `today`: itself done, and for one
/// that repeats, the next one, due on the first day of the repeat after
/// its day that is not already past (made at `now_ms`). Done again, it
/// is open again, alone.
share fn todos_after_done(todo: Todo, now: Int, today: Int, now_ms: Int) -> [Todo] = {
    let toggled = todo_toggled(todo, now)
    if !is_done(toggled) || (todo.repeat ?? "") == "" => return [toggled]
    let due_day = date_to_day_number(todo.due) ?? today
    let next = next_repeat_day(todo.repeat, due_day)
    if next == () => return [toggled]
    let landing = if next >= today => next else => next_repeat_day(todo.repeat, today - 1) ?? today
    [toggled, { ...todo, id: ID_PREFIX + to_string(now_ms), due: day_number_to_date(landing), created_at: now, done_at: 0, notes: [] }]
}

// The words with a date phrase at their end taken off, and that date
// (ISO, or "" when the words end in none). The longest phrase wins.
fn words_and_trailing_date(words: [String], today: Int) -> ([String], String) = {
    for length in [3, 2, 1] {
        if len(words) >= length => {
            let phrase = map(skip(words, len(words) - length), str.to_lower)
            let day = phrase_day(phrase, today)
            if day != () => return (take(words, len(words) - length), if day == SOMEDAY => "" else => day_number_to_date(day))
        }
    }
    (words, "")
}

// The day a date phrase names, `SOMEDAY` for "no date", or `()`.
fn phrase_day(phrase: [String], today: Int) -> Int | () = match len(phrase) {
    1 => if contains(SOMEDAY_WORDS, phrase[0]) => SOMEDAY else => date_word_day(phrase[0], today),
    2 => if phrase[0] == "next" && phrase[1] == "week" => next_weekday(today + 1, MONDAY, true)
        else if phrase[0] == "next" && weekday_number(phrase[1]) != () => next_weekday(next_weekday(today + 1, MONDAY, true), weekday_number(phrase[1]), true)
        else if phrase[0] == "this" && weekday_number(phrase[1]) != () => next_weekday(today, weekday_number(phrase[1]), true)
        else if phrase[0] == "in" && short_days_ahead(phrase[1]) != () => today + short_days_ahead(phrase[1])
        else => (),
    3 => if phrase[0] == "in" && days_ahead(phrase[1], phrase[2]) != () => today + days_ahead(phrase[1], phrase[2]) else => (),
    _ => (),
}

/// Which bucket an open to-do is in on day `today`.
share fn todo_bucket(todo: Todo, today: Int) -> String = {
    let due_day = date_to_day_number(todo.due)
    if due_day == () => "someday"
    else if due_day <= today => "today"
    else => "upcoming"
}

/// Is the to-do past its day?
share fn is_overdue(todo: Todo, today: Int) -> Bool = {
    let due_day = date_to_day_number(todo.due)
    todo.done_at == 0 && due_day != () && due_day < today
}

/// Is the to-do done?
share fn is_done(todo: Todo) -> Bool = todo.done_at > 0

/// The open to-dos of a bucket, the order they are worked in: by day,
/// then priority, then when they were made.
share fn todos_in_bucket(todos: [Todo], bucket: String, today: Int) -> [Todo] = todos
    |> filter((todo) => !is_done(todo) && todo_bucket(todo, today) == bucket)
    |> map((todo) => ((date_to_day_number(todo.due) ?? 0, PRIORITY_ORDER[todo.priority] ?? 1, todo.created_at, todo.id), todo))
    |> sort
    |> map((pair) => pair[1])

/// The to-do marked done at `now` (seconds), or open again when it was.
share fn todo_toggled(todo: Todo, now: Int) -> Todo = { ...todo, done_at: if is_done(todo) => 0 else => now }

/// A to-do as it was typed, for editing: title, then date, priority and
/// tags in the words `parse_todo` reads.
share fn todo_to_typed(todo: Todo) -> String = {
    let priority = if todo.priority == "normal" => [] else => ["!" + todo.priority]
    let due = if todo.due == "" => [] else => [todo.due]
    let repeat = if (todo.repeat ?? "") == "" => [] else => [todo.repeat]
    str.join([todo.title] + due + repeat + priority + map(todo.tags, (tag) => "#" + tag), " ")
}

/// A to-do made from an item: its title, linked back to the item.
share fn todo_from_item(item: Item, today: Int, now_ms: Int) -> Todo = {
    id: ID_PREFIX + to_string(now_ms), title: item.title, due: "", priority: "normal", tags: [],
    created_at: now_ms / 1000, done_at: 0, link: item.id, url: item.url, notes: [], repeat: "",
}

// The day a single word names, from `today`: today, tomorrow, a weekday
// (the next one, today counting), an ISO date; `()` for any other word.
fn date_word_day(word: String, today: Int) -> Int | () =
    if contains(TODAY_WORDS, word) => today
    else if contains(TOMORROW_WORDS, word) => today + 1
    else if word == "yesterday" => today - 1
    else if weekday_number(word) != () => next_weekday(today, weekday_number(word), true)
    else if unwrap(re.is_match("^\\d{4}-\\d{2}-\\d{2}$", word)) => date_to_day_number(word)
    else => ()

// The weekday a word names, 0 Sunday, from `fri`, `friday` or `fri.`.
fn weekday_number(word: String) -> Int | () = {
    let trimmed = str.replace(word, ".", "")
    if str.length(trimmed) < 3 => return ()
    let short = map(weekday_names(), str.to_lower)
    let index = col.index_of(short, str.substring(trimmed, 0, 3))
    if index == () => ()
    else if str.length(trimmed) == 3 || str.starts_with(LONG_WEEKDAYS[index], trimmed) => index
    else => ()
}

// The first day on or after `from` (after, without `inclusive`) that is
// weekday `weekday`.
fn next_weekday(from: Int, weekday: Int, inclusive: Bool) -> Int = {
    let start = if inclusive => from else => from + 1
    let current = (start + 4) % DAYS_A_WEEK
    start + (weekday - current + DAYS_A_WEEK) % DAYS_A_WEEK
}

// `3d`, `2w` (after `in`): the days ahead, or `()`.
fn short_days_ahead(amount: String) -> Int | () = match re.captures("^(\\d+)([dw])$", amount) {
    Ok(parts) if parts != () => unwrap(str.parse_int(parts[1])) * (if parts[2] == "w" => DAYS_A_WEEK else => 1),
    _ => (),
}

// `3 days`, `2 weeks` (after `in`): the days ahead, or `()`.
fn days_ahead(amount: String, unit: String) -> Int | () = {
    let count = unwrap_or(str.parse_int(amount), ())
    if count == () => ()
    else if str.starts_with(unit, "day") => count
    else if str.starts_with(unit, "week") => count * DAYS_A_WEEK
    else => ()
}
