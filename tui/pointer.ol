//! pointer: what the mouse does past a click on a row. The gutters
//! between the dashboard's columns drag to resize them, kept per layout;
//! the actions menu offers what the keys do to the selected row, for a
//! click (Heddle hears no right button, so `.` or the hint opens it).

use tui.page_topics { topic_of_this }
use heddle { focus }
use core.store { save_meta }
use tui.model { Boot, Model, Message, PANELS, panel_key, panel_of_key, selected_row, selected_item, home_key }
use tui.plan { ColumnPlan, plan_columns, column_starts, split_key, LEAST_COLUMN_WIDTH, COLUMN_GAP }
use tui.hints { binding_fired }
use tui.common { store_effect }

// A drag that comes later than this after the last is a new gesture,
// not the gutter's: Heddle doesn't say when the button is let go.
let DRAG_PAUSE_MS = 600
// Two presses on a gutter this close put its columns back.
let DOUBLE_PRESS_MS = 400

/// A press on a gutter: a drag may follow. A second press soon after
/// puts the layout's columns back as they were.
share fn press_gutter(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let gutter = gutter_index(message.key)
    let now = time.now_ms()
    let previous = model.resizing
    if previous != () && previous.gutter == gutter && now - previous.pressed_at < DOUBLE_PRESS_MS => return reset_split(boot, { ...model, resizing: () })
    ({ ...model, resizing: { gutter: gutter, pressed_at: now, moved_at: now } }, [])
}

/// The pointer dragged, over the gutter or a panel: the gutter being
/// dragged follows it.
share fn drag_gutter(boot: Boot, model: Model, message: Message) -> (Model, [Map]) = {
    let resizing = model.resizing
    if resizing == () || message.at == () => return (model, [])
    let now = time.now_ms()
    if now - resizing.moved_at > DRAG_PAUSE_MS => return ({ ...model, resizing: () }, [])
    let plan = plan_columns(model)
    let starts = column_starts(plan)
    let origin = pointer_origin(plan, starts, message.key)
    if origin == () || resizing.gutter + 1 >= len(plan) => return (model, [])
    let widths = with_edge_at(map(plan, (placed) => placed.width), starts, resizing.gutter, origin + message.at[0])
    with_widths(boot, { ...model, resizing: { ...resizing, moved_at: now } }, widths)
}

/// The focused column widened by `step` cells (narrowed when negative):
/// the edge on its right moves, or on its left for the last column.
share fn nudge_split(boot: Boot, model: Model, step: Any) -> (Model, [Map]) = {
    let plan = plan_columns(model)
    let cells = if typeof(step) == "Int" => step else => unwrap_or(str.parse_int(to_string(step)), 0)
    if len(plan) < 2 || cells == 0 => return (model, [])
    let starts = column_starts(plan)
    let focused = first(filter(0..len(plan), (index) => any(plan[index].panels, (placed) => placed.panel == model.focus))) ?? 0
    let widths = map(plan, (placed) => placed.width)
    let moved = if focused + 1 < len(plan) => with_edge_at(widths, starts, focused, starts[focused] + widths[focused] + cells)
        else => with_edge_at(widths, starts, focused - 1, starts[focused] - COLUMN_GAP - cells)
    with_widths(boot, model, moved)
}

// The columns at `widths`, kept as shares of the width so they hold as
// the window changes; stored when they changed.
fn with_widths(boot: Boot, model: Model, widths: [Int]) -> (Model, [Map]) = {
    let usable = model.size[0] - COLUMN_GAP * (len(widths) - 1)
    // shares rounded up, so the widths come back the same
    let shares = map(widths, (width) => (width * 1000 + usable - 1) / usable)
    let key = split_key(model.layout, len(widths))
    if (model.splits ?? #{})[key] == shares => return (model, [])
    let splits = map_set(model.splits ?? #{}, key, shares)
    ({ ...model, splits: splits }, store_effect(boot, (store) => save_meta(store, "splits", splits)))
}

// The widths with the edge after column `gutter` moved to `x`: the two
// columns beside it share their room, neither under the least.
fn with_edge_at(widths: [Int], starts: [Int], gutter: Int, x: Int) -> [Int] = {
    let left = starts[gutter]
    let room = widths[gutter] + widths[gutter + 1]
    let first_width = clamp(x - left, LEAST_COLUMN_WIDTH, room - LEAST_COLUMN_WIDTH)
    map(enumerate(widths), ((index, width)) => if index == gutter => first_width else if index == gutter + 1 => room - first_width else => width)
}

// Where the node a drag message came from starts, from the window's left.
fn pointer_origin(plan: [ColumnPlan], starts: [Int], key: Any) -> Int | () = {
    if typeof(key) != "String" => return ()
    if str.starts_with(key, "gutter:") => {
        let gutter = gutter_index(key)
        return if gutter + 1 < len(starts) => starts[gutter + 1] - COLUMN_GAP else => ()
    }
    let panel = panel_of_key(key)
    let column = first(filter(0..len(plan), (index) => any(plan[index].panels, (placed) => placed.panel == panel)))
    if column == () => () else => starts[column]
}

fn gutter_index(key: Any) -> Int = if typeof(key) == "String" => unwrap_or(str.parse_int(str.replace(key, "gutter:", "")), 0) else => 0

/// The columns put back as the layout has them.
share fn reset_split(boot: Boot, model: Model) -> (Model, [Map]) = {
    let key = split_key(model.layout, len(plan_columns(model)))
    if (model.splits ?? #{})[key] == () => return (model, [])
    let splits = map_remove(model.splits ?? #{}, key)
    ({ ...model, splits: splits }, store_effect(boot, (store) => save_meta(store, "splits", splits)))
}

// ── the actions menu ────────────────────────────────────────────────

// The keys the menu offers, by where the focus is, in this order.
let MENU_CHORDS = #{
    "hn": ["enter", "o", "s", "t", "y", "m", "W", "x"],
    "headlines": ["enter", "o", "s", "t", "y", "m", "W", "x"],
    "feeds": ["enter", "o", "s", "t", "y", "m", "W", "x"],
    "markets": ["enter", "W", "f", "p", "d"],
    "todos": ["space", "F", "e", "x"],
    "notebook": ["enter", "e", "p", "o", "y", "x"],
    "system": ["enter"],
    "topics": ["enter", "m", "o", "s", "t", "y", "e", "n", "d"],
    "today": ["enter", "space", "F", "o", "s", "t", "y", "m", "W"],
    "system:page": ["enter", "x"],
}

/// A menu entry: what it says, its key, and the message the key sends.
share type MenuEntry = { label: String, chord: String, msg: Any }

/// The actions menu for the selected row: what each key there would do.
share fn open_menu(model: Model) -> (Model, [Map]) = {
    let place = if model.mode == "system" => "system:page" else => model.focus
    let entries = flatten(map(MENU_CHORDS[place] ?? [], (chord) => {
        let binding = binding_fired(model, chord)
        if binding == () || binding.builtin == true || chord == "W" && topic_of_this(model) == () => [] else => [{ label: binding.desc, chord: chord, msg: binding.msg }]
    }))
    if len(entries) == 0 => return (model, [])
    ({ ...model, menu: { title: menu_title(model), entries: entries } }, [focus("menu:entry:0")])
}

// What the menu is for: the story, the symbol or the to-do.
fn menu_title(model: Model) -> String = {
    if model.mode == "system" => return "Actions"
    let row = selected_row(model, model.focus)
    let item = selected_item(model, model.focus)
    if item != () => item.title
    else if row == () => "Actions"
    else if row.kind == "todo" => (first(filter(model.todos, (todo) => todo.id == row.id)) ?? { title: "Actions" }).title
    else if row.text != () && row.text != "" => row.text
    else if typeof(row.id) == "String" && row.id != "" => row.id
    else => "Actions"
}

/// The menu closed, the focus back where it was.
share fn close_menu(model: Model) -> (Model, [Map]) =
    ({ ...model, menu: () }, [focus(home_key(model))])

/// The entry at `index`, or `()`.
share fn menu_entry(model: Model, index: Any) -> MenuEntry | () = {
    let entries = if model.menu == () => [] else => model.menu.entries
    if typeof(index) != "Int" || index < 0 || index >= len(entries) => () else => entries[index]
}
