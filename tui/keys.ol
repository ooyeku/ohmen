//! keys: one verb set everywhere. In any list: j/k move, Enter reads, o
//! opens in the browser, s saves, x dismisses, t makes a to-do, y copies
//! the link, m marks read or unread, a adds what the panel holds (a
//! symbol, a to-do, a feed), n writes a note about it. Everywhere: / searches everything (Tab
//! there narrows the panel instead), ctrl+f filters the panel, : runs a command,
//! r refreshes, u undoes, z zooms, L changes the layout, the digits reach
//! the views in the order of the settings, ctrl+n writes a quick note over
//! any view, N opens the Notebook and D the day's note, h or Backspace goes
//! back and l forward, g r lists
//! the recent places, ? shows the keys of the view you are in (tui/help.ol),
//! q quits. The reader has its own
//! moves (n the next thread, Enter folds one, c between the article and
//! its comments, 1–9 open a numbered link). A symbol's page has its own
//! too: ← and → the range, ↑ and ↓ the next symbol, , and . the chart's
//! cursor, and a key for each way to draw the chart.
//!
//! A binding the bottom line offers carries a `hint`: the word it shows
//! and its rank (1 first; the line drops the highest rank first as it
//! narrows). tui/hints.ol picks, for what is on screen, the hinted keys
//! that really fire there, so the line cannot name a key that does not.

use core.config { DEFAULT_VIEWS }
use heddle { key }
use tui.model { is_page }

// The list keys work in the panels ohmen draws (the dashboard, a zoomed
// panel, the recent places) while no input is open.
// The System panel is a summary, so they don't work there.
let IN_A_LIST = (model) => model.notebook.quick == () && (model.mode != "notebook" || model.notebook.editor == ()) && model.command == () && model.filter == () && model.splash == () && model.tour == () && model.find_box == () && model.command_box == () && model.menu == () && model.gallery == ()
    && (model.mode == "recent" || model.mode == "notebook" || is_page(model.mode) || ((model.mode == "dashboard" || model.mode == "zoom") && model.focus != "system"))

// Back with Esc only when there is somewhere to go back to, so Esc on
// the dashboard does nothing (and never quits).
let CAN_GO_BACK = (model) => model.mode != "dashboard" || len(model.filters[model.focus] ?? "") > 0 || len(model.history.back) > 0

/// What the bottom line says for a key: `verb` the word, `rank` its
/// place as the line narrows (1 is kept longest).
share type KeyHint = { verb: String, rank: Int }

// `binding` offered on the bottom line as `verb`, at `rank`.
fn hinted(binding: Map, verb: String, rank: Int) -> Map = { ...binding, hint: { verb: verb, rank: rank } }

/// The hints for Heddle's own keys, by the binding's id: the panels Tab
/// walks.
share let BUILT_IN_HINTS = #{
    "heddle.focus:1": { verb: "panel", rank: 4 },
    "heddle.activate": { verb: "choose", rank: 1 },
    "heddle.close": { verb: "close", rank: 1 },
}

let BOUND_KEYS = [
    hinted(key(["j", "down"], "Next", "move:1", { when: IN_A_LIST }), "move", 1),
    hinted(key(["k", "up"], "Previous", "move:-1", { when: IN_A_LIST }), "move", 1),
    key(["g g", "home"], "First", "move:top", { when: IN_A_LIST }),
    key(["G", "end"], "Last", "move:bottom", { when: IN_A_LIST }),
    key(["ctrl+d", "pagedown"], "Page down", "page:1", { when: IN_A_LIST }),
    key(["ctrl+u", "pageup"], "Page up", "page:-1", { when: IN_A_LIST }),
    hinted(key(["enter"], "Open it", "read", { when: IN_A_LIST }), "open", 2),
    hinted(key(["o"], "Open in the browser", "open", { when: IN_A_LIST }), "browser", 5),
    hinted(key(["s"], "Save, or unsave", "save", { when: IN_A_LIST }), "save", 6),
    hinted(key(["x"], "Dismiss; a to-do: done", "dismiss", { when: IN_A_LIST }), "dismiss", 7),
    key(["t"], "Make a to-do of it", "make_todo", { when: IN_A_LIST }),
    hinted(key(["n"], "Write a note about it: the story, the symbol, the topic", "note.about", { when: IN_A_LIST }), "note", 6),
    key(["y"], "Copy the link", "copy", { when: IN_A_LIST }),
    key(["m"], "Mark read or unread", "mark", { when: IN_A_LIST }),
    hinted(key(["."], "Actions for the selected row (or right-click it)", "menu.open", { when: IN_A_LIST }), "actions", 4),
    key(["space"], "Done or not (to-dos)", "toggle", { when: IN_A_LIST }),
    key(["e"], "Edit the to-do", "todo.edit", { when: IN_A_LIST }),
    key(["["], "Previous tab or folder", "tab:-1", { when: IN_A_LIST }),

    hinted(key(["j", "down"], "Next comment, or down a line", "reader.move:1", { when: "reader" }), "move", 1),
    hinted(key(["k", "up"], "Previous comment, or up a line", "reader.move:-1", { when: "reader" }), "move", 1),
    hinted(key(["space", "pagedown", "ctrl+d"], "Page down", "reader.page:1", { when: "reader" }), "page", 3),
    key(["b", "pageup", "ctrl+u"], "Page up", "reader.page:-1", { when: "reader" }),
    key(["g g", "home"], "Top", "reader.edge:top", { when: "reader" }),
    key(["G", "end"], "Bottom", "reader.edge:bottom", { when: "reader" }),
    hinted(key(["n"], "Next thread", "reader.thread:1", { when: "reader" }), "thread", 6),
    key(["p"], "Previous thread", "reader.thread:-1", { when: "reader" }),
    hinted(key(["J"], "Next new comment: one since you last read the thread", "reader.new:1", { when: "reader" }), "new", 7),
    key(["K"], "Previous new comment", "reader.new:-1", { when: "reader" }),
    key(["enter"], "Fold or unfold the comment", "reader.fold", { when: "reader" }),
    hinted(key(["c"], "Comments or the article", "reader.switch", { when: "reader" }), "comments/article", 4),
    hinted(key(["o"], "Open in the browser", "open", { when: "reader" }), "browser", 5),
    key(["y"], "Copy the link", "copy", { when: "reader" }),
    key(["s"], "Save, or unsave", "save", { when: "reader" }),
    key(["t"], "Make a to-do of it", "make_todo", { when: "reader" }),
    hinted(key(["ctrl+n"], "Write a note about this page", "note.quick", { when: "reader" }), "note", 6),
    key(["1"], "Open link 1", "reader.link:1", { when: "reader" }),
    key(["2"], "Open link 2", "reader.link:2", { when: "reader" }),
    key(["3"], "Open link 3", "reader.link:3", { when: "reader" }),
    key(["4"], "Open link 4", "reader.link:4", { when: "reader" }),
    key(["5"], "Open link 5", "reader.link:5", { when: "reader" }),
    key(["6"], "Open link 6", "reader.link:6", { when: "reader" }),
    key(["7"], "Open link 7", "reader.link:7", { when: "reader" }),
    key(["8"], "Open link 8", "reader.link:8", { when: "reader" }),
    key(["9"], "Open link 9", "reader.link:9", { when: "reader" }),
    hinted(key(["v"], "Pick a paragraph to highlight", "mark.start", { when: "reader" }), "highlight", 7),
    hinted(key(["j", "down"], "The next paragraph", "mark.move:1", { when: "reader:mark" }), "move", 1),
    hinted(key(["k", "up"], "The one before", "mark.move:-1", { when: "reader:mark" }), "move", 1),
    hinted(key(["enter"], "Highlight it and save the article, or take that back", "mark.keep", { when: "reader:mark" }), "highlight", 2),
    hinted(key(["n"], "Highlight it with a note", "mark.note", { when: "reader:mark" }), "note", 3),
    hinted(key(["esc", "v"], "Stop highlighting", "mark.stop", { when: "reader:mark" }), "cancel", 4),
    key(["["], "Back", "back", { when: "reader" }),
    key(["]"], "Forward", "forward", { when: "reader" }),

    hinted(key(["left", "h", "["], "Shorter range", "range.step:-1", { when: "detail:chart" }), "range", 1),
    hinted(key(["right", "]"], "Longer range", "range.step:1", { when: "detail:chart" }), "range", 1),
    hinted(key(["up"], "Previous symbol", "symbol.step:-1", { when: "detail" }), "symbol", 2),
    hinted(key(["down", "j"], "Next symbol", "symbol.step:1", { when: "detail" }), "symbol", 2),
    hinted(key([",", "shift+left"], "Move the chart's cursor back", "chart.cursor:-1", { when: "detail:chart" }), "cursor", 6),
    hinted(key([".", "shift+right"], "Move the chart's cursor on", "chart.cursor:1", { when: "detail:chart" }), "cursor", 6),
    hinted(key(["c"], "Compare with the market, its sector, its peers or any symbol", "picker.open:compares", { when: "detail:chart" }), "compare", 3),
    hinted(key(["i"], "Studies: trend, momentum, volatility, MACD, none", "chart.study", { when: "detail:chart" }), "study", 5),
    hinted(key(["w"], "Why it moved: the market's part, its sector's and its own", "chart.explain", { when: "detail:chart" }), "why", 4),
    hinted(key(["m"], "Measure from the cursor to where it goes next; m again ends it", "chart.measure", { when: "detail:chart" }), "measure", 7),
    key(["k"], "The price as a line, candles or bars", "chart.style", { when: "detail:chart" }),
    key(["l"], "A logarithmic scale, or the plain one", "chart.log", { when: "detail:chart" }),
    key(["e"], "Show or hide the dividends and splits on the chart", "chart.events", { when: "detail:chart" }),
    key(["1"], "The page's chart", "page.tab:0", { when: "detail" }),
    key(["2"], "Its financials: the statements, the margins, the valuation", "page.tab:1", { when: "detail" }),
    key(["3"], "Its earnings by quarter, and how the share took them", "page.tab:2", { when: "detail" }),
    key(["4"], "Its peers, side by side", "page.tab:3", { when: "detail" }),
    key(["5"], "Its risk: falls, volatility, what it moves with, its months", "page.tab:4", { when: "detail" }),
    key(["6"], "Your notes on it", "page.tab:5", { when: "detail" }),
    key(["7"], "What it filed with the SEC", "page.tab:6", { when: "detail" }),
    key(["a"], "Set an alert, at the price under the cursor if it is up", "alert.new", { when: "detail" }),
    key(["E"], "Write the prices, or the reports on Financials, as a CSV file", "page.export", { when: "detail" }),
    key(["n"], "Write a note, for the day under the chart's cursor or today", "note.new", { when: "detail" }),
    hinted(key(["s"], "Sort the peers by the next column", "peers.sort", { when: "detail:peers" }), "sort", 3),
    hinted(key(["p"], "Pick the peers", "picker.open:peers", { when: "detail:peers" }), "peers", 4),
    hinted(key([",", "shift+up"], "The note above", "note.move:-1", { when: "detail:notes" }), "note", 3),
    hinted(key([".", "shift+down"], "The note below", "note.move:1", { when: "detail:notes" }), "note", 3),
    hinted(key(["enter"], "Open the note in the Notebook", "note.change", { when: "detail:notes" }), "open", 4),
    hinted(key(["x", "delete"], "Delete the note (u brings it back)", "note.delete", { when: "detail:notes" }), "delete", 5),
    hinted(key([",", "shift+up"], "The filing above", "filing.move:-1", { when: "detail:filings" }), "filing", 3),
    hinted(key([".", "shift+down"], "The filing below", "filing.move:1", { when: "detail:filings" }), "filing", 3),
    hinted(key(["enter"], "Open the filing", "filing.open", { when: "detail:filings" }), "open", 4),
    hinted(key(["t"], "Make a to-do of the filing", "filing.todo", { when: "detail:filings" }), "to-do", 5),
    hinted(key(["q"], "The reports by quarter, or by year", "page.yearly", { when: "detail:financials" }), "quarter or year", 3),
    hinted(key(["ctrl+d", "pagedown", "space"], "Page down, on a tab longer than the window", "page.page:1", { when: "detail" }), "page", 7),
    key(["ctrl+u", "pageup", "b"], "Page up there", "page.page:-1", { when: "detail" }),
    key(["f"], "Star the symbol, or unstar it", "market.favourite", { when: "detail" }),
    hinted(key(["o"], "Open its page on Yahoo Finance", "open", { when: "detail" }), "Yahoo", 8),
    key(["d", "-"], "Remove the symbol (u brings it back)", "market.remove", { when: "detail" }),
    key(["y"], "Copy the quote page's link", "copy", { when: "detail" }),

    hinted(key(["enter"], "The symbol's page: chart, ranges and figures", "read", { when: "markets" }), "open", 2),
    hinted(key(["f"], "Star the symbol, or unstar it", "market.favourite", { when: "markets" }), "star", 3),
    hinted(key(["a", "+"], "Add a symbol (suggestions as you type)", "market.add", { when: "markets" }), "add", 4),
    hinted(key(["]"], "Next tab: List, Overview, Table and your screens, Filings", "tab:1", { when: "markets" }), "tab", 5),
    hinted(key(["s"], "Sort: as added, by the day's move, by name; the table by its next column", "market.sort", { when: "markets" }), "sort", 6),
    key(["S"], "Turn the table's order round", "table.reverse", { when: "markets" }),
    key(["c"], "Choose the table's columns", "table.columns", { when: "markets" }),
    key(["v"], "Save a screen of the table: a name and its conditions", "screen.new", { when: "markets" }),
    key(["left"], "A shorter range on the Markets layout's chart", "range.step:-1", { when: "markets" }),
    key(["right"], "A longer range there", "range.step:1", { when: "markets" }),
    key(["J"], "Move the star down", "market.move:1", { when: "markets" }),
    key(["K"], "Move the star up", "market.move:-1", { when: "markets" }),
    key(["d", "-"], "Remove the symbol (u brings it back)", "market.remove", { when: "markets" }),
    key(["p"], "Open the Markets layout on this chart", "market.pin", { when: "markets" }),

    hinted(key(["enter"], "Open the note to write in it", "read", { when: "notebook" }), "write", 2),
    hinted(key(["a"], "New note", "notebook.new", { when: "notebook" }), "add", 3),
    hinted(key(["p"], "Pin the note to the top, or unpin it", "note.pin", { when: "notebook" }), "pin", 4),
    key(["e"], "Change the title", "note.rename", { when: "notebook" }),
    hinted(key(["d", "x", "delete"], "Delete the note (u brings it back)", "note.delete", { when: "notebook" }), "delete", 5),
    hinted(key(["o"], "Open what the note is about, or its first link", "note.follow", { when: "notebook" }), "its link", 6),
    key(["y"], "Copy the note's text", "note.copy", { when: "notebook" }),
    hinted(key(["/"], "Search everything, the notes' text too (ctrl+f filters the list)", "find.open", { when: "notebook" }), "search", 7),

    // a note being written, in the Notebook or over another view
    hinted(key(["esc"], "Back to where you were (it is saved as you type)", "note.close", { when: "note" }), "close", 1),
    hinted(key(["tab", "shift+tab"], "From the title to the text, or back", "note.part", { when: "note" }), "title or text", 2),
    hinted(key(["ctrl+l"], "Link the note to the story, symbol or topic you came from, or unlink it", "note.link", { when: "note" }), "link", 3),
    hinted(key(["ctrl+o"], "Open what it is about, or the link on the line", "note.follow", { when: "note" }), "open link", 4),
    key(["ctrl+c"], "Copy what is selected; with nothing selected, save and quit", "note.copy_or_quit", { when: "note" }),
    key(["enter", "down"], "To the text", "note.part:body", { when: "note:title" }),
    key(["enter"], "New line; in a list, its next item", "note.edit:newline", { when: "note:body" }),
    hinted(key(["ctrl+z", "ctrl+_"], "Undo in this note", "note.edit:undo", { when: "note:body" }), "undo", 5),
    key(["ctrl+y"], "Put back what was undone", "note.edit:redo", { when: "note:body" }),
    key(["up"], "Up a line", "note.edit:up", { when: "note:body", hidden: true }),
    key(["down"], "Down a line", "note.edit:down", { when: "note:body", hidden: true }),
    key(["left", "ctrl+b"], "Left", "note.edit:left", { when: "note:body", hidden: true }),
    key(["right", "ctrl+f"], "Right", "note.edit:right", { when: "note:body", hidden: true }),
    key(["backspace", "ctrl+h"], "Delete back", "note.edit:backspace", { when: "note:body", hidden: true }),
    key(["delete", "ctrl+d"], "Delete on", "note.edit:delete", { when: "note:body", hidden: true }),
    key(["home", "ctrl+a"], "Start of the line", "note.edit:home", { when: "note:body" }),
    key(["end", "ctrl+e"], "End of the line", "note.edit:end", { when: "note:body" }),
    key(["alt+left", "ctrl+left", "alt+b"], "A word back", "note.edit:word_left", { when: "note:body" }),
    key(["alt+right", "ctrl+right", "alt+f"], "A word on", "note.edit:word_right", { when: "note:body" }),
    key(["ctrl+home", "alt+up"], "Start of the note", "note.edit:top", { when: "note:body" }),
    key(["ctrl+end", "alt+down"], "End of the note", "note.edit:bottom", { when: "note:body" }),
    key(["pageup"], "Page up", "note.edit:page_up", { when: "note:body" }),
    key(["pagedown"], "Page down", "note.edit:page_down", { when: "note:body" }),
    key(["shift+left"], "Select with shift and the arrows, or drag", "note.edit:select_left", { when: "note:body" }),
    key(["shift+right"], "Select on", "note.edit:select_right", { when: "note:body", hidden: true }),
    key(["shift+up"], "Select up", "note.edit:select_up", { when: "note:body", hidden: true }),
    key(["shift+down"], "Select down", "note.edit:select_down", { when: "note:body", hidden: true }),
    key(["shift+home"], "Select to the line's start", "note.edit:select_home", { when: "note:body", hidden: true }),
    key(["shift+end"], "Select to its end", "note.edit:select_end", { when: "note:body", hidden: true }),
    key(["alt+shift+left", "ctrl+shift+left"], "Select a word back", "note.edit:select_word_left", { when: "note:body", hidden: true }),
    key(["alt+shift+right", "ctrl+shift+right"], "Select a word on", "note.edit:select_word_right", { when: "note:body", hidden: true }),
    key(["ctrl+w", "alt+backspace"], "Delete the word before", "note.edit:kill_word", { when: "note:body" }),
    key(["alt+d"], "Delete the word after", "note.edit:kill_word_right", { when: "note:body" }),
    key(["ctrl+u"], "Delete to the line's start", "note.edit:kill_start", { when: "note:body" }),
    key(["ctrl+k"], "Delete to the line's end", "note.edit:kill_end", { when: "note:body" }),

    hinted(key(["enter"], "The System view: graphs, cores and the processes", "system.open", { when: "system" }), "open", 2),

    hinted(key(["j", "down"], "Next process", "system.move:1", { when: "system:page" }), "move", 1),
    hinted(key(["k", "up"], "Previous process", "system.move:-1", { when: "system:page" }), "move", 1),
    key(["g g", "home"], "First process", "system.move:top", { when: "system:page" }),
    key(["G", "end"], "Last process", "system.move:bottom", { when: "system:page" }),
    key(["ctrl+d", "pagedown"], "Page down", "system.page:1", { when: "system:page" }),
    key(["ctrl+u", "pageup"], "Page up", "system.page:-1", { when: "system:page" }),
    hinted(key(["enter"], "The process's detail: command, folder, ports, children", "system.detail", { when: "system:page" }), "open", 2),
    hinted(key(["c"], "Sort by CPU", "system.sort:c", { when: "system:page" }), "sort c m p n", 4),
    key(["m"], "Sort by memory", "system.sort:m", { when: "system:page" }),
    key(["p"], "Sort by pid", "system.sort:p", { when: "system:page" }),
    key(["n"], "Sort by name", "system.sort:n", { when: "system:page" }),
    hinted(key(["t"], "The processes as a tree, or a list", "system.tree", { when: "system:page" }), "tree", 5),
    hinted(key(["/"], "Filter by name, user or pid", "filter.start", { when: "system:page" }), "filter", 7),
    hinted(key(["x", "delete"], "Stop the process (asks first; again to force it)", "system.stop", { when: "system:page" }), "stop", 6),
    hinted(key(["esc", "q"], "Close", "dialog.close", { when: "dialog" }), "close", 1),
    hinted(key(["?"], "The keys of the view you are in", "help.open", { when: "dialog", hidden: true }), "keys", 0),

    hinted(key(["left", "shift+tab", "h"], "The view before", "help.step:-1", { when: "help" }), "view", 1),
    hinted(key(["right", "tab", "l"], "The view after", "help.step:1", { when: "help" }), "view", 1),
    hinted(key(["up", "k"], "Up a line", "heddle.scroll:-1", { when: "help" }), "scroll", 3),
    hinted(key(["down", "j"], "Down a line", "heddle.scroll:1", { when: "help" }), "scroll", 3),
    key(["pageup", "ctrl+u", "b"], "Page up", "heddle.scroll:page-", { when: "help" }),
    key(["pagedown", "ctrl+d", "space"], "Page down", "heddle.scroll:page+", { when: "help" }),
    hinted(key(["esc", "?", "q"], "Close the help", "help.close", { when: "help" }), "close", 2),
    hinted(key(["space", "pagedown", "ctrl+d", "down", "j"], "More keys, in a small window", "help.more:1", { when: "help:pages" }), "more", 1),
    key(["b", "pageup", "ctrl+u", "up", "k"], "The keys before", "help.more:-1", { when: "help:pages" }),
    key(["r"], "The reader's keys", "help.tab:reader", { when: "help", hidden: true }),
    key(["s"], "A symbol page's keys", "help.tab:symbol", { when: "help", hidden: true }),
    key(["c"], "The chart's keys", "help.tab:chart", { when: "help", hidden: true }),
    key(["e"], "The keys that work everywhere", "help.tab:general", { when: "help", hidden: true }),
    key(["i"], "The dialogs' keys", "help.tab:dialogs", { when: "help", hidden: true }),

    hinted(key(["down"], "Next suggestion", "choice.move:1", { when: "input" }), "move", 2),
    hinted(key(["up"], "Previous suggestion", "choice.move:-1", { when: "input" }), "move", 2),
    hinted(key(["a"], "Add a to-do", "todo.add", { when: "todos" }), "add", 3),
    hinted(key(["space"], "Done or not", "toggle", { when: "todos" }), "done", 4),
    hinted(key(["e"], "Edit the to-do", "todo.edit", { when: "todos" }), "edit", 5),
    hinted(key(["f"], "Star its feed: its new posts come to Today", "feed.star", { when: "feeds" }), "star", 7),

    hinted(key(["]"], "Next tab: Topics, Saved", "tab:1", { when: "topics" }), "tab", 3),
    hinted(key(["enter"], "Open it: the topic, the company, the story", "read", { when: "topics" }), "open", 2),
    key(["left"], "On a topic's page, the topic before", "topics.step:-1", { when: "topics" }),
    key(["right"], "The one after", "topics.step:1", { when: "topics" }),
    hinted(key(["a"], "Follow a word, a phrase or an industry", "topics.add", { when: "topics" }), "add", 5),
    key(["e"], "Change the industry, or open the note; on Saved, the tags", "topics.change", { when: "topics" }),
    key(["d"], "Drop the topic or the note", "topics.drop", { when: "topics" }),
    hinted(key(["n"], "Write a note about it: the topic, the company, the story", "note.about", { when: "topics" }), "note", 6),
    key(["v"], "On Saved: to read, finished, highlights, notes, what you read", "saved.show", { when: "topics" }),
    key(["m"], "Mark read or unread; on Saved, finished or to read", "mark", { when: "topics" }),
    key(["E"], "Write the topic, or what Saved shows, as Markdown", "page.export", { when: "topics" }),

    hinted(key(["]"], "Next tab: Brief, Agenda, Weather", "tab:1", { when: "today" }), "tab", 3),
    hinted(key(["enter"], "Open it: the story, the symbol, the filing, the to-do", "read", { when: "today" }), "open", 2),
    hinted(key(["v"], "The Agenda by week, month or day", "agenda.span", { when: "today" }), "week month day", 4),
    key(["left"], "On the Agenda, the week, month or day before", "agenda.shift:-1", { when: "today" }),
    key(["right"], "The one after", "agenda.shift:1", { when: "today" }),
    key(["0"], "Back to this day, then to the Brief", "agenda.shift:0", { when: "today" }),
    hinted(key(["a"], "Add a to-do; on Weather, a place", "today.add", { when: "today" }), "add", 5),
    key(["d"], "On Weather, drop a place you added", "today.drop", { when: "today" }),
    hinted(key(["space"], "A to-do done or not", "toggle", { when: "today" }), "done", 6),
    key(["F"], "Work on the to-do", "work.open", { when: "today" }),
    hinted(key(["F"], "Work on it: a timer, its notes and nothing else", "work.open", { when: "todos" }), "focus", 4),

    hinted(key(["space"], "Stop the time, or go on", "work.toggle", { when: "work" }), "stop or go on", 1),
    hinted(key(["n", "a"], "Write a note on the to-do", "work.note", { when: "work" }), "note", 2),
    hinted(key(["j", "down"], "The note below", "work.move:1", { when: "work" }), "move", 5),
    hinted(key(["k", "up"], "The note above", "work.move:-1", { when: "work" }), "move", 5),
    key(["enter", "e"], "Change the note", "work.note.change", { when: "work" }),
    key(["x", "delete"], "Delete the note (u brings it back)", "work.note.delete", { when: "work" }),
    key(["+"], "Five minutes more", "work.minutes:1", { when: "work" }),
    key(["-"], "Five minutes fewer", "work.minutes:-1", { when: "work" }),
    hinted(key(["d"], "Done: mark the to-do and go back", "work.done", { when: "work" }), "done", 4),
    key(["o"], "Open the to-do's link in the browser", "open", { when: "work" }),
    hinted(key(["a"], "Follow a feed (its URL)", "feed.add", { when: "feeds" }), "add", 6),
    hinted(key(["]"], "Next feed folder", "tab:1", { when: "feeds" }), "tab", 5),
    hinted(key(["]"], "Next Hacker News tab", "tab:1", { when: "hn" }), "tab", 5),

    hinted(key(["enter"], "Run, or keep the filter", "input.enter", { when: "input" }), "done", 1),
    hinted(key(["esc"], "Cancel, or clear the filter", "input.escape", { when: "input" }), "cancel", 1),

    hinted(key(["enter"], "Pick it, or take it off", "picker.choose", { when: "picker" }), "add or remove", 1),
    hinted(key(["down"], "Next", "picker.move:1", { when: "picker" }), "move", 2),
    hinted(key(["up"], "Previous", "picker.move:-1", { when: "picker" }), "move", 2),
    hinted(key(["esc"], "Close the picker", "picker.close", { when: "picker" }), "close", 3),
    hinted(key(["enter"], "Open it (a recent search: search it again)", "find.pick", { when: "find" }), "open", 1),
    hinted(key(["down"], "Next", "find.move:1", { when: "find" }), "move", 2),
    hinted(key(["up"], "Previous", "find.move:-1", { when: "find" }), "move", 2),
    hinted(key(["tab"], "Filter the panel by these words instead", "find.narrow", { when: "find" }), "narrow", 4),
    hinted(key(["esc"], "Close the search", "find.close", { when: "find" }), "close", 3),

    hinted(key(["enter"], "Run it", "commands.run", { when: "commands" }), "run", 1),
    hinted(key(["down"], "Next", "commands.move:1", { when: "commands" }), "move", 2),
    hinted(key(["up"], "Previous", "commands.move:-1", { when: "commands" }), "move", 2),
    hinted(key(["esc"], "Close the commands", "commands.close", { when: "commands" }), "close", 3),

    hinted(key(["down", "j"], "Next theme (the screen shows it)", "themes.move:1", { when: "themes" }), "move", 1),
    hinted(key(["up", "k"], "Previous theme", "themes.move:-1", { when: "themes" }), "move", 1),
    hinted(key(["enter"], "Keep this theme (written to config.toml)", "themes.pick", { when: "themes" }), "keep", 2),
    hinted(key(["esc", "q"], "Put the theme back as it was", "themes.close", { when: "themes" }), "cancel", 3),

    hinted(key(["right", "l", "n"], "The tour's next card", "tour.next", { when: "tour" }), "next", 1),
    hinted(key(["left", "h", "p"], "The tour's card before", "tour.previous", { when: "tour" }), "back", 2),
    hinted(key(["esc", "q"], "Close the tour", "tour.close", { when: "tour" }), "close", 3),

    hinted(key(["/"], "Search everything: notes, stories, feeds, headlines, to-dos, symbols", "find.open"), "search", 8),
    hinted(key(["ctrl+n"], "New note, over whatever is on screen (esc keeps it)", "note.quick"), "new note", 4),
    // a dialog holds the keys, so each has it too
    key(["ctrl+n"], "New note, over the dialog", "note.quick", { when: "dialog", hidden: true }),
    key(["ctrl+n"], "New note", "note.quick", { when: "prefix", hidden: true }),
    key(["N"], "Open the Notebook: every note", "notebook.open"),
    key(["D"], "The day's note, made if there is none", "note.day"),
    key(["ctrl+p"], "Every command by name", "commands.open"),
    key(["ctrl+f"], "Filter this panel", "filter.start"),
    key([":"], "Command line", "command.open"),
    key(["r"], "Refresh everything", "refresh"),
    key(["u"], "Undo", "undo"),
    hinted(key(["z"], "Zoom the panel, or back", "zoom"), "zoom", 9),
    key(["L"], "Next layout", "layout.next"),
    key([">"], "Widen the focused column (or drag the gap between columns)", "split:4"),
    key(["<"], "Narrow the focused column", "split:-4"),
    key(["="], "Put the columns back as they were", "split:reset"),
    hinted(key(["esc"], "Go back", "back", { when: CAN_GO_BACK }), "back", 3),
    key(["backspace", "h", "alt+left", "back"], "Go back", "back"),
    key(["l", "alt+right", "forward"], "Go forward", "forward"),
    key(["g r"], "Recent places", "history.recent"),
    key(["g t"], "Take the tour again", "tour.open"),
    key(["g d"], "Go to Today: the brief, the agenda, the weather", "go:today"),
    key(["g w"], "Go to Topics: the words and industries you follow", "go:topics"),
    key(["g l"], "Go to Saved: what you kept to read", "topics.open:saved"),
    key(["W"], "Open its topic", "topics.of_this"),
    key(["g s"], "The System view", "system.open"),
    key(["g v"], "Choose your views: show, hide, order and number them", "views.open"),
    key(["g o"], "Set up ohmen: city, interests, stocks, views and theme", "setup.open"),
    key(["g c"], "Themes: pick how ohmen looks", "themes.open"),
    hinted(key(["?"], "The keys of the view you are in", "help.open"), "keys", 0),
    key(["q"], "Quit", "quit"),

    hinted(key(["j", "down"], "Next view", "views.move:1", { when: "views" }), "move", 2),
    hinted(key(["k", "up"], "Previous view", "views.move:-1", { when: "views" }), "move", 2),
    hinted(key(["space"], "Show or hide the view (or click its box)", "views.toggle", { when: "views" }), "show or hide", 3),
    hinted(key(["J", "shift+down"], "Move the view down (or drag it)", "views.shift:1", { when: "views" }), "reorder", 3),
    hinted(key(["K", "shift+up"], "Move the view up", "views.shift:-1", { when: "views" }), "reorder", 3),
    hinted(key(["enter"], "Keep the views", "views.keep", { when: "views:dialog" }), "keep", 1),
    hinted(key(["esc", "q"], "Leave the views as they were", "views.close", { when: "views:dialog" }), "cancel", 1),

    // the setup: the step's own keys, then those of every step
    hinted(key(["enter"], "Add what is selected", "setup.enter", { when: "setup:box" }), "add", 1),
    hinted(key(["down"], "Next one found", "setup.move:1", { when: "setup:box" }), "move", 2),
    hinted(key(["up"], "The one found before", "setup.move:-1", { when: "setup:box" }), "move", 2),
    hinted(key(["down"], "Next one picked", "setup.move:1", { when: "setup:picked" }), "move", 4),
    hinted(key(["up"], "The one picked before", "setup.move:-1", { when: "setup:picked" }), "move", 4),
    // the box has the focus and takes this key itself (tui/setup.ol's
    // edit_setup_box); Heddle starts only when a click has a key too
    key(["backspace"], "Remove the one picked", "setup.drop_picked", { when: "setup:picked" }),
    hinted(key(["space"], "Tick the interest or not (or click it)", "setup.toggle", { when: "setup:interests" }), "tick", 2),
    hinted(key(["j", "down"], "Next interest", "setup.move:1", { when: "setup:interests" }), "move", 4),
    hinted(key(["k", "up"], "Previous interest", "setup.move:-1", { when: "setup:interests" }), "move", 4),
    hinted(key(["j", "down"], "Next theme", "setup.move:1", { when: "setup:look" }), "theme", 2),
    hinted(key(["k", "up"], "Previous theme", "setup.move:-1", { when: "setup:look" }), "theme", 2),
    hinted(key(["left"], "Open on the dashboard, or on Today", "setup.opening", { when: "setup:look" }), "open on", 2),
    hinted(key(["right", "space"], "Open on Today, or on the dashboard", "setup.opening", { when: "setup:look" }), "open on", 2),
    hinted(key(["enter", "tab"], "The next step, or the end (F1 to F5 go to one)", "setup.next", { when: "setup" }), "next", 1),
    hinted(key(["shift+tab"], "The step before", "setup.back", { when: "setup" }), "back", 3),
    key(["f1"], "The city", "setup.step:0", { when: "setup", hidden: true }),
    key(["f2"], "The interests", "setup.step:1", { when: "setup", hidden: true }),
    key(["f3"], "The stocks", "setup.step:2", { when: "setup", hidden: true }),
    key(["f4"], "The views", "setup.step:3", { when: "setup", hidden: true }),
    key(["f5"], "The look", "setup.step:4", { when: "setup", hidden: true }),
    hinted(key(["esc", "q"], "Stop here: keep what you chose, or not", "setup.leave", { when: "setup" }), "close", 2),
    hinted(key(["enter"], "Keep it", "setup.keep", { when: "setup:ask" }), "keep", 1),
    hinted(key(["d"], "Keep nothing", "setup.drop", { when: "setup:ask" }), "don't keep", 2),
    hinted(key(["esc", "q"], "Go on with the setup", "setup.resume", { when: "setup:ask" }), "go on", 3),

    // Esc, and the keys that type nothing, end the wait for a sequence's
    // second key; one that types is `prefix.key`
    hinted(key(["esc"], "Stop waiting for the next key", "prefix.close", { when: "prefix" }), "cancel", 1),
    key(["enter", "tab", "shift+tab", "backspace", "delete", "up", "down", "left", "right", "home", "end", "pageup", "pagedown"], "Stop waiting for the next key", "prefix.close", { when: "prefix", hidden: true }),
]

// A digit for each view: which one it opens is the settings' order, so
// the line under the clock names it. In the help it is that view's tab.
let DIGIT_KEYS = flatten(map(0..len(DEFAULT_VIEWS), (place) => [
    key([to_string(place)], `Go to view ${place}, as the line of views numbers them`, "view.at:" + to_string(place), { hidden: true }),
    key([to_string(place)], `The keys of view ${place}`, "help.view:" + to_string(place), { when: "help", hidden: true }),
]))

// The keys that start a sequence in the table above: `g`.
let PREFIX_CHORDS = col.unique(flatten(map(BOUND_KEYS, (binding) => map(filter(binding.keys, (chord) => str.contains(chord, " ")), (chord) => first(str.split(chord, " "))))))

// Nothing is waiting for a second key yet.
let IS_NOT_WAITING = (model) => model.prefix == ()

/// The key table. Each key that starts a sequence is also bound by
/// itself, so ohmen hears it and can show what may follow (tui/prefix.ol).
share let OHMEN_KEYS = BOUND_KEYS + DIGIT_KEYS + map(PREFIX_CHORDS, (chord) => key([chord], `What can follow ${chord}`, "prefix.start:" + chord, { when: IS_NOT_WAITING, hidden: true }))
