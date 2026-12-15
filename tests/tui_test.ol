//! The program with no terminal and no network: heddle.test drives it,
//! every fetcher's task runs against a `get` that answers from the
//! fixtures, the clock is fixed, and nothing is written (no store). The
//! size sweep and the key-table fuzzer run over the same program.
use heddle.test { drive, send, cells, press, type, settle, advance, performed, resize, boot_check, sweep_report, sweep_sizes, fuzz, runtime_of }
use tui.app { ohmen_program }
use tui.readings { prefetch_idle }
use heddle.lib.theme { style_bg }
use heddle.lib.engine { run_runtime_turn, drain_runtime_output }
use core.config { default_config }
use core.item { new_item }
use core.store { new_stored_feed }

let FIXTURES = "tests/fixtures/"
let NOW = 1797355673
let FEED_URL = "https://lamplight.example/rss"

fn fixture(name) = unwrap(fs.read_file(FIXTURES + name))
fn ok_response(body) = Ok({ status: 200, body: body, headers: #{} })

// The web as the fixtures have it: Hacker News, one feed, a quote, the
// forecast. Anything else is a 404.
fn fixture_get(url, headers) =
    if str.ends_with(url, "stories.json") => ok_response("[8863, 8864]")
    else if str.contains(url, "/item/8863.json") => ok_response(fixture("hn_item_story.json"))
    else if str.contains(url, "/item/8864.json") => ok_response("{\"id\": 8864, \"type\": \"story\", \"title\": \"Second story\", \"url\": \"https://second.example/post\", \"score\": 5, \"time\": 1797350000, \"kids\": [9001]}")
    else if str.contains(url, "/item/9001.json") => ok_response("{\"id\": 9001, \"type\": \"comment\", \"by\": \"ada\", \"text\": \"Nice\", \"time\": 1797350100}")
    else if str.contains(url, "hn.algolia.com") => ok_response(fixture("hn_algolia_search.json"))
    else if url == FEED_URL => ok_response(fixture("rss.xml"))
    else if str.contains(url, "query1.finance.yahoo.com") && !str.contains(url, "ZZZQ") => ok_response(fixture("yahoo_chart_aapl.json"))
    else if str.contains(url, "finance/search?q=apple") => ok_response(fixture("yahoo_search_apple.json"))
    else if str.contains(url, "finance/search?q=") => ok_response("{\"count\": 0, \"quotes\": []}")
    else if str.contains(url, "query1.finance.yahoo.com") && str.contains(url, "ZZZQ") => Ok({ status: 404, body: "{\"chart\": {\"result\": null, \"error\": {\"code\": \"Not Found\", \"description\": \"No data found, symbol may be delisted\"}}}", headers: #{} })
    else if str.contains(url, "api.open-meteo.com") => ok_response(fixture("open_meteo.json"))
    else => Ok({ status: 404, body: "", headers: #{} })

let TEST_BOOT = {
    config: default_config(),
    config_problem: (),
    config_path: (),
    now: NOW,
    items: [],
    lists: #{},
    feeds: [new_stored_feed({ url: FEED_URL, title: "Lamplight Notes", folder: "Blogs", kind: "feed" })],
    quotes: #{},
    todos: [],
    meta: #{},
    offsets: #{ "local": 0 },
    store: (),
    get: fixture_get,
}

let PROGRAM = ohmen_program(TEST_BOOT)

// A task runs as the runtime would run it; the clock answers NOW, and
// the zones answer UTC (no `date` is started).
fn run_task(effect) = effect["fn"]()

let STUBS = #{
    "now": Ok(NOW),
    "zones.fetched": Ok(#{}),
    "hn.fetched": run_task,
    "feeds.fetched": run_task,
    "quotes.fetched": run_task,
    "weather.fetched": run_task,
    "reading.stored": run_task,
    "reading.fetched": run_task,
    "reading.prefetched": run_task,
    "search.fetched": run_task,
    "detail.fetched": run_task,
    "symbols.found": run_task,
    "opened": Ok(""),
}

fn started(size = (120, 40)) = drive(PROGRAM, #{ "size": size, "effects": STUBS }) |> settle()

test "the program passes Heddle's boot check" {
    assert_eq(boot_check(PROGRAM), [])
}

test "the first frame fetches and fills the panels" {
    let screen = started()
    let text = screen.text()
    assert(str.contains(text, "Hacker News"))
    assert(str.contains(text, "Second story"))
    assert(str.contains(text, "Lamplight Notes") || str.contains(text, "Feeds"))
    assert_eq(screen.focused(), "panel:hn")
}

test "j moves the selection and Enter opens the reader; Esc comes back" {
    let screen = started() |> press("j")
    assert_eq(screen.model().selected.hn, screen.model().rows.hn[1].id)
    let reading = screen |> press("enter") |> settle()
    assert_eq(reading.model().mode, "reader")
    assert(str.contains(reading.text(), "ada"))
    let back = reading |> press("esc")
    assert_eq(back.model().mode, "dashboard")
}

test "a story that stays selected has its comments fetched ahead; the reader then opens without fetching" {
    let moved = started() |> press("j")
    let fetched_ahead = (effects) => filter(effects, (effect) => show(effect.tag) == "reading.prefetched")
    assert_eq(len(fetched_ahead(performed(moved |> advance(100)))), 0)
    let rested = moved |> advance(200) |> settle()
    assert_eq(len(fetched_ahead(performed(rested))), 1)
    assert(rested.model().readings["discussion:" + rested.model().selected.hn] != ())
    let reading = rested |> press("enter") |> settle()
    assert_eq(reading.model().reader.loading, false)
    assert(str.contains(reading.text(), "ada"))
    assert_eq(len(filter(performed(reading), (effect) => show(effect.tag) == "reading.fetched" || show(effect.tag) == "reading.stored")), 0)
}

test "fetching ahead after a refresh passes over a list's divider" {
    let model = started().model()
    let divided = { ...model, rows: map_set(model.rows, "feeds", [{ kind: "divider", text: "Seen before" }] + (model.rows.feeds ?? [])) }
    let (fetching, effects) = prefetch_idle(TEST_BOOT, divided)
    assert_eq(len(effects), 1)
}

test "back and forward walk the places visited, the selection with them" {
    let dashboard = started() |> press("j")
    let selected_title = if str.contains(dashboard.text(), "› ") => "Second story" else => ""
    let reading = dashboard |> press("enter")
    assert_eq(reading.model().mode, "reader")
    let comments = reading |> press("c")
    assert_eq(comments.model().reader.kind, "article")
    let once = comments |> press("h")
    assert_eq(once.model().mode, "reader")
    assert_eq(once.model().reader.kind, "discussion")
    let twice = once |> press("backspace")
    assert_eq(twice.model().mode, "dashboard")
    assert_eq(twice.model().selected.hn, dashboard.model().selected.hn)
    let ahead = twice |> press("l")
    assert_eq(ahead.model().mode, "reader")
    assert_eq(ahead.model().reader.kind, "discussion")
    assert(str.contains(ahead.text(), "Hacker News  ›  "))
    let further = ahead |> press("alt+right")
    assert_eq(further.model().reader.kind, "article")
    assert_eq((further |> press("l")).model().notice, "Nothing further forward")
}

test "a layout change and a zoom are places; g r lists them to jump back" {
    let markets = started() |> press("L") |> press("L")
    assert_eq(markets.model().layout, "markets")
    let zoomed = markets |> press("z")
    let recent = zoomed |> press("g") |> press("r")
    assert_eq(recent.model().mode, "recent")
    assert(str.contains(recent.text(), "Recent"))
    assert_eq(map(recent.model().recent, (place) => place.layout), ["markets", "reading", "overview"])
    let jumped = recent |> press("j") |> press("j") |> press("enter")
    assert_eq(jumped.model().mode, "dashboard")
    assert_eq(jumped.model().layout, "overview")
    assert_eq((jumped |> press("esc")).model().mode, "recent")
}

test "Enter on a symbol opens its chart, ] fetches a longer range, Esc returns" {
    // The fixture answers every symbol with Apple's chart, kept as AAPL.
    let markets = started() |> press("4")
    let apple_row = first(filter(0..len(markets.model().rows.markets), (index) => markets.model().rows.markets[index].id == "AAPL"))
    let detail = fold(0..apple_row, markets, (screen, unused) => screen |> press("j")) |> press("enter")
    assert_eq(detail.model().mode, "detail")
    assert(str.contains(detail.text(), "Apple"))
    let longer = detail |> press("]") |> settle()
    assert_eq(longer.model().quote_range, "5d")
    assert_eq((longer |> press("esc")).model().mode, "dashboard")
}

test "a in Markets adds a symbol, never a to-do; it shows at once and its quote comes" {
    // Ola's first try: Markets focused, a, a ticker, Enter. It made a to-do.
    let markets = started() |> press("4")
    let typed = markets |> press("a") |> type("apple")
    assert_eq(typed.model().command_purpose, "symbol")
    let suggested = typed |> advance(300) |> settle()
    assert(str.contains(suggested.text(), "Apple Hospitality"))
    assert(str.contains(markets.text(), "a add symbol"))
    let added = suggested |> press("down") |> press("enter")
    assert_eq(added.model().todos, [])
    // The quote is asked for at once, not at the next tick.
    assert(any(performed(added), (effect) => show(effect.tag) == "quotes.fetched" && str.contains(show(effect.key ?? ""), "APLE")))
    assert(contains(added.model().watchlist, "APLE"))
    assert_eq(added.model().selected.markets, "APLE")
    assert(str.contains(added.text(), "APLE"))
    assert((added |> settle()).model().quotes["APLE"] != ())
    let undone = added |> press("u")
    assert(!contains(undone.model().watchlist, "APLE"))
}

test "a ticker typed and entered before the suggestions is looked up; a wrong one is named" {
    let markets = started() |> press("4")
    let unknown = markets |> press("+") |> type("ZZZQ") |> press("enter") |> settle()
    assert(!contains(unknown.model().watchlist, "ZZZQ"))
    assert_eq(unknown.model().notice, "Yahoo knows no symbol ZZZQ")
    let forced = markets |> press(":") |> type("quote add ZZZQ") |> press("enter") |> settle()
    assert(contains(forced.model().watchlist, "ZZZQ"))
    assert(str.contains(forced.text(), "no quote"))
}

test ":add names what it adds; a in Hacker News adds nothing" {
    let screen = started()
    let symbol = screen |> press(":") |> type("add symbol tsla") |> press("enter") |> settle()
    assert(contains(symbol.model().watchlist, "TSLA"))
    let todo = screen |> press(":") |> type("add todo water the plants") |> press("enter")
    assert_eq(map(todo.model().todos, (item) => item.title), ["water the plants"])
    let feed = screen |> press(":") |> type("add feed https://new.example/rss") |> press("enter")
    assert(any(feed.model().feeds, (known) => known.url == "https://new.example/rss"))
    let nothing = screen |> press("a")
    assert_eq(nothing.model().command, ())
    assert_eq(nothing.model().todos, [])
    let feed_prompt = screen |> press("3") |> press("a")
    assert(str.contains(feed_prompt.text(), "add feed"))
}

test "f stars a symbol to the top, J and K order the stars, d removes and u brings it back" {
    let markets = started() |> press("4")
    let rows = (screen) => map(screen.model().rows.markets, (row) => row.id)
    let last_symbol = last(rows(markets))
    let starred = markets |> press("G") |> press("f")
    assert_eq(first(rows(starred)), last_symbol)
    assert(str.contains(starred.text(), "★ " + last_symbol))
    let two = starred |> press("G") |> press("f")
    let second_star = rows(two)[1]
    let reordered = two |> press("K")
    assert_eq(take(rows(reordered), 2), [second_star, last_symbol])
    let removed = reordered |> press("d")
    assert(!contains(removed.model().watchlist, second_star))
    let back = removed |> press("u")
    assert(contains(back.model().watchlist, second_star))
    assert(contains(back.model().favourites, second_star))
}

test "paper is drawn on its own page on a dark terminal; auto leaves the terminal's" {
    let paper = drive(ohmen_program({ ...TEST_BOOT, config: { ...TEST_BOOT.config, theme: "paper" } }), #{ "size": (120, 40), "effects": STUBS, "caps": #{ "bg": "dark", "depth": 24 } })
    assert(style_bg(cells(paper).st[39][60]) != 0)
    let auto = drive(PROGRAM, #{ "size": (120, 40), "effects": STUBS, "caps": #{ "bg": "dark", "depth": 24 } })
    assert_eq(style_bg(cells(auto).st[39][60]), 0)
}

test "less motion skips the opening mark; the mouse's side buttons walk the history" {
    let opening = drive(ohmen_program({ ...TEST_BOOT, animate: true }), #{ "size": (120, 40), "effects": STUBS }) |> settle()
    assert_eq((opening |> send({ tag: "heddle.motion", arg: "reduced" })).model().splash, ())
    let reading = started() |> press("enter")
    assert_eq((reading |> press("back")).model().mode, "dashboard")
    assert_eq((reading |> press("back") |> press("forward")).model().mode, "reader")
}

test "the opening mark plays, ends by itself, and any key skips it" {
    let animated = ohmen_program({ ...TEST_BOOT, animate: true })
    let opening = drive(animated, #{ "size": (120, 40), "effects": STUBS }) |> settle()
    assert(opening.model().splash != ())
    assert(str.contains(opening.text(), "╭──"))
    assert(str.contains((opening |> advance(400)).text(), "╰─╯ ╵ ╵ ╵╵╵ ╰─╴ ╵ ╵"))
    let ended = opening |> advance(600) |> settle()
    assert_eq(ended.model().splash, ())
    assert_eq(ended.focused(), "panel:hn")
    assert(str.contains(ended.text(), "Second story"))
    // A key ends it and does nothing else: q here is not a quit.
    let skipped = opening |> press("q")
    assert_eq(skipped.model().splash, ())
    assert_eq((skipped |> press("j")).model().selected.hn, skipped.model().rows.hn[1].id)
    let typed = opening |> press("x")
    assert_eq(typed.model().splash, ())
}

test "Tab and the digits move between panels" {
    let screen = started()
    assert_eq((screen |> press("tab")).focused(), "panel:headlines")
    assert_eq((screen |> press("3")).focused(), "panel:feeds")
    assert_eq((screen |> press("5")).focused(), "panel:todos")
}

test "a to-do is captured from the command line and undone with u" {
    // a adds what the focused panel holds: in To-dos, a to-do.
    let added = started() |> press("5") |> press("a") |> type("call the dentist tomorrow !1") |> press("enter")
    let todos = added.model().todos
    assert_eq(len(todos), 1)
    assert_eq(todos[0].title, "call the dentist")
    assert_eq(len((added |> press("u")).model().todos), 0)
}

test "s saves and x dismisses the story under the cursor" {
    let screen = started()
    let saved = screen |> press("s")
    let first_id = saved.model().rows.hn[0].id
    assert_eq(saved.model().items[first_id].state, "saved")
    let dismissed = screen |> press("x")
    assert(!any(dismissed.model().rows.hn, (row) => row.id == first_id))
}

test "a filter narrows the focused panel" {
    // Backspace and h edit the filter; they go back only outside an input.
    let narrowed = started() |> press("/") |> type("Secondh") |> press("backspace") |> press("enter")
    let model = narrowed.model()
    let titles = map(filter(model.rows.hn, (row) => row.kind == "item"), (row) => model.items[row.id].title)
    assert_eq(titles, ["Second story"])
}

test "the layout follows the width: three columns, two, one with a tab strip" {
    let wide = started((180, 40))
    let middle = resize(wide, 120, 40)
    let narrow = resize(wide, 80, 30)
    assert(str.contains(wide.text(), "Markets"))
    assert(str.contains(narrow.text(), "Hacker News"))
    assert_eq(narrow.model().size, (80, 30))
    assert_eq(middle.model().size, (120, 40))
}

test "a story can be made into a to-do with t" {
    let made = started() |> press("t") |> press("enter")
    assert_eq(len(made.model().todos), 1)
}

// ohmen plans its panels from the size Heddle tells it (heddle.resize),
// and Heddle's sweep paints a state at each size without telling it; so
// each state is resized first and then swept at that one size.
fn problems_at_every_size(states) = {
    let mut problems = []
    for size in sweep_sizes(#{}, PROGRAM.min_size) {
        let (width, height) = size
        let at_size = map(states, (state) => resize(state, width, height))
        problems = problems + sweep_report(PROGRAM, at_size, #{ "sizes": [size] })
    }
    problems
}

test "a feed entry whose link is on Hacker News is shown there only" {
    let same_link = new_item({ id: "feed:x#1", kind: "feed", title: "Dropbox screencast", url: "https://getdropbox.com/u/2/screencast.html?utm_source=rss", source: "Lamplight Notes", folder: "Blogs", time: NOW - 60, seen_at: NOW - 60 })
    let other = new_item({ id: "feed:x#2", kind: "feed", title: "Something else", url: "https://lamplight.example/else", source: "Lamplight Notes", folder: "Blogs", time: NOW - 60, seen_at: NOW - 60 })
    let screen = drive(ohmen_program({ ...TEST_BOOT, items: [same_link, other] }), #{ "size": (120, 40), "effects": STUBS }) |> settle()
    let feed_ids = map(screen.model().rows.feeds, (row) => row.id)
    assert(!contains(feed_ids, "feed:x#1"))
    assert(contains(feed_ids, "feed:x#2"))
}

test "a wrong setting is named on the status bar" {
    let screen = drive(ohmen_program({ ...TEST_BOOT, config_problem: "layout is wide: use one of overview, reading, markets, focus" }), #{ "size": (120, 40), "effects": STUBS })
    assert(str.contains(screen.text(), "layout is wide"))
}

test "the screens hold at every size" {
    let screen = started()
    let problems = problems_at_every_size([screen, screen |> press("enter") |> settle(), screen |> press("?"), screen |> press("5") |> press("a"), screen |> press("4") |> press("a") |> type("apple") |> advance(300) |> settle()])
    assert_eq(map(take(problems, 5), (problem) => `${show(problem.size)} ${problem.kind}: ${problem.detail}`), [])
}

test "the key table survives the fuzzer" {
    fuzz(PROGRAM, #{ "rounds": 6, "steps": 25, "seed": 11, "effects": STUBS })
}

// The bytes ohmen writes, fed to olang's terminal emulator (the one Olang
// Studio's terminal shows), leave the screen as the frame Heddle drew,
// action after action, through resizes of the height alone.
fn screen_row(term, y) = {
    let line = vt.line(term, vt.info(term).screen + y)
    if line == () => "" else => str.trim_end(line.text)
}

fn frame_row(grid, y) = str.trim_end(str.join(grid.ch[y], ""))

fn rows_unlike_frame(runtime, term) = filter(0..runtime.grid.h, (y) => frame_row(runtime.grid, y) != screen_row(term, y))

fn written_to(term, runtime, events) = {
    let (drained, bytes, requests, cancels, lines) = drain_runtime_output(run_runtime_turn(runtime, events))
    let _reply = vt.feed(term, bytes)
    drained
}

test "the terminal shows the frame after every action, through resizes" {
    let (columns, rows) = (120, 32)
    let term = vt.new(rows, columns)
    let _alternate = vt.feed(term, "\u{1b}[?1049h")
    let mut runtime = written_to(term, { ...runtime_of(started((columns, rows))), grid: (), dirty: true }, [])
    let actions = ["j", "tab", "rows:30", "j", "enter", "rows:34", "h", "z", "cols:90", "rows:28", "z", "tab", "rows:32", "cols:120", "l", "h", "L"]
    for action in actions {
        let events = if str.starts_with(action, "rows:") || str.starts_with(action, "cols:") => {
            let amount = to_int(str.substring(action, 5, str.length(action)))
            let (new_columns, new_rows) = if str.starts_with(action, "rows:") => (vt.info(term).cols, amount) else => (amount, vt.info(term).rows)
            vt.resize(term, new_rows, new_columns)
            [{ type: "resize", cols: new_columns, rows: new_rows }]
        } else => [{ type: "key", key: action }]
        runtime = written_to(term, runtime, map(events, (event) => { src: "input", event: event }))
        assert_eq([action, rows_unlike_frame(runtime, term)], [action, []])
    }
}
