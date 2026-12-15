//! To-dos: typed words read into a title, a day, a priority and tags;
//! buckets, order, overdue, done and back, and a to-do from an item.
use core.todo { parse_todo, todo_bucket, is_overdue, todos_in_bucket, todo_toggled, todo_to_typed, todo_from_item }
use core.times { date_to_day_number }
use core.item { new_item }

// Tuesday 15 December 2026.
let TODAY = date_to_day_number("2026-12-15")
let NOW_MS = 1797355673000

fn typed(words) = unwrap(parse_todo(words, TODAY, NOW_MS))

test "the words, the day, the priority and the tags come apart" {
    let todo = typed("ship the parser fri !high #work")
    assert_eq(todo.title, "ship the parser")
    assert_eq(todo.due, "2026-12-18")
    assert_eq(todo.priority, "high")
    assert_eq(todo.tags, ["work"])
}

test "days: today, tomorrow, a weekday, next week, in N days, a date" {
    assert_eq(typed("a today").due, "2026-12-15")
    assert_eq(typed("a tomorrow").due, "2026-12-16")
    assert_eq(typed("a tue").due, "2026-12-15")
    assert_eq(typed("a monday").due, "2026-12-21")
    assert_eq(typed("a next fri").due, "2026-12-25")
    assert_eq(typed("a next week").due, "2026-12-21")
    assert_eq(typed("a in 3 days").due, "2026-12-18")
    assert_eq(typed("a in 2w").due, "2026-12-29")
    assert_eq(typed("a 2027-01-04").due, "2027-01-04")
    assert_eq(typed("call mom").due, "")
}

test "a day is read only from the end, so words that look like days stay" {
    assert_eq(typed("read the friday report").title, "read the friday report")
    assert_eq(typed("fix the sat solver").due, "")
    assert_eq(typed("talk to tom").title, "talk to tom")
    assert_eq(typed("fix monitor").title, "fix monitor")
}

test "nothing but a date is no to-do" {
    assert(is_err(parse_todo("tomorrow #x", TODAY, NOW_MS)))
}

test "buckets, the order inside one, and overdue" {
    let todos = [typed("later thing"), typed("b fri"), typed("a yesterday !low"), typed("c today !high"), typed("d 2026-12-14")]
    assert_eq(map(todos_in_bucket(todos, "today", TODAY), (todo) => todo.title), ["d", "a", "c"])
    assert_eq(map(todos_in_bucket(todos, "upcoming", TODAY), (todo) => todo.title), ["b"])
    assert_eq(map(todos_in_bucket(todos, "someday", TODAY), (todo) => todo.title), ["later thing"])
    assert(is_overdue(typed("x yesterday"), TODAY))
    assert(!is_overdue(typed("x today"), TODAY))
    assert_eq(todo_bucket(typed("x"), TODAY), "someday")
}

test "done and open again; a done to-do leaves its bucket" {
    let done = todo_toggled(typed("x today"), 100)
    assert_eq(done.done_at, 100)
    assert_eq(todos_in_bucket([done], "today", TODAY), [])
    assert_eq(todo_toggled(done, 200).done_at, 0)
}

test "a to-do reads back as words that parse to it again" {
    let todo = typed("ship it fri !high #work #q4")
    let again = typed(todo_to_typed(todo))
    assert_eq({ ...again, id: todo.id }, todo)
}

test "a to-do from an item links back to it" {
    let todo = todo_from_item(new_item({ id: "hn:1", title: "Read this", url: "https://a.example" }), TODAY, NOW_MS)
    assert_eq((todo.title, todo.link, todo.url), ("Read this", "hn:1", "https://a.example"))
}
