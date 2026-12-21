//! meetings: the meetings of config.toml's `[[calendars]]` in the
//! model: fetched every half hour, kept for the next start, and told a
//! few minutes before they begin. The day's to-dos are told once a day.

use heddle { task }
use core.calendar { Meeting }
use core.store { save_meta }
use core.schedule { slot_after_success, slot_after_failure }
use core.times { local_day_number, local_fields, clock_words }
use core.todo { todos_in_bucket }
use sources.calendars { fetch_calendars }
use tui.model { Boot, Model, Message, today_of }
use tui.common { fetched_value, with_notice, store_effect, filter_failures }
use tui.desktop { desktop_notice }

// How long before a meeting it is told.
let TOLD_BEFORE = 5 * 60
// The hour from which the day's to-dos are told.
let TODO_HOUR = 9
let SECONDS_A_DAY = 86400

/// The fetch of every calendar, when any is set.
share fn calendars_effects(boot: Boot, model: Model) -> [Map] = {
    if len(model.config.calendars) == 0 => return []
    let (sources, now) = (model.config.calendars, model.now)
    [task("calendars.fetched", () => fetch_calendars(boot.get, sources, now), { key: "calendars" })]
}

/// The calendars came: their meetings kept, each one that failed named.
share fn on_calendars_fetched(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let running = filter(model.running, (name) => name != "calendars")
    let others = filter_failures(model.failures, (name) => !str.starts_with(name, "Calendar"))
    match fetched_value(message, ["meetings", "failures"]) {
        Err(why) => ({ ...model, running: running, slots: map_set(model.slots, "calendars", slot_after_failure(model.slots.calendars, "calendars", model.now, why)), failures: map_set(others, "Calendars", why) }, []),
        Ok(answer) => {
            // a calendar that failed keeps the meetings it had
            let failed = map(answer.failures, (pair) => pair[0])
            let kept = filter(model.meetings, (meeting) => contains(failed, meeting.calendar))
            let meetings = col.sort_by(answer.meetings + kept, (meeting) => meeting.start)
            let failures = fold(answer.failures, others, (all, (name, why)) => map_set(all, "Calendar " + name, why))
            let slot = if len(failed) == len(model.config.calendars) && len(failed) > 0 => slot_after_failure(model.slots.calendars, "calendars", model.now, answer.failures[0][1])
                else => slot_after_success(model.slots.calendars, "calendars", model.now)
            let changed = { ...model, meetings: meetings, running: running, failures: failures, slots: map_set(model.slots, "calendars", slot), page_rows_key: () }
            let (reminded, told) = reminders(boot, changed)
            (reminded, told + store_effect(boot, (store) => save_meta(store, "meetings", meetings)))
        },
    }
}

/// The meetings of a day (a local day number), all-day ones first.
share fn meetings_on(model: Model, day: Int) -> [Meeting] = {
    let offset = model.offsets.local ?? 0
    filter(model.meetings, (meeting) => if meeting.all_day => day >= meeting.day && day < meeting.day + max(1, (meeting.end - meeting.start) / SECONDS_A_DAY)
        else => local_day_number(meeting.start, offset) == day || (local_day_number(meeting.start, offset) < day && local_day_number(meeting.end - 1, offset) >= day))
        |> col.sort_by((meeting) => if meeting.all_day => 0 else => meeting.start)
}

/// The next meeting that has not ended, today.
share fn next_meeting(model: Model) -> Meeting | () =
    first(filter(meetings_on(model, today_of(model)), (meeting) => !meeting.all_day && meeting.end > model.now))

/// A meeting's time: `09:30 to 10:00`, `all day`.
share fn meeting_time_words(model: Model, meeting: Meeting) -> String = {
    if meeting.all_day => return "all day"
    let offset = model.offsets.local ?? 0
    clock_words(meeting.start, offset) + " to " + clock_words(meeting.end, offset)
}

/// What the clock says should be told now: a meeting about to start,
/// the day's to-dos. Each once.
share fn reminders(boot: Boot, model: Model) -> (Model, [Map]) = {
    let soon = filter(model.meetings, (meeting) => !meeting.all_day && meeting.start > model.now - 60 && meeting.start - model.now <= TOLD_BEFORE && !contains(model.reminded.meetings, meeting.id))
    let (told_meetings, meeting_effects) = fold(soon, (model, []), ((current, effects), meeting) => {
        let minutes = max(0, (meeting.start - model.now + 59) / 60)
        let when = if minutes == 0 => "now" else => `in ${minutes} min`
        let (noticed, notice_effects) = with_notice({ ...current, reminded: { ...current.reminded, meetings: take([meeting.id] + current.reminded.meetings, 50) } }, `${meeting.title} ${when}` + (if meeting.link == "" => "" else => " · enter on it in Today joins"))
        (noticed, effects + notice_effects + desktop_notice(current, meeting.title, `Starts ${when}` + (if meeting.location == "" => "" else => " · " + meeting.location)))
    })
    let (told_todos, todo_effects) = todo_reminder(boot, told_meetings)
    (told_todos, meeting_effects + todo_effects)
}

// Once a day, from nine: how many to-dos are due or late.
fn todo_reminder(boot: Boot, model: Model) -> (Model, [Map]) = {
    let today = today_of(model)
    if model.reminded.todo_day == today || local_fields(model.now, model.offsets.local ?? 0).hour < TODO_HOUR => return (model, [])
    let due = todos_in_bucket(model.todos, "today", today)
    let told = { ...model, reminded: { ...model.reminded, todo_day: today } }
    let kept = store_effect(boot, (store) => save_meta(store, "todo_day_told", today))
    if len(due) == 0 => return (told, kept)
    let body = if len(due) == 1 => due[0].title else => `${due[0].title}, and ${len(due) - 1} more`
    (told, kept + desktop_notice(model, if len(due) == 1 => "A to-do is due today" else => `${len(due)} to-dos are due today`, body))
}
