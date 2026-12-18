//! highlights: v in the reader picks a paragraph. j and k go to others,
//! Enter highlights it or takes that back, n highlights it with a note.
//! Highlighting something saves it, and Saved lists every highlight.

use core.library { Highlight, entry_of, paragraphs_of, paragraph_text }
use core.item { Item }
use tui.common { with_notice, with_states }
use tui.model { Boot, Model }
use tui.page_saved { with_entry }

/// The command line's purpose for a highlight's note.
share let HIGHLIGHT_NOTE = "highlight-note"

/// v: the first paragraph on screen picked.
share fn start_marking(model: Model) -> (Model, [Map]) = {
    if model.reader == () => return (model, [])
    let paragraphs = paragraphs_of(model.reader.lines)
    if len(paragraphs) == 0 => return with_notice(model, "Nothing to highlight yet")
    let at = first(filter(0..len(paragraphs), (index) => paragraphs[index][0] >= model.reader.top)) ?? len(paragraphs) - 1
    ({ ...model, marking: at }, [])
}

/// j and k: the paragraph after or before, scrolled into view.
share fn move_marking(model: Model, step: Int, body_rows: Int) -> (Model, [Map]) = {
    if model.reader == () || model.marking == () => return (model, [])
    let paragraphs = paragraphs_of(model.reader.lines)
    let at = clamp(model.marking + step, 0, max(0, len(paragraphs) - 1))
    let (from, to) = paragraphs[at]
    let top = model.reader.top
    let shown_top = if from < top || to - from >= body_rows => from else if to > top + body_rows => to - body_rows else => top
    ({ ...model, marking: at, reader: { ...model.reader, top: shown_top } }, [])
}

/// Esc: no paragraph picked.
share fn stop_marking(model: Model) -> (Model, [Map]) = ({ ...model, marking: () }, [])

/// Enter: the paragraph highlighted, or not any more.
share fn toggle_highlight(boot: Boot, model: Model) -> (Model, [Map]) = {
    let (text, known) = picked(model)
    if text == "" => return (model, [])
    if known == () => return keep_highlight(boot, model, text, "")
    let item = model.reader.item
    let (changed, effects) = with_entry(boot, model, item.id, { highlights: filter(highlights_of(model), (each) => each.text != text) })
    let (noticed, notice_effects) = with_notice(changed, "Highlight removed")
    (noticed, effects + notice_effects)
}

/// Enter on the command line: the paragraph highlighted with a note.
share fn keep_highlight_note(boot: Boot, model: Model, words: String) -> (Model, [Map]) = {
    let (text, _) = picked(model)
    if text == "" => (model, []) else => keep_highlight(boot, model, text, words)
}

/// The note on the paragraph picked, `""` with none.
share fn picked_note(model: Model) -> String = {
    let (_, known) = picked(model)
    if known == () => "" else => known.words
}

fn highlights_of(model: Model) -> [Highlight] = entry_of(model.library, model.reader.item_id).highlights

// The words of the paragraph picked, and its highlight or `()`.
fn picked(model: Model) -> (String, Any) = {
    if model.reader == () || model.marking == () => return ("", ())
    let paragraphs = paragraphs_of(model.reader.lines)
    if model.marking >= len(paragraphs) => return ("", ())
    let text = paragraph_text(model.reader.lines, paragraphs[model.marking])
    (text, first(filter(highlights_of(model), (each) => each.text == text)))
}

fn keep_highlight(boot: Boot, model: Model, text: String, words: String) -> (Model, [Map]) = {
    let item = model.items[model.reader.item_id] ?? model.reader.item
    let known = if model.items[item.id] != () => model else => { ...model, items: map_set(model.items, item.id, item) }
    let (saved, save_effects) = if item.state == "saved" => (known, []) else => with_states(boot, known, [item.id], (known_item) => "saved", false)
    let others = filter(highlights_of(saved), (each) => each.text != text)
    let entry = entry_of(saved.library, item.id)
    let (kept, effects) = with_entry(boot, saved, item.id, { highlights: others + [{ time: model.now, text: text, words: words }], saved_at: if entry.saved_at == 0 => model.now else => entry.saved_at })
    let (noticed, notice_effects) = with_notice(kept, if words == "" => "Highlighted, and saved" else => "Highlighted with your note, and saved")
    (noticed, save_effects + effects + notice_effects)
}

/// The lines of the reader that are highlighted, and those of the
/// paragraph picked: `(highlighted, picked)`, each line's place to true.
share fn marked_lines(model: Model) -> (Map<String, Bool>, Map<String, Bool>) = {
    let highlights = map(highlights_of(model), (highlight) => highlight.text)
    if len(highlights) == 0 && model.marking == () => return (#{}, #{})
    let lines = model.reader.lines
    let paragraphs = paragraphs_of(lines)
    let places = (chosen) => fold(flatten(map(chosen, ((from, to)) => collect_places(from, to))), #{}, (all, place) => map_set(all, to_string(place), true))
    let highlighted = if len(highlights) == 0 => [] else => filter(paragraphs, (paragraph) => contains(highlights, paragraph_text(lines, paragraph)))
    (places(highlighted), if model.marking == () || model.marking >= len(paragraphs) => #{} else => places([paragraphs[model.marking]]))
}

fn collect_places(from: Int, to: Int) -> [Int] = map(from..to, (place) => place)
