//! page_saved: the Saved tab of Topics. Everything you saved, to read and
//! finished, with how long each article takes, its tags and highlights;
//! your notes on stories, symbols and topics; and what you read. v picks which part shows,
//! and the filter looks in titles, sources and tags.

use heddle { pad_left, pad_right, truncate, task }
use core.item { Item, age_words }
use core.library { LibraryEntry, entry_of, reading_minutes, count_words, saved_markdown }
use core.store { save_meta }
use core.times { day_number_to_date }
use core.topics { title_text, has_words }
use tui.common { with_notice, with_undo, store_effect, next_in, fetched_value }
use tui.frame { Span, spans_with_right }
use tui.market_export { write_export }
use tui.model { Boot, Model, Message, Row, selected_row, today_of }
use tui.readings { fetch_reading }
use tui.notebook { link_words }
use tui.notebook_state { notes_on_item }
use core.notes { title_of, link_parts, moment_of_note }

/// The parts of the tab, in the order v goes through them.
share let SAVED_SHOWS = [("all", "Everything"), ("to_read", "To read"), ("finished", "Finished"), ("highlights", "Highlights"), ("notes", "Notes"), ("reading", "What you read")]

let SHOW_NAMES = map(SAVED_SHOWS, (show_entry) => show_entry[0])
let MOST_MEASURED_AT_ONCE = 2
let MOST_SOURCES = 10

/// The saved items, the last saved first.
share fn saved_items(model: Model) -> [Item] =
    col.sort_by(filter(map_values(model.items), (item) => item.state == "saved"), (item) => 0 - saved_moment(model, item))

// When it was saved; one saved before that was kept, when it came out.
fn saved_moment(model: Model, item: Item) -> Int = {
    let saved_at = entry_of(model.library, item.id).saved_at
    if saved_at == 0 => item.time else => saved_at
}

fn is_wanted(model: Model, words: String) -> Bool = str.contains(str.to_lower(words), str.to_lower(model.filters.topics ?? ""))

fn wanted_items(model: Model) -> [Item] = filter(saved_items(model), (item) =>
    is_wanted(model, str.join([item.title, item.source, item.folder] + map(entry_of(model.library, item.id).tags, (tag) => "#" + tag), " ")))

// ── the rows ────────────────────────────────────────────────────────

/// The tab's rows.
share fn saved_rows(model: Model) -> [Row] = {
    let show_at = model.saved_show
    let items = wanted_items(model)
    let is_finished = (item) => entry_of(model.library, item.id).finished_at > 0
    let (to_read, finished) = (filter(items, (item) => !is_finished(item)), filter(items, is_finished))
    let parts = match show_at {
        "to_read" => queue_rows(model, to_read),
        "finished" => item_section("Finished", finished),
        "highlights" => highlight_rows(model, items),
        "notes" => linked_note_rows(model),
        "reading" => reading_rows(model),
        _ => queue_rows(model, to_read) + item_section("Finished", finished) + linked_note_rows(model),
    }
    [{ kind: "show", text: title_of_show(show_at), data: title_of_show(next_in(SHOW_NAMES, show_at)) }] + (if len(parts) == 0 => [{ kind: "note", text: nothing_words(model) }] else => parts)
}

fn title_of_show(name: String) -> String = (first(filter(SAVED_SHOWS, (show_entry) => show_entry[0] == name)) ?? SAVED_SHOWS[0])[1]

fn nothing_words(model: Model) -> String =
    if (model.filters.topics ?? "") != "" => "Nothing saved matches."
    else => match model.saved_show {
        "highlights" => "No highlights yet. v in the reader picks a paragraph.",
        "notes" => "No notes about anything yet. n on a story, a symbol or a topic writes one.",
        "finished" => "Nothing finished yet.",
        "reading" => "Nothing opened yet.",
        _ => "Nothing saved yet. s saves a story, an article or a filing.",
    }

fn item_section(title: String, items: [Item]) -> [Row] = if len(items) == 0 => [] else => [{ kind: "group", text: title }] + map(items, (item) => { kind: "saved", id: item.id })

// What is to read, with the time it all takes.
fn queue_rows(model: Model, items: [Item]) -> [Row] = {
    let minutes = sum([0] + map(items, (item) => reading_minutes(entry_of(model.library, item.id)) ?? 0))
    item_section(if minutes == 0 => "To read" else => `To read, about ${minutes} min`, items)
}

fn highlight_rows(model: Model, items: [Item]) -> [Row] = flatten(map(items, (item) => {
    let highlights = entry_of(model.library, item.id).highlights
    if len(highlights) == 0 => [] else => [{ kind: "saved", id: item.id }] + map(enumerate(highlights), ((index, highlight)) => { kind: "highlight", id: `highlight:${index}:${item.id}`, text: highlight.text, data: { item_id: item.id, words: highlight.words } })
}))

// Every note that is about something: a story, a symbol, a topic. Each
// row is the note, with what it is about before its title.
fn linked_note_rows(model: Model) -> [Row] = {
    let linked = filter(model.notebook.notes, (note) => note.link != "")
    let rows = map(linked, (note) => { kind: "linked_note", id: note.id, text: title_of(note), data: { about: link_words(model, note), kind: link_parts(note.link)[0], time: moment_of_note(note) } })
    let wanted = filter(rows, (entry) => is_wanted(model, entry.data.about + " " + entry.text))
    if len(wanted) == 0 => [] else => [{ kind: "group", text: "Notes" }] + col.sort_by(wanted, (entry) => 0 - entry.data.time)
}

// What you opened and saved by source and by topic, and the feeds none
// of whose posts you opened.
fn reading_rows(model: Model) -> [Row] = {
    let opened = filter(map_values(model.items), (item) => contains(["read", "saved"], item.state) && item.kind != "filing")
    if len(opened) == 0 => return []
    let by_source = fold(opened, #{}, (all, item) => map_set(all, source_of(item), (all[source_of(item)] ?? []) + [item]))
    let sources = take(col.sort_by(map_keys(by_source), (source) => 0 - len(by_source[source])), MOST_SOURCES)
    let texts = map(opened, (item) => title_text(item.title))
    let topics = filter(map(model.industries + map(model.keywords, (word) => { name: word, words: [word] }), (topic) =>
        { kind: "tally", text: topic.name, data: { opened: len(filter(texts, (text) => any(topic.words, (words) => has_words(text, words)))), saved: () } }), (entry) => entry.data.opened > 0)
    let unopened = filter(model.feeds, (feed) => feed.kind == "feed" && !any(opened, (item) => str.starts_with(item.id, "feed:" + feed.url + "#")))
    [{ kind: "group", text: "Opened, by source" }]
        + map(sources, (source) => { kind: "tally", text: source, data: { opened: len(by_source[source]), saved: len(filter(by_source[source], (item) => item.state == "saved")) } })
        + (if len(topics) == 0 => [] else => [{ kind: "group", text: "Opened, by topic" }] + topics)
        + (if len(unopened) == 0 => [] else => [{ kind: "group", text: "Feeds you have not opened a post of" }] + map(unopened, (feed) => { kind: "note", text: feed.title }))
}

fn source_of(item: Item) -> String = if item.kind == "hn" => "Hacker News" else => item.source

// ── drawing ─────────────────────────────────────────────────────────

/// A row of the tab.
share fn saved_row(model: Model, entry: Row, width: Int) -> [Span] = match entry.kind {
    "show" => [(entry.text, { fg: "fg", bold: true }), ("   v " + str.to_lower(entry.data), "muted")],
    "saved" => item_row(model, model.items[entry.id], width),
    "highlight" => [("    " + truncate(entry.text, if entry.data.words == "" => width - 4 else => max(20, width / 2)), "fg"), (if entry.data.words == "" => "" else => "   " + entry.data.words, "accent")],
    "linked_note" => spans_with_right([("  " + truncate(entry.data.about, max(9, width / 3)) + "  ", if entry.data.kind == "item" => "muted" else => { fg: "fg", bold: true }), (entry.text, "fg")], [(age_words(entry.data.time, model.now), "muted")], width),
    "tally" => [("  " + pad_right(truncate(entry.text, 28), 30), "fg"), (pad_left(to_string(entry.data.opened), 5) + " opened", "muted")] + (if entry.data.saved == () || entry.data.saved == 0 => [] else => [(pad_left(to_string(entry.data.saved), 6) + " saved", "muted")]),
    _ => [("", ())],
}

fn item_row(model: Model, item: Item | (), width: Int) -> [Span] = {
    if item == () => return [("", ())]
    let entry = entry_of(model.library, item.id)
    let minutes = reading_minutes(entry)
    let tags = if len(entry.tags) == 0 => [] else => [(str.join(map(entry.tags, (tag) => "#" + tag), " ") + "  ", "accent")]
    let marks = if len(entry.highlights) == 0 => [] else => [(`${len(entry.highlights)} marked  `, "muted")]
    let noted = len(notes_on_item(model.notebook.notes, item.id))
    let note_marks = if noted == 0 => [] else => [(if noted == 1 => "✎ note  " else => `✎ ${noted} notes  `, "accent")]
    let time = (pad_left(if minutes == () => "" else => `${minutes} min`, 8), "muted")
    spans_with_right([(if entry.finished_at > 0 => "✓ " else => "  ", "ok"), (item.title, "fg")], tags + note_marks + marks + [(truncate(source_of(item), 20), "muted"), time, (pad_left(age_words(saved_moment(model, item), model.now), 5), "muted")], width)
}

// ── what is kept about an item ──────────────────────────────────────

/// v: the next part of the tab.
share fn next_show(model: Model) -> (Model, [Map]) = if model.topics_tab != "saved" => (model, []) else => ({ ...model, saved_show: next_in(SHOW_NAMES, model.saved_show) }, [])

/// What is kept about `id` changed, and saved.
share fn with_entry(boot: Boot, model: Model, id: String, changes: Map) -> (Model, [Map]) = {
    let library = map_set(model.library, id, { ...entry_of(model.library, id), ...changes })
    ({ ...model, library: library }, store_effect(boot, (store) => save_meta(store, "library", library)))
}

/// The saved item on the selected row, or `()`.
share fn selected_saved(model: Model) -> Item | () = {
    let row = if model.focus == "topics" && model.mode == "topics" => selected_row(model, "topics") else => ()
    if row == () || row.kind != "saved" => () else => model.items[row.id]
}

/// m on a saved item: finished, or to read again.
share fn toggle_finished(boot: Boot, model: Model, item: Item) -> (Model, [Map]) =
    with_entry(boot, model, item.id, { finished_at: if entry_of(model.library, item.id).finished_at > 0 => 0 else => model.now })

/// `:tag ai later`: the selected item's tags, none to clear them.
share fn set_tags(boot: Boot, model: Model, words: [String]) -> (Model, [Map]) = {
    let item = selected_saved(model)
    if item == () => return with_notice(model, "Select something on Saved to tag it")
    with_entry(boot, model, item.id, { tags: col.unique(filter(map(words, (word) => str.to_lower(str.replace(word, "#", ""))), (tag) => tag != "")) })
}

/// The article read to its end in the reader counts as finished.
share fn with_end_noted(boot: Boot, model: Model, body_rows: Int) -> (Model, [Map]) = {
    let reader = model.reader
    if reader == () || reader.loading || reader.kind != "article" || len(reader.lines) == 0 || reader.top + body_rows < len(reader.lines) => return (model, [])
    let item = model.items[reader.item_id]
    if item == () || item.state != "saved" || entry_of(model.library, item.id).finished_at > 0 => (model, []) else => with_entry(boot, model, item.id, { finished_at: model.now })
}

/// The articles of what is on the tab fetched, a couple at a time, to
/// know how long each takes; the text stays in the store to read later.
share fn with_saved_measured(boot: Boot, model: Model) -> (Model, [Map]) = {
    if model.mode != "topics" || model.topics_tab != "saved" => return (model, [])
    let room = MOST_MEASURED_AT_ONCE - len(filter(model.measure_tried, (id) => contains(model.measuring, id)))
    let unmeasured = filter(saved_items(model), (item) => item.url != "" && item.kind != "filing" && !str.contains(item.url, "news.ycombinator.com") && entry_of(model.library, item.id).word_count == () && !contains(model.measure_tried, item.id))
    let next = take(unmeasured, max(0, room))
    if len(next) == 0 => return (model, [])
    let ids = map(next, (item) => item.id)
    let now = model.now
    ({ ...model, measuring: model.measuring + ids, measure_tried: model.measure_tried + ids }, map(next, (item) => task("saved.measured", () => {
        let reading = fetch_reading(boot, item, "article", now, true)?
        Ok({ id: item.id, word_count: count_words(reading.value.document) })
    }, { key: "measure:" + item.id })))
}

/// How long one is, or it could not be fetched.
share fn on_measured(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let id = str.replace(show(message.key ?? ""), "measure:", "")
    let settled = { ...model, measuring: filter(model.measuring, (each) => each != id) }
    match fetched_value(message, ["id", "word_count"]) {
        Ok(measured) => with_entry(boot, settled, measured.id, { word_count: measured.word_count }),
        Err(_) => (settled, []),
    }
}

/// E on Saved: what the filter leaves, as Markdown in `exports`.
share fn export_saved(model: Model) -> (Model, [Map]) = {
    let text = saved_markdown(wanted_items(model), model.library, filter(model.notebook.notes, (note) => note.link != ""), (note) => link_words(model, note), model.offsets.local ?? 0)
    (model, [task("page.exported", () => write_export(`saved-${day_number_to_date(today_of(model))}.md`, text))])
}
