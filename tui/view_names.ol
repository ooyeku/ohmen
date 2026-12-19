//! view_names: every view, what it is called and the digit that opens
//! it. The order is the settings' `views`: the first is 0. A view left
//! out is hidden: it has no digit and no place in the line of views, and
//! the search still finds it.

use core.config { DEFAULT_VIEWS }
use tui.model { PANELS }

/// A view: its name in the program, what it is called, and what it is
/// called where there is less room.
share type NamedView = { name: String, title: String, short: String }

let NAMED_VIEWS: [NamedView] = [
    { name: "today", title: "Today", short: "Today" },
    { name: "notebook", title: "Notebook", short: "Notes" },
    { name: "hn", title: "Hacker News", short: "HN" },
    { name: "headlines", title: "Headlines", short: "News" },
    { name: "feeds", title: "Feeds", short: "Feeds" },
    { name: "markets", title: "Markets", short: "Markets" },
    { name: "todos", title: "To-dos", short: "To-dos" },
    { name: "system", title: "System", short: "System" },
    { name: "topics", title: "Topics", short: "Topics" },
]

/// The view called `name`.
share fn view_named(name: String) -> NamedView = first(filter(NAMED_VIEWS, (view) => view.name == name)) ?? { name: name, title: name, short: name }

/// The digit that opens `name`, `""` when it is hidden.
share fn digit_of_view(views: [String], name: String) -> String = {
    let place = col.index_of(views, name)
    if place == () => "" else => to_string(place)
}

/// The views left out of `views`, in the order they start in.
share fn hidden_views(views: [String]) -> [String] = filter(DEFAULT_VIEWS, (name) => !contains(views, name))

/// The shown views that are panels of the dashboard.
share fn shown_panels(views: [String]) -> [String] = filter(views, (name) => contains(PANELS, name))
