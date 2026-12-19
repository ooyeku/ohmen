//! navigation: back and forward through the places you have been. After
//! every turn the place on screen is recorded (core/history.ol keeps
//! one entry per place and the selection fresh in it); back and forward
//! put a recorded place on screen again, its selection, scroll and open
//! comment with it. Recent lists the places to jump to.

use heddle { focus }
use core.history { Place, visit, go_back, go_forward, can_go_back, recent_places, jump_to }
use tui.model { Boot, Model, panel_key, with_rows }
use tui.view { place_words }
use tui.market_needs { with_symbol_shown }
use tui.reader { open_reader }
use tui.common { with_notice }
use tui.page_today { open_today }
use tui.page_topics { open_topics, topics_page }
use tui.work_timer { open_work }
use core.notes { note_with_id }
use tui.notebook { open_notebook, open_note }

/// What the window shows now, as a place history keeps.
share fn place_of(model: Model) -> Place = {
    let reader = model.reader
    {
        view: model.mode,
        layout: model.layout,
        focus: model.focus,
        selected: model.selected,
        hn_tab: model.hn_tab,
        feed_folder: model.feed_folder,
        search: model.search,
        search_query: if model.search == () => () else => model.search.query,
        symbol: model.detail_symbol,
        page: if model.mode == "work" => model.work.todo_id else if model.mode == "today" => model.today_tab else if model.mode == "topics" => topics_page(model) else if model.mode == "notebook" && model.notebook.editor != () => model.notebook.editor.id else => (),
        reader: if reader == () => () else => { item_id: reader.item_id, item: reader.item, kind: reader.kind, top: reader.top, current: reader.current, folded: reader.folded },
        words: place_words(model),
    }
}

/// `model` after a turn, the place it shows recorded.
share fn with_place_recorded(model: Model) -> Model = { ...model, history: visit(model.history, place_of(model)) }

/// Can back step anywhere?
share fn has_back(model: Model) -> Bool = can_go_back(model.history)

/// One step back (`step` -1) or forward (1): the place shows again.
share fn step_history(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = {
    let (history, place) = if step < 0 => go_back(model.history) else => go_forward(model.history)
    if place == () => return with_notice(model, if step < 0 => "Nothing further back" else => "Nothing further forward")
    let (restored, effects) = restore_place(boot, model, place)
    ({ ...restored, history: history }, effects)
}

/// The list of recent places, to pick one with Enter.
share fn open_recent(model: Model) -> (Model, [Map]) = ({ ...model, mode: "recent", recent: recent_places(model.history), recent_at: 0, command: (), filter: () }, [focus("recent")])

/// Move the recent list's selection by `step`: a count of rows, or
/// "top" or "bottom".
share fn move_in_recent(model: Model, step: Int | String) -> Model = {
    let most = max(0, len(model.recent ?? []) - 1)
    let moved = match step {
        "top" => 0,
        "bottom" => most,
        _ => (model.recent_at ?? 0) + step,
    }
    { ...model, recent_at: clamp(moved, 0, most) }
}

/// Go to the place chosen in the recent list.
share fn go_to_recent(boot: Boot, model: Model) -> (Model, [Map]) = {
    let places = model.recent ?? []
    let at = model.recent_at ?? 0
    if at >= len(places) => return (model, [])
    let place = places[at]
    let (restored, effects) = restore_place(boot, model, place)
    ({ ...restored, history: jump_to(model.history, place_of(restored)) }, effects)
}

/// Put `place` on screen: its layout, panel, tab, selection and view,
/// the reader opened where it was left.
share fn restore_place(boot: Boot, model: Model, place: Place) -> (Model, [Map]) = {
    let base = with_rows({
        ...model,
        layout: place.layout, focus: place.focus, selected: place.selected,
        hn_tab: place.hn_tab, feed_folder: place.feed_folder, search: place.search,
        filter: (), command: (), command_purpose: (),
    })
    match place.view {
        "reader" => {
            let item = base.items[place.reader.item_id] ?? place.reader.item
            open_reader(boot, { ...base, mode: "dashboard", reader: () }, item, place.reader.kind, place.reader)
        },
        "detail" => (with_symbol_shown({ ...base, reader: () }, place.symbol), [focus("detail")]),
        "today" => open_today(base, place.page),
        // a note that was never written has nothing to open
        "notebook" => if place.page == () || note_with_id(base.notebook.notes, place.page) == () => open_notebook(base) else => open_note(boot, base, place.page),
        "topics" => open_topics(boot, base, place.page),
        "work" => open_work({ ...base, reader: () }, first(filter(base.todos, (todo) => todo.id == place.page))),
        "recent" => open_recent({ ...base, reader: () }),
        "system" => ({ ...base, mode: "system", focus: "system", reader: () }, [focus("system:page")]),
        view => ({ ...base, mode: view, reader: () }, [focus(panel_key(place.focus))]),
    }
}
