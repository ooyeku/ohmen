//! setup_page: the setup as drawn: a dialog of one size for its five
//! steps, the steps' names along the top, what the step asks, the step
//! itself and the buttons. The keys are on the line at the bottom.

use heddle { dialog, column, box, rich, text, input, button, pad_right }
use core.interests { INTERESTS, followed_count }
use tui.frame { Span, lines_around, spans_with_right }
use tui.gallery { theme_entries }
use tui.model { Model }
use tui.setup { Setup, SETUP_STEPS, CITY_STEP, INTERESTS_STEP, STOCKS_STEP, VIEWS_STEP, LOOK_STEP, typed_in, box_context, theme_place }
use tui.view_editor { draw_view_lines }

let DIALOG_WIDTH = 72
let LEAST_HEIGHT = 12
let MOST_HEIGHT = 22
// The rows around a step's own: the frame, the steps, the question, the
// line of what went wrong, the buttons and the blanks between.
let ROWS_AROUND = 10
// A window shorter than this goes without the blanks.
let BLANKS_FROM = 20
let STEP_GAP = 3
let STEPS_WIDTH = 40
let MARKER_STYLE = { fg: "focus", bold: true }
let SELECTED_STYLE = { fg: "heading", bold: true }

let QUESTIONS = [
    "Where are you? This sets the weather and the first clock.",
    "What do you follow? Each brings its feeds and a topic.",
    "Which stocks? Type a name or a ticker.",
    "Which views show, and in what order? The first is 0.",
    "How does ohmen open, and how does it look?",
]

/// The setup over the dashboard, or nothing while it is closed.
share fn draw_setup(model: Model, width: Int, height: Int) -> [Map] = {
    let setup = model.setup
    if setup == () => return []
    let dialog_width = min(DIALOG_WIDTH, width - 4)
    let line_width = dialog_width - 4
    let dialog_height = clamp(height - 4, LEAST_HEIGHT, MOST_HEIGHT)
    let body = if setup.asking != "" => draw_question(setup) else => {
        let blanks = if height < BLANKS_FROM => [] else => [text("setup:gap:1", "")]
        let room = dialog_height - ROWS_AROUND + 2 - 2 * len(blanks)
        box({ key: "setup:body", context: "setup", dir: "column", width: line_width }, [draw_steps(setup.step, line_width)] + blanks + [text("setup:question", QUESTIONS[setup.step], { truncate: "end" })] + (if len(blanks) == 0 => [] else => [text("setup:gap:2", "")]) + [
            box({ key: "setup:step", dir: "column", height: room, width: line_width }, draw_step(model, line_width, room)),
            if setup.step == INTERESTS_STEP => text("setup:how", "space ticks, Enter continues", { style: "muted" }) else => text("setup:problem", setup.problem, { style: "warn", truncate: "end" }),
            draw_buttons(setup),
        ])
    }
    [dialog("Set up ohmen", body, [], { key: "setup", width: dialog_width, height: dialog_height, modal: true })]
}

// The steps' names, the one open lit; a click opens one.
fn draw_steps(step: Int, width: Int) -> Map = box({ key: "setup:steps", dir: "row", gap: if width < STEPS_WIDTH => 1 else => STEP_GAP, height: 1 }, map(enumerate(SETUP_STEPS), ((index, name)) =>
    rich([(name, if index == step => { fg: "focus", bold: true, underline: true } else => "muted")], { key: "setup:step:" + to_string(index), width: str.length(name), on_click: "setup.step:" + to_string(index) })))

fn draw_buttons(setup: Setup) -> Map = {
    let is_last = setup.step == len(SETUP_STEPS) - 1
    let back = if setup.step == 0 => [] else => [button("setup:back", "Back", "setup.back")]
    box({ key: "setup:buttons", dir: "row", gap: 2, justify: "end", height: 1 }, back + [button("setup:next", if is_last => "Finish" else => "Next", "setup.next")])
}

fn draw_step(model: Model, width: Int, room: Int) -> [Map] = match model.setup.step {
    0 => draw_search(model, "City ", city_lines(model.setup), "No city yet: no weather, and the clock is this machine's.", width, room),
    1 => [draw_interests(model, width, room)],
    2 => draw_search(model, "Stock ", stock_lines(model), "No stocks yet.", width, room),
    3 => [draw_view_lines(model.view_choices, width, room)],
    _ => [draw_look(model, width, room)],
}

// ── a box that searches, over what is picked ────────────────────────

type PlainLine = { left: String, right: String }

fn draw_search(model: Model, prompt: String, picked: [PlainLine], nothing: String, width: Int, room: Int) -> [Map] = {
    let setup = model.setup
    let field = box({ key: "setup:field", dir: "row", height: 1 }, [
        text("setup:prompt", prompt, { style: "accent", width: str.length(prompt) }),
        input("setup:box", setup.box, { on_edit: "setup.edit", label: str.trim(prompt), context: box_context(setup) }),
    ])
    let lines = if typed_in(setup) != "" => {
            if len(setup.choices) > 0 => draw_lines("setup:choice", "setup.pick", found_lines(setup), setup.choice_at, width, room - 2)
            else => [text("setup:looking", if setup.is_looking => "Searching…" else => "", { style: "muted" })]
        } else if len(picked) == 0 => [text("setup:nothing", nothing, { style: "muted", truncate: "end" })]
        else => draw_lines("setup:picked", "setup.drop_picked", picked, setup.picked_at, width, room - 2)
    [field, text("setup:gap:3", "")] + lines
}

// Lines around the one selected, as many as there is room for.
fn draw_lines(key: String, tag: String, lines: [PlainLine], at: Int, width: Int, room: Int) -> [Map] = {
    map(lines_around(enumerate(lines), at, room), ((index, line)) => {
        let is_selected = index == at
        let left = [(if is_selected => "› " else => "  ", MARKER_STYLE), (line.left, if is_selected => SELECTED_STYLE else => "fg")]
        rich(spans_with_right(left, [(line.right, "muted")], width), { key: key + ":" + to_string(index), width: width, on_click: tag + ":" + to_string(index) })
    })
}

fn found_lines(setup: Setup) -> [PlainLine] =
    if setup.step == CITY_STEP => map(setup.choices, (place) => { left: place.name, right: str.join(col.unique(filter([place.region, place.country], (part) => part != "")), ", ") })
    else => map(setup.choices, (found) => { left: pad_right(found.symbol, 10) + found.name, right: found.exchange })

fn city_lines(setup: Setup) -> [PlainLine] =
    (if setup.home == () => [] else => [{ left: setup.home.name, right: "weather and first clock" }]) + map(setup.clocks, (clock) => { left: clock.label, right: "clock" })

fn stock_lines(model: Model) -> [PlainLine] = map(model.setup.stocks, (stock) => {
    let name = if stock.name != "" => stock.name else => (model.quotes[stock.symbol] ?? { name: "" }).name ?? ""
    { left: pad_right(stock.symbol, 10) + name, right: "" }
})

// ── interests and look ──────────────────────────────────────────────

fn draw_interests(model: Model, width: Int, room: Int) -> Map = {
    let setup = model.setup
    let followed = map(model.feeds, (feed) => feed.url)
    box({ key: "setup:interests", focusable: true, context: "setup:interests", label: "Interests", dir: "column", width: width }, map(lines_around(enumerate(INTERESTS), setup.interest_at, room), ((index, interest)) => {
        let is_selected = index == setup.interest_at
        let is_on = setup.interests[index].is_on
        let count = followed_count(interest, followed)
        let total = len(interest.feeds)
        let left = [(if is_selected => "› " else => "  ", MARKER_STYLE), (if is_on => "[x] " else => "[ ] ", if is_on => "accent" else => "muted"),
            (pad_right(interest.name, 13), if is_selected => SELECTED_STYLE else => "fg"), (interest.words, "muted")]
        let right = if count == 0 || count == total => `${total} feeds` else => `${count} of ${total} feeds`
        rich(spans_with_right(left, [(right, "muted")], width), { key: "setup:interest:" + to_string(index), width: width, on_click: "setup.toggle:" + to_string(index) })
    }))
}

fn draw_look(model: Model, width: Int, room: Int) -> Map = {
    let setup = model.setup
    let opening = (words, opens_today) => {
        let is_chosen = setup.opens_today == opens_today
        rich([(if is_chosen => "(•) " else => "( ) ", if is_chosen => "accent" else => "muted"), (words, if is_chosen => SELECTED_STYLE else => "fg")], { key: "setup:opens:" + words, width: str.length(words) + 4, on_click: { tag: "setup.opening", arg: opens_today } })
    }
    let themes = map(theme_entries(model.custom_themes), (entry) => { left: pad_right(entry.title, 12) + entry.words, right: "" })
    box({ key: "setup:look", focusable: true, context: "setup:look", label: "Look", dir: "column", width: width }, [
        box({ key: "setup:opens", dir: "row", gap: if width < STEPS_WIDTH => 1 else => STEP_GAP, height: 1 }, [text("setup:opens:label", "Open on", { style: "muted", width: 7 }), opening("dashboard", false), opening("Today", true)]),
        text("setup:gap:4", ""),
    ] + draw_lines("setup:theme", "setup.theme", themes, theme_place(model), width, room - 2))
}

// ── the question before leaving or writing ──────────────────────────

fn draw_question(setup: Setup) -> Map = {
    let (asked, drop_words) = if setup.asking == "write" => ("Write what you chose into config.toml? The rest of the file stays as it is.", "Leave it as it was")
        else if setup.is_first => ("Keep what you chose so far? The rest starts with its defaults.", "Use the defaults")
        else => ("Keep what you chose so far? It is written into config.toml, and the rest of the file stays as it is.", "Leave it as it was")
    box({ key: "setup:ask", focusable: true, context: "setup:ask", label: asked, dir: "column", gap: 1 }, [
        text("setup:asked", asked, { wrap: true }),
        box({ key: "setup:answers", dir: "row", gap: 2, height: 1 }, [button("setup:keep", "Keep it", "setup.keep"), button("setup:drop", drop_words, "setup.drop"), button("setup:resume", "Go on", "setup.resume")]),
    ])
}
