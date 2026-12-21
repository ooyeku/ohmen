//! page_today: the day on one page, g d. Brief is what waits for you and
//! what happened: the weather, to-dos, alerts, moves, filings and news,
//! notes, each line opening what it is about. Agenda is what is dated: to-dos,
//! reports, dividends, filings and economic figures, by day, week or
//! month. Weather is the next day by the hour and a week, for the places
//! of your clocks and any added.

use heddle { pad_left, pad_right, truncate, focus }
use core.agenda { AGENDA_SPANS, span_days, shifted_day, month_weeks, day_title, span_title, day_of_month }
use core.headlines { top_stories, telling_words }
use core.item { Item, age_words, new_item }
use core.market_data { next_dividend }
use core.company { next_report }
use core.notes { title_of }
use core.places { WeatherPlace, weather_places, key_of_place }
use core.providers.quotes { QuoteAlert, alert_words, is_alert_met, price_words, signed_percent_words }
use core.store { Todo, save_meta }
use core.times { clock_words, date_to_day_number, day_number_to_date, day_words, local_day_number, relative_day_words }
use core.todo { is_done, todos_in_bucket }
use core.weather { PlaceForecast, degrees, sky_words }
use tui.alerts { told_at, fired_words }
use tui.common { with_notice, store_effect, next_in }
use tui.frame { Span, spans_with_right, spans_width }
use tui.market_company { page_quarters }
use tui.market_lists { SymbolFiling, filings_since, releases_ahead, overview_row }
use tui.market_state { data_of }
use tui.market_table { is_company_symbol }
use tui.model { FiredAlert, Boot, Model, Row, chart_quote, index_of_selection, is_watched, selected_row, today_of }
use tui.note_view { note_row }
use tui.rows { row_content }
use tui.meetings { meetings_on, meeting_time_words }
use tui.page_topics { rising_topic_rows, bars_of }
use core.topics { usual_words }
use core.calendar { Meeting }

/// The page's tabs: each with its name and what it is called.
share let TODAY_TABS = [("brief", "Brief"), ("agenda", "Agenda"), ("weather", "Weather")]

let SECONDS_A_DAY = 86400
let MOST_A_SECTION = 5
let MOST_TODOS = 8
let DAYS_AHEAD = 7
let DAYS_A_NOTE_IS_RECENT = 7
// How close a price is to its alert to be worth saying, in percent.
let NEAR_AN_ALERT = 3.0
// Past this a row's end is too far from its start to read across.
let WIDEST_ROW = 110

/// Something dated: its day, the row that shows it.
share type DatedRow = { day: Int, entry: Row }

// ── opening and moving ──────────────────────────────────────────────

/// The page opened on a tab.
share fn open_today(model: Model, tab: String) -> (Model, [Map]) =
    ({ ...model, mode: "today", focus: "today", today_tab: tab, reader: (), command: (), filter: (), page_rows_key: () }, [focus("panel:today")])

/// A tab picked, or with [ and ] the one before or after.
share fn pick_today_tab(model: Model, tab: String) -> (Model, [Map]) = ({ ...model, today_tab: tab, page_rows_key: () }, [])
share fn step_today_tab(model: Model, step: Int) -> (Model, [Map]) = pick_today_tab(model, next_in(map(TODAY_TABS, (tab) => tab[0]), model.today_tab, step))

/// v: the Agenda by week, month or day.
share fn next_agenda_span(model: Model) -> (Model, [Map]) = ({ ...model, today_tab: "agenda", agenda_span: next_in(AGENDA_SPANS, model.agenda_span) }, [])

/// ← and →: the week, month or day before or after; 0 for today's,
/// and from there the Brief.
share fn shift_agenda(model: Model, step: Int) -> (Model, [Map]) = {
    if step == 0 && (model.today_tab != "agenda" || model.agenda_day == ()) => return pick_today_tab(model, "brief")
    if model.today_tab != "agenda" => return (model, [])
    let day = if step == 0 => () else => shifted_day(model.agenda_span, model.agenda_day ?? today_of(model), step)
    ({ ...model, agenda_day: day }, [])
}

/// `:weather Berlin` adds a place, `:weather remove Berlin` drops it.
share fn change_places(boot: Boot, model: Model, typed: String) -> (Model, [Map]) = {
    if typed == "" => return open_today(model, "weather")
    let is_removing = str.starts_with(typed, "remove ")
    let name = if is_removing => str.trim(str.replace(typed, "remove ", "")) else => typed
    let others = filter(model.weather_places, (place) => str.to_lower(place) != str.to_lower(name))
    if is_removing && len(others) == len(model.weather_places) => return with_notice(model, `${name} is not a place you added`)
    let places = if is_removing => others else => others + [name]
    let (opened, effects) = open_today({ ...model, weather_places: places }, "weather")
    let (noticed, notice_effects) = with_notice(opened, if is_removing => `Dropped ${name}` else => `Added ${name}`)
    (noticed, effects + notice_effects + store_effect(boot, (store) => save_meta(store, "weather_places", places)))
}

/// d on the Weather tab: the selected place dropped, when it was added.
share fn drop_place(boot: Boot, model: Model) -> (Model, [Map]) = {
    let row = selected_row(model, "today")
    if row == () || row.kind != "place" => (model, []) else => change_places(boot, model, "remove " + row.text)
}

/// The places the weather is for.
share fn places_of(model: Model) -> [WeatherPlace] = weather_places(model.config, model.weather_places)

/// A dated or alert row as a to-do's item, with its day: what `t` makes.
share fn dated_item(entry: Row, now: Int) -> (Item, String) =
    (new_item({ id: "", title: entry.text, time: now, url: if entry.kind == "meeting" => entry.data.link else => "" }), if entry.kind == "event" || entry.kind == "meeting" => day_number_to_date(entry.data.day ?? 0) else => "")

// ── the rows ────────────────────────────────────────────────────────

/// `model` with the page's rows, worked out again only when something
/// they are read from changed.
share fn with_today_rows(model: Model) -> Model = {
    if model.mode != "today" => return model
    let place = if model.today_tab == "weather" => model.selected.today else => ()
    let key = ["today", model.today_tab, model.agenda_span, model.agenda_day, place, model.items, model.todos, model.notebook.notes, model.meetings, model.quotes, model.alerts, model.alerts_fired, model.keywords, model.industries, model.topic_texts,
        model.market.answers, model.market.errors, model.weather_places, model.starred_feeds, model.config, model.watchlist, model.offsets, model.filters.today, model.now / 60]
    if key == model.page_rows_key => return model
    let rows = match model.today_tab {
        "agenda" => agenda_rows(model),
        "weather" => weather_rows(model),
        _ => brief_rows(model),
    }
    { ...model, page_rows_key: key, rows: map_set(model.rows, "today", rows), at: map_set(model.at, "today", index_of_selection(rows, model.selected.today)) }
}

fn section(title: String, rows: [Row]) -> [Row] = if len(rows) == 0 => [] else => [{ kind: "group", text: title }] + rows
fn note(words: String) -> Row = { kind: "note", text: words }
fn item_rows(items: [Item]) -> [Row] = map(items, (item) => { kind: "item", id: item.id })

/// Does `words` hold what the filter asks for?
fn is_wanted(model: Model, words: String) -> Bool = str.contains(str.to_lower(words), str.to_lower(model.filters.today ?? ""))

fn brief_rows(model: Model) -> [Row] = {
    let since = model.now - SECONDS_A_DAY
    let today = today_of(model)
    let fresh = filter(map_values(model.items), (item) => item.seen_at >= since && item.state != "dismissed" && is_wanted(model, item.title))
    let posts = filter(fresh, (item) => item.kind == "feed")
    let words_of = (item) => model.headline_words[item.id] ?? telling_words(item.title)
    let headlines = filter(map_values(model.items), (item) => item.kind == "headline" && item.state != "dismissed" && is_wanted(model, item.title))
    let stories = map(top_stories(headlines, model.now, MOST_A_SECTION, words_of), (story) => { kind: "story", id: story.lead.id, ids: map(story.items, (item) => item.id), sources: len(story.sources) })
    let todos = filter(todos_in_bucket(model.todos, "today", today), (todo) => is_wanted(model, todo.title))
    let todo_rows = map(take(todos, MOST_TODOS), todo_row)
    let filed = filter(filings_since(model, filter(model.watchlist, is_company_symbol), since), (each) => is_wanted(model, each.symbol + " " + each.filing.words))
    let ahead = filter(company_events(model) + release_events(model), (each) => each.day >= today && each.day < today + DAYS_AHEAD && is_wanted(model, each.entry.text))
    let best = filter(fresh, (item) => item.kind == "hn") |> col.sort_by((item) => 0 - item.score)
    let watched = filter(fresh, (item) => item.kind != "headline" && is_watched(model, item)) |> col.sort_by((item) => 0 - item.time)
    weather_line(model)
        + section("Calendar", calendar_rows(model, today))
        + section("To-dos due", if len(todo_rows) == 0 => [note("Nothing due today.")] else => todo_rows)
        + section("Notes", note_rows(model, today))
        + section("Alerts", alert_rows(model, since))
        + section("Biggest moves on your list", moves(model))
        + section("This week", map(take(col.sort_by(ahead, (each) => each.day), MOST_A_SECTION), (each) => each.entry))
        + section("Filed since yesterday", map(take(filed, MOST_A_SECTION), filing_row))
        + section("Rising today", take(filter(rising_topic_rows(model), (entry) => is_wanted(model, entry.text)), MOST_A_SECTION))
        + section("Headlines", stories)
        + section("Hacker News, the last day", item_rows(take(best, MOST_A_SECTION)))
        + starred_section(model, posts)
        + section("Your watched words", item_rows(take(watched, MOST_A_SECTION)))
}

// The notes pinned, then those written in lately.
fn note_rows(model: Model, today: Int) -> [Row] = {
    let offset = model.offsets.local ?? 0
    let wanted = filter(model.notebook.notes, (note) => is_wanted(model, title_of(note)) && (note.is_pinned || today - local_day_number(note.edited_at, offset) < DAYS_A_NOTE_IS_RECENT))
    map(take(wanted, MOST_A_SECTION), (note) => { kind: "notebook_note", id: note.id, text: title_of(note) })
}

// The posts of the starred feeds; how to star one when none is.
fn starred_section(model: Model, posts: [Item]) -> [Row] = {
    let title = "Starred feeds"
    if len(model.starred_feeds) == 0 => return section(title, [note("f on a post in Feeds stars its feed, and its new posts come here.")])
    let starred = filter(posts, (item) => any(model.starred_feeds, (url) => str.starts_with(item.id, "feed:" + url + "#")))
    section(title, item_rows(take(col.sort_by(starred, (item) => 0 - item.time), MOST_A_SECTION)))
}

fn todo_row(todo: Todo) -> Row = { kind: "todo", id: todo.id }

// Today's meetings that have not ended, all-day ones first.
fn calendar_rows(model: Model, today: Int) -> [Row] = {
    if len(model.config.calendars) == 0 => return []
    let left = filter(meetings_on(model, today), (meeting) => (meeting.all_day || meeting.end > model.now) && is_wanted(model, meeting.title))
    if len(left) == 0 => [note("Nothing more on your calendar today.")] else => map(take(left, MOST_TODOS), (meeting) => meeting_entry(meeting, today))
}

fn meeting_entry(meeting: Meeting, day: Int) -> Row = { kind: "meeting", id: meeting.id + "@" + to_string(day), text: meeting.title, data: { ...meeting, day: day } }
fn filing_row(filed: SymbolFiling) -> Row = { kind: "filing", id: filed.filing.id, text: filed.symbol, data: filed.filing }

fn weather_line(model: Model) -> [Row] = {
    let place = first(places_of(model))
    if place == () => [note(":weather and a town puts its weather here.")] else => [{ kind: "place", id: key_of_place(place), text: place.name }]
}

// Alerts that went off since yesterday, then those whose price is near.
fn alert_rows(model: Model, since: Int) -> [Row] = {
    let fired = map(filter(model.alerts_fired, (each) => told_at(each) >= since), (each) =>
        { kind: "alert", id: each.symbol, text: `${each.words}, at ${price_words(each.price)}`, data: each })
    let near = flatten(map(model.alerts, (alert) => {
        let quote = model.quotes[alert.symbol]
        if quote == () || is_alert_met(alert, quote) || distance_of(alert, quote.price) > NEAR_AN_ALERT => []
        else => [{ kind: "alert", id: alert.symbol, text: `${alert_words(alert)}, now ${price_words(quote.price)}`, data: () }]
    }))
    filter(fired + near, (entry) => is_wanted(model, entry.text))
}

// When an alert went off, at the end of its row.
fn fired_when(model: Model, fired: FiredAlert | ()) -> String =
    if fired == () => "near" else if fired.while_closed == true => "while closed, " + fired_words(model, fired) else => age_words(fired.time, model.now)

// How far a price is from its alert, in percent; an alert on a move has
// no price to be near.
fn distance_of(alert: QuoteAlert, price: Float) -> Float = if alert.kind == "move" => 100.0 else => math.abs(price / alert.value - 1.0) * 100.0

fn moves(model: Model) -> [Row] = {
    let quotes = filter(map(model.watchlist, (symbol) => model.quotes[symbol]), (quote) => quote != () && is_wanted(model, quote.symbol + " " + quote.name))
    map(take(col.sort_by(quotes, (quote) => 0.0 - math.abs(quote.change_percent)), MOST_A_SECTION), (quote) => { kind: "quote", id: quote.symbol, text: quote.name })
}

// ── what is dated ───────────────────────────────────────────────────

fn event(day: Int, symbol: String, text: String, detail: String) -> DatedRow =
    { day: day, entry: { kind: "event", id: `event:${day}:${text}`, text: text, data: { day: day, symbol: symbol, detail: detail } } }

// The next report and dividend of each company on the list, both worked
// out from the past ones.
fn company_events(model: Model) -> [DatedRow] = flatten(map(filter(model.watchlist, is_company_symbol), (symbol) => {
    let history = data_of(model.market, "history", symbol)
    let report = next_report(page_quarters(model, symbol), model.now)
    let dividend = if history == () => () else => next_dividend(history, model.now)
    (if report == () => [] else => [event(local_day_number(report, 0), symbol, symbol + " reports earnings", "estimated")])
        + (if dividend == () => [] else => [event(local_day_number(dividend.time, 0), symbol, symbol + " goes ex-dividend", `estimated, last ${price_words(dividend.amount)}`)])
}))

fn release_events(model: Model) -> [DatedRow] = map(releases_ahead(model), (release) =>
    event(date_to_day_number(release.date) ?? 0, "", release.label, if release.reading == "" => "" else => "last " + release.reading))

// Everything dated from one day to another, in order of day.
fn dated_rows(model: Model, from: Int, to: Int) -> [DatedRow] = {
    let due = flatten(map(filter(model.todos, (todo) => !is_done(todo) && is_wanted(model, todo.title)), (todo) => {
        let day = date_to_day_number(todo.due)
        if day == () => [] else => [{ day: day, entry: todo_row(todo) }]
    }))
    let filed = map(filings_since(model, filter(model.watchlist, is_company_symbol), from * SECONDS_A_DAY), (each) => { day: date_to_day_number(each.filing.date) ?? 0, entry: filing_row(each) })
    let events = filter(company_events(model) + release_events(model), (each) => is_wanted(model, each.entry.text))
    let meetings = flatten(map(from..to + 1, (day) => map(filter(meetings_on(model, day), (meeting) => is_wanted(model, meeting.title)), (meeting) => { day: day, entry: meeting_entry(meeting, day) })))
    col.sort_by(meetings + filter(due + events + filed, (each) => each.day >= from && each.day <= to), (each) => each.day)
}

fn agenda_rows(model: Model) -> [Row] = {
    let (span, today) = (model.agenda_span, today_of(model))
    let day = model.agenda_day ?? today
    let (from, to) = span_days(span, day)
    let dated = dated_rows(model, from, to)
    let rows_on = (shown) => map(filter(dated, (each) => each.day == shown), (each) => each.entry)
    let heading = (shown) => { kind: "group", text: day_title(shown) + (if shown == today => ", today" else => "") }
    let days = filter(from..to + 1, (shown) => span != "month" || len(rows_on(shown)) > 0)
    let grid = if span != "month" => [] else => map(month_weeks(day), (week) => { kind: "week", text: "", data: map(week, (shown) => { day: shown, count: len(rows_on(shown)), is_inside: shown >= from && shown <= to }) })
    let figures = if model.config.markets.fred_key == "" => [note("fred_key in config.toml adds the days economic figures are due.")] else => []
    [{ kind: "span", text: span_title(span, day), data: span }]
        + (if len(grid) == 0 => [] else => [{ kind: "weekdays", text: "" }] + grid)
        + flatten(map(days, (shown) => {
            let rows = rows_on(shown)
            if len(rows) == 0 => [{ kind: "empty_day", text: heading(shown).text }] else => [heading(shown)] + rows
        })) + (if span == "month" && len(days) == 0 => [note("Nothing dated this month.")] else => []) + figures
}

// ── the weather ─────────────────────────────────────────────────────

fn weather_rows(model: Model) -> [Row] = {
    let places = places_of(model)
    if len(places) == 0 => return [note("No places yet. a adds one; each clock of another zone brings its own.")]
    let rows = map(places, (place) => { kind: "place", id: key_of_place(place), text: place.name })
    let chosen = first(filter(rows, (entry) => entry.id == model.selected.today)) ?? first(rows)
    let forecast = data_of(model.market, "forecast", chosen.id)
    if forecast == () => return rows
    let hours = filter(forecast.hours, (hour) => hour.time > model.now - 3600)
    rows + [{ kind: "group", text: forecast.name + ", the next 24 hours" }]
        + map(["time", "temperature", "rain", "wind"], (field) => { kind: "hours", text: field, data: { hours: take(hours, 24), offset: forecast.offset } })
        + [{ kind: "group", text: "The week" }]
        + map(filter(forecast.days, (day) => day.time > model.now - SECONDS_A_DAY), (day) => { kind: "weather_day", text: "", data: { day: day, offset: forecast.offset } })
}

// ── drawing ─────────────────────────────────────────────────────────

let DAY_CELLS = 7
let HOUR_CELLS = 5
let FIELD_CELLS = 9
// From this width the week has the sun's times too.
let SUN_FROM = 90
let HOUR_FIELDS = #{ "time": "Hour", "temperature": "Degrees", "rain": "Rain %", "wind": "Wind" }

/// A row of the page.
share fn today_row(model: Model, entry: Row, row_width: Int) -> [Span] = {
    let width = min(row_width, WIDEST_ROW)
    match entry.kind {
        "group" => [(entry.text, { fg: "heading", bold: true })],
        "empty_day" => spans_with_right([(entry.text, "muted")], [("nothing", "border")], min(width, 40)),
        "note" => [("  " + truncate(entry.text, width - 2), "muted")],
        "quote" => overview_row(model, entry, width),
        "notebook_note" => note_row(model, entry, width),
        "filing" => spans_with_right([("  ", ()), (pad_right(entry.text, 8), { fg: "fg", bold: true }), (pad_right(entry.data.form, 9), "muted"), (entry.data.words, "fg")], [(pad_left(age_words(entry.data.moment, model.now), 5), "muted")], width),
        "event" => event_row(model, entry, width),
        "meeting" => meeting_row(model, entry, width),
        "topic" => spans_with_right([("  " + entry.text, { fg: "fg", bold: true }), ("  " + bars_of(entry.data.counts), "accent")], [(`${last(entry.data.counts) ?? 0} today, ${usual_words(entry.data.counts)}`, "muted")], width),
        "alert" => spans_with_right([("! ", "warn"), (entry.text, "fg")], [(fired_when(model, entry.data), "muted")], width),
        "place" => place_row(model, entry, width),
        "hours" => hours_row(entry, width),
        "weather_day" => weather_day_row(model, entry, width),
        "span" => [(entry.text, { fg: "fg", bold: true }), ("   ← → v " + next_in(AGENDA_SPANS, entry.data), "muted")],
        "weekdays" => [("  " + str.join(map(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], (name) => pad_right(name, DAY_CELLS)), ""), "muted")],
        "week" => [("  ", ())] + flatten(map(entry.data, (cell) => day_cell(cell, today_of(model)))),
        _ => row_content(model, "feeds", entry, width),
    }
}

// A meeting: its time and title, how soon on the Brief, where.
fn meeting_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let meeting = entry.data
    let is_now = !meeting.all_day && meeting.start <= model.now && meeting.end > model.now
    let soon = if model.today_tab == "agenda" || meeting.all_day => ""
        else if is_now => "now"
        else => "in " + age_words(model.now, meeting.start)
    let place = if meeting.link != "" => "↗ join" else if meeting.location != "" => meeting.location else => meeting.calendar
    let time_style = if is_now => { fg: "accent", bold: true } else => "muted"
    spans_with_right([("  " + pad_right(meeting_time_words(model, meeting), 15), time_style), (entry.text, "fg")], [(truncate(place, 24), "muted")] + (if soon == "" => [] else => [(pad_left(soon, 8), if is_now => "accent" else => "fg")]), width)
}

// A day of the month: its number, and how many things are on it.
fn day_cell(cell: Map, today: Int) -> [Span] = {
    let number = pad_left(to_string(day_of_month(cell.day)), 2)
    let style = if cell.day == today => { fg: "focus", bold: true, underline: true } else if cell.is_inside => "fg" else => "border"
    let count = if cell.count == 0 || !cell.is_inside => "" else => " " + to_string(cell.count)
    [(number, style), (pad_right(count, DAY_CELLS - 2), "accent")]
}

fn event_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let when = if model.today_tab == "agenda" => [] else => [(pad_left(relative_day_words(entry.data.day, today_of(model)), 10), "fg")]
    spans_with_right([("  " + entry.text, "fg")], [(entry.data.detail, "muted")] + when, width)
}

// A place: its time, the sky, the temperature, the day's high and low,
// and where there is room the rain and the sun.
fn place_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let forecast = data_of(model.market, "forecast", entry.id)
    let problem = model.market.errors["forecast " + entry.id]
    let name = [("  " + entry.text, { fg: "fg", bold: true })]
    if forecast == () => return spans_with_right(name, [(if problem == () => "loading…" else => "no weather: " + problem, "muted")], width)
    let today = first(filter(forecast.days, (day) => day.time > model.now - SECONDS_A_DAY)) ?? last(forecast.days)
    let left = name + [("  " + clock_words(model.now, forecast.offset), "muted")]
    let now = [(`${degrees(forecast.temperature)} ${sky_words(forecast.code)}`, "fg"), (`   ${degrees(today.high)} / ${degrees(today.low)}`, "muted")]
    let more = [(`   rain ${today.rain_chance}%`, "muted"), (`   sun ${clock_words(today.sunrise, forecast.offset)} to ${clock_words(today.sunset, forecast.offset)}`, "muted")]
    let right = if spans_width(left + now + more) + 2 <= width => now + more else => now
    spans_with_right(left, right, width)
}

// One field over the hours: every hour where they fit, else every second
// or third one.
fn hours_row(entry: Row, width: Int) -> [Span] = {
    let hours = entry.data.hours
    let room = max(1, (width - FIELD_CELLS - 2) / HOUR_CELLS)
    let step = max(1, (len(hours) + room - 1) / room)
    let shown = map(filter(0..len(hours), (index) => index % step == 0), (index) => hours[index])
    let words = (hour) => match entry.text {
        "time" => str.substring(clock_words(hour.time, entry.data.offset), 0, 2),
        "temperature" => degrees(hour.temperature),
        "rain" => if hour.rain_chance == 0 => "-" else => to_string(hour.rain_chance),
        _ => to_string(to_int(math.round(hour.wind))),
    }
    let style = if entry.text == "temperature" => "fg" else if entry.text == "rain" => "accent" else => "muted"
    [("  " + pad_right(HOUR_FIELDS[entry.text], FIELD_CELLS), "muted")] + map(shown, (hour) => (pad_left(words(hour), HOUR_CELLS), style))
}

fn weather_day_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let (day, offset) = (entry.data.day, entry.data.offset)
    let rain = if day.rain_chance == 0 => "dry" else => `${day.rain_chance}%  ${str.fixed(day.rain, 1)} mm`
    let columns = [(pad_right("  " + day_words(day.time, offset), 14), "fg"), (pad_left(degrees(day.high), 5), "fg"), (pad_left(degrees(day.low), 5), "muted"), (pad_left(rain, 15), "accent"),
        (pad_left("wind " + to_string(to_int(math.round(day.wind))), 10), "muted")]
    let sun = if width < SUN_FROM => [] else => [("   " + clock_words(day.sunrise, offset) + " to " + clock_words(day.sunset, offset), "muted")]
    columns + sun + [("   " + sky_words(day.code), "fg")]
}

/// What the page is about now, for its top edge: the date on the Brief.
share fn today_facts(model: Model) -> [Span] = if model.today_tab == "brief" => [(day_words(model.now, model.offsets.local ?? 0), "muted")] else => []
