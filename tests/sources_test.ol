//! The fetchers, with a `get` that answers from fixtures: a Hacker News
//! tab into the store, a discussion a level at a time, feeds with their
//! validators and failures, quotes. No network.
use sources.hacker_news { fetch_hn_tab, fetch_discussion, fetch_hn_search }
use sources.feeds { fetch_feed, refresh_feeds, fetch_article }
use sources.markets { fetch_quotes, fetch_weather, fetch_symbol_search }
use core.store { open_store, load_items, load_lists, load_feeds, new_stored_feed, load_quotes }

let FIXTURES = "tests/fixtures/"
let NOW = 1797355673
let FEED_URL = "https://lamplight.example/rss"

fn fixture(name) = unwrap(fs.read_file(FIXTURES + name))
fn ok_response(body, headers = #{}) = Ok({ status: 200, body: body, headers: headers })

// Hacker News as recorded: a list of three ids, each a story.
fn hn_get(url, headers) =
    if str.ends_with(url, "topstories.json") => ok_response("[8863, 8864, 8865]")
    else if str.contains(url, "/item/8863.json") => ok_response(fixture("hn_item_story.json"))
    else if str.contains(url, "/item/8864.json") => ok_response("{\"id\": 8864, \"type\": \"story\", \"title\": \"Second\", \"score\": 5, \"time\": 1797350000, \"kids\": [9001]}")
    else if str.contains(url, "/item/8865.json") => Err("timed out")
    else if str.contains(url, "/item/9001.json") => ok_response("{\"id\": 9001, \"type\": \"comment\", \"by\": \"ada\", \"text\": \"Nice\", \"time\": 1797350100, \"kids\": [9002]}")
    else if str.contains(url, "/item/9002.json") => ok_response("{\"id\": 9002, \"type\": \"comment\", \"by\": \"bo\", \"text\": \"Agreed\", \"time\": 1797350200}")
    else if str.contains(url, "hn.algolia.com") => ok_response(fixture("hn_algolia_search.json"))
    else => Ok({ status: 404, body: "", headers: #{} })

test "a tab's stories are fetched, kept with the list, and one that fails is skipped" {
    let store = unwrap(open_store(":memory:"))
    let answer = unwrap(fetch_hn_tab(store, hn_get, "top", 30, NOW))
    assert_eq(answer.ids, [8863, 8864, 8865])
    assert_eq(map(answer.stories, (story) => story.id), ["hn:8863", "hn:8864"])
    assert_eq(len(load_items(store)), 2)
    assert_eq(load_lists(store).top.ids, [8863, 8864, 8865])
}

test "without Algolia, a discussion comes a level at a time and flattens" {
    let answer = unwrap(fetch_discussion(hn_get, 8864))
    assert_eq(map(answer.comments, (comment) => (comment.author, comment.depth)), [("ada", 0), ("bo", 1)])
    assert(is_err(fetch_discussion(hn_get, 1)))
}

// Algolia's whole thread for story 8864, oldest first, beside a story
// that ranks its replies the other way round.
let ALGOLIA_THREAD = "{\"id\": 8864, \"author\": \"pg\", \"children\": [" +
    "{\"id\": 9001, \"author\": \"ada\", \"text\": \"Nice\", \"created_at_i\": 1797350100, \"children\": [{\"id\": 9002, \"author\": \"bo\", \"text\": \"Agreed\", \"created_at_i\": 1797350200, \"children\": []}]}," +
    "{\"id\": 9003, \"author\": \"cy\", \"text\": \"Later\", \"created_at_i\": 1797350300, \"children\": []}," +
    "{\"id\": 9004, \"author\": null, \"text\": null, \"created_at_i\": 1797350400, \"children\": []}]}"

fn thread_get(url, headers) =
    if str.contains(url, "/item/8864.json") => ok_response("{\"id\": 8864, \"type\": \"story\", \"title\": \"Second\", \"kids\": [9003, 9001, 9004]}")
    else if str.contains(url, "hn.algolia.com/api/v1/items/8864") => ok_response(ALGOLIA_THREAD)
    else => hn_get(url, headers)

test "a discussion comes whole from Algolia in the order Hacker News ranks it" {
    let answer = unwrap(fetch_discussion(thread_get, 8864))
    assert_eq(map(answer.comments, (comment) => (comment.author, comment.depth, comment.replies)), [("cy", 0, 0), ("ada", 0, 1), ("bo", 1, 0)])
    assert_eq(answer.story.title, "Second")
}

test "a search answers stories from Algolia" {
    assert(len(unwrap(fetch_hn_search(hn_get, "sqlite", NOW)).stories) > 0)
}

test "a symbol search answers Yahoo's matches, futures left out" {
    let search_get = (url, headers) => if str.contains(url, "finance/search?q=apple") => ok_response(fixture("yahoo_search_apple.json")) else => Ok({ status: 500, body: "", headers: #{} })
    let found = unwrap(fetch_symbol_search(search_get, "apple"))
    assert_eq(found.matches[0], { symbol: "AAPL", name: "Apple Inc.", exchange: "NASDAQ", kind: "Equity" })
    assert(!any(found.matches, (match_found) => str.ends_with(match_found.symbol, "=F")))
    assert(is_err(fetch_symbol_search(search_get, "pear")))
}

test "a feed's entries take its title and folder; its validators are kept" {
    let get = (url, headers) => ok_response(fixture("rss.xml"), #{ "etag": "\"v1\"", "last-modified": "Tue, 15 Dec 2026 14:05:00 GMT" })
    let answer = fetch_feed(get, new_stored_feed({ url: FEED_URL, folder: "Blogs" }), 1800, NOW)
    assert_eq(answer.outcome, "new")
    assert_eq(answer.feed.title, "Lamplight Notes")
    assert_eq(answer.feed.etag, "\"v1\"")
    assert(answer.feed.next_at > NOW + 1700)
    assert_eq(answer.items[0].source, "Lamplight Notes")
    assert_eq(answer.items[0].folder, "Blogs")
}

test "a feed that has not changed is asked with its validators and answers 304" {
    let get = (url, headers) => if headers["if-none-match"] == "\"v1\"" => Ok({ status: 304, body: "", headers: #{} }) else => ok_response(fixture("rss.xml"))
    let answer = fetch_feed(get, new_stored_feed({ url: FEED_URL, title: "Mine", etag: "\"v1\"" }), 1800, NOW)
    assert_eq(answer.outcome, "unchanged")
    assert_eq(answer.items, [])
    assert_eq(answer.feed.title, "Mine")
}

test "a failing feed waits longer each time and says why" {
    let get = (url, headers) => Ok({ status: 500, body: "", headers: #{} })
    let once = fetch_feed(get, new_stored_feed({ url: FEED_URL }), 1800, NOW)
    assert_eq(once.outcome, "HTTP 500")
    assert_eq(once.feed.failures, 1)
    let twice = fetch_feed(get, once.feed, 1800, NOW)
    assert(twice.feed.next_at - NOW > once.feed.next_at - NOW)
}

test "refreshing feeds keeps feeds and entries in the store and lists the failures" {
    let store = unwrap(open_store(":memory:"))
    let get = (url, headers) => if url == FEED_URL => ok_response(fixture("rss.xml")) else => Err("refused")
    let feeds = [new_stored_feed({ url: FEED_URL }), new_stored_feed({ url: "https://down.example/rss" })]
    let answer = unwrap(refresh_feeds(store, get, feeds, 1800, NOW))
    assert_eq(len(answer.items), 3)
    assert_eq(answer.failures, [("https://down.example/rss", "refused")])
    assert_eq(len(load_items(store)), 3)
    assert_eq(map(load_feeds(store), (feed) => feed.failures), [0, 1])
}

test "an article is read from its page's <article>" {
    let page = "<html><nav>menu</nav><article><p>Short</p></article><article><h1>Main</h1><p>The body of it.</p></article></html>"
    let answer = unwrap(fetch_article((url, headers) => ok_response(page), "https://a.example"))
    assert_eq(map(answer.document.blocks, (block) => block.text), ["Main", "The body of it."])
}

test "quotes are fetched side by side, kept, and a refused symbol is a failure" {
    let store = unwrap(open_store(":memory:"))
    let get = (url, headers) => if str.contains(url, "AAPL") => ok_response(fixture("yahoo_chart_aapl.json")) else => Ok({ status: 404, body: "{\"chart\":{\"result\":null,\"error\":{\"code\":\"Not Found\",\"description\":\"No data found\"}}}", headers: #{} })
    let answer = unwrap(fetch_quotes(store, get, ["AAPL", "NOPE"], NOW))
    assert_eq(map(answer.quotes, (quote) => quote.symbol), ["AAPL"])
    assert_eq(answer.failures, [("NOPE", "No data found")])
    assert_eq(load_quotes(store).AAPL.price, 329.14)
}

test "the weather comes from Open-Meteo" {
    let weather = unwrap(fetch_weather((url, headers) => ok_response(fixture("open_meteo.json")), 40.7, -74.0, "celsius", NOW))
    assert_eq(weather.code, 3)
}

test "a busy or unreachable server is asked once more, and the reason is plain" {
    use sources.net { getter, USER_AGENT }
    use fetch { sequence_transport, ok_response as answered, NetworkError, Timeout }
    let waits = cell([])
    let asked = cell([])
    let get_from = (answers) => {
        let next = sequence_transport(answers)
        getter((request) => { cell.update(asked, (all) => all + [request]); next(request) }, (ms) => cell.update(waits, (all) => all + [ms]))
    }
    assert_eq((unwrap(get_from([Ok(answered(503, "busy")), Ok(answered(200, "here"))])("https://a.example/x", #{ "if-none-match": "1" }))).body, "here")
    assert_eq((len(cell.get(waits)), cell.get(asked)[0].headers["user-agent"], cell.get(asked)[1].headers["if-none-match"]), (1, USER_AGENT, "1"))
    assert(all(cell.get(asked), (request) => request.headers["accept-encoding"] == "gzip"), "each request asks for gzip")
    let unreached = NetworkError("error sending request for url (https://a.example/x): dns error: failed to lookup address")
    assert_eq(get_from([Err(unreached), Err(unreached)])("https://a.example/x", #{}), Err("no connection"))
    assert_eq(get_from([Err(Timeout(10000)), Err(Timeout(10000))])("https://a.example/x", #{}), Err("timed out"))
    cell.set(asked, [])
    assert_eq((unwrap(get_from([Ok(answered(404, "")), Ok(answered(200, ""))])("https://a.example/x", #{}))).status, 404)
    assert_eq(len(cell.get(asked)), 1)
}
