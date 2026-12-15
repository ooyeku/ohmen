//! The store: items keep the reader's state over a fresh fetch, lists,
//! feeds with their validators, quotes, to-dos, settings, readings,
//! pruning, and a file on disk under OHMEN_HOME.
use core.store { open_store, load_items, load_items_without_summaries, load_summary, save_items, save_item_states, prune_items, load_lists, save_list, load_feeds, save_feed, remove_feed, new_stored_feed, load_quotes, save_quote, load_todos, save_todo, delete_todo, load_meta, save_meta, load_reading, save_reading, prune_readings, data_folder }
use core.item { new_item }

let NOW = 1797355673
let SECONDS_A_DAY = 86400

fn memory_store() = unwrap(open_store(":memory:"))

fn story(id, fields = {}) = new_item({ id: id, kind: "hn", title: "story " + id, url: "https://a.example/" + id, time: NOW, seen_at: NOW, score: 1, ...fields })

test "items round-trip, newest first" {
    let store = memory_store()
    assert_eq(unwrap(save_items(store, [story("a", { time: NOW - 10 }), story("b")])), 2)
    assert_eq(map(load_items(store), (item) => item.id), ["b", "a"])
    assert_eq(load_items(store)[0], story("b"))
}

test "items load without their summaries, and a summary loads alone" {
    let store = memory_store()
    unwrap(save_items(store, [story("a", { summary: "<p>The whole article</p>" })]))
    assert_eq(load_items_without_summaries(store)[0].summary, "")
    assert_eq(load_summary(store, "a"), "<p>The whole article</p>")
    assert_eq(load_summary(store, "missing"), "")
}

test "a fresh fetch updates the source's fields and keeps the reader's" {
    let store = memory_store()
    unwrap(save_items(store, [story("a")]))
    unwrap(save_item_states(store, ["a"], "saved"))
    unwrap(save_items(store, [story("a", { score: 99, state: "unread", seen_at: NOW + 500 })]))
    let kept = load_items(store)[0]
    assert_eq(kept.score, 99)
    assert_eq(kept.state, "saved")
    assert_eq(kept.seen_at, NOW)
}

test "pruning drops old unsaved items and keeps saved ones" {
    let store = memory_store()
    let old = NOW - 40 * SECONDS_A_DAY
    unwrap(save_items(store, [story("old", { time: old, seen_at: old }), story("kept", { time: old, seen_at: old }), story("new")]))
    unwrap(save_item_states(store, ["kept"], "saved"))
    assert_eq(unwrap(prune_items(store, NOW)), 1)
    assert_eq(sort(map(load_items(store), (item) => item.id)), ["kept", "new"])
}

test "lists, feeds, quotes, to-dos and settings round-trip" {
    let store = memory_store()
    unwrap(save_list(store, "top", [3, 1, 2], NOW))
    assert_eq(load_lists(store).top, { ids: [3, 1, 2], fetched_at: NOW })
    unwrap(save_feed(store, new_stored_feed({ url: "https://b.example/rss", title: "B" })))
    unwrap(save_feed(store, new_stored_feed({ url: "https://a.example/rss", title: "A", etag: "\"x\"" })))
    unwrap(save_feed(store, new_stored_feed({ url: "https://b.example/rss", title: "B2", failures: 2 })))
    assert_eq(map(load_feeds(store), (feed) => (feed.title, feed.failures)), [("B2", 2), ("A", 0)])
    unwrap(save_quote(store, { symbol: "AAPL", price: 329.14, fetched_at: NOW }))
    assert_eq(load_quotes(store).AAPL.price, 329.14)
    let todo = { id: "t1", title: "ship", due: "2026-12-18", priority: "high", tags: ["work"], created_at: NOW, done_at: 0, link: "", url: "" }
    unwrap(save_todo(store, todo))
    assert_eq(load_todos(store), [todo])
    unwrap(delete_todo(store, "t1"))
    assert_eq(load_todos(store), [])
    unwrap(save_meta(store, "looked", #{ "hn": NOW }))
    assert_eq(load_meta(store, "looked").hn, NOW)
    assert_eq(load_meta(store, "missing"), ())
}

test "a reading round-trips by item and kind, and old ones are pruned" {
    let store = memory_store()
    let document = { blocks: [{ kind: "paragraph", text: "Hello" }], links: ["https://a.example/"] }
    unwrap(save_reading(store, "feed:1", "article", { document: document }, NOW - 20 * SECONDS_A_DAY))
    unwrap(save_reading(store, "hn:2", "discussion", { comments: [], story: () }, NOW))
    assert_eq(load_reading(store, "feed:1", "article").value.document.blocks[0].text, "Hello")
    assert_eq(load_reading(store, "feed:1", "discussion"), ())
    assert_eq(unwrap(prune_readings(store, NOW)), 1)
    assert_eq(load_reading(store, "feed:1", "article"), ())
    assert_eq(load_reading(store, "hn:2", "discussion").fetched_at, NOW)
}

test "removing a feed takes its unsaved entries with it" {
    let store = memory_store()
    let url = "https://a.example/rss"
    unwrap(save_feed(store, new_stored_feed({ url: url })))
    unwrap(save_items(store, [new_item({ id: `feed:${url}#1`, kind: "feed" }), new_item({ id: `feed:${url}#2`, kind: "feed", state: "saved" })]))
    unwrap(remove_feed(store, url))
    assert_eq(load_feeds(store), [])
    assert_eq(map(load_items(store), (item) => item.id), [`feed:${url}#2`])
}

test "the store is a file under OHMEN_HOME, and reopening keeps what was written" {
    let folder = fs.join([os.temp_dir(), "ohmen-store-test-" + to_string(os.pid())])
    os.set_env("OHMEN_HOME", folder)
    assert_eq(data_folder(), folder)
    let path = fs.join([folder, "ohmen.db"])
    let first_open = unwrap(open_store(path))
    unwrap(save_items(first_open, [story("a")]))
    db.close(first_open)
    let second_open = unwrap(open_store(path))
    assert_eq(len(load_items(second_open)), 1)
    db.close(second_open)
    fs.remove_dir_all(folder)
    os.remove_env("OHMEN_HOME")
}
