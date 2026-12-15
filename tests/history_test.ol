//! history: back and forward over places, the same place updated in
//! its own slot, the recent list.
use core.history { new_history, visit, go_back, go_forward, can_go_back, can_go_forward, recent_places, same_place, MOST_PLACES_BACK }

fn dashboard(layout, selected) = { view: "dashboard", layout: layout, focus: "hn", selected: selected }
fn reader(item_id, kind) = { view: "reader", layout: "overview", focus: "hn", reader: { item_id: item_id, kind: kind, top: 0 } }

test "back and forward walk the places visited, and a new visit clears forward" {
    let history = new_history()
        |> visit(dashboard("overview", 1))
        |> visit(reader("hn:1", "discussion"))
        |> visit(reader("hn:1", "article"))
    assert(can_go_back(history))
    let (once, place) = go_back(history)
    assert_eq(place.reader.kind, "discussion")
    let (twice, start) = go_back(once)
    assert_eq(start.view, "dashboard")
    assert(!can_go_back(twice))
    assert_eq(go_back(twice)[1], ())
    let (ahead, next) = go_forward(twice)
    assert_eq(next.reader.kind, "discussion")
    assert(can_go_forward(ahead))
    let branched = visit(ahead, dashboard("markets", 0))
    assert(!can_go_forward(branched))
    assert_eq(len(branched.back), 2)
}

test "moving the selection keeps one place and remembers the selection" {
    let history = new_history() |> visit(dashboard("overview", 1)) |> visit(dashboard("overview", 7))
    assert_eq(len(history.back), 0)
    assert_eq(history.current.selected, 7)
    let (back_again, place) = go_back(visit(history, reader("hn:2", "discussion")))
    assert_eq(place.selected, 7)
    assert(same_place(place, dashboard("overview", 99)))
}

test "history keeps a bounded number of places, and recent lists each once" {
    let long = fold(0..(MOST_PLACES_BACK + 20), new_history(), (history, index) => visit(history, reader("hn:" + to_string(index), "discussion")))
    assert_eq(len(long.back), MOST_PLACES_BACK)
    let history = new_history()
        |> visit(dashboard("overview", 0))
        |> visit(reader("hn:1", "discussion"))
        |> visit(dashboard("overview", 3))
        |> visit(reader("hn:2", "discussion"))
    let recent = recent_places(history)
    assert_eq(map(recent, (place) => place.view), ["dashboard", "reader"])
    assert_eq(recent[1].reader.item_id, "hn:1")
}
