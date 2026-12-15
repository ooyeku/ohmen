//! keys: one verb set everywhere. In any list: j/k move, Enter reads, o
//! opens in the browser, s saves, x dismisses, t makes a to-do, y copies
//! the link, m marks read or unread, a adds what the panel holds (a
//! symbol, a to-do, a feed). Everywhere: / filters, : runs a command,
//! r refreshes, u undoes, z zooms, L changes the layout, 1–5
//! reach the panels, h or Backspace goes back and l forward, g r lists
//! the recent places, ? shows these keys, q quits. The reader has its own
//! moves (n the next thread, Enter folds one, c between the article and
//! its comments, 1–9 open a numbered link).

use heddle { key }

// The list keys work in the panels ohmen draws (the dashboard, a zoomed
// panel, the recent places) while no input is open.
let IN_A_LIST = (model) => model.command == () && model.filter == () && model.splash == () && (model.mode == "dashboard" || model.mode == "zoom" || model.mode == "recent")

/// The key table.
share let OHMEN_KEYS = [
    key(["j", "down"], "Next", "move:1", { when: IN_A_LIST }),
    key(["k", "up"], "Previous", "move:-1", { when: IN_A_LIST }),
    key(["g g", "home"], "First", "move:top", { when: IN_A_LIST }),
    key(["G", "end"], "Last", "move:bottom", { when: IN_A_LIST }),
    key(["ctrl+d", "pagedown"], "Page down", "page:1", { when: IN_A_LIST }),
    key(["ctrl+u", "pageup"], "Page up", "page:-1", { when: IN_A_LIST }),
    key(["enter"], "Read", "read", { when: IN_A_LIST }),
    key(["o"], "Open in the browser", "open", { when: IN_A_LIST }),
    key(["s"], "Save, or unsave", "save", { when: IN_A_LIST }),
    key(["x"], "Dismiss (a to-do: done)", "dismiss", { when: IN_A_LIST }),
    key(["t"], "Make a to-do of it", "make_todo", { when: IN_A_LIST }),
    key(["y"], "Copy the link", "copy", { when: IN_A_LIST }),
    key(["m"], "Mark read or unread", "mark", { when: IN_A_LIST }),
    key(["space"], "Done or not (to-dos)", "toggle", { when: IN_A_LIST }),
    key(["e"], "Edit the to-do", "todo.edit", { when: IN_A_LIST }),
    key(["["], "Previous tab, folder or range", "tab:-1", { when: IN_A_LIST }),
    key(["]"], "Next tab, folder or range", "tab:1", { when: IN_A_LIST }),

    key(["j", "down"], "Next comment, or down a line", "reader.move:1", { when: "reader" }),
    key(["k", "up"], "Previous comment, or up a line", "reader.move:-1", { when: "reader" }),
    key(["space", "pagedown", "ctrl+d"], "Page down", "reader.page:1", { when: "reader" }),
    key(["b", "pageup", "ctrl+u"], "Page up", "reader.page:-1", { when: "reader" }),
    key(["g g", "home"], "Top", "reader.edge:top", { when: "reader" }),
    key(["G", "end"], "Bottom", "reader.edge:bottom", { when: "reader" }),
    key(["n"], "Next thread", "reader.thread:1", { when: "reader" }),
    key(["p"], "Previous thread", "reader.thread:-1", { when: "reader" }),
    key(["enter"], "Fold or unfold the comment", "reader.fold", { when: "reader" }),
    key(["c"], "Comments or the article", "reader.switch", { when: "reader" }),
    key(["o"], "Open in the browser", "open", { when: "reader" }),
    key(["y"], "Copy the link", "copy", { when: "reader" }),
    key(["s"], "Save, or unsave", "save", { when: "reader" }),
    key(["t"], "Make a to-do of it", "make_todo", { when: "reader" }),
    key(["1"], "Open link 1", "reader.link:1", { when: "reader" }),
    key(["2"], "Open link 2", "reader.link:2", { when: "reader" }),
    key(["3"], "Open link 3", "reader.link:3", { when: "reader" }),
    key(["4"], "Open link 4", "reader.link:4", { when: "reader" }),
    key(["5"], "Open link 5", "reader.link:5", { when: "reader" }),
    key(["6"], "Open link 6", "reader.link:6", { when: "reader" }),
    key(["7"], "Open link 7", "reader.link:7", { when: "reader" }),
    key(["8"], "Open link 8", "reader.link:8", { when: "reader" }),
    key(["9"], "Open link 9", "reader.link:9", { when: "reader" }),
    key(["["], "Back", "back", { when: "reader" }),
    key(["]"], "Forward", "forward", { when: "reader" }),

    key(["["], "Shorter range", "tab:-1", { when: "detail" }),
    key(["]"], "Longer range", "tab:1", { when: "detail" }),
    key(["o"], "Open the quote page", "open", { when: "detail" }),
    key(["y"], "Copy the quote page's link", "copy", { when: "detail" }),

    key(["f"], "Star the symbol, or unstar it", "market.favourite", { when: "markets" }),
    key(["J"], "Move the star down", "market.move:1", { when: "markets" }),
    key(["K"], "Move the star up", "market.move:-1", { when: "markets" }),
    key(["a", "+"], "Add a symbol (suggestions as you type)", "market.add", { when: "markets" }),
    key(["d", "-"], "Remove the symbol (u brings it back)", "market.remove", { when: "markets" }),
    key(["p"], "Open the Markets layout on this chart", "market.pin", { when: "markets" }),

    key(["down"], "Next suggestion", "choice.move:1", { when: "input" }),
    key(["up"], "Previous suggestion", "choice.move:-1", { when: "input" }),
    key(["a"], "Add a to-do", "todo.add", { when: "todos" }),
    key(["a"], "Follow a feed (its URL)", "feed.add", { when: "feeds" }),

    key(["enter"], "Run, or keep the filter", "input.enter", { when: "input" }),
    key(["esc"], "Cancel, or clear the filter", "input.escape", { when: "input" }),

    key(["1"], "Hacker News", "focus_panel:hn"),
    key(["2"], "Headlines", "focus_panel:headlines"),
    key(["3"], "Feeds", "focus_panel:feeds"),
    key(["4"], "Markets", "focus_panel:markets"),
    key(["5"], "To-dos", "focus_panel:todos"),
    key(["/"], "Filter this panel", "filter.start"),
    key([":"], "Command line", "command.open"),
    key(["r"], "Refresh everything", "refresh"),
    key(["u"], "Undo", "undo"),
    key(["z"], "Zoom the panel, or back", "zoom"),
    key(["L"], "Next layout", "layout.next"),
    key(["esc"], "Go back", "back", { when: (model) => model.mode != "dashboard" || len(model.filters[model.focus] ?? "") > 0 || len(model.history.back) > 0 }),
    key(["backspace", "h", "alt+left", "back"], "Go back", "back"),
    key(["l", "alt+right", "forward"], "Go forward", "forward"),
    key(["g r"], "Recent places", "history.recent"),
    key(["q"], "Quit", "quit"),
]
