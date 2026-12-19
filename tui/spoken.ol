//! spoken: what a screen reader hears in Heddle's accessible mode
//! (HEDDLE_A11Y=1, or --heddle-a11y). Heddle says which panel has the
//! focus, each dialog as it opens and what is typed; ohmen draws its own
//! lists and pages, so it says the line selected, the lines that are new
//! on a page, and each notice. Read from the view as it is drawn, so it
//! says what is on the screen.

use heddle { announce, role_of, key_of, prop, prop_or }
use tui.model { Model, home_key }

/// What was last said: where, and every line that was there.
share type Spoken = { place: String, lines: [String], notice: String }

// How a selected line begins.
let MARKER = "›"
// Frames, charts, bars and what else is drawn with characters.
let DRAWN = "[\u{2500}-\u{25ff}\u{2800}-\u{28ff}]+"

/// `model` drawn as `tree`: what to say, after what was said before.
share fn with_spoken(model: Model, tree: Map) -> (Model, [Map]) = {
    let nodes = nodes_of(tree)
    let dialog = last(filter(nodes, (node) => role_of(node) == "dialog"))
    let scope = dialog ?? first(filter(nodes, (node) => key_of(node) == home_key(model)))
    let place = if scope == () => "" else => show(key_of(scope))
    let lines = if scope == () => [] else => filter(map(flatten(map(nodes_of(scope), lines_of)), said), (line) => line != "")
    let selected = first(filter(lines, (line) => str.starts_with(line, MARKER)))
    let before = model.spoken
    let is_new_place = place != before.place
    // Heddle reads a dialog out as it opens
    let fresh = if selected != () => (if !is_new_place && contains(before.lines, selected) => [] else => [selected])
        else if is_new_place && dialog != () => []
        else => filter(lines, (line) => is_new_place || !contains(before.lines, line))
    let notice = if model.notice != "" && model.notice != before.notice => [model.notice] else => []
    let words = map(notice + fresh, (line) => str.trim(str.replace(line, MARKER, "")))
    ({ ...model, spoken: { place: place, lines: lines, notice: model.notice } }, map(words, announce))
}

// Every node, the remembered parts built.
fn nodes_of(node: Any) -> [Map] = {
    if node == () => return []
    let inside = if role_of(node) == "memo" => [(prop(node, "build"))()] else => node.children ?? []
    [node] + flatten(map(inside, nodes_of))
}

// A node's own words: a text's, or the selected row of a list.
fn lines_of(node: Map) -> [String] = match role_of(node) {
    "text" => [words_of(prop(node, "content"))],
    "list" => {
        let at = prop_or(node, "at", 0)
        if prop(node, "row") == () || at < 0 || at >= prop_or(node, "count", 0) => [] else => [MARKER + " " + words_of((prop(node, "row"))(at))]
    },
    _ => [],
}

fn words_of(content: Any) -> String =
    if typeof(content) == "List" => str.join(map(content, (span) => if typeof(span) == "String" => span else => show(span[0])), "") else => show(content ?? "")

// A line as it is said: without what is drawn, its columns apart by a
// comma.
fn said(line: String) -> String = {
    let bare = unwrap_or(re.replace(DRAWN, line, " "), line)
    let marked = if str.starts_with(str.trim(bare), MARKER) => (MARKER + " ", str.replace(bare, MARKER, " ")) else => ("", bare)
    let words = filter(map(str.split(unwrap_or(re.replace(" {2,}", str.trim(marked[1]), "\n"), marked[1]), "\n"), str.trim), (part) => part != "")
    if len(words) == 0 => "" else => marked[0] + str.join(words, ", ")
}
