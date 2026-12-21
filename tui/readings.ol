//! readings: the text behind an item, an article's page or a story's
//! comments, kept in memory and in the store so the reader opens at
//! once. A reading is fetched when the reader asks for one it has not
//! got, and ahead of time: for the selected story or entry once it has
//! stayed selected a moment, and for the first few unread ones after a
//! refresh. Fetching ahead is one request at a time on each of two keys,
//! and a newer one on a key cancels the one before.

use heddle { task, after }
use core.store { load_reading, save_reading, load_summary }
use core.html { html_to_document, html_to_plain_text }
use core.item { Item }
use core.hn { hn_id_of }
use sources.hacker_news { fetch_discussion }
use sources.feeds { fetch_article }
use tui.model { Boot, Model, Message, Reading, selected_row }
use tui.common { fetched_value }

/// An article's summary shorter than this is a teaser: the page itself
/// is fetched for the reader.
share let LEAST_SUMMARY_CHARACTERS = 600

/// A discussion fetched longer ago than this is shown, and fetched again
/// behind it.
share let FRESH_DISCUSSION_SECONDS = 600

// Readings kept in memory for going back and forth.
let MOST_KEPT_READINGS = 40
// Items tried ahead of time, remembered so a failure is not retried.
let MOST_REMEMBERED_TRIES = 200
// How long a story stays selected before its reading is fetched ahead.
let PREFETCH_AFTER_REST_MS = 150
// After a refresh, the wait before fetching ahead, and between fetches.
let IDLE_PREFETCH_AFTER_MS = 3000
let IDLE_PREFETCH_GAP_MS = 400
// The unread items from the top of each list fetched ahead after a
// refresh.
let MOST_PREFETCHED_AT_IDLE = 4
// The lists whose items have readings.
let READING_PANELS = ["hn", "feeds", "headlines"]

/// What the store holds for an item's reader: its summary, and the
/// reading kept for it or `()`.
share type StoredReading = { item_id: String, kind: String, summary: String, reading: Reading | () }

/// The reading the reader opens an item at: a story's discussion, an
/// entry's article.
share fn reading_kind(item: Item) -> String = if item.kind == "hn" => "discussion" else => "article"

/// The key a reading is kept under.
share fn reading_key(item_id: String, kind: String) -> String = kind + ":" + item_id

/// The reading kept in memory for `item_id`, or `()`.
share fn kept_reading(model: Model, item_id: String, kind: String) -> Reading | () = (model.readings ?? #{})[reading_key(item_id, kind)]

/// `model` keeping `reading` in memory, the oldest let go past the limit.
share fn with_kept_reading(model: Model, reading: Reading) -> Model = {
    let key = reading_key(reading.item_id, reading.kind)
    let order = filter(model.reading_order ?? [], (kept) => kept != key) + [key]
    let dropped = if len(order) > MOST_KEPT_READINGS => take(order, len(order) - MOST_KEPT_READINGS) else => []
    let readings = fold(dropped, map_set(model.readings ?? #{}, key, reading), (all, old) => map_remove(all, old))
    { ...model, readings: readings, reading_order: skip(order, len(dropped)) }
}

/// Whether a reading should be fetched again behind what it shows.
share fn is_stale_reading(reading: Reading, now: Int) -> Bool =
    reading.kind == "discussion" && reading.source != "summary" && now - reading.fetched_at > FRESH_DISCUSSION_SECONDS

/// A reading: `value` is `{ document }` for an article and
/// `{ comments, story }` for a discussion; `source` says where it came
/// from ("network", "store" or "summary").
share fn new_reading(item_id: String, kind: String, value: Any, fetched_at: Int, source: String) -> Reading =
    { item_id: item_id, kind: kind, value: value, fetched_at: fetched_at, source: source }

/// What the store holds for the reader, read off the UI turn: the item's
/// summary and the reading kept for it (`()` when there is none).
share fn stored_reading(store: Any, item: Item, kind: String) -> StoredReading = {
    if store == () => return { item_id: item.id, kind: kind, summary: item.summary, reading: () }
    let summary = if item.summary != "" => item.summary else => load_summary(store, item.id)
    let kept = load_reading(store, item.id, kind)
    let reading = if kept == () => () else => new_reading(item.id, kind, kept.value, kept.fetched_at, "store")
    { item_id: item.id, kind: kind, summary: summary, reading: reading }
}

/// An article read from its summary, when the summary is the whole of it.
share fn summary_reading(item_id: String, summary: String, now: Int) -> Reading | () =
    if str.length(html_to_plain_text(summary)) < LEAST_SUMMARY_CHARACTERS => ()
    else => new_reading(item_id, "article", { document: html_to_document(summary) }, now, "summary")

/// Fetch `item`'s reading over the network, off the UI turn, and keep it
/// in the store. With `stored_first`, what the store has, or the
/// summary when that is the whole article, answers instead.
share fn fetch_reading(boot: Boot, item: Item, kind: String, now: Int, stored_first: Bool = false) -> Result<Reading, String> = {
    if stored_first => {
        let stored = stored_reading(boot.store, item, kind)
        if stored.reading != () && !is_stale_reading(stored.reading, now) => return Ok(stored.reading)
        if kind == "article" => {
            let from_summary = summary_reading(item.id, stored.summary, now)
            if from_summary != () => return Ok(from_summary)
        }
    }
    let value = if kind == "discussion" => {
        let story_id = hn_id_of(item.id)
        if story_id == () => return Err("only a Hacker News story has comments")
        let answer = fetch_discussion(boot.get, story_id)?
        { comments: answer.comments, story: answer.story }
    } else => {
        if item.url == "" => return Err("there is no page to read")
        { document: (fetch_article(boot.get, item.url)?).document }
    }
    if boot.store != () => { save_reading(boot.store, item.id, kind, value, now) }
    Ok(new_reading(item.id, kind, value, now, "network"))
}

// ── fetching ahead ──────────────────────────────────────────────────

/// The effect that fetches the selected item's reading ahead, once it
/// has stayed selected a moment: a newer one replaces it.
share fn prefetch_after_rest() -> Map = after(PREFETCH_AFTER_REST_MS, "prefetch.rest")

/// The effect that starts fetching the first unread ahead after a
/// refresh.
share fn prefetch_after_refresh() -> Map = after(IDLE_PREFETCH_AFTER_MS, "prefetch.idle")

/// Whether moving from `before` to `after` changed the selected item a
/// reading could be fetched ahead for.
share fn selection_moved(before: Model, after: Model) -> Bool =
    contains(READING_PANELS, after.focus) && (after.mode == "dashboard" || after.mode == "zoom")
        && (before.focus != after.focus || before.at[after.focus] != after.at[after.focus] || before.rows[after.focus] != after.rows[after.focus])

/// Fetch the selected item's reading ahead, unless it is kept or tried.
share fn prefetch_selected(boot: Boot, model: Model) -> (Model, [Map]) = {
    if !contains(READING_PANELS, model.focus) => return (model, [])
    let row_entry = selected_row(model, model.focus)
    let item = if row_entry == () => () else => model.items[row_entry.id]
    if item == () => return (model, [])
    start_prefetch(boot, model, item, "prefetch.rest")
}

/// Fetch ahead the next unread item from the top of each list that has
/// no reading yet; one at a time, each answer asking for the next.
share fn prefetch_idle(boot: Boot, model: Model) -> (Model, [Map]) = {
    let candidates = flatten(map(["hn", "feeds"], (panel) => take(unread_items(model, panel), MOST_PREFETCHED_AT_IDLE)))
    let next = first(filter(candidates, (item) => is_worth_fetching(model, item)))
    if next == () => return (model, [])
    start_prefetch(boot, model, next, "prefetch.idle")
}

// A list's divider ("Seen before") and group rows name no item.
fn unread_items(model: Model, panel: String) -> [Item] = (model.rows[panel] ?? [])
    |> filter((entry) => entry.kind == "item")
    |> map((entry) => model.items[entry.id])
    |> filter((item) => item != () && item.state == "unread")

fn is_worth_fetching(model: Model, item: Item) -> Bool = {
    let key = reading_key(item.id, reading_kind(item))
    kept_reading(model, item.id, reading_kind(item)) == () && !contains(model.prefetch_tried ?? [], key)
}

fn start_prefetch(boot: Boot, model: Model, item: Item, slot: String) -> (Model, [Map]) = {
    if !is_worth_fetching(model, item) => return (model, [])
    let kind = reading_kind(item)
    let key = reading_key(item.id, kind)
    let tried = take_last((model.prefetch_tried ?? []) + [key], MOST_REMEMBERED_TRIES)
    let prefetching = map_set(model.prefetching ?? #{}, slot, key)
    let now = model.now
    let effect = task("reading.prefetched", () => fetch_reading(boot, item, kind, now, true), { key: slot })
    ({ ...model, prefetch_tried: tried, prefetching: prefetching }, [effect])
}

fn take_last(list: [String], count: Int) -> [String] = if len(list) <= count => list else => skip(list, len(list) - count)

/// What a fetch ahead brought: kept, and the next one asked for when it
/// was fetching ahead after a refresh.
share fn on_prefetched(model: Model, message: Message) -> (Model, [Map]) = {
    let slot = message.key ?? "prefetch.rest"
    let cleared = { ...model, prefetching: map_remove(model.prefetching ?? #{}, slot) }
    let next = if slot == "prefetch.idle" => [after(IDLE_PREFETCH_GAP_MS, "prefetch.idle")] else => []
    match fetched_value(message, ["item_id", "kind", "value"]) {
        Ok(reading) => (with_kept_reading(cleared, reading), next),
        Err(why) => (cleared, next),
    }
}

/// Whether a fetch ahead is bringing the reading under `key`.
share fn is_prefetching(model: Model, key: String) -> Bool = any(map_values(model.prefetching ?? #{}), (fetching) => fetching == key)
