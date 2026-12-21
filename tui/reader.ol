//! reader: an article or a discussion, laid out at a reading measure,
//! moved through a comment or a page at a time.

use heddle { task, focus }
use core.hn { hn_id_of, visible_comments, thread_lines, next_top_level, previous_top_level, story_from_json, is_new_comment }
use core.store { save_meta }
use core.item { Item, new_item, domain_of }
use core.headlines { canonical_url }
use core.html { document_lines, html_to_document }
use tui.model { Boot, Model, Message, Reader, Reading }
use tui.view { reader_measure, reader_body_rows }
use tui.common { open_url_effect, with_states, fetched_value, with_notice, store_effect }
use tui.readings { kept_reading, with_kept_reading, is_stale_reading, stored_reading, summary_reading, fetch_reading, reading_key, is_prefetching }

let HN_ITEM_LINK = "news.ycombinator.com/item?id="

/// Open `item` in the reader: its discussion when it is a Hacker News
/// story, else the article, unless `kind` says which. `resume` (a
/// place's `{top, current, folded}`) puts the reader back where it was.
share fn open_reader(boot: Boot, model: Model, item: Item, kind: String | () = (), resume: Map | () = ()) -> (Model, [Map]) = {
    let shown_kind = kind ?? (if item.kind == "hn" => "discussion" else => "article")
    let (read_model, effects) = with_states(boot, model, [item.id], (known) => if known.state == "unread" => "read" else => known.state, false)
    let reader = {
        kind: shown_kind, item_id: item.id, item: item, lines: [],
        top: (resume ?? {}).top ?? 0, current: (resume ?? {}).current ?? 0, folded: (resume ?? {}).folded ?? [],
        comments: [], document: (), loading: true, error: (), new_after: (model.comments_seen[item.id] ?? {}).top, return_mode: if model.mode == "reader" => "dashboard" else => model.mode,
    }
    let opened = { ...read_model, mode: "reader", reader: reader, command: (), filter: (), marking: () }
    let (loaded, load_effects) = load_reader(boot, opened)
    (loaded, effects + load_effects + [focus("reader")])
}

/// `:read <address>`: any page on the web in the reader, kept as a page
/// of its own, so s saves it and n writes a note about it. It is called
/// by its first heading once that has come.
share fn read_page_at(boot: Boot, model: Model, address: String) -> (Model, [Map]) = {
    let url = str.trim(address)
    if !str.starts_with(url, "https://") && !str.starts_with(url, "http://") => return with_notice(model, "A page's address starts with https://")
    let id = "page:" + canonical_url(url)
    let item = model.items[id] ?? new_item({ id: id, kind: "page", title: url, url: url, source: domain_of(url), folder: "search", state: "read", time: model.now, seen_at: model.now })
    open_reader(boot, { ...model, items: map_set(model.items, id, item) }, item, "article")
}

// A page opened by its address, called by its first heading.
fn with_page_titled(model: Model, reading: Reading) -> Model = {
    let item = model.items[reading.item_id]
    if item == () || item.kind != "page" || item.title != item.url || reading.kind != "article" || reading.value.document == () => return model
    let heading = first(filter(reading.value.document.blocks, (block) => block.kind == "heading" && str.trim(block.text) != ""))
    if heading == () => model else => { ...model, items: map_set(model.items, item.id, { ...item, title: str.trim(heading.text) }) }
}

// The reader shows what it has at once: a reading kept in memory, else
// what the store has (a moment later, off the UI turn), else the
// summary while the page or the comments come over the network.
fn load_reader(boot: Boot, model: Model) -> (Model, [Map]) = {
    let reader = model.reader
    let item = model.items[reader.item_id] ?? reader.item
    let kept = kept_reading(model, item.id, reader.kind)
    if kept != () => {
        let shown = with_reading(model, kept)
        return (shown, comments_seen_effects(boot, model, shown) + (if is_stale_reading(kept, model.now) => [network_effect(boot, item, reader.kind, model.now)] else => []))
    }
    let kind = reader.kind
    let store = boot.store
    let waiting = with_reader_lines({ ...model, reader: { ...reader, loading: true, error: () } })
    (waiting, [task("reading.stored", () => Ok(stored_reading(store, item, kind)), { key: "reader" })])
}

/// r in the reader: a reading that did not load is asked for again; `()`
/// when there is none.
share fn retry_reading(boot: Boot, model: Model) -> (Model, [Map]) | () = {
    let reader = model.reader
    if model.mode != "reader" || reader == () || reader.error == () => return ()
    (with_reader_lines({ ...model, reader: { ...reader, loading: true, error: () } }), [network_effect(boot, model.items[reader.item_id] ?? reader.item, reader.kind, model.now)])
}

fn network_effect(boot: Boot, item: Item, kind: String, now: Int) -> Map = task("reading.fetched", () => fetch_reading(boot, item, kind, now), { key: "reader" })

/// What the store had for the reader: shown when it is the reading,
/// else the summary shown while the network brings the rest (unless a
/// fetch ahead is already bringing it).
share fn on_reading_stored(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let reader = model.reader
    let answer = match fetched_value(message, ["item_id", "kind", "summary"]) { Ok(value) => value, Err(why) => return (model, []) }
    if reader == () || answer.item_id != reader.item_id || answer.kind != reader.kind => return (model, [])
    let known = model.items[answer.item_id]
    let items = if known == () || answer.summary == "" => model.items else => map_set(model.items, answer.item_id, { ...known, summary: answer.summary })
    let with_summary = { ...model, items: items }
    let item = items[answer.item_id] ?? reader.item
    if answer.reading != () => {
        let shown = with_reading(with_kept_reading(with_summary, answer.reading), answer.reading)
        return (shown, comments_seen_effects(boot, model, shown) + (if is_stale_reading(answer.reading, model.now) => [network_effect(boot, item, reader.kind, model.now)] else => []))
    }
    let from_summary = if reader.kind == "article" => summary_reading(item.id, answer.summary, model.now) else => ()
    if from_summary != () => return (with_reading(with_kept_reading(with_summary, from_summary), from_summary), [])
    let preview = if reader.kind == "article" && answer.summary != "" => { ...reader, document: html_to_document(answer.summary) } else => reader
    let waiting = with_reader_lines({ ...with_summary, reader: { ...preview, loading: true } })
    if is_prefetching(model, reading_key(item.id, reader.kind)) => (waiting, [])
    else => (waiting, [network_effect(boot, item, reader.kind, model.now)])
}

/// A reading that came over the network for the reader.
share fn on_reading_fetched(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let reader = model.reader
    match fetched_value(message, ["item_id", "kind", "value"]) {
        Err(why) => if reader == () => (model, []) else => ({ ...model, reader: { ...reader, loading: false, error: why } }, []),
        Ok(reading) => {
            let kept = with_kept_reading(model, reading)
            let shown = if is_reading_of(reader, reading) => with_reading(kept, reading) else => kept
            (shown, comments_seen_effects(boot, model, shown))
        },
    }
}

/// A fetch ahead ended that may have been bringing the reader's reading
/// (`waited`, its key): shown when it came, fetched by the reader when it
/// did not.
share fn after_prefetch(boot: Boot, model: Model, waited: String | ()) -> (Model, [Map]) = {
    let reader = model.reader
    if reader == () || !reader.loading || waited != reading_key(reader.item_id, reader.kind) => return (model, [])
    let kept = kept_reading(model, reader.item_id, reader.kind)
    if kept != () => {
        let shown = with_reading(model, kept)
        (shown, comments_seen_effects(boot, model, shown))
    } else => (model, [network_effect(boot, model.items[reader.item_id] ?? reader.item, reader.kind, model.now)])
}

fn is_reading_of(reader: Reader | (), reading: Reading) -> Bool = reader != () && reading.item_id == reader.item_id && reading.kind == reader.kind

// The reader filled from `reading`, where it was in it kept.
fn with_reading(unnamed: Model, reading: Reading) -> Model = {
    let model = with_page_titled(unnamed, reading)
    let reader = model.reader
    let item = model.items[reader.item_id] ?? reader.item
    let filled = if reading.kind == "discussion" => {
        let story = reading.value.story
        // An item followed from a link is known only by its number until
        // its story arrives with the comments.
        let known_item = if model.items[reader.item_id] == () && story != () => { ...reader.item, ...(story_from_json(story, model.now) ?? {}), state: "read" } else => reader.item
        let story_html = if story != () && story.text != () => show(story.text) else => item.summary
        { ...reader, item: known_item, comments: reading.value.comments, document: if story_html == "" => () else => html_to_document(story_html) }
    } else => {
        let known_length = if reader.document == () => 0 else => len(reader.document.blocks)
        let better = len(reading.value.document.blocks) >= known_length
        { ...reader, document: if better => reading.value.document else => reader.document }
    }
    let seen = if reading.kind == "discussion" => with_comments_seen(model, filled) else => model
    let laid = with_reader_lines({ ...seen, reader: { ...filled, loading: false, error: () } })
    let most_top = max(0, len(laid.reader.lines) - reader_body_rows(laid))
    { ...laid, reader: { ...laid.reader, top: clamp(laid.reader.top, 0, most_top) } }
}

share fn switch_reader(boot: Boot, model: Model) -> (Model, [Map]) = {
    let reader = model.reader
    if reader == () => return (model, [])
    let item = model.items[reader.item_id] ?? reader.item
    if item.kind != "hn" => return (model, [])
    let kind = if reader.kind == "discussion" => "article" else => "discussion"
    load_reader(boot, { ...model, marking: (), reader: { ...reader, kind: kind, document: (), comments: [], top: 0, current: 0, folded: [], lines: [], loading: true, error: () } })
}

// `model` with the reader's lines laid out again at the window's width.
share fn with_reader_lines(model: Model) -> Model = {
    let reader = model.reader
    if reader == () => return model
    let measure = reader_measure(model.size[0])
    let document_part = if reader.document == () => [] else => document_lines(reader.document, measure)
    let lines = if reader.kind == "discussion" => {
        let comments = visible_comments(reader.comments, reader.folded)
        let story_line = (line) => { ...line, comment: -1, is_header: false, depth: 0, indent: 0 }
        let story_part = if len(document_part) == 0 => [] else => map(document_part + [{ text: "", style: "fg" }], story_line)
        story_part + thread_lines(comments, reader.folded, measure, model.now, reader.new_after)
    } else => map(document_part, (line) => { ...line, comment: -1, is_header: false, depth: 0, indent: 0 })
    { ...model, reader: { ...reader, lines: lines } }
}

share fn move_in_reader(model: Model, step: Int) -> Model = {
    let reader = model.reader
    if reader == () => return model
    if reader.kind != "discussion" || len(reader.comments) == 0 => return scroll_reader(model, step)
    let comments = visible_comments(reader.comments, reader.folded)
    let current = clamp(reader.current + step, 0, max(0, len(comments) - 1))
    show_comment({ ...model, reader: { ...reader, current: current } })
}

// The thread read: its newest comment and how many it has are kept, so
// the next read marks what came after. The 400 read last are kept.
let MOST_THREADS_SEEN = 400

fn with_comments_seen(model: Model, reader: Reader) -> Model = {
    if len(reader.comments) == 0 => return model
    let before = model.comments_seen[reader.item_id] ?? {}
    let top = fold(reader.comments, before.top ?? 0, (most, comment) => max(most, comment.id))
    let count = max((model.items[reader.item_id] ?? reader.item).comments, len(reader.comments))
    let seen = map_set(model.comments_seen, reader.item_id, { top: top, count: count, at: model.now })
    let kept = if len(map_keys(seen)) <= MOST_THREADS_SEEN => seen else => {
        let newest = take(col.sort_by(map_keys(seen), (id) => 0 - (seen[id].at ?? 0)), MOST_THREADS_SEEN)
        fold(newest, #{}, (all, id) => map_set(all, id, seen[id]))
    }
    { ...model, comments_seen: kept }
}

/// The thread read: what is kept of it written to the store.
share fn comments_seen_effects(boot: Boot, before: Model, after: Model) -> [Map] =
    if after.comments_seen == before.comments_seen => [] else => {
        let seen = after.comments_seen
        store_effect(boot, (store) => save_meta(store, "comments_seen", seen))
    }

/// J and K: the next or previous comment that came since the thread was
/// last read.
share fn step_new_comment(model: Model, step: Int) -> (Model, [Map]) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return (model, [])
    let comments = visible_comments(reader.comments, reader.folded)
    let fresh = filter(0..len(comments), (index) => is_new_comment(comments[index], reader.new_after))
    if len(fresh) == 0 => return with_notice(model, if reader.new_after == () => "The first time you read it: no comment is marked new" else => "No new comments since you last read it")
    let target = if step > 0 => first(filter(fresh, (index) => index > reader.current)) ?? fresh[0]
        else => last(filter(fresh, (index) => index < reader.current)) ?? last(fresh)
    (show_comment({ ...model, reader: { ...reader, current: target } }), [])
}

share fn step_thread(model: Model, step: Int) -> Model = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return model
    let comments = visible_comments(reader.comments, reader.folded)
    if len(comments) == 0 => return model
    let current = if step > 0 => next_top_level(comments, reader.current) else => previous_top_level(comments, reader.current)
    show_comment({ ...model, reader: { ...reader, current: current } })
}

share fn toggle_fold(model: Model) -> Model = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return model
    let comments = visible_comments(reader.comments, reader.folded)
    if reader.current >= len(comments) => return model
    let comment = comments[reader.current]
    let folded = if contains(reader.folded, comment.id) => filter(reader.folded, (id) => id != comment.id) else => reader.folded + [comment.id]
    show_comment(with_reader_lines({ ...model, reader: { ...reader, folded: folded } }))
}

// Scroll so the current comment's header is on screen, a few lines
// below the top when the reader had to move.
fn show_comment(model: Model) -> Model = {
    let reader = model.reader
    let header_line = first(filter(0..len(reader.lines), (index) => reader.lines[index].is_header && reader.lines[index].comment == reader.current)) ?? 0
    let rows = reader_body_rows(model)
    let top = if header_line < reader.top || header_line >= reader.top + rows - 2 => max(0, header_line - 2) else => reader.top
    { ...model, reader: { ...reader, top: top } }
}

share fn scroll_reader(model: Model, step: Int) -> Model = {
    let reader = model.reader
    if reader == () => return model
    let most = max(0, len(reader.lines) - reader_body_rows(model))
    { ...model, reader: { ...reader, top: clamp(reader.top + step, 0, most) } }
}

/// Follow the reader's link `number`: a Hacker News item opens here, in
/// the reader (a new place, so back returns); anything else opens in the
/// browser.
share fn open_link(boot: Boot, model: Model, number: Int) -> (Model, [Map]) = {
    let reader = model.reader
    if reader == () || reader.document == () => return (model, [])
    let links = reader.document.links
    if number < 1 || number > len(links) => return with_notice(model, `There is no link ${number}`)
    let link = links[number - 1]
    let story_id = hn_story_in_link(link)
    if story_id == () => return (model, [open_url_effect(model, link)])
    let item_id = "hn:" + story_id
    let item = model.items[item_id] ?? new_item({ id: item_id, kind: "hn", title: "Hacker News item " + story_id, url: link, source: "news.ycombinator.com", state: "read" })
    open_reader(boot, model, item, "discussion")
}

// The story number in a link to a Hacker News item, or `()`.
fn hn_story_in_link(link: String) -> String | () = {
    let at = str.index_of(link, HN_ITEM_LINK)
    if at == () => return ()
    let after = str.chars(str.substring(link, at + str.length(HN_ITEM_LINK), str.length(link)))
    let digits = str.join(col.take_while(after, (character) => character >= "0" && character <= "9"), "")
    if digits == "" => () else => digits
}
