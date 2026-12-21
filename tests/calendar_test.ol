// The calendar: reading .ics files and laying out their meetings.

use core.calendar { parse_ics, meetings_between, dates_of, duration_seconds, zone_name }
use core.times { moment_of, date_to_day_number }

let ICS = "BEGIN:VCALENDAR\r
VERSION:2.0\r
BEGIN:VEVENT\r
UID:standup\r
SUMMARY:Standup\r
DTSTART;TZID=Europe/Berlin:20261207T093000\r
DTEND;TZID=Europe/Berlin:20261207T094500\r
RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR\r
EXDATE;TZID=Europe/Berlin:20261223T093000\r
DESCRIPTION:Join at https://meet.google.com/abc-defg-hij or dial in\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:standup\r
RECURRENCE-ID;TZID=Europe/Berlin:20261221T093000\r
SUMMARY:Standup (moved)\r
DTSTART;TZID=Europe/Berlin:20261221T110000\r
DTEND;TZID=Europe/Berlin:20261221T111500\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:holiday\r
SUMMARY:Winter\r
  break\r
DTSTART;VALUE=DATE:20261224\r
DTEND;VALUE=DATE:20261227\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:call\r
SUMMARY:Call\\, with Ada\r
DTSTART:20261222T150000Z\r
DURATION:PT30M\r
LOCATION:https://zoom.us/j/123\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:gone\r
SUMMARY:Gone\r
STATUS:CANCELLED\r
DTSTART:20261222T150000Z\r
END:VEVENT\r
END:VCALENDAR\r
"

fn day(date) = date_to_day_number(date) ?? 0
// Berlin is an hour ahead in winter; the machine here is on UTC.
fn offset_at(zone, moment) = if zone == "Europe/Berlin" => 3600 else => 0

test "an .ics file's events are read: zones, all-day, lengths, links, folded lines and escapes" {
    let events = parse_ics(ICS)
    assert_eq(len(events), 5)
    let standup = events[0]
    assert_eq((standup.zone, standup.time, standup.length, standup.link), ("Europe/Berlin", 9 * 3600 + 1800, 900, "https://meet.google.com/abc-defg-hij"))
    assert_eq((events[2].title, events[2].all_day, events[2].length), ("Winter break", true, 3 * 86400))
    assert_eq((events[3].title, events[3].length, events[3].link, events[3].zone), ("Call, with Ada", 1800, "https://zoom.us/j/123", "UTC"))
    assert(events[4].cancelled)
}

test "the week's meetings: repeats on their days, less skipped ones, moved ones in their place" {
    let meetings = meetings_between(parse_ics(ICS), "Work", day("2026-12-21"), day("2026-12-27"), offset_at)
    assert_eq(map(meetings, (meeting) => meeting.title), ["Standup (moved)", "Call, with Ada", "Winter break", "Standup"])
    assert_eq(meetings[0].start, moment_of(2026, 12, 21, 10, 0, 0) ?? 0, "11:00 in Berlin is 10:00 UTC")
    assert_eq(meetings[3].start, moment_of(2026, 12, 25, 8, 30, 0) ?? 0, "the 23rd is skipped, the 25th is a Friday")
    assert(all(meetings, (meeting) => meeting.title != "Gone"))
}

test "repeat rules: every other week, the second Tuesday, the last Friday, a count, an end" {
    let event = (rule) => first(parse_ics(str.join(["BEGIN:VEVENT", "UID:x", "DTSTART:20260105T090000Z", "RRULE:" + rule, "END:VEVENT"], "\n")))
    let days_between = (rule, from, to) => dates_of(event(rule), day(from), day(to))
    assert_eq(days_between("FREQ=WEEKLY;INTERVAL=2", "2026-01-01", "2026-02-10"), map(["2026-01-05", "2026-01-19", "2026-02-02"], day))
    assert_eq(days_between("FREQ=MONTHLY;BYDAY=2TU", "2026-01-01", "2026-03-31"), map(["2026-01-13", "2026-02-10", "2026-03-10"], day))
    assert_eq(days_between("FREQ=MONTHLY;BYDAY=-1FR", "2026-01-01", "2026-02-28"), map(["2026-01-30", "2026-02-27"], day))
    assert_eq(days_between("FREQ=DAILY;COUNT=3", "2026-01-01", "2026-12-31"), map(["2026-01-05", "2026-01-06", "2026-01-07"], day))
    assert_eq(days_between("FREQ=DAILY;UNTIL=20260107T000000Z", "2026-01-01", "2026-12-31"), map(["2026-01-05", "2026-01-06", "2026-01-07"], day))
    assert_eq(days_between("FREQ=YEARLY", "2026-01-01", "2028-12-31"), map(["2026-01-05", "2027-01-05", "2028-01-05"], day))
    assert_eq(days_between("FREQ=MONTHLY;BYMONTHDAY=31", "2026-01-01", "2026-04-30"), map(["2026-01-31", "2026-03-31"], day))
}

test "durations and zone names" {
    assert_eq(map(["PT1H30M", "P1D", "P1W", "PT45S", "nonsense"], duration_seconds), [5400, 86400, 604800, 45, ()])
    assert_eq(map(["Eastern Standard Time", "/Europe/Paris", "Asia/Tokyo"], zone_name), ["America/New_York", "Europe/Paris", "Asia/Tokyo"])
}
