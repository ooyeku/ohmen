//! todo: to-dos written the way a person types them. `ship the parser fri
//! !high #work` is "ship the parser", due this Friday, high priority,
//! tagged work. To-dos fall into Today (due today or before), Upcoming
//! (due later) and Someday (no date). Pure: the day is passed in.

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
    let (title_words, due) = words_and_trailing_date(words, today)
    let title = str.join(title_words, " ")
    if title == "" => return Err("a to-do needs some words besides its date and tags")
    Ok({ id: ID_PREFIX + to_string(now_ms), title: title, due: due, priority: priority, tags: tags, created_at: now_ms / 1000, done_at: 0, link: "", url: "", notes: [] })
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
    str.join([todo.title] + due + priority + map(todo.tags, (tag) => "#" + tag), " ")
}

/// A to-do made from an item: its title, linked back to the item.
share fn todo_from_item(item: Item, today: Int, now_ms: Int) -> Todo = {
    id: ID_PREFIX + to_string(now_ms), title: item.title, due: "", priority: "normal", tags: [],
    created_at: now_ms / 1000, done_at: 0, link: item.id, url: item.url, notes: [],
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
