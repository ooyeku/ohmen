//! The store: items keep the reader's state over a fresh fetch, lists,
//! feeds with their validators, quotes, to-dos, settings, readings,
//! pruning, and a file on disk under OHMEN_HOME.
use core.store { open_store, load_items, load_items_without_summaries, load_summary, save_items, save_item_states, prune_items, load_lists, save_list, load_feeds, save_feed, remove_feed, new_stored_feed, load_quotes, save_quote, load_todos, save_todo, delete_todo, load_meta, save_meta, load_reading, save_reading, prune_readings, data_folder, search_candidates }
use core.search { parse_search, fts_expression, ranked, grouped, lit_ranges, match_score }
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
    unwrap(save_items(store, [story("paper", { folder: "Research", time: NOW - 8 * 86400, seen_at: NOW - 8 * 86400 })]))
    unwrap(prune_items(store, NOW))
    assert(!any(load_items(store), (item) => item.id == "paper"))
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
    let todo = { id: "t1", title: "ship", due: "2026-12-18", priority: "high", tags: ["work"], created_at: NOW, done_at: 0, link: "", url: "", notes: ["ask Ada first"] }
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

// What the search index finds for `text`, ranked.
fn found(store, text) = {
    let query = parse_search(text)
    ranked(search_candidates(store, query.words, fts_expression(query.words), 200), query, 20)
}

test "search finds stories, to-dos and symbols as they are written, a typo too, and forgets what is gone" {
    let store = memory_store()
    unwrap(save_items(store, [story("1", { title: "A compiler in a weekend" }), story("2", { title: "Gardening notes", state: "saved" }), story("3", { kind: "headline", title: "Markets rally on rates" })]))
    unwrap(save_todo(store, { id: "t1", title: "Read the compiler book", due: "", priority: "", tags: [], created_at: NOW, done_at: 0, link: "", url: "", notes: [] }))
    unwrap(save_quote(store, { symbol: "AAPL", name: "Apple Inc.", currency: "USD", exchange: "NASDAQ", price: 1.0, previous_close: 1.0, open: 1.0, volume: 1, fetched_at: NOW }))
    let compiler = found(store, "compiler")
    assert_eq(map(compiler, (each) => each.candidate.ref), ["1", "t1"])
    assert_eq(map(found(store, "complier"), (each) => each.candidate.ref), ["1", "t1"])
    assert_eq(map(found(store, "todo: compiler"), (each) => each.candidate.ref), ["t1"])
    assert_eq(map(found(store, "$apple"), (each) => each.candidate.ref), ["AAPL"])
    assert_eq(map(found(store, "ap"), (each) => each.candidate.ref), ["AAPL"])
    assert_eq(map(grouped(found(store, "gardening"), 5), (group) => group[0]), ["Saved"])
    unwrap(save_items(store, [story("1", { title: "A parser in a weekend" })]))
    assert_eq(map(found(store, "compiler"), (each) => each.candidate.ref), ["t1"])
    unwrap(delete_todo(store, "t1"))
    assert_eq(found(store, "compiler"), [])
}

test "a match lights the runs of the title the query holds" {
    assert_eq(lit_ranges("A compiler in a weekend", "compiler"), [(2, 10)])
    assert_eq(lit_ranges("A compiler in a weekend", "complier"), [(2, 10)])
    assert_eq(lit_ranges("Apple Inc.", "ap"), [(0, 2)])
    assert(match_score({ kind: "hn", ref: "1", title: "A compiler", words: "", state: "", time: 0 }, "compiler") > match_score({ kind: "hn", ref: "1", title: "A complier", words: "", state: "", time: 0 }, "compiler"))
    assert_eq(match_score({ kind: "hn", ref: "1", title: "Gardening", words: "", state: "", time: 0 }, "compiler"), 0.0)
}

test "what is saved keeps its text, and is loaded before anything newer" {
    let store = memory_store()
    let saved = new_item({ id: "feed:a#1", title: "Kept", state: "saved", time: 10, seen_at: 10 })
    let newer = new_item({ id: "feed:a#2", title: "Newer", state: "read", time: 900, seen_at: 900 })
    unwrap(save_items(store, [saved, newer]))
    for item in [saved, newer] { unwrap(save_reading(store, item.id, "article", { document: { blocks: [], links: [] } }, 1000)) }
    unwrap(prune_readings(store, 1000 + 86400 * 400))
    assert(load_reading(store, saved.id, "article") != () && load_reading(store, newer.id, "article") == ())
    assert_eq(map(load_items_without_summaries(store, 1), (item) => item.id), [saved.id])
}
