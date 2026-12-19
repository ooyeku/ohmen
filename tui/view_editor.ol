//! view_editor: which views show, and in what order. `g v` or `:views`
//! lists them with a box each: Space shows or hides one, J and K or a
//! drag move it. The line of views at the top follows as you go. Enter
//! keeps it, written into config.toml as `views = […]`; Esc leaves it as
//! it was. The setup's Views step is the same list.

use tui.common { with_notice }
use heddle { dialog, focus, box, rich, text, column }
use core.config { config_text_with_views }
use tui.frame { lines_around, spans_with_right }
use tui.model { Boot, Model, Message, home_key }
use tui.settings { settings_effect }
use tui.view_names { view_named, hidden_views, digit_of_view }

/// A view in the list: its name and whether it shows.
share type ViewChoice = { name: String, is_shown: Bool }

/// The list while it is open: the views, the one selected, and what went
/// wrong with the last key, if anything.
share type ViewChoices = { entries: [ViewChoice], at: Int, problem: String }

/// The view key of the list.
share let VIEW_LIST_KEY = "views:list"

// The cells before a line's name: the marker and the box, which a click
// turns over.
let BOX_CELLS = 6
let LIST_WIDTH = 44
// The dialog's frame, the note and the rows it leaves around itself.
let ROWS_AROUND_LIST = 8
let ONE_STAYS = "One view has to stay."

/// The list for `views`: those shown in their order, then the hidden.
share fn choices_for(views: [String]) -> ViewChoices =
    { entries: map(views, (name) => { name: name, is_shown: true }) + map(hidden_views(views), (name) => { name: name, is_shown: false }), at: 0, problem: "" }

/// The views the list would keep.
share fn views_chosen(choices: ViewChoices) -> [String] = map(filter(choices.entries, (entry) => entry.is_shown), (entry) => entry.name)

/// The list opened on the views there are.
share fn open_view_editor(model: Model) -> (Model, [Map]) = ({ ...model, view_choices: choices_for(model.config.views) }, [focus(VIEW_LIST_KEY)])

/// Esc: the views left as they were.
share fn close_view_editor(model: Model) -> (Model, [Map]) = {
    let closed = { ...model, view_choices: () }
    (closed, [focus(home_key(closed))])
}

/// Enter: the views kept, in the model and in config.toml.
share fn keep_views(boot: Boot, model: Model) -> (Model, [Map]) = {
    if model.view_choices == () => return (model, [])
    let views = views_chosen(model.view_choices)
    let kept = { ...model, view_choices: (), config: { ...model.config, views: views } }
    let (noticed, effects) = with_notice(kept, "Your views are kept")
    (noticed, effects + [focus(home_key(kept))] + settings_effect(boot, (text) => config_text_with_views(text, views)))
}

fn with_choices(model: Model, change: (ViewChoices) -> ViewChoices) -> Model =
    if model.view_choices == () => model else => { ...model, view_choices: change({ ...model.view_choices, problem: "" }) }

/// j and k: the selection moved.
share fn move_in_views(model: Model, step: Int) -> Model =
    with_choices(model, (choices) => { ...choices, at: clamp(choices.at + step, 0, len(choices.entries) - 1) })

/// Space: the selected view shown or hidden; the last one shown stays.
share fn toggle_view(model: Model) -> Model = with_choices(model, (choices) => {
    let entry = choices.entries[choices.at]
    if entry.is_shown && len(views_chosen(choices)) == 1 => { ...choices, problem: ONE_STAYS }
    else => { ...choices, entries: col.set(choices.entries, choices.at, { ...entry, is_shown: !entry.is_shown }) }
})

/// J and K: the selected view moved `step` places.
share fn shift_view(model: Model, step: Int) -> Model = with_choices(model, (choices) => moved_to(choices, choices.at + step))

/// A drag over line `index`: the view held goes there.
share fn drag_view(model: Model, index: Int) -> Model = with_choices(model, (choices) => moved_to(choices, index))

fn moved_to(choices: ViewChoices, wanted: Int) -> ViewChoices = {
    let place = clamp(wanted, 0, len(choices.entries) - 1)
    let others = take(choices.entries, choices.at) + skip(choices.entries, choices.at + 1)
    { ...choices, at: place, entries: take(others, place) + [choices.entries[choices.at]] + skip(others, place) }
}

/// A click on a line selects it; on its box, shows or hides it too.
share fn click_view(model: Model, message: Message) -> Model = {
    let selected = with_choices(model, (choices) => { ...choices, at: clamp(message.arg, 0, len(choices.entries) - 1) })
    if message.at != () && message.at[0] < BOX_CELLS => toggle_view(selected) else => selected
}

/// The views as lines, as many as `room` holds, each with its box and the digit it would have.
share fn draw_view_lines(choices: ViewChoices, width: Int, room: Int) -> Map = {
    let views = views_chosen(choices)
    box({ key: VIEW_LIST_KEY, focusable: true, context: "views", label: "Views", dir: "column", width: width }, map(lines_around(enumerate(choices.entries), choices.at, room), ((index, entry)) => {
        let is_selected = index == choices.at
        let digit = digit_of_view(views, entry.name)
        let name_style = if is_selected => { fg: "heading", bold: true } else if entry.is_shown => "fg" else => "muted"
        let left = [(if is_selected => "› " else => "  ", { fg: "focus", bold: true }), (if entry.is_shown => "[x] " else => "[ ] ", if entry.is_shown => "accent" else => "muted"),
            (if digit == "" => "   " else => digit + "  ", "muted"), (view_named(entry.name).title, name_style)]
        rich(spans_with_right(left, if entry.is_shown => [] else => [("hidden", "muted")], width), { key: "views:line:" + to_string(index), width: width, on_click: "views.pick:" + to_string(index), on_drag: "views.drag:" + to_string(index) })
    }))
}

/// What the list says under itself.
share fn view_list_note(choices: ViewChoices) -> Map =
    if choices.problem != "" => text("views:note", choices.problem, { style: "warn", wrap: true }) else => text("views:note", "The line at the top shows it.", { style: "muted" })

/// The list as a dialog, or nothing while it is closed or the setup has it.
share fn draw_view_editor(model: Model, width: Int, height: Int) -> [Map] = {
    if model.view_choices == () || model.setup != () => return []
    let list_width = min(LIST_WIDTH, width - 8)
    let body = box({ key: "views:body", context: "views:dialog", dir: "column", gap: 1 }, [draw_view_lines(model.view_choices, list_width, height - ROWS_AROUND_LIST), view_list_note(model.view_choices)])
    [dialog("Choose your views", body, [], { key: "views:editor", width: list_width + 4, modal: true })]
}
