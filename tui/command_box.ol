//! command_box: every command by name, from ctrl+p: what the key table
//! names, and each view. One that goes to a hidden view says so, as the
//! search does, which Heddle's own palette can't: its lines are the same
//! whatever the model holds.

use heddle { focus, input_state, input_edit, input_value, fuzzy_filter, palette_entries }
use core.config { DEFAULT_VIEWS }
use tui.keys { OHMEN_KEYS }
use tui.model { Model, Message, home_key }
use tui.view_names { view_named, digit_of_view }

/// The box: what is typed and the line selected.
share type CommandBox = { input: Map, at: Int }

/// A command: what it does, its keys (`""` for a view, whose digit the
/// settings give), what it sends, and the view it goes to, or `""`.
share type Command = { label: String, keys: String, msg: Any, view: String }

// The keys of what opens over the screen do nothing from here.
let LEFT_OUT = ["dialog", "help", "input", "picker", "find", "themes", "tour", "views", "views:dialog", "prefix", "commands", "reader:mark", "note", "note:title", "note:body"]

let VIEW_COMMANDS: [Command] = map(DEFAULT_VIEWS, (name) => { label: "Go to " + view_named(name).title, keys: "", msg: { tag: "go", arg: name }, view: name })

// The view a key's message opens, or `""`.
fn view_opened(msg: Any) -> String = match msg.tag {
    "system.open" => "system",
    "topics.open" => "topics",
    "notebook.open" => "notebook",
    _ => "",
}

let COMMANDS = {
    let named = filter(palette_entries(OHMEN_KEYS, false), (entry) => !contains(LEFT_OUT, entry.ctx) && !str.starts_with(show(entry.ctx), "setup") && !contains(["go", "view.at", "prefix.start", "commands.open"], entry.msg.tag))
    VIEW_COMMANDS + map(named, (entry) => { label: entry.label, keys: entry.keys, msg: entry.msg, view: view_opened(entry.msg) })
}

/// The commands the words typed find, the closest first.
share fn commands_found(box: CommandBox) -> [Command] = fuzzy_filter(COMMANDS, str.trim(input_value(box.input)), (command) => command.label + " " + command.keys)

/// What stands at the end of a command's line: its keys, or "hidden" for
/// a view that is left out, with the digit of one that isn't.
share fn command_facts(model: Model, command: Command) -> String = {
    let views = model.config.views
    let is_hidden = command.view != "" && !contains(views, command.view)
    let keys = if command.keys == "" => digit_of_view(views, command.view) else => command.keys
    if !is_hidden => keys else if keys == "" => "hidden" else => "hidden  " + keys
}

/// ctrl+p: the box, empty.
share fn open_commands(model: Model) -> (Model, [Map]) = ({ ...model, command_box: { input: input_state(""), at: 0 } }, [focus("commands")])

/// Esc: the box closed, the focus back where it was.
share fn close_commands(model: Model) -> (Model, [Map]) = ({ ...model, command_box: () }, [focus(home_key(model))])

/// A keystroke in the box.
share fn edit_commands(model: Model, edit: Any) -> (Model, [Map]) = {
    let box = model.command_box
    if box == () => (model, []) else => ({ ...model, command_box: { input: input_edit(box.input, edit), at: 0 } }, [])
}

/// The selection moved.
share fn move_in_commands(model: Model, step: Int) -> (Model, [Map]) = {
    let box = model.command_box
    if box == () => return (model, [])
    ({ ...model, command_box: { ...box, at: clamp(box.at + step, 0, max(0, len(commands_found(box)) - 1)) } }, [])
}

/// The message of line `index`, or of the selected one for `()`; `()`
/// when no command is there.
share fn message_chosen(box: CommandBox | (), index: Any) -> Message | () = {
    if box == () => return ()
    let found = first(skip(commands_found(box), if typeof(index) == "Int" => index else => box.at))
    if found == () => () else => { ...found.msg, source: "palette" }
}
