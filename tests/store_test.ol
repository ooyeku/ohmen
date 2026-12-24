//! The store: items keep the reader's state over a fresh fetch, lists,
//! feeds with their validators, quotes, to-dos, settings, readings,
//! pruning, and a file on disk under OHMEN_HOME.
use core.store { open_store, load_items, load_items_without_summaries, load_summary, save_items, save_item_states, prune_items, load_lists, save_list, load_feeds, save_feed, save_refresh, remove_feed, STORE_IS_BUSY, new_stored_feed, load_quotes, save_quote, load_todos, save_todo, delete_todo, load_meta, save_meta, load_reading, save_reading, prune_readings, data_folder, search_candidates }
use core.search { parse_search, fts_expression, ranked, grouped, lit_ranges, match_score }
use core.item { new_item }
use core.notes { new_note, note_text, with_text, title_of, file_name_for, note_with_id, notes_about }
use core.note_files { save_note, sync_notes, delete_note_file, move_old_notes }
use core.tables { TABLES }
use orm { sqlite_repo, check_drift }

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
    let todo = { id: "t1", title: "ship", due: "2026-12-18", priority: "high", tags: ["work"], created_at: NOW, done_at: 0, link: "", url: "", notes: ["ask Ada first"], repeat: "" }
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

// Two connections to one file, as two ohmens open at once have.
fn with_two_windows(name: String, work) = {
    let folder = fs.join([os.temp_dir(), `ohmen-${name}-${os.pid()}`])
    let path = fs.join([folder, "ohmen.db"])
    let first_window = unwrap(open_store(path))
    let second_window = unwrap(open_store(path))
    work(first_window, second_window)
    unwrap(db.close(first_window))
    unwrap(db.close(second_window))
    unwrap(fs.remove_dir_all(folder))
}

test "two windows keep their feeds at the same time, and neither is refused" {
    with_two_windows("two-windows", (first_window, second_window) => {
        let answers = flatten(par_map([("a", first_window), ("b", second_window)], ((name, store)) =>
            map(range(0, 1500), (turn) => save_feed(store, new_stored_feed({ url: `https://${name}.example/${turn % 50}`, failures: turn })))))
        assert_eq(col.unique(filter(answers, is_err)), [])
        assert_eq(len(load_feeds(first_window)), 100)
    })
}

test "a refresh is kept whole or not at all, so no feed has a new ETag without its entries" {
    let store = memory_store()
    let feed = new_stored_feed({ url: "https://a.example/rss", etag: "old" })
    unwrap(save_feed(store, feed))
    unwrap(db.execute(store, "CREATE TRIGGER refuse BEFORE INSERT ON items BEGIN SELECT RAISE(ABORT, 'refused'); END"))
    assert(is_err(save_refresh(store, [{ ...feed, etag: "new" }], [story("a")])))
    assert_eq(load_feeds(store)[0].etag, "old")
    unwrap(db.execute(store, "DROP TRIGGER refuse"))
    unwrap(save_refresh(store, [{ ...feed, etag: "new" }], [story("a")]))
    assert_eq((load_feeds(store)[0].etag, len(load_items(store))), ("new", 1))
}

test "a store held by another ohmen says so in plain words" {
    with_two_windows("busy", (first_window, second_window) => {
        unwrap(db.query(second_window, "PRAGMA busy_timeout = 1"))
        unwrap(db.execute(first_window, "BEGIN IMMEDIATE"))
        assert_eq(save_feed(second_window, new_stored_feed({ url: "https://a.example/rss" })), Err(STORE_IS_BUSY))
        unwrap(db.execute(first_window, "ROLLBACK"))
        unwrap(save_feed(second_window, new_stored_feed({ url: "https://a.example/rss" })))
    })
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
    unwrap(save_todo(store, { id: "t1", title: "Read the compiler book", due: "", priority: "", tags: [], created_at: NOW, done_at: 0, link: "", url: "", notes: [], repeat: "" }))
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

// ── the notebook ────────────────────────────────────────────────────

fn notes_home(name) = fs.join([os.temp_dir(), `ohmen_notes_${name}_${os.pid()}_${time.now_ms()}`])

test "a note's file reads back as the note, with another program's lines kept" {
    let plain = new_note({ title: "Groceries", body: "- milk\n\n- bread\n" })
    assert_eq(note_text(plain), "# Groceries\n\n- milk\n\n- bread\n\n")
    for body in ["", "one", "\nstarts blank", "ends\n", "# not a title\n---\nx: y"] {
        let note = new_note({ title: "T", body: body, is_pinned: true, link: "symbol:BTC-USD", url: "https://a.example/?x=1:2", about: NOW, price: 12.5, extra: "tags: [a, b]\n  - deep" })
        assert_eq(with_text(new_note({}), note_text(note)), note)
    }
    let outside = with_text(new_note({ file: "From Elsewhere.md" }), "just text\r\nmore")
    assert_eq((outside.title, outside.body), ("From Elsewhere", "just text\nmore"))
    let titled = with_text(new_note({ file: "x.md" }), "---\ntitle: \"Named: there\"\ntags: a\n---\ntext\n")
    assert_eq((titled.title, titled.extra, titled.body), ("Named: there", "tags: a", "text"))
    assert_eq(title_of(new_note({ body: "\n- [ ] ring the bank\nmore" })), "ring the bank")
    assert_eq(file_name_for("Héllo, World!", ["héllo-world.md"]), "héllo-world-2.md")
    assert_eq(file_name_for("?!", []), "note.md")
}

test "notes are files: written, renamed, read when another program changes them, and deleted to .deleted" {
    let (store, folder) = (memory_store(), notes_home("files"))
    let first_note = unwrap(save_note(store, folder, new_note({ id: "a", title: "Plans", body: "ship it", created_at: NOW, edited_at: NOW })))
    assert_eq(first_note.file, "plans.md")
    assert_eq(unwrap(save_note(store, folder, new_note({ id: "b", title: "Plans" }))).file, "plans-2.md")
    let renamed = unwrap(save_note(store, folder, { ...first_note, title: "Big plans" }, true))
    assert_eq(sort(map(unwrap(fs.list_dir(folder)), fs.basename)), ["big-plans.md", "plans-2.md"])
    // `/` finds a note by its title and its text
    assert_eq(map(search_candidates(store, "ship", fts_expression("ship"), 5), (found) => (found.kind, found.ref)), [("note", "a")])
    // another program's file, and its change to one of ours
    unwrap(fs.write_file(fs.join([folder, "outside.md"]), "# From outside\n\nhello\n"))
    unwrap(fs.write_file(fs.join([folder, "big-plans.md"]), "# Big plans\n\nchanged elsewhere\n"))
    let synced = unwrap(sync_notes(store, folder))
    assert_eq(sort(map(synced, (note) => note.title)), ["Big plans", "From outside", "Plans"])
    assert_eq(note_with_id(synced, "a").body, "changed elsewhere")
    assert_eq(unwrap(sync_notes(store, folder)), synced)
    // written over without having been read: the other words are kept beside
    unwrap(save_note(store, folder, { ...renamed, body: "mine" }))
    let both = unwrap(sync_notes(store, folder))
    assert_eq(note_with_id(both, "a").body, "mine")
    assert(any(both, (note) => note.title == "Big plans (other copy)" && note.body == "changed elsewhere"))
    unwrap(delete_note_file(store, folder, note_with_id(both, "a")))
    assert(fs.exists(fs.join([folder, ".deleted", "big-plans.md"])))
    assert(!any(unwrap(sync_notes(store, folder)), (note) => note.id == "a"))
    assert_eq(search_candidates(store, "mine", fts_expression("mine"), 5), [])
    // the whole folder gone: it is made again
    let before = unwrap(sync_notes(store, folder))
    fs.remove_dir_all(folder)
    assert_eq(sort(map(unwrap(sync_notes(store, folder)), (note) => note.title)), sort(map(before, (note) => note.title)))
    fs.remove_dir_all(folder)
}

test "the notes on symbols and topics move to the notebook once, and the old ones stay" {
    let (store, folder) = (memory_store(), notes_home("moved"))
    let long = str.repeat("a long thought ", 12) + "ends"
    let symbol_notes = #{ "AAPL": [{ time: NOW, price: 190.5, words: "trimmed" }, { time: NOW - 5, price: 180.0, words: long }] }
    unwrap(save_meta(store, "market_notes", symbol_notes))
    unwrap(save_meta(store, "topic_notes", #{ "Chips": [{ time: NOW, words: "watch capex" }] }))
    assert_eq(unwrap(move_old_notes(store, folder)), 3)
    let notes = unwrap(sync_notes(store, folder))
    let about_apple = notes_about(notes, "symbol:AAPL")
    assert_eq(map(about_apple, (note) => (note.about, note.price)), [(NOW, 190.5), (NOW - 5, 180.0)])
    assert_eq((about_apple[0].title, about_apple[0].body, about_apple[0].edited_at), ("trimmed", "", NOW))
    assert_eq(about_apple[1].body, long)
    assert_eq(map(notes_about(notes, "topic:Chips"), (note) => note.title), ["watch capex"])
    assert_eq(load_meta(store, "market_notes"), symbol_notes)
    // one deleted since does not come back; one an older ohmen adds later is moved
    unwrap(delete_note_file(store, folder, about_apple[0]))
    unwrap(save_meta(store, "topic_notes", #{ "Chips": [{ time: NOW, words: "watch capex" }, { time: NOW + 9, words: "later" }] }))
    assert_eq(unwrap(move_old_notes(store, folder)), 1)
    assert_eq(len(unwrap(sync_notes(store, folder))), 3)
    fs.remove_dir_all(folder)
}

test "the migrations make the tables core/tables.ol declares" {
    let differences = unwrap(check_drift(sqlite_repo(memory_store()), TABLES))
    assert_eq(filter(differences, (each) => each.kind != "extra_table"), [])
}

test "one to-do or setting that is not JSON leaves the others" {
    let store = memory_store()
    unwrap(db.execute(store, "INSERT INTO todos (id, title, due, priority, tags, created_at, done_at, link, url) VALUES ('bad', 'x', '', 'normal', 'not json', 1, 0, '', '')"))
    assert_eq(load_todos(store)[0].tags, [])
    unwrap(db.execute(store, "INSERT INTO meta (key, value) VALUES ('bad', 'not json')"))
    assert_eq(load_meta(store, "bad"), ())
    unwrap(save_meta(store, "word", "plain"))
    assert_eq(load_meta(store, "word"), "plain")
}
