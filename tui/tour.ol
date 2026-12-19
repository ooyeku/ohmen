//! tour: seven cards the first time ohmen opens, over the dashboard: the
//! panels, the notebook, going in and back, a symbol's page, and the keys line. → or
//! Enter on Next moves on, ← goes back a card, Esc closes it; once
//! closed it is not shown again. g t (or :tour) shows it again.

use tui.view_names { view_named, digit_of_view }
use heddle { dialog, text, column, box, button, focus }
use core.store { save_meta }
use tui.model { Boot, Model, panel_key }
use tui.common { store_effect }

/// A card: its title and its lines.
share type TourCard = { title: String, lines: [String] }

/// The cards, in order, with the keys `views` gives.
share fn tour_cards(views: [String]) -> [TourCard] = [
    { title: "The panels", lines: [
        "The line under the clock has every view and its key.", `0 is ${view_named(views[0]).title}.`,
        "Tab walks the panels; a click on a name works too.",
        "z zooms a panel, L changes the layout, g v picks your views.",
    ] },
    { title: "The notebook", lines: [
        "ctrl+n writes a quick note over any view. Esc keeps it and puts you back.",
        "N opens the Notebook, every note with its search; D opens the day's note.",
        "What you type is saved as you go, each note a Markdown file of its own.",
    ] },
    { title: "In and back", lines: [
        "Enter opens what is selected: a story, an article, a symbol.",
        "Esc, h or the mouse's back button go back; l goes forward.",
        "Esc never quits. g r lists the places you have been.",
    ] },
    { title: "Today and Topics", lines: [
        key_to(views, "today", "g d") + " is Today: the brief, the agenda and the weather.",
        key_to(views, "topics", "g w") + " is Topics: the words and industries you follow, and what you saved.",
        "[ and ] go through their tabs. W on a story or symbol opens its topic.",
    ] },
    { title: "A symbol's page", lines: [
        "Enter on a symbol in Markets opens its page.",
        "← and → change the range, or click a tab.",
        "↑ and ↓ step to the next symbol; , and . move a cursor on the chart.",
    ] },
    { title: "System", lines: [
        key_to(views, "system", "g s") + " is the machine: CPU, memory, network, disk, battery.",
        "Enter, z or g s open the System view: graphs, then the processes.",
        "Enter shows one's command, folder and ports; x asks it to stop.",
    ] },
    { title: "The keys line", lines: [
        "The bottom line shows the keys that work where you are.",
        "? shows the keys of the view you are in.", "ctrl+p finds any command by its name.",
        "g t shows this tour again.",
    ] },
]

let TOUR_WIDTH = 64
let NEXT_ACTION_KEY = "tour:next"

// The digit of a view, or the other way to it when it is hidden.
fn key_to(views: [String], name: String, other_way: String) -> String = {
    let digit = digit_of_view(views, name)
    if digit == "" => other_way else => digit
}

/// The tour's card over the screen, or nothing when it is closed.
share fn draw_tour(model: Model) -> [Map] = {
    if model.tour == () => return []
    let cards = tour_cards(model.config.views)
    let at = clamp(model.tour, 0, len(cards) - 1)
    let card = cards[at]
    let is_last = at == len(cards) - 1
    let lines = map(enumerate(card.lines), ((index, line)) => text("tour:line:" + to_string(index), line, { wrap: true }))
    let counter = text("tour:counter", `${at + 1} of ${len(cards)}   ← → move   esc closes`, { style: "muted" })
    // The buttons sit in the tour's own key context, so its keys work
    // while either has the focus.
    let buttons = if is_last => [button(NEXT_ACTION_KEY, "Done", "tour.close")] else => [button(NEXT_ACTION_KEY, "Next", "tour.next"), button("tour:skip", "Skip", "tour.close")]
    let actions = box({ key: "tour:actions", context: "tour", dir: "row", gap: 2, justify: "end" }, buttons)
    [dialog(card.title, column(lines + [text("tour:gap", ""), counter, text("tour:gap:2", ""), actions]), [], { key: "tour", width: TOUR_WIDTH, modal: true })]
}

/// The tour from its first card.
share fn open_tour(model: Model) -> (Model, [Map]) = ({ ...model, tour: 0 }, [focus(NEXT_ACTION_KEY)])

/// The next card, or the end of the tour after the last.
share fn next_card(boot: Boot, model: Model) -> (Model, [Map]) =
    if (model.tour ?? 0) + 1 >= len(tour_cards(model.config.views)) => close_tour(boot, model)
    else => ({ ...model, tour: model.tour + 1 }, [focus(NEXT_ACTION_KEY)])

/// The card before.
share fn previous_card(model: Model) -> (Model, [Map]) = ({ ...model, tour: max(0, (model.tour ?? 0) - 1) }, [focus(NEXT_ACTION_KEY)])

/// The tour closed, and kept closed from now on.
share fn close_tour(boot: Boot, model: Model) -> (Model, [Map]) =
    ({ ...model, tour: () }, [focus(if model.mode == "reader" => "reader" else if model.mode == "detail" => "detail" else => panel_key(model.focus))] + store_effect(boot, (store) => save_meta(store, "tour_seen", true)))
