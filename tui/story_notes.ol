//! story_notes: a note about anything ohmen shows. n on a row (a story,
//! a headline, a feed's post, a paper, a saved article, a symbol, a
//! topic) or ctrl+n in the reader starts a quick note already linked to
//! it, and ctrl+l takes the link off. A story with a note is kept as
//! saved, with its text, so the note never points at something gone. The
//! reader shows the notes on what it reads, a story's row is marked, and
//! Saved lists every note that is about something.

use core.library { entry_of }
use tui.notebook_state { noted_items }
use tui.common { with_states }
use tui.model { Boot, Model, selected_row }
use tui.notebook { open_quick_note, link_target, start_note }
use tui.market_notes { start_symbol_note }
use tui.page_saved { with_entry }

/// n: a quick note about what is selected or open. In the Notebook it is
/// a new note there, on a symbol's page one for the chart's cursor, and
/// over a row that is about nothing a plain one.
share fn open_note_about(boot: Boot, model: Model) -> (Model, [Map]) = {
    if model.mode == "notebook" => return start_note(model)
    if model.mode == "detail" => return start_symbol_note(boot, model)
    // on a topic's page a note is about the topic, or a company of it
    let row = selected_row(model, model.focus)
    let on_topic = model.mode == "topics" && model.topic_name != () && (row == () || row.kind != "company")
    let target = if on_topic => { link: "topic:" + model.topic_name, url: "" } else => link_target(model)
    if target == () => open_quick_note(boot, model)
    else => open_quick_note(boot, model, "", { link: target.link, url: target.url, about: model.now })
}

/// ctrl+n: in the reader the note is about the page read; elsewhere it
/// is about nothing until ctrl+l links it.
share fn open_quick_note_here(boot: Boot, model: Model) -> (Model, [Map]) =
    if model.mode == "reader" && model.reader != () && model.notebook.quick == () => open_note_about(boot, model) else => open_quick_note(boot, model)

/// The story the note with this id is about kept as saved, as a
/// highlight keeps its article: the store keeps a saved story and its
/// text for good.
share fn with_noted_story_kept(boot: Boot, model: Model, note_id: String) -> (Model, [Map]) = {
    let noted = map_keys(noted_items(filter(model.notebook.notes, (note) => note.id == note_id)))
    let unkept = filter(noted, (id) => model.items[id] != () && model.items[id].state != "saved" && model.items[id].state != "dismissed")
    if len(unkept) == 0 => return (model, [])
    let (saved, effects) = with_states(boot, model, unkept, (item) => "saved", false)
    fold(unkept, (saved, effects), ((kept, kept_effects), id) => {
        if entry_of(kept.library, id).saved_at > 0 => (kept, kept_effects)
        else => {
            let (entered, entry_effects) = with_entry(boot, kept, id, { saved_at: model.now })
            (entered, kept_effects + entry_effects)
        }
    })
}
