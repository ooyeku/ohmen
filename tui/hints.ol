//! hints: the keys the bottom line offers for what is on screen. They
//! come from the key table: every binding with a `hint` (tui/keys.ol)
//! whose chord Heddle would dispatch to that very binding here, in the
//! contexts it tries for the focused node. So a hint never names a key
//! that does something else, or nothing, where you are. The most useful
//! are kept, in one order everywhere: move, Enter, the place's own keys,
//! the way out; as the line narrows the least useful go, and "? keys"
//! stays at the end while ? opens the help. Pure.
//!
//! Heddle keeps how it picks a binding for a chord to itself, so the
//! rule is followed here: the focused node's contexts innermost first,
//! then each predicate that holds, in the table's order, then `global`;
//! in a context the first binding of the chord wins; a built-in key is
//! left out where the program binds its chord in the same context.
//! tests/tui_test.ol presses every hint in Heddle's own driver.

use tui.setup { setup_contexts }
use heddle { text_width, parse_chord, BUILTIN_KEYS }
use tui.keys { OHMEN_KEYS, BUILT_IN_HINTS }
use tui.model { Model }
use tui.frame { Span }

/// A hint on the line: the keys shown together, the word for what they
/// do, and its rank (1 is kept longest).
/// `msg` is what the key sends, so a click on the hint does the same;
/// `()` for Heddle's own keys, which a program can't send.
share type Hint = { chords: [String], verb: String, rank: Int, msg: Any }

/// The most hints the line offers before "? keys".
share let MOST_HINTS = 5

// A binding as the hints read it: its place in the table, its context,
// its chords in their one spelling, and whether it is Heddle's own.
type Binding = { index: Int, binding: Map, context: String, chords: [String], builtin: Bool }

let GLOBAL_CONTEXT = "global"
let PREDICATE_PREFIX = "when#"
let HELP_VERB = "keys"
// Said on every line but a dialog's, before "? keys".
let NOTE_VERB = "new note"
let HINT_GAP = "   "
let KEY_STYLE = { fg: "accent", bold: true }
let VERB_STYLE = "muted"

// How a chord is drawn on the line: arrows and Enter as their signs.
let CHORD_SIGNS = #{
    "enter": "↵", "left": "←", "right": "→", "up": "↑", "down": "↓",
    "shift+left": "⇧←", "shift+right": "⇧→", "shift+up": "⇧↑", "shift+down": "⇧↓", "pagedown": "pgdn", "pageup": "pgup",
}

/// How a chord is written on the screen.
share fn chord_sign(chord: String) -> String = CHORD_SIGNS[chord] ?? chord

fn binding_entry(index: Int, binding: Map, builtin: Bool) -> Binding = {
    let context = if binding.when == () => GLOBAL_CONTEXT else if typeof(binding.when) == "String" => binding.when else => PREDICATE_PREFIX + to_string(index)
    { index: index, binding: binding, context: context, chords: map(binding.keys, canonical_chord), builtin: builtin }
}

fn canonical_chord(written: String) -> Any = unwrap_or(parse_chord(written), written)

// A chord as a map key: a sequence ("g t") is a list of chords.
fn chord_name(chord: Any) -> String = if typeof(chord) == "String" => chord else => show(chord)

// The program's bindings and Heddle's, as Heddle compiles them.
let PROGRAM_BINDINGS = map(enumerate(OHMEN_KEYS), ((index, binding)) => binding_entry(index, binding, false))
let ALL_BINDINGS = PROGRAM_BINDINGS + filter(map(enumerate(BUILTIN_KEYS), ((index, binding)) => {
    let entry = binding_entry(len(OHMEN_KEYS) + index, binding, true)
    { ...entry, chords: filter(entry.chords, (chord) => !any(PROGRAM_BINDINGS, (program_entry) => program_entry.context == entry.context && contains(program_entry.chords, chord))) }
}), (entry) => len(entry.chords) > 0)

// Each context's chords and the first binding of each there, built once:
// the line is drawn every frame.
let FIRST_BINDINGS = fold(ALL_BINDINGS, #{}, (by_context, entry) => {
    let chords = by_context[entry.context] ?? #{}
    let added = fold(entry.chords, chords, (kept, chord) => if kept[chord_name(chord)] != () => kept else => map_set(kept, chord_name(chord), entry))
    map_set(by_context, entry.context, added)
})
let PREDICATE_BINDINGS = filter(ALL_BINDINGS, (entry) => str.starts_with(entry.context, PREDICATE_PREFIX))

/// The key contexts of the node that has the focus while `model` is on
/// screen, outermost first, as the view names them: the tour's card, an
/// input on the bottom line, the reader, a symbol's page, the recent
/// places, or the focused panel; then Heddle's overlay.
share fn focus_contexts(model: Model) -> [String] = {
    let focused = if is_prefix_shown(model) => ["prefix"]
        else if model.notebook.quick != () => ["dialog", "note", "note:" + model.notebook.quick.part]
        else if model.help != () => ["dialog", "help"] + (if model.help_pages > 1 => ["help:pages"] else => [])
        else if model.setup != () => setup_contexts(model)
        else if model.tour != () => ["dialog", "tour", "button"]
        else if model.view_choices != () => ["dialog", "views:dialog", "views"]
        else if model.find_box != () => ["dialog", "find"]
        else if model.command_box != () => ["dialog", "commands"]
        else if model.gallery != () => ["dialog", "themes"]
        else if model.market.picker != () => ["dialog", "picker"]
        else if model.market.is_explaining => ["dialog", "button"]
        else if model.command != () || model.filter != () => ["input"]
        else => match model.mode {
            "reader" => [if model.marking == () => "reader" else => "reader:mark"],
            "detail" => ["detail", "detail:" + model.market.view.tab],
            "system" => if model.system.stopping != () || model.system.detail_pid != () || model.menu != () => ["dialog", "button"] else => ["system:page"],
            "recent" => ["recent"],
            "work" => ["work"],
            "notebook" => if model.menu != () => ["dialog", "button"] else if model.notebook.editor == () => ["notebook"] else => ["note", "note:" + model.notebook.editor.part],
            _ => if model.menu != () => ["dialog", "button"] else => [model.focus],
        }
    if model.overlay == () => focused else => focused + ["overlay", model.overlay]
}

fn is_prefix_shown(model: Model) -> Bool = model.prefix != () && model.prefix.is_shown

// One of ohmen's dialogs is open; each is modal.
fn has_modal_dialog(model: Model) -> Bool =
    model.notebook.quick != () || model.help != () || model.setup != () || model.tour != () || model.view_choices != () || model.gallery != () || model.find_box != () || model.command_box != () || model.menu != () || model.market.picker != () || model.market.is_explaining || model.system.detail_pid != () || model.system.stopping != ()

/// The contexts Heddle tries a key in while `model` is on screen,
/// innermost first, ending with each predicate that holds and `global`.
share fn hint_contexts(model: Model) -> [String] = {
    // a modal dialog holds the keys: the predicates wait until it closes
    let holding = if has_modal_dialog(model) || is_prefix_shown(model) => [] else => filter(PREDICATE_BINDINGS, (entry) => predicate_holds(entry.binding.when, model))
    reverse(focus_contexts(model)) + map(holding, (entry) => entry.context) + [GLOBAL_CONTEXT]
}

/// A key that may follow the one waiting: what it does, in a few words,
/// and the message it sends.
share type Follower = { chord: String, words: String, msg: Any }

/// Every key that does something after `prefix` where `model` is, in the
/// key table's order.
share fn followers_of(model: Model, prefix: String) -> [Follower] = {
    let contexts = hint_contexts({ ...model, prefix: () })
    let start = prefix + " "
    flatten(map(PROGRAM_BINDINGS, (entry) => {
        let chords = filter(entry.binding.keys, (chord) => str.starts_with(chord, start) && fires_here(entry, canonical_chord(chord), contexts, false))
        map(chords, (chord) => { chord: str.replace(chord, start, ""), words: first(str.split(entry.binding.desc, ":")) ?? "", msg: entry.binding.msg })
    }))
}

/// The binding `chord` fires while `model` is on screen, or `()`.
share fn binding_fired(model: Model, chord: String) -> Map | () = {
    let entry = entry_fired(hint_contexts(model), canonical_chord(chord), model.overlay != ())
    if entry == () => () else => entry.binding
}

/// What the hints depend on: the contexts a key is tried in, whether a
/// dialog or overlay holds the keys, the dashboard, typing, the overlay.
/// Equal keys, equal hints.
share fn hints_key(model: Model) -> [Any] =
    [hint_contexts(model), model.overlay != () || has_modal_dialog(model) || is_prefix_shown(model), model.mode == "dashboard", is_typing(model), model.overlay]

/// The hints for what is on screen, most useful first, "? keys" last.
share fn hints_for(model: Model) -> [Hint] = {
    let contexts = hint_contexts(model)
    let modal = model.overlay != () || has_modal_dialog(model) || is_prefix_shown(model)
    // Tab walks the panels on the dashboard and the buttons of a menu. The
    // tour's card has keys of its own for its buttons. In an input a key that
    // types a letter types it: only the program's own input keys and
    // named keys show.
    let offered = if !modal && model.mode == "dashboard" => ALL_BINDINGS
        else if has_buttons(model) => map(ALL_BINDINGS, (entry) => if entry.binding.id == "heddle.focus:1" => { ...entry, binding: { ...entry.binding, hint: { verb: "move", rank: 2 } } } else => entry)
        else => filter(ALL_BINDINGS, (entry) => !entry.builtin || !contains(["heddle.focus:1", "heddle.activate"], entry.binding.id))
    let typing = is_typing(model)
    let usable = if !typing => offered else => map(filter(offered, (entry) => !entry.builtin), (entry) => if entry.context == "input" && !is_in_a_box(model) => entry else => { ...entry, chords: filter(entry.chords, (chord) => text_width(chord) > 1) })
    let found = fold(usable, [], (hints, entry) => {
        let hint = entry.binding.hint ?? (if entry.builtin => BUILT_IN_HINTS[entry.binding.id] else => ())
        let chord = if hint == () => () else => first(filter(entry.chords, (chord) => fires_here(entry, chord, contexts, modal)))
        if chord == () || any(hints, (each) => each.verb == hint.verb && contains(each.chords, chord)) => hints
        else => hints + [{ chords: [chord], verb: hint.verb, rank: hint.rank, msg: if entry.builtin => () else => entry.binding.msg }]
    })
    // In the help itself ? only closes it, and where you type it is a letter.
    let help = if model.help != () || model.overlay != () || model.find_box != () || model.command_box != () || model.market.picker != () || is_writing(model) => [] else => filter(found, (hint) => hint.verb == HELP_VERB)
    let note = if modal => [] else => filter(found, (hint) => hint.verb == NOTE_VERB)
    let ranked = col.sort_by(filter(found, (hint) => !contains([HELP_VERB, NOTE_VERB], hint.verb)), (hint) => hint.rank)
    col.sort_by(take(merged_by_verb(ranked), MOST_HINTS), place_of) + note + help
}

// Every line reads the same way: how to move, what Enter does, the keys
// of the place itself with the most useful first, then the way out.
fn place_of(hint: Hint) -> Int =
    if contains(["move", "symbol"], hint.verb) => 0
    else if contains(hint.chords, "enter") => 1
    else if contains(WAYS_OUT, hint.verb) && contains(hint.chords, "esc") => LAST_PLACE
    else => 1 + hint.rank

let WAYS_OUT = ["back", "close", "cancel"]
let LAST_PLACE = 100

// What is open is a row of buttons.
fn has_buttons(model: Model) -> Bool = model.help == () && last(focus_contexts(model)) == "button" && model.tour == ()

// A box with a line to type in is open.
fn is_in_a_box(model: Model) -> Bool =
    model.help == () && (model.find_box != () || model.command_box != () || model.market.picker != ())

// A note is being written.
fn is_writing(model: Model) -> Bool = model.notebook.quick != () || model.mode == "notebook" && model.notebook.editor != ()

fn is_typing(model: Model) -> Bool = model.command != () || model.filter != () || is_in_a_box(model) || is_writing(model)

/// The hints as spans in `width` cells: the highest ranks dropped until
/// they fit, "? keys" kept.
share fn hint_spans(hints: [Hint], width: Int) -> [Span] = spans_of(kept_hints(hints, width))

/// The hints that fit in `width` cells: the highest ranks dropped first,
/// the way out after them, "? keys" kept; none when even that doesn't fit.
share fn kept_hints(hints: [Hint], width: Int) -> [Hint] = {
    let mut kept = hints
    while len(kept) > 1 && spans_width_of(kept) > width {
        // the way out goes last, after the view's own keys
        let others = filter(kept, (hint) => hint.verb != HELP_VERB)
        let own = filter(others, (hint) => !contains(WAYS_OUT, hint.verb))
        let droppable = if len(own) > 0 => own else => others
        if len(droppable) == 0 => break
        let dropped = last(col.sort_by(droppable, (hint) => hint.rank))
        kept = filter(kept, (hint) => hint != dropped)
    }
    if spans_width_of(kept) > width => [] else => kept
}

/// One hint's spans: its keys, then its word.
share fn spans_of_hint(hint: Hint) -> [Span] = [(chords_words(hint.chords), KEY_STYLE), (" " + hint.verb, VERB_STYLE)]

/// The gap between two hints.
share let HINT_GAP_WORDS = HINT_GAP

fn predicate_holds(predicate: Any, model: Model) -> Bool = match attempt(() => predicate(model)) {
    Ok(answer) => answer == true,
    Err(_) => false,
}

// The binding a chord fires in `contexts`: the first context holding it,
// the first binding of it there. Under an overlay the program's global
// keys wait.
fn entry_fired(contexts: [String], chord: String, modal: Bool) -> Binding | () = {
    for context in contexts {
        let found = (FIRST_BINDINGS[context] ?? #{})[chord_name(chord)]
        if found != () => return if modal && found.context == GLOBAL_CONTEXT && !found.builtin => () else => found
    }
    ()
}

// Does `chord` reach `entry` where the focus is?
fn fires_here(entry: Binding, chord: String, contexts: [String], modal: Bool) -> Bool = {
    let fired = entry_fired(contexts, chord, modal)
    fired != () && fired.index == entry.index
}

// Neighbours with the same word are one hint: "j k move", "←→ range".
fn merged_by_verb(hints: [Hint]) -> [Hint] = fold(hints, [], (merged, hint) => {
    let same = first(filter(merged, (each) => each.verb == hint.verb))
    if same == () => merged + [hint]
    else => map(merged, (each) => if each.verb == hint.verb => { ...each, chords: each.chords + hint.chords } else => each)
})

fn spans_of(hints: [Hint]) -> [Span] = flatten(map(enumerate(hints), ((index, hint)) =>
    (if index == 0 => [] else => [(HINT_GAP, ())]) + spans_of_hint(hint)))

fn spans_width_of(hints: [Hint]) -> Int = fold(spans_of(hints), 0, (total, span) => total + text_width(span[0]))

let ARROWS = ["←", "→", "↑", "↓"]

// Two arrows read as a pair ("←→"); other chords with a space between.
fn chords_words(chords: [String]) -> String = {
    let signs = map(chords, (chord) => CHORD_SIGNS[chord] ?? chord)
    let all_arrows = all(signs, (sign) => contains(ARROWS, sign))
    str.join(if all_arrows => filter(ARROWS, (arrow) => contains(signs, arrow)) else => signs, if all_arrows => "" else => " ")
}
