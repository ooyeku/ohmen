//! reader: an article or a discussion, laid out at a reading measure,
//! moved through a comment or a page at a time.

use heddle { task, focus }
use core.hn { hn_id_of, visible_comments, thread_lines, next_top_level, previous_top_level }
use core.html { document_lines, html_to_document, html_to_plain_text }
use core.store { load_summary }
use fetch.hacker_news { fetch_discussion }
use fetch.feeds { fetch_article }
use tui.view { reader_measure, reader_body_rows }
use tui.common { open_url_effect, with_states, fetched_value, with_notice }

// An article's summary shorter than this is a teaser: the page itself
// is fetched for the reader.
let LEAST_SUMMARY_CHARACTERS = 600

share fn open_reader(boot, model, item) = {
    let kind = if item.kind == "hn" => "discussion" else => "article"
    let (read_model, effects) = with_states(boot, model, [item.id], (known) => if known.state == "unread" => "read" else => known.state, false)
    let reader = {
        kind: kind, item_id: item.id, item: item, lines: [], top: 0, current: 0,
        comments: [], folded: [], document: (), loading: true, error: (), return_mode: model.mode,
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

share fn open_link(boot, model, number) = {
    let reader = model.reader
    if reader == () || reader.document == () => return (model, [])
    let links = reader.document.links
    if number < 1 || number > len(links) => with_notice(model, `There is no link ${number}`)
    else => (model, [open_url_effect(model, links[number - 1])])
}

share fn on_discussion_fetched(model, message) = {
    let reader = model.reader
    if reader == () || reader.kind != "discussion" => return (model, [])
    match fetched_value(message, ["comments"]) {
        Err(why) => ({ ...model, reader: { ...reader, loading: false, error: why } }, []),
        Ok(answer) => (with_reader_lines({ ...model, reader: { ...reader, comments: answer.comments, loading: false, error: () } }), []),
    }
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
