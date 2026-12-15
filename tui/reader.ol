//! reader: an article or a discussion, laid out at a reading measure,
//! moved through a comment or a page at a time.

use heddle { task, focus }
use core.hn { hn_id_of, visible_comments, thread_lines, next_top_level, previous_top_level, story_from_json }
use core.item { new_item }
use core.html { document_lines, html_to_document, html_to_plain_text }
use core.store { load_summary }
use fetch.hacker_news { fetch_discussion }
use fetch.feeds { fetch_article }
use tui.view { reader_measure, reader_body_rows }
use tui.common { open_url_effect, with_states, fetched_value, with_notice }

// An article's summary shorter than this is a teaser: the page itself
// is fetched for the reader.
let LEAST_SUMMARY_CHARACTERS = 600

// Discussions kept for going back and forth without fetching again.
let MOST_KEPT_DISCUSSIONS = 8
let HN_ITEM_LINK = "news.ycombinator.com/item?id="

/// Open `item` in the reader: its discussion when it is a Hacker News
/// story, else the article, unless `kind` says which. `resume` (a
/// place's `{top, current, folded}`) puts the reader back where it was.
share fn open_reader(boot, model, item, kind = (), resume = ()) = {
    let shown_kind = kind ?? (if item.kind == "hn" => "discussion" else => "article")
    let (read_model, effects) = with_states(boot, model, [item.id], (known) => if known.state == "unread" => "read" else => known.state, false)
    let reader = {
        kind: shown_kind, item_id: item.id, item: item, lines: [],
        top: (resume ?? {}).top ?? 0, current: (resume ?? {}).current ?? 0, folded: (resume ?? {}).folded ?? [],
        comments: [], document: (), loading: true, error: (), return_mode: if model.mode == "reader" => "dashboard" else => model.mode,
    }
    let opened = { ...read_model, mode: "reader", reader: reader, command: (), filter: () }
    let (loaded, load_effects) = load_reader(boot, opened)
    (loaded, effects + load_effects + [focus("reader")])
}

fn load_reader(boot, model) = {
    let reader = model.reader
    let item = model.items[reader.item_id] ?? reader.item
    // Items come from the store without their summaries; the reader asks
    // for the one it shows.
    if item.summary == "" && boot.store != () && reader.summary_asked != true => {
        let asking = { ...model, reader: { ...reader, summary_asked: true, loading: true } }
        return (asking, [task("summary.loaded", () => Ok({ id: item.id, summary: load_summary(boot.store, item.id) }), { key: "reader" })])
    }
    if reader.kind == "discussion" => {
        let id = hn_id_of(item.id)
        let story_text = if item.summary == "" => () else => html_to_document(item.summary)
        let kept = (model.discussions ?? #{})[item.id]
        if kept != () => return (with_reader_lines({ ...model, reader: { ...reader, document: story_text, comments: kept, loading: false } }), [])
        let waiting = with_reader_lines({ ...model, reader: { ...reader, document: story_text, loading: true } })
        return (waiting, [task("discussion.fetched", () => fetch_discussion(boot.get, id), { key: "reader" })])
    }
    let summary = html_to_document(item.summary)
    let summary_length = str.length(html_to_plain_text(item.summary))
    let shown = with_reader_lines({ ...model, reader: { ...reader, document: summary, loading: summary_length < LEAST_SUMMARY_CHARACTERS } })
    if summary_length >= LEAST_SUMMARY_CHARACTERS || item.url == "" => (shown, [])
    else => (shown, [task("article.fetched", () => fetch_article(boot.get, item.url), { key: "reader" })])
}

share fn switch_reader(boot, model) = {
    let reader = model.reader
    if reader == () => return (model, [])
    let item = model.items[reader.item_id] ?? reader.item
    if item.kind != "hn" => return (model, [])
    let kind = if reader.kind == "discussion" => "article" else => "discussion"
    if kind == "article" => {
        let switched = with_reader_lines({ ...model, reader: { ...reader, kind: "article", document: (), lines: [], top: 0, loading: true, error: () } })
        return (switched, [task("article.fetched", () => fetch_article(boot.get, item.url), { key: "reader" })])
    }
    load_reader(boot, { ...model, reader: { ...reader, kind: "discussion", top: 0, current: 0, lines: [], loading: true, error: () } })
}

// `model` with the reader's lines laid out again at the window's width.
share fn with_reader_lines(model) = {
    let reader = model.reader
    if reader == () => return model
    let measure = reader_measure(model.size[0])
    let document_part = if reader.document == () => [] else => document_lines(reader.document, measure)
    let lines = if reader.kind == "discussion" => {
        let comments = visible_comments(reader.comments, reader.folded)
        let story_part = if len(document_part) == 0 => [] else => map(document_part, (line) => { ...line, comment: -1, is_header: false, depth: 0 }) + [{ text: "", style: "fg", comment: -1, is_header: false, depth: 0 }]
        story_part + thread_lines(comments, reader.folded, measure, model.now)
    } else => document_part
    { ...model, reader: { ...reader, lines: lines } }
}

share fn move_in_reader(model, step) = {
    let reader = model.reader
    if reader == () => return model
    if reader.kind != "discussion" || len(reader.comments) == 0 => return scroll_reader(model, step)
    let comments = visible_comments(reader.comments, reader.folded)
    let current = clamp(reader.current + step, 0, max(0, len(comments) - 1))
    show_comment({ ...model, reader: { ...reader, current: current } })
}

share fn step_thread(model, step) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return model
    let comments = visible_comments(reader.comments, reader.folded)
    if len(comments) == 0 => return model
    let current = if step > 0 => next_top_level(comments, reader.current) else => previous_top_level(comments, reader.current)
    show_comment({ ...model, reader: { ...reader, current: current } })
}

share fn toggle_fold(model) = {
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
fn show_comment(model) = {
    let reader = model.reader
    let header_line = first(filter(0..len(reader.lines), (index) => reader.lines[index].is_header && reader.lines[index].comment == reader.current)) ?? 0
    let rows = reader_body_rows(model)
    let top = if header_line < reader.top || header_line >= reader.top + rows - 2 => max(0, header_line - 2) else => reader.top
    { ...model, reader: { ...reader, top: top } }
}

share fn scroll_reader(model, step) = {
    let reader = model.reader
    if reader == () => return model
    let most = max(0, len(reader.lines) - reader_body_rows(model))
    { ...model, reader: { ...reader, top: clamp(reader.top + step, 0, most) } }
}

/// Follow the reader's link `number`: a Hacker News item opens here, in
/// the reader (a new place, so back returns); anything else opens in the
/// browser.
share fn open_link(boot, model, number) = {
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
fn hn_story_in_link(link: String) = {
    let at = str.index_of(link, HN_ITEM_LINK)
    if at == () => return ()
    let after = str.chars(str.substring(link, at + str.length(HN_ITEM_LINK), str.length(link)))
    let digits = str.join(col.take_while(after, (character) => character >= "0" && character <= "9"), "")
    if digits == "" => () else => digits
}

share fn on_discussion_fetched(model, message) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return (model, [])
    match fetched_value(message, ["comments"]) {
        Err(why) => ({ ...model, reader: { ...reader, loading: false, error: why } }, []),
        Ok(answer) => {
            // An item followed from a link is known only by its number
            // until its story arrives with the comments.
            let item = if model.items[reader.item_id] == () && answer.story != () => { ...reader.item, ...(story_from_json(answer.story, model.now) ?? {}), state: "read" } else => reader.item
            let kept = with_kept_discussion(model, reader.item_id, answer.comments)
            (with_reader_lines({ ...kept, reader: { ...reader, item: item, comments: answer.comments, loading: false, error: () } }), [])
        },
    }
}

fn with_kept_discussion(model, item_id, comments) = {
    let order = filter(model.discussion_order ?? [], (id) => id != item_id) + [item_id]
    let dropped = if len(order) > MOST_KEPT_DISCUSSIONS => take(order, len(order) - MOST_KEPT_DISCUSSIONS) else => []
    let kept = fold(dropped, map_set(model.discussions ?? #{}, item_id, comments), (discussions, id) => map_remove(discussions, id))
    { ...model, discussions: kept, discussion_order: skip(order, len(dropped)) }
}

share fn on_article_fetched(model, message) = {
    let reader = model.reader
    if reader == () || reader.kind != "article" => return (model, [])
    match fetched_value(message, ["document"]) {
        Err(why) => ({ ...model, reader: { ...reader, loading: false, error: why } }, []),
        Ok(answer) => {
            let known_length = if reader.document == () => 0 else => len(reader.document.blocks)
            let better = len(answer.document.blocks) > known_length
            (with_reader_lines({ ...model, reader: { ...reader, document: if better => answer.document else => reader.document, loading: false, error: () } }), [])
        },
    }
}

share fn on_summary_loaded(boot, model, message) = {
    let reader = model.reader
    let answer = match fetched_value(message, ["id", "summary"]) { Ok(value) => value, Err(why) => { id: (), summary: "" } }
    if reader == () || answer.id != reader.item_id => return (model, [])
    let item = model.items[answer.id]
    let items = if item == () || answer.summary == "" => model.items else => map_set(model.items, answer.id, { ...item, summary: answer.summary })
    load_reader(boot, { ...model, items: items })
}
