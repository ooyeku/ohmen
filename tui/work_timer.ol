//! work_timer: F on a to-do: the panels go and the to-do, its time and
//! its notes have the window. The time counts down while it runs, also
//! when you look at something else; the status line says what is left.
//! Notes are kept with the to-do: n writes one, Enter changes the one
//! selected, x deletes it.

use heddle { rich, text, box, column, focus, after }
use core.item { domain_of }
use core.store { Todo, save_todo }
use core.times { date_to_day_number, relative_day_words, local_day_number }
use core.todo { todos_after_done }
use tui.common { with_notice, with_undo, store_effect, SECONDS_A_MINUTE }
use tui.desktop { desktop_notice }
use tui.frame { Span, framed, focused_title, wrap_plain }
use tui.model { Boot, Model, WorkTimer, today_of, with_rows }

/// The command line's purpose for a note on the to-do: a new one, or the
/// change of one, its place after the colon.
share let NEW_TODO_NOTE = "todo-note:new"
let TODO_NOTE = "todo-note:"

// The clock is read by the program, off the view.
let READ_CLOCK_NOW = after(1, { tag: "work.tick" })
let MINUTES_A_STEP = 5
let WIDEST_PAGE = 84
let MOST_MINUTES = 240

/// F: the timer opened on `todo`. The one it is already on goes on where
/// it was.
share fn open_work(model: Model, todo: Todo | ()) -> (Model, [Map]) = {
    if todo == () => return (model, [])
    let going = if model.work != () && model.work.todo_id == todo.id && !model.work.is_over => model.work
        else => { todo_id: todo.id, minutes: model.config.todos.focus_minutes, passed: 0, clock_at: (), is_running: true, is_over: false, note_at: 0 }
    ({ ...model, mode: "work", focus: "todos", work: going, command: (), filter: () }, [READ_CLOCK_NOW, focus("work")])
}

/// The to-do the timer is on, or `()`.
share fn work_todo(model: Model) -> Todo | () = if model.work == () => () else => first(filter(model.todos, (todo) => todo.id == model.work.todo_id))

/// The seconds left.
share fn seconds_left(work: WorkTimer) -> Int = max(0, work.minutes * SECONDS_A_MINUTE - work.passed)

/// The clock read at `now`: the time since it was last read has passed.
/// The first reading after a start only says from when to count.
share fn with_time_passed(model: Model, now: Any) -> (Model, [Map]) = {
    let work = model.work
    if work == () || !work.is_running || typeof(now) != "Int" => return (model, [])
    let passed = work.passed + (if work.clock_at == () => 0 else => max(0, now - work.clock_at))
    let counted = { ...work, passed: passed, clock_at: now }
    if seconds_left(counted) > 0 => return ({ ...model, work: counted }, [])
    let todo = work_todo(model)
    let (noticed, effects) = with_notice({ ...model, work: { ...counted, is_running: false, is_over: true } }, `${work.minutes} minutes are up` + (if todo == () => "" else => ": " + todo.title))
    (noticed, effects + desktop_notice(model, `${work.minutes} minutes are up`, if todo == () => "The timer is done" else => todo.title))
}

/// Space: the time stopped, or going again; once it is up, started over.
share fn toggle_work(model: Model) -> (Model, [Map]) = {
    let work = model.work
    if work == () => return (model, [])
    if work.is_running => return ({ ...model, work: { ...work, is_running: false, clock_at: () } }, [])
    let passed = if work.is_over => 0 else => work.passed
    ({ ...model, work: { ...work, is_running: true, is_over: false, clock_at: (), passed: passed } }, [READ_CLOCK_NOW])
}

/// + and -: five minutes more or fewer.
share fn change_minutes(model: Model, step: Int) -> (Model, [Map]) = {
    let work = model.work
    if work == () => return (model, [])
    let least = work.passed / SECONDS_A_MINUTE + 1
    ({ ...model, work: { ...work, minutes: clamp(work.minutes + step * MINUTES_A_STEP, max(1, least), MOST_MINUTES) } }, [])
}

/// The to-do marked done: the timer ends.
share fn finish_work(boot: Boot, model: Model) -> (Model, [Map]) = {
    let todo = work_todo(model)
    if todo == () => return ({ ...model, work: () }, [])
    let changed = todos_after_done(todo, model.now, local_day_number(model.now, model.offsets.local ?? 0), model.now * 1000 + len(model.todos))
    with_todo_changed(boot, { ...model, work: () }, changed[0], `Done: ${todo.title} · u to undo`, drop(changed, 1))
}

// ── its notes ───────────────────────────────────────────────────────

/// Is the command line open for a note on the to-do?
share fn is_todo_note(purpose: String | ()) -> Bool = purpose != () && str.starts_with(purpose, TODO_NOTE)

/// The words of the selected note and the command line's purpose to
/// change it, purpose first, or `()` with no note.
share fn note_to_change(model: Model) -> (String, String) | () = {
    let todo = work_todo(model)
    if todo == () || len(todo.notes) == 0 => return ()
    let at = note_place(model, todo)
    (TODO_NOTE + to_string(at), todo.notes[at])
}

fn note_place(model: Model, todo: Todo) -> Int = clamp(model.work.note_at, 0, max(0, len(todo.notes) - 1))

/// j and k: the note below or above.
share fn move_in_todo_notes(model: Model, step: Int) -> (Model, [Map]) = {
    let todo = work_todo(model)
    if todo == () => (model, []) else => ({ ...model, work: { ...model.work, note_at: clamp(note_place(model, todo) + step, 0, max(0, len(todo.notes) - 1)) } }, [])
}

/// Enter on the command line: the note kept; nothing typed changes
/// nothing.
share fn keep_todo_note(boot: Boot, model: Model, purpose: String, typed: String) -> (Model, [Map]) = {
    let todo = work_todo(model)
    if todo == () || typed == "" => return (model, [])
    let changed_at = unwrap_or(str.parse_int(str.replace(purpose, TODO_NOTE, "")), len(todo.notes))
    let notes = if changed_at < len(todo.notes) => col.set(todo.notes, changed_at, typed) else => todo.notes + [typed]
    with_todo_changed(boot, { ...model, work: { ...model.work, note_at: min(changed_at, len(notes) - 1) } }, { ...todo, notes: notes }, "Note kept")
}

/// x: the selected note deleted.
share fn delete_todo_note(boot: Boot, model: Model) -> (Model, [Map]) = {
    let todo = work_todo(model)
    if todo == () || len(todo.notes) == 0 => return (model, [])
    let at = note_place(model, todo)
    with_todo_changed(boot, model, { ...todo, notes: take(todo.notes, at) + skip(todo.notes, at + 1) }, "Note deleted. u brings it back")
}

fn with_todo_changed(boot: Boot, model: Model, changed: Todo, words: String, added: [Todo] = []) -> (Model, [Map]) = {
    let remembered = with_undo(model, { kind: "todos", before: model.todos })
    let (noticed, effects) = with_notice(with_rows({ ...remembered, todos: map(model.todos, (todo) => if todo.id == changed.id => changed else => todo) + added }), words)
    (noticed, effects + flatten(map([changed] + added, (each) => store_effect(boot, (store) => save_todo(store, each)))))
}

// ── drawing ─────────────────────────────────────────────────────────

/// The time left as a clock: `24:31`.
share fn time_words(seconds: Int) -> String = `${seconds / SECONDS_A_MINUTE}:${str.pad_start(to_string(seconds % SECONDS_A_MINUTE), 2, "0")}`

/// The page: the to-do, its time, its notes, in a column in the middle.
share fn draw_work(model: Model, size: (Int, Int)) -> Map = {
    let (width, height) = size
    let todo = work_todo(model)
    let page_width = min(WIDEST_PAGE, width)
    let room = page_width - 4
    let lines = if todo == () => [[("This to-do is gone.", "muted")]] else => title_lines(model, todo, room) + [[]] + [time_line(model.work, room), []] + note_lines(model, todo, room)
    let rows = max(1, height - 2)
    let at = if todo == () => 0 else => line_of_note(model, todo, room)
    let top = clamp(at - rows + 2, 0, max(0, len(lines) - rows))
    let shown = map(enumerate(take(skip(lines, top), rows)), ((index, spans)) => rich(spans, { key: "work:line:" + to_string(index), truncate: "end" }))
    box({ key: "work:place", dir: "row", pad: [0, (width - page_width) / 2], width: "fill", height: height }, [
        framed("work", focused_title("Working on"), [], (page_width, height), true, column(shown, { width: "fill" }), { context: "work", label: "Working on a to-do" }),
    ])
}

fn title_lines(model: Model, todo: Todo, room: Int) -> [[Span]] = {
    let due_day = date_to_day_number(todo.due)
    let facts = filter([if due_day == () => "" else => "due " + relative_day_words(due_day, today_of(model)), str.join(map(todo.tags, (tag) => "#" + tag), " "), domain_of(todo.url)], (fact) => fact != "")
    map(wrap_plain(todo.title, room), (line) => [(line, { fg: "heading", bold: true })]) + (if len(facts) == 0 => [] else => [[(str.join(facts, " · "), "muted")]])
}

// The clock, what it is doing, and a bar of the time passed.
fn time_line(work: WorkTimer, room: Int) -> [Span] = {
    let state = if work.is_over => "time is up, space starts again" else if work.is_running => `of ${work.minutes} min` else => `of ${work.minutes} min, stopped`
    let clock = time_words(seconds_left(work))
    let bar_width = max(0, min(40, room - str.length(clock) - str.length(state) - 5))
    let filled = bar_width * min(work.passed, work.minutes * SECONDS_A_MINUTE) / (work.minutes * SECONDS_A_MINUTE)
    [(clock, { fg: if work.is_running => "focus" else => "muted", bold: true }), ("  " + state + "   ", "muted"), (str.repeat("━", filled), "accent"), (str.repeat("─", bar_width - filled), "border")]
}

fn note_lines(model: Model, todo: Todo, room: Int) -> [[Span]] = {
    if len(todo.notes) == 0 => return [[("No notes yet. n writes one.", "muted")]]
    let at = note_place(model, todo)
    flatten(map(enumerate(todo.notes), ((index, note)) => map(enumerate(wrap_plain(note, room - 2)), ((line_index, line)) =>
        [(if index == at && line_index == 0 => "› " else => "  ", { fg: "focus", bold: true }), (line, if index == at => "focus" else => "fg")])))
}

// The line the selected note ends on, so a long list keeps it in view.
fn line_of_note(model: Model, todo: Todo, room: Int) -> Int =
    len(title_lines(model, todo, room)) + 3 + sum([0] + map(take(todo.notes, note_place(model, todo) + 1), (note) => len(wrap_plain(note, room - 2)))) - 1
