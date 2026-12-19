//! history: where you have been, as a browser keeps it. A place is a
//! record of what the window shows (the view, the layout, the panel, the
//! selection, an open item); `visit` records a new one and clears the
//! way forward, `go_back` and `go_forward` step along. Two places are
//! the same place when they show the same thing, whatever is selected
//! in them: moving the selection updates the place, it does not add one.
//! Pure.

/// The most places kept behind you.
share let MOST_PLACES_BACK = 100

/// A place: what the window shows. `view` says which fields it has.
share type Place = {
    view: String,
    layout: String,
    focus: String,
    search_query: String | (),
    symbol: String | (),
    // which of a view's pages: the to-do worked on, the note open
    page: String | (),
    reader: Any,
    selected: Map<String, Any>,
    hn_tab: String,
    feed_folder: String,
    search: Any,
    words: [String],
}

/// The places behind, the one shown, and the ones ahead.
share type History = { back: [Place], current: Place | (), forward: [Place] }

/// No places yet.
share fn new_history() -> History = { back: [], current: (), forward: [] }

/// What makes a place itself: the view and what it shows. The selection
/// and the scroll are not part of it.
share fn place_identity(place: Place) -> [String | ()] = match place.view {
    "reader" => ["reader", place.reader.item_id, place.reader.kind],
    "zoom" => ["zoom", place.focus],
    "detail" => ["detail", place.symbol],
    "recent" => ["recent"],
    "system" => ["system"],
    "notebook" => ["notebook"],
    "work" => ["work", place.page],
    "today" => ["today", place.page],
    "topics" => ["topics", place.page],
    _ => ["dashboard", place.layout, place.search_query ?? ""],
}

/// Do `first_place` and `second_place` show the same thing?
share fn same_place(first_place: Place | (), second_place: Place | ()) -> Bool =
    first_place != () && second_place != () && place_identity(first_place) == place_identity(second_place)

/// `history` having arrived at `place`. The same place as the current
/// one replaces it (so its selection stays fresh); a new one pushes the
/// current one behind and clears the way forward.
share fn visit(history: History, place: Place) -> History = {
    if history.current == () || same_place(history.current, place) => return { ...history, current: place }
    let back = history.back + [history.current]
    let kept = if len(back) > MOST_PLACES_BACK => skip(back, len(back) - MOST_PLACES_BACK) else => back
    { back: kept, current: place, forward: [] }
}

/// A step back: the history after it and the place to show, or `()`
/// with the history unchanged when there is nowhere back.
share fn go_back(history: History) -> (History, Place | ()) = {
    if len(history.back) == 0 => return (history, ())
    let place = last(history.back)
    let forward = if history.current == () => history.forward else => [history.current] + history.forward
    ({ back: take(history.back, len(history.back) - 1), current: place, forward: forward }, place)
}

/// A step forward, as `go_back` the other way.
share fn go_forward(history: History) -> (History, Place | ()) = {
    if len(history.forward) == 0 => return (history, ())
    let place = first(history.forward)
    let back = if history.current == () => history.back else => history.back + [history.current]
    ({ back: back, current: place, forward: skip(history.forward, 1) }, place)
}

/// Can `history` step back, or forward?
share fn can_go_back(history: History) -> Bool = len(history.back) > 0
share fn can_go_forward(history: History) -> Bool = len(history.forward) > 0

/// The places visited, newest first, each once, the current one left
/// out: what a list of recent places offers.
share fn recent_places(history: History, limit: Int = 20) -> [Place] = {
    let newest_first = reverse(history.back) + history.forward
    let mut seen = []
    let mut places = []
    for place in newest_first {
        let identity = place_identity(place)
        if !contains(seen, identity) && !same_place(place, history.current) => {
            seen = seen + [identity]
            places = places + [place]
        }
    }
    take(places, limit)
}

/// `history` having jumped to `place` from its list of recent places:
/// an ordinary visit, so back returns to where the jump started.
share fn jump_to(history: History, place: Place) -> History = visit(history, place)
