//! agents: what an AI agent can see and do through `ohmen mcp`, what it
//! is refused, and how an agent is set up. Everything is in a folder of
//! its own: no agent's real settings and no real store is touched.

use agents.activity { CHANGING_TOOLS, activity_folder, call_words, connected_words, read_activity }
use agents.presence { agent_in, keep_call }
use agents.command { read_arguments, run_agent_command, status_text }
use agents.connect { connect_agent, json_with_entry, known_agents, shell_word, toml_with_entry }
use agents.rules { NO_LIMITS, check_rules, narrowed, rules_now }
use agents.server { agent_server, guarded_handler, owner_token, token_path }
use agents.tools { plain }
use core.config { AGENT_PARTS }
use core.item { new_item }
use core.store { load_todos, open_store, save_items, save_meta, save_quote, save_reading }
use core.times { day_number_to_date, local_day_number }
use cli.boot { local_offset_seconds }
use mcp { call_tool, connect_memory, connect_stdio, close_client, list_tools, read_resource, MCP_VERSIONS_LEGACY }

let HOME = fs.join([os.temp_dir(), `ohmen-agents-${os.pid()}`])

// `check` with ohmen's home in a folder of its own and `settings` as its
// [mcp] section (`()` for no settings file).
fn with_home(name: String, settings: String | (), check: (String) -> Any) = {
    let home = fs.join([HOME, name])
    if fs.exists(home) => { unwrap(fs.remove_dir_all(home)) }
    unwrap(fs.create_dir_all(home))
    if settings != () => { unwrap(fs.write_file(fs.join([home, "config.toml"]), "[mcp]\n" + settings + "\n")) }
    let before = unwrap_or(os.get_env("OHMEN_HOME"), "")
    os.set_env("OHMEN_HOME", home)
    let outcome = attempt(() => check(home))
    os.set_env("OHMEN_HOME", before)
    unwrap(fs.remove_dir_all(home))
    unwrap(outcome)
}

fn settings_text(home: String, text: String) = unwrap(fs.write_file(fs.join([home, "config.toml"]), "[mcp]\n" + text + "\n"))
fn names_of(client) = map(unwrap(list_tools(client)), (tool) => tool.name)
fn asked(client, name, args) = unwrap(call_tool(client, name, args))
fn said(answer) = answer.content[0].text

test "the settings decide, and a command line only takes away" {
    let read_only = { access: "read", share: ["todos", "notes"] }
    assert_eq(narrowed(read_only, NO_LIMITS), read_only)
    assert_eq(narrowed({ access: "write", share: AGENT_PARTS }, { access: "read", share: ["news"] }), { access: "read", share: ["news"] })
    assert_eq(narrowed({ access: "off", share: [] }, NO_LIMITS), { access: "off", share: [] })
    assert(is_ok(check_rules(read_only, ["notes"], false)))
    assert(is_err(check_rules(read_only, ["notes"], true)))
    assert(is_err(check_rules(read_only, ["news"], false)))
    assert(is_err(check_rules({ access: "off", share: AGENT_PARTS }, ["news"], false)))
}

test "a settings file with a mistake shuts agents out, and names no setting" {
    with_home("wrong", "access = \"all\"", (home) => {
        let why = match rules_now(NO_LIMITS) { Err(words) => words, Ok(_) => "" }
        assert(str.contains(why, "mistake") && !str.contains(why, "access"), why)
    })
}

test "an agent adds, lists and finishes to-dos" {
    with_home("todos", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let added = asked(client, "add_todo", #{ "text": "call Ada tomorrow !high #work" }).structuredContent.added
        assert_eq((added.title, added.priority, added.tags), ("call Ada", "high", ["work"]))
        asked(client, "add_todo", #{ "text": "water plants every day" })
        assert_eq(asked(client, "list_todos", #{}).structuredContent.count, 2)
        assert(!(asked(client, "finish_todo", #{ "id": added.id }).isError ?? false))
        assert(asked(client, "finish_todo", #{ "id": added.id }).isError)
        assert(asked(client, "finish_todo", #{ "id": "todo:none" }).isError)
        assert_eq(map(asked(client, "list_todos", #{ "which": "done" }).structuredContent.todos, (todo) => todo.title), ["call Ada"])
        let daily = asked(client, "list_todos", #{}).structuredContent.todos[0]
        assert(asked(client, "finish_todo", #{ "id": daily.id }).structuredContent.comes_back_on != ())
        assert_eq(len(load_todos(store)), 3)
    })
}

test "an agent writes a note and adds to it, inside the notes folder, and can't replace it" {
    with_home("notes", (), (home) => {
        let client = connect_memory(agent_server(unwrap(open_store(":memory:")), NO_LIMITS))
        let note = asked(client, "write_note", #{ "title": "../../escape", "text": "one\u{202E}\u{0007}" }).structuredContent
        assert_eq(note.file, "escape.md")
        assert_eq(asked(client, "add_to_note", #{ "id": note.id, "text": "two" }).structuredContent.added, 3)
        assert_eq(asked(client, "read_note", #{ "id": note.id }).structuredContent.text, "one\n\ntwo")
        assert(asked(client, "read_note", #{ "id": "../config.toml" }).isError)
        assert(asked(client, "add_to_note", #{ "id": note.id, "text": str.repeat("x", 100001) }).isError)
        assert_eq(map(unwrap(fs.list_dir(home)), fs.basename), ["notes"])
    })
}

test "a story is read from what is kept, a part at a time, marked as a stranger's words" {
    with_home("story", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        unwrap(save_items(store, [new_item({ id: "hn:1", kind: "hn", title: "Pencils", url: "https://example.com/p", source: "hn", time: 1700000000, seen_at: 1700000000 })]))
        unwrap(save_reading(store, "hn:1", "article", { document: { blocks: [{ kind: "paragraph", text: str.repeat("a", 10005), depth: 0 }], links: [] } }, 1700000000))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let found = asked(client, "search", #{ "query": "pencils" }).structuredContent
        assert_eq(map(found.results, (each) => (each.kind, each.id)), [("story", "hn:1")])
        let page = asked(client, "read_item", #{ "id": "hn:1" }).structuredContent
        assert_eq((str.length(page.text), page.next_from, page.text_is), (10000, 10000, "the article"))
        assert(str.contains(page.about, "strangers"))
        let rest = asked(client, "read_item", #{ "id": "hn:1", "from": page.next_from }).structuredContent
        assert_eq((rest.text, rest.next_from), ("aaaaa", ()))
    })
}

test "comments are read as plain text, with each link's whole address" {
    with_home("comments", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        unwrap(save_items(store, [new_item({ id: "hn:2", kind: "hn", title: "Ask", url: "https://news.ycombinator.com/item?id=2", source: "hn", time: 1700000000, seen_at: 1700000000, summary: "I&#x27;m asking.<p>Twice." })]))
        let answer = "It&#x27;s <i>fine</i> [1].<p>[1] <a href=\"https:&#x2F;&#x2F;example.com&#x2F;a?b=1&amp;c=2\" rel=\"nofollow\">https:&#x2F;&#x2F;example.com&#x2F;a?...</a>"
        unwrap(save_reading(store, "hn:2", "discussion", { comments: [{ id: 3, author: "ada", time: 0, text: answer, depth: 1, replies: 0 }, { id: 4, author: "bo", time: 0, text: "Yes.<p>And no.", depth: 2, replies: 0 }] }, 1700000000))
        let read = asked(connect_memory(agent_server(store, NO_LIMITS)), "read_item", #{ "id": "hn:2" }).structuredContent
        assert_eq((read.text_is, read.text), ("the comments", "I'm asking.\n\nTwice.\n\n  ada: It's fine [1].\n  \n  [1] https://example.com/a?b=1&c=2\n\n    bo: Yes.\n    \n    And no."), read.text)
    })
}

test "search tells an article once, with its address, and each thing's own date" {
    with_home("found", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let carried = (id, source, address) => new_item({ id: id, kind: "headline", title: "Pencil exports rise", url: address, source: source, folder: "World", author: "Ada", time: 1700000000, seen_at: 1700000000 })
        unwrap(save_items(store, [
            carried("feed:a", "BBC World", "https://example.com/p?at_medium=RSS"),
            carried("feed:b", "BBC Business", "https://www.example.com/p"),
            carried("feed:c", "The Post", "https://post.example/p"),
        ]))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let headlines = asked(client, "search", #{ "query": "pencil" }).structuredContent.results
        assert_eq((len(headlines), len(filter(headlines, (each) => str.contains(each.url, "example.com/p")))), (2, 1))
        assert(!any(headlines, (each) => str.contains(each.source, "Ada") || str.contains(each.source, "World World")))
        assert_eq(headlines[0].published, "2023-11-14T22:13:20Z")
        asked(client, "add_todo", #{ "text": "sharpen it 2031-02-03" })
        let todo = asked(client, "search", #{ "query": "sharpen" }).structuredContent.results[0]
        assert_eq((todo.due, todo.is_done, todo.is_late, todo.when), ("2031-02-03", false, false, ()))
    })
}

test "one price is read by its symbol, and the brief's times are dates" {
    with_home("quote", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let now = time.now_ms() / 1000
        unwrap(save_quote(store, {
            symbol: "AAPL", name: "Apple Inc.", currency: "USD", exchange: "NasdaqGS", price: 342.01, previous_close: 337.76, open: 338.0, volume: 10, change: 4.25, change_percent: 1.258,
            day_high: 343.0, day_low: 337.0, year_high: 350.0, year_low: 200.0, market_state: "post", quote_time: 1700000000, fetched_at: now,
        }))
        unwrap(save_items(store, [new_item({ id: "feed:n", kind: "feed", title: "New", url: "https://example.com/n", source: "A feed", time: 1700000000, seen_at: now })]))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let quote = asked(client, "read_quote", #{ "symbol": " aapl " }).structuredContent
        assert_eq((quote.symbol, quote.name, quote.price, quote.as_of), ("AAPL", "Apple Inc.", 342.01, "2023-11-14T22:13:20Z"))
        assert(asked(client, "read_quote", #{ "symbol": "NONE" }).isError)
        let brief = asked(client, "brief", #{}).structuredContent
        assert_eq((brief.quotes[0].as_of, brief.entries[0].time), ("2023-11-14T22:13:20Z", "2023-11-14T22:13:20Z"))
    })
}

test "the news is read a section at a time" {
    with_home("sections", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let now = time.now_ms() / 1000
        let item = (id, kind, title, folder, age) => new_item({ id: id, kind: kind, title: title, url: "https://example.com/" + id, source: "From " + id, folder: folder, time: now - age, seen_at: now, score: age })
        unwrap(save_items(store, [
            item("h1", "headline", "Chip makers agree a standard for memory", "Tech", 60), item("h2", "headline", "Chip makers agree a memory standard", "Tech", 90), item("h3", "headline", "Rain in Lagos", "World", 60),
            item("f1", "feed", "One", "Blogs", 30), item("f2", "feed", "Two", "Blogs", 20), item("f3", "feed", "Three", "Tech", 10), item("f4", "feed", "A paper", "Research", 5),
            item("s1", "hn", "Low", "", 5), item("s2", "hn", "High", "", 50),
        ]))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let news = (args) => asked(client, "list_news", args).structuredContent
        let titles = (section) => map(news(#{ "section": section }).items, (each) => each.title)
        assert_eq(map(news(#{}).sections, (each) => (each.section, each.new_in_last_day)), [("Hacker News", 2), ("World", 1), ("Tech", 2), ("Business", 0), ("Science", 0), ("Feeds", 3), ("Blogs", 2), ("Research", 1), ("Tech feeds", 1)])
        let tech = news(#{ "section": "tech" })
        assert_eq((tech.count, len(tech.items[0].sources)), (1, 2))
        assert_eq((titles("hacker news"), titles("Feeds"), titles("Tech feeds")), (["High", "Low"], ["Three", "Two", "One"], ["Three"]))
        assert_eq((news(#{}).sections[5].note, news(#{ "section": "Feeds" }).note), ("Leaves out Research: it has its own section, and the brief counts it with the rest.", "Leaves out Research: it has its own section, and the brief counts it with the rest."))
        let page = news(#{ "section": "Feeds", "limit": 2 })
        assert_eq((page.next_from, map(news(#{ "section": "Feeds", "limit": 2, "from": page.next_from }).items, (each) => each.title)), (2, ["One"]))
        assert(str.contains(said(asked(client, "list_news", #{ "section": "Sport" })), "Hacker News, World"))
    })
}

test "what was saved is listed, a note on a passage only where notes are shared" {
    with_home("saved", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let item = (id, state) => new_item({ id: id, kind: "feed", title: id, url: "https://example.com/" + id, source: "A", time: 1700000000, seen_at: 1700000000, state: state })
        unwrap(save_items(store, [item("old", "saved"), item("new", "saved"), item("other", "read")]))
        unwrap(save_meta(store, "library", #{
            "old": { tags: ["ink"], highlights: [{ time: 1, text: "a passage", words: "mine" }], word_count: 1, finished_at: 5, saved_at: 1700000001 },
            "new": { tags: [], highlights: [], word_count: (), finished_at: 0, saved_at: 1700000002 },
        }))
        let saved = (limits, which) => asked(connect_memory(agent_server(store, limits)), "list_saved", #{ "which": which }).structuredContent.items
        assert_eq(map(saved(NO_LIMITS, "all"), (each) => each.title), ["new", "old"])
        assert_eq(map(saved(NO_LIMITS, "to_read"), (each) => each.title), ["new"])
        let finished = saved(NO_LIMITS, "finished")[0]
        assert_eq((finished.tags, finished.saved, finished.highlights[0].note), (["ink"], "2023-11-14T22:13:21Z", "mine"))
        assert_eq(saved({ ...NO_LIMITS, share: ["news"] }, "finished")[0].highlights[0].note, ())
    })
}

test "an article's numbered links come with their addresses" {
    with_home("links", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        unwrap(save_items(store, [new_item({ id: "hn:1", kind: "hn", title: "Pencils", url: "https://example.com/p", source: "hn", time: 1700000000, seen_at: 1700000000 })]))
        // the first number is cut in two by the end of the first part
        let words = str.repeat("a", 9998) + " [1] then more " + str.repeat("b", 100) + " [2]"
        unwrap(save_reading(store, "hn:1", "article", { document: { blocks: [{ kind: "paragraph", text: words }], links: ["https://one.example", "https://two.example"] } }, 1700000000))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let numbers = (from) => map(asked(client, "read_item", #{ "id": "hn:1", "from": from }).structuredContent.links, (link) => (link.number, link.url))
        assert_eq(numbers(0), [(1, "https://one.example")])
        assert_eq(numbers(10000), [(1, "https://one.example"), (2, "https://two.example")])
    })
}

test "a to-do is changed in part, and opened again" {
    with_home("change", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let told = shared.new([])
        let client = connect_memory(agent_server(store, NO_LIMITS, (tool, ok, about) => shared.swap(told, (all) => all + [(tool, ok, about)])))
        let id = asked(client, "add_todo", #{ "text": "call Ada 2031-02-03 !high #work" }).structuredContent.added.id
        let change = (args) => asked(client, "change_todo", map_set(args, "id", id))
        let renamed = change(#{ "title": "call  Grace" }).structuredContent
        assert_eq((renamed.changed.title, renamed.changed.due, renamed.changed.priority, renamed.changed.tags, renamed.was), ("call Grace", "2031-02-03", "high", ["work"], "call Ada 2031-02-03 !high #work"))
        assert_eq(last(shared.get(told)), ("change_todo", true, "call Grace"))
        assert_eq(change(#{ "day": "2031-02-04", "priority": "low" }).structuredContent.changed.due, "2031-02-04")
        assert_eq(change(#{ "day": "every mon" }).structuredContent.changed.repeats, "every mon")
        assert_eq(change(#{ "day": "2031-02-05" }).structuredContent.changed.repeats, "every mon")
        let someday = change(#{ "day": "someday" }).structuredContent.changed
        assert_eq((someday.due, someday.repeats), ("", ""))
        for wrong in [#{}, #{ "day": "whenever" }, #{ "day": "fri !high" }, #{ "day": "#work" }] { assert(change(wrong).isError, show(wrong)) }
        assert(asked(client, "reopen_todo", #{ "id": id }).isError)
        asked(client, "finish_todo", #{ "id": id })
        assert(change(#{ "title": "x" }).isError)
        assert_eq(asked(client, "reopen_todo", #{ "id": id }).structuredContent.reopened.is_done, false)
        assert_eq(last(shared.get(told)), ("reopen_todo", true, "call Grace"))
        // one that repeats has left its next one: only that goes on
        let daily = asked(client, "add_todo", #{ "text": "water plants every day" }).structuredContent.added
        let next_day = asked(client, "finish_todo", #{ "id": daily.id }).structuredContent.comes_back_on
        let again = asked(client, "reopen_todo", #{ "id": daily.id }).structuredContent
        assert_eq((again.reopened.repeats, again.goes_on_repeating.due), ("", next_day))
    })
}

test "meetings are for agents only once the settings share them" {
    with_home("meetings", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let now = time.now_ms() / 1000
        let today = local_day_number(now, local_offset_seconds())
        let meeting = (id, day, all_day) => { id: id, title: id, start: if all_day => day * 86400 else => now + (day - today) * 86400 + 60, end: if all_day => (day + 2) * 86400 else => now + (day - today) * 86400 + 120, all_day: all_day, day: day, location: "Room", link: "", calendar: "Work" }
        unwrap(save_meta(store, "meetings", [meeting("gone", today - 3, false), meeting("trip", today - 1, true), meeting("later", today + 3, false), meeting("far", today + 20, true)]))
        let closed = connect_memory(agent_server(store, NO_LIMITS))
        assert(!contains(names_of(closed), "list_meetings"))
        assert_eq(asked(closed, "brief", #{}).structuredContent.meetings_today, ())
        settings_text(home, "share = [\"meetings\"]")
        let client = connect_memory(agent_server(store, NO_LIMITS))
        assert_eq(names_of(client), ["brief", "list_meetings"])
        assert_eq(map(asked(client, "brief", #{}).structuredContent.meetings_today, (each) => (each.title, each.time, each.days)), [("trip", "all day", 2)])
        assert_eq(map(asked(client, "list_meetings", #{}).structuredContent.meetings, (each) => each.title), ["trip", "later"])
        assert_eq(asked(client, "list_meetings", #{ "days": 30 }).structuredContent.meetings[2].day, day_number_to_date(today + 20))
    })
}

test "what is not shared is not offered, not found and not in the brief" {
    with_home("share", "share = [\"news\"]", (home) => {
        let store = unwrap(open_store(":memory:"))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        assert_eq(names_of(client), ["brief", "search", "read_item", "list_news", "list_saved"])
        assert_eq(asked(client, "brief", #{}).structuredContent.todos_today, ())
        assert_eq(asked(client, "search", #{ "query": "any", "kind": "todo" }).structuredContent.results, [])
        assert(is_err(read_resource(client, "ohmen://todos")))
    })
}

test "read only offers no change, and a change of the settings holds at once" {
    with_home("rules", "access = \"write\"", (home) => {
        let store = unwrap(open_store(":memory:"))
        let limited = connect_memory(agent_server(store, { ...NO_LIMITS, access: "read" }))
        assert(!any(names_of(limited), (name) => contains(CHANGING_TOOLS, name)))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        asked(client, "add_todo", #{ "text": "one" })
        settings_text(home, "access = \"read\"")
        assert(str.contains(said(asked(client, "add_todo", #{ "text": "two" })), "change nothing"))
        settings_text(home, "access = \"off\"")
        assert(asked(client, "list_todos", #{}).isError)
        assert_eq(len(load_todos(store)), 1)
    })
}

test "an agent that goes round in circles is stopped" {
    with_home("circles", (), (home) => {
        let store = unwrap(open_store(":memory:"))
        let client = connect_memory(agent_server(store, NO_LIMITS))
        let answers = map(0..32, (index) => asked(client, "add_todo", #{ "text": `number ${index}` }).isError ?? false)
        assert_eq((len(filter(answers, (failed) => failed)), len(load_todos(store))), (2, 30))
    })
}

test "characters nobody sees are taken out" {
    assert_eq(plain("a\u{0000}b\u{001B}[31mc\u{202E}d\u{2066}e\u{E0041}f\tg\nh"), "ab[31mcdef\tg\nh")
    assert_eq(plain("naïve 👩‍👩‍👧 — ok"), "naïve 👩‍👩‍👧 — ok")
}

test "every tool says plainly what it takes and does" {
    with_home("schemas", (), (home) => {
        for tool in unwrap(list_tools(connect_memory(agent_server(unwrap(open_store(":memory:")), NO_LIMITS)))) {
            assert_eq(tool.inputSchema.type, "object")
            assert(unwrap(re.is_match("^[a-z_]{1,40}$", tool.name)), tool.name)
            assert(tool.annotations.readOnlyHint != () && tool.annotations.destructiveHint == (tool.name == "change_todo"), tool.name)
            for name in map_keys(tool.inputSchema.properties) {
                let field = map_get(tool.inputSchema.properties, name)
                assert(contains(["string", "integer"], field.type) && field.description != (), `${tool.name}.${name}`)
            }
        }
    })
}

// ── the program itself ──────────────────────────────────────────────

fn initialized(server, version) = {
    let answer = guarded_handler(server, 7341, "secret")(request_of("secret", "localhost:7341", #{ "jsonrpc": "2.0", "id": 1, "method": "initialize", "params": #{ "protocolVersion": version, "capabilities": #{}, "clientInfo": #{ "name": "t", "version": "1" } } }))
    unwrap(json.parse(answer.body)).result
}

fn request_of(token, host, message) = {
    method: "POST", path: "/mcp", query: #{}, body: unwrap(json.stringify(message)),
    headers: #{ "host": host, "authorization": "Bearer " + token, "content-type": "application/json", "accept": "application/json, text/event-stream" },
}

test "ohmen mcp answers over its input and output, in every revision an agent may ask for" {
    with_home("stdio", (), (home) => {
        for version in MCP_VERSIONS_LEGACY {
            let answer = initialized(agent_server(unwrap(open_store(":memory:")), NO_LIMITS), version)
            assert_eq(answer.protocolVersion, version)
        }
        let client = unwrap(connect_stdio([unwrap(os.exe_path()), unwrap(fs.real_path("main.ol")), "mcp", "--share", "todos"]))
        assert_eq(names_of(client), ["brief", "search", "list_todos", "add_todo", "finish_todo", "reopen_todo", "change_todo"])
        assert_eq(asked(client, "add_todo", #{ "text": "from outside" }).structuredContent.added.title, "from outside")
        // it shows while it lasts, and what it did stays
        let now = time.now_ms() / 1000
        let during = read_activity(activity_folder(), now, 5)
        assert_eq((len(during.connected), map(during.calls, (call) => (call.tool, call.ok, call.about))), (1, [("add_todo", true, "from outside")]))
        close_client(client)
        let until = time.now_ms() + 3000
        while len(read_activity(activity_folder(), now, 5).connected) > 0 && time.now_ms() < until { time.sleep(20) }
        let after = read_activity(activity_folder(), now, 5)
        assert_eq((len(after.connected), len(after.calls)), (0, 1))
    })
}

test "the address answers this machine and the token only" {
    with_home("address", (), (home) => {
        let handler = guarded_handler(agent_server(unwrap(open_store(":memory:")), NO_LIMITS), 7341, "secret")
        let ping = #{ "jsonrpc": "2.0", "id": 1, "method": "ping" }
        assert_eq(handler(request_of("secret", "evil.test:7341", ping)).status, 403)
        assert_eq(handler(request_of("wrong", "localhost:7341", ping)).status, 401)
        let foreign = request_of("secret", "localhost:7341", ping)
        assert_eq(handler({ ...foreign, headers: map_set(foreign.headers, "origin", "https://evil.test") }).status, 403)
        assert_eq(handler({ ...foreign, headers: map_remove(foreign.headers, "authorization") }).status, 401)
    })
}

test "the token is kept in a file only its owner reads, until a new one is asked for" {
    with_home("token", (), (home) => {
        let token = unwrap(owner_token())
        assert_eq(str.length(token), 64)
        assert_eq(unwrap(owner_token()), token)
        assert(str.starts_with(unwrap(os.exec(["ls", "-l", token_path()])).stdout, "-rw-------"))
        assert(unwrap(owner_token(true)) != token)
    })
}

// ── what shows of it ────────────────────────────────────────────────

test "each use is told, with what a change was to and what was refused" {
    with_home("record", "access = \"read\"", (home) => {
        let told = shared.new([])
        let client = connect_memory(agent_server(unwrap(open_store(":memory:")), NO_LIMITS, (tool, ok, about) => shared.swap(told, (all) => all + [(tool, ok, about)])))
        asked(client, "list_notes", #{})
        asked(client, "search", #{ "query": "secret words" })
        settings_text(home, "access = \"off\"")
        asked(client, "brief", #{})
        assert_eq(shared.get(told), [("list_notes", true, ""), ("search", true, ""), ("brief", false, "")])
    })
}

test "the activity says who is here, and leaves out a program that is gone" {
    with_home("activity", (), (home) => {
        let folder = activity_folder()
        assert_eq(read_activity(folder, 1000, 5), { connected: [], calls: [] })
        assert(str.contains(status_text(1000), "No agent has used ohmen yet"))
        unwrap(fs.create_dir_all(folder))
        let write = (name, seen_at) => unwrap(fs.write_file(fs.join([folder, name + ".json"]), unwrap(json.stringify({ who: name, access: "write", started_at: 900, seen_at: seen_at }))))
        write("Codex", 995)
        write("Cursor", 900)
        unwrap(fs.write_file(fs.join([folder, "half.json"]), "{\"who\":"))
        keep_call(folder, { who: "Codex", tool: "add_todo", ok: true, about: "call Ada", at_ms: 990000 })
        let read = read_activity(folder, 1000, 5)
        assert_eq(map(read.connected, (each) => each.who), ["Codex"])
        assert_eq(connected_words(read.connected), "Codex connected")
        assert_eq(map(read.calls, call_words), ["Codex added a to-do: call Ada"])
        assert(str.contains(status_text(1000), "● Codex"), status_text(1000))
    })
}

test "an agent is known by the program that started ohmen" {
    let above = (program) => agent_in(`  1     0 /sbin/launchd${"\n"} 10     1 ${program}${"\n"} 11    10 /bin/sh${"\n"} 12    11 olang`, 12)
    assert_eq(above("/Applications/Claude.app/Contents/Helpers/disclaimer"), "Claude Desktop")
    assert_eq(above("/Users/ada/Library/Application Support/Claude/claude-code/2.1/claude.app/Contents/MacOS/claude"), "Claude Code")
    assert_eq(above("claude"), "Claude Code")
    assert_eq(above("/opt/homebrew/bin/codex"), "Codex")
    assert_eq(above("/Applications/Cursor.app/Contents/MacOS/Cursor"), "Cursor")
    assert_eq(above("node"), "An agent")
}

// ── setting up an agent ─────────────────────────────────────────────

let START = { program: "/opt/ohmen", arguments: ["mcp"], environment: #{ "OHMEN_HOME": "/a b" } }

fn agent_named(home, name) = first(filter(known_agents(home), (agent) => agent.name == name))

test "an agent's JSON settings keep everything else, and a copy" {
    with_home("json", (), (home) => {
        let agent = agent_named(home, "cursor")
        assert_eq(connect_agent(agent, START, 7341, false)[0], 1)
        assert(!fs.exists(agent.file))
        unwrap(fs.create_dir_all(fs.dirname(agent.file)))
        let before = "{\"theme\": \"dark\", \"mcpServers\": {\"other\": {\"command\": \"x\"}}}"
        unwrap(fs.write_file(agent.file, before))
        assert_eq(connect_agent(agent, START, 7341, true)[0], 0)
        assert_eq(unwrap(fs.read_file(agent.file)), before)
        assert_eq(connect_agent(agent, START, 7341, false)[0], 0)
        let after = unwrap(json.parse(unwrap(fs.read_file(agent.file))))
        assert_eq((after.theme, after.mcpServers.other.command, after.mcpServers.ohmen.command, after.mcpServers.ohmen.env.OHMEN_HOME), ("dark", "x", "/opt/ohmen", "/a b"))
        assert_eq(unwrap(fs.read_file(agent.file + ".before-ohmen")), before)
    })
    assert(is_err(json_with_entry("// mine\n{}", "mcpServers", #{})))
    assert(is_err(json_with_entry("[1]", "mcpServers", #{})))
}

test "Codex's settings keep their words, and one entry of ohmen's" {
    let before = "# mine\nmodel = \"x\"\n\n[mcp_servers.ohmen]\ncommand = \"old\"\n\n[mcp_servers.ohmen.env]\nA = \"b\"\n\n[mcp_servers.other]\ncommand = \"y\" # kept\n"
    let after = unwrap(toml_with_entry(before, "mcp_servers", START))
    assert(str.starts_with(after, "# mine\nmodel = \"x\"\n\n[mcp_servers.other]\ncommand = \"y\" # kept\n"), after)
    let read = unwrap(toml.parse(after)).mcp_servers
    assert_eq((read.ohmen.command, read.ohmen.args, read.ohmen.env), ("/opt/ohmen", ["mcp"], { OHMEN_HOME: "/a b" }))
    assert_eq(unwrap(toml_with_entry(after, "mcp_servers", START)), after)
    assert(is_err(toml_with_entry("a = ", "mcp_servers", START)))
}

test "every agent's way is shown without changing anything" {
    for agent in known_agents("/nowhere") {
        let (code, words) = connect_agent(agent, START, 7341, true)
        assert_eq(code, 0)
        assert(str.contains(words, if agent.name == "joule" => "http://localhost:7341/mcp" else => "/opt/ohmen"), words)
    }
    assert_eq(map(["plain", "a b", "it's"], shell_word), ["plain", "'a b'", "'it'\\''s'"])
}

test "the command line's words are read, and an unknown one is refused" {
    assert_eq(unwrap(read_arguments(["connect", "codex", "--read-only", "--share", "notes,todos"])).limits, { access: "read", share: ["todos", "notes"] })
    assert(is_err(read_arguments(["--share", "all"])))
    assert(is_err(read_arguments(["--write"])))
    assert_eq(run_agent_command(["connect", "nobody"])[0], 2)
}
