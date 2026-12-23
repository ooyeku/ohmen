//! The program with no terminal and no network: heddle.test drives it,
//! every fetcher's task runs against a `get` that answers from the
//! fixtures, the clock is fixed, and nothing is written (no store). The
//! size sweep and the key-table fuzzer run over the same program.
use heddle.test { drive, send, cells, press, type, settle, advance, performed, resize, boot_check, sweep_report, fuzz, runtime_of, driver_of, node, click, right_click, hover, drag, wheel, screen_text, find, focused }
use tui.hints { hints_for }
use tui.app { ohmen_program }
use tui.readings { prefetch_idle }
use heddle.lib.theme { style_bg }
use heddle.lib.engine { run_runtime_turn, drain_runtime_output }
use core.config { default_config, config_from_text }
use core.item { new_item }
use core.headlines { canonical_url }
use tui.model { selected_row }
use core.store { new_stored_feed }
use heddle { focus }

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
    else if str.contains(url, "screener/predefined") => ok_response(fixture("yahoo_day_gainers.json"))
    else if str.contains(url, "query1.finance.yahoo.com") && !str.contains(url, "ZZZQ") => ok_response(fixture("yahoo_chart_aapl.json"))
    else if str.contains(url, "finance/search?q=apple") => ok_response(fixture("yahoo_search_apple.json"))
    else if str.contains(url, "finance/search?q=") => ok_response("{\"count\": 0, \"quotes\": []}")
    else if str.contains(url, "query1.finance.yahoo.com") && str.contains(url, "ZZZQ") => Ok({ status: 404, body: "{\"chart\": {\"result\": null, \"error\": {\"code\": \"Not Found\", \"description\": \"No data found, symbol may be delisted\"}}}", headers: #{} })
    else if str.contains(url, "efts.sec.gov") => ok_response(if str.ends_with(url, "=AAPL") => "{\"hits\": {\"hits\": [{\"_id\": \"1108524\", \"_source\": {\"tickers\": \"AAPL\"}}]}}" else => "{\"hits\": {\"hits\": []}}")
    else if str.contains(url, "data.sec.gov/submissions") => ok_response(fixture("sec_filings_crm.json"))
    else if str.contains(url, "www.sec.gov/Archives") => if str.contains(headers["user-agent"] ?? "", "@") => ok_response("<html><body><p>The quarterly report itself.</p></body></html>") else => Ok({ status: 403, body: "", headers: #{} })
    else if str.contains(url, "geocoding-api.open-meteo.com") => ok_response(if str.contains(url, "name=Boston") => "{\"results\": [{\"name\": \"Boston\", \"latitude\": 42.36, \"longitude\": -71.06, \"timezone\": \"America/New_York\", \"country_code\": \"US\", \"country\": \"United States\", \"admin1\": \"Massachusetts\"}]}" else => "{}")
    else if str.contains(url, "api.open-meteo.com") && str.contains(url, "hourly=") => ok_response(fixture("open_meteo_place.json"))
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
    // The Linux clock (a tick a second) unless a test asks for macOS's.
    macos: false,
}

let PROGRAM = ohmen_program(TEST_BOOT)

// A task runs as the runtime would run it; the clock answers NOW, and
// the zones answer UTC (no `date` is started).
fn run_task(effect) = effect["fn"]()

// The machine as the fixtures have it: a Mac's memory, network and
// processes, and the Linux tick counts for its cores.
use core.system { parse_vm_stat, with_swap_and_pressure, parse_netstat_interfaces, parse_ps, parse_proc_stat, parse_pmset, parse_df }
fn system_fixture(name) = fixture("system/" + name)
let SYSTEM_SAMPLE = {
    at: to_float(NOW), cpu: (), cpu_user: (), cpu_system: (), cores: [], ticks: parse_proc_stat(system_fixture("linux_proc_stat_after.txt")),
    load: (1.5, 1.2, 1.0),
    memory: with_swap_and_pressure(parse_vm_stat(system_fixture("macos_vm_stat.txt"), 24 * 1073741824), "total = 2048.00M  used = 828.62M  free = 1219.38M", 73),
    interfaces: parse_netstat_interfaces(system_fixture("macos_netstat.txt")),
    disks: [], processes: parse_ps(system_fixture("macos_ps.txt"), false, 0), core_count: 8, booted_at: NOW - 90000, iostat: (),
}
let SYSTEM_SLOW = { battery: parse_pmset(system_fixture("macos_pmset.txt")), volumes: parse_df(system_fixture("macos_df.txt")) }

let STUBS = #{
    "system.iostat": "pending",
    "system.sampled": Ok(SYSTEM_SAMPLE),
    "system.slow": Ok(SYSTEM_SLOW),
    "system.detail.fetched": Ok({ pid: 412, command: "/Applications/Editor.app/Contents/MacOS/Editor --restore", folder: "/Users/ada", ports: ["127.0.0.1:5173"] }),
    "system.signalled": Ok(""),
    "now": Ok(NOW),
    "zones.fetched": Ok(#{}),
    "hn.fetched": run_task,
    "feeds.fetched": run_task,
    "quotes.fetched": run_task,
    "weather.fetched": run_task,
    "saved.measured": run_task,
    "reading.stored": run_task,
    "reading.fetched": run_task,
    "reading.prefetched": run_task,
    "search.fetched": run_task,
    "detail.fetched": run_task,
    "market.fetched": run_task,
    "picker.found": run_task,
    "symbols.found": run_task,
    "setup.found": run_task,
    "find.found": run_task,
    "opened": Ok(""),
    "notified": Ok(""),
    // the notes folder is only read and written where a test has one
    "notes.read": "pending",
    "todos.read": "pending",
    "agents.read": "pending",
    "note.saved": "pending",
}

fn started(size = (120, 40)) = drive(PROGRAM, #{ "size": size, "effects": STUBS }) |> settle()

// The program with every message it hears kept in the model, so a test
// can see what a key sent.
let HEARD_PROGRAM = {
    ...PROGRAM,
    update: (model, message) => {
        let (changed, effects) = PROGRAM.update(model, message)
        ({ ...changed, heard: (model.heard ?? []) + [message.tag] }, effects)
    },
}

fn started_hearing(size = (120, 40)) = drive(HEARD_PROGRAM, #{ "size": size, "effects": STUBS }) |> settle()

// The tags `chord` made the program hear.
fn heard_after(screen, chord) = {
    let before = len(screen.model().heard ?? [])
    let after = screen |> press(chord)
    (after, drop(after.model().heard ?? [], before))
}

// The tag a hint's binding sends, from the key table, or the built-in
// key's id.
fn tag_of_message(message) = if typeof(message) == "String" => str.split(message, ":")[0] else => message.tag


// A symbol's page, opened from the Markets list on its first symbol.
fn market_page(screen) = screen |> press("3") |> press("enter") |> settle()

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

// A story whose text has everything that has run past a reader's
// edge: wide characters, emoji, tabs in code, a 300-character address
// and a code line longer than any window; then a thread 16 deep.
let LONG_ADDRESS = "https://example.com/" + str.repeat("a1b2c3d4e5", 28)
let AWKWARD_HTML = "<p>日本語の文章が長く続くとき、行は列の幅で折り返されるべきです。" + str.repeat("全角文字", 12) + "</p>"
    + "<p>Party 🎉 people 👩‍💻 coding " + str.repeat("emoji 🎉 ", 14) + "</p>"
    + "<p>" + LONG_ADDRESS + "</p>"
    + "<pre><code>fn main() {\n\tlet answer = 42\n\t\treturn " + str.repeat("answer + ", 30) + "answer\n}</code></pre>"
let DEEP_THREAD = map(0..16, (depth) => {
    id: 9100 + depth, author: "reader" + to_string(depth), time: NOW - 600, depth: depth, replies: 16 - depth - 1,
    text: "<p>At depth " + to_string(depth) + " the words still wrap " + str.repeat("inside their own column ", 6) + LONG_ADDRESS + "</p>",
})

// The reader of the second story at `size`, its text and thread
// AWKWARD_HTML and DEEP_THREAD.
fn awkward_reader(size, kind) = {
    use core.html { html_to_document }
    use tui.reader { with_reader_lines }
    let opened = started(size) |> press("j") |> press("enter") |> settle()
    let model = opened.model()
    let reader = { ...model.reader, kind: kind, document: html_to_document(AWKWARD_HTML), comments: DEEP_THREAD, top: 0, current: 3 }
    drive({ ...PROGRAM, init: (args) => (with_reader_lines({ ...model, reader: reader }), []) }, #{ "size": size, "effects": STUBS })
}

// The reader's lines checked against its column: each laid out to fit
// it, and on screen page by page each shown whole (its words all there
// from its first) with nothing cut at the frame's edge.
fn assert_reader_fits(driver) = {
    use tui.view { reader_measure }
    let model = driver.model()
    let size = show(model.size)
    let measure = reader_measure(model.size[0])
    let lines = model.reader.lines
    for line in lines {
        let cells = line.indent + (if line.comment >= 0 => 2 else => 0) + str.width(line.text)
        assert(cells <= measure, `${size}: ${cells} cells in a ${measure} column: ${line.text}`)
    }
    let mut page = driver
    let mut last_top = -1
    while page.model().reader.top != last_top {
        last_top = page.model().reader.top
        let rows = str.lines(screen_text(page))
        for row in rows { assert(!str.contains(row, "…┃"), `${size}: cut at the edge: ${row}`) }
        let shown = take(skip(lines, last_top), 5)
        for line in filter(shown, (line) => line.text != "") {
            assert(any(rows, (row) => str.contains(row, line.text)), `${size}: not shown whole: ${line.text}`)
        }
        page = page |> press("space")
    }
}

test "the reader's lines fit their column at every size: wide characters, emoji, tabs, a long address, code and a thread 16 deep" {
    for size in [(180, 45), (120, 35), (80, 24), (50, 20)] {
        for kind in ["article", "discussion"] {
            let reader = awkward_reader(size, kind)
            assert_reader_fits(reader)
            let texts = map(reader.model().reader.lines, (line) => line.text)
            assert(str.contains(str.join(texts, ""), LONG_ADDRESS), "the address is all there, in pieces")
            assert(!any(texts, (text) => str.contains(text, "\t")), "tabs are expanded")
        }
    }
}

test "a reply 15 deep keeps 40 cells for its words; the reader lays itself out again at each width" {
    let wide = awkward_reader((180, 45), "discussion")
    let deepest = filter(wide.model().reader.lines, (line) => line.depth == 15 && !line.is_header)
    use tui.view { reader_measure }
    assert(reader_measure(180) - deepest[0].indent - 2 >= 40, "40 cells for the words")
    assert(deepest[0].indent > 0, "still indented")
    let narrow = wide |> resize(80, 24)
    assert_reader_fits(narrow)
    let wide_again = narrow |> resize(180, 45)
    assert_eq(wide_again.model().reader.lines, wide.model().reader.lines)
    assert_reader_fits(wide_again)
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
    let markets = started() |> press("3")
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
    let markets = started() |> press("3")
    let typed = markets |> press("a") |> type("apple")
    assert_eq(typed.model().command_purpose, "symbol")
    let suggested = typed |> advance(300) |> settle()
    assert(str.contains(suggested.text(), "Apple Hospitality"))
    assert(str.contains(markets.text(), "a add"))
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
    let markets = started() |> press("3")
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
    let feed_prompt = screen |> press("6") |> press("a")
    assert(str.contains(feed_prompt.text(), "add feed"))
}

test "f stars a symbol to the top, J and K order the stars, d removes and u brings it back" {
    let markets = started() |> press("3")
    let rows = (screen) => map(filter(screen.model().rows.markets, (row) => row.kind == "quote"), (row) => row.id)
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

// The RGB of "#rrggbb".
fn rgb_of(hex) = map([1, 3, 5], (at) => hex_digit(str.substring(hex, at, at + 1)) * 16 + hex_digit(str.substring(hex, at + 1, at + 2)))
fn hex_digit(digit) = str.index_of("0123456789abcdef", str.to_lower(digit))

test "every palette reads at AA on its page, its selection and its hover, at every depth; up is blue and down orange" {
    use tui.theme { PALETTES, palette_theme }
    use heddle.lib.theme { check_contrast, contrast }
    assert(len(PALETTES) >= 8)
    for palette in PALETTES {
        // Heddle checks against the terminal's own colour on each side; a
        // palette is drawn on its own page, on its own side, checked below
        assert_eq((palette.name, filter(check_contrast(palette_theme(palette)), (problem) => problem.theme == palette.side)), (palette.name, []))
        for text_token in ["fg", "quiet", "muted", "accent", "ok", "warn", "danger", "heading", "code"] {
            for page in ["bg", "selection", "hover"] {
                let (r, g, b) = rgb_of(palette.colours[text_token])
                let (pr, pg, pb) = rgb_of(palette.colours[page])
                let ratio = contrast((r, g, b), (pr, pg, pb))
                assert(ratio >= 4.5, `${palette.name}: ${text_token} on ${page} is ${ratio}`)
            }
        }
        let up = rgb_of(palette.colours.ok)
        let down = rgb_of(palette.colours.danger)
        assert(up[2] > up[0] && down[0] > down[2], palette.name + ": up blue, down orange")
    }
}

test "g c lists the themes and the whole screen takes on the one selected; Esc puts it back, Enter keeps it" {
    let screen = started((180, 45))
    let page = (driver) => style_bg(cells(driver).st[20][90])
    let gallery = screen |> press("g c")
    assert_eq(focused(gallery), "gallery:list")
    let moved = gallery |> press("j") |> press("j") |> press("j") |> press("j") |> press("j")
    let previewed = moved.model().look.name
    // the gallery is modal: the page's keys wait until it closes
    assert_eq((moved |> press("/")).model().find_box, ())
    assert(previewed != "auto")
    assert(page(moved) != page(screen))
    let reverted = moved |> press("esc")
    assert_eq(reverted.model().look.name, "auto")
    assert_eq(page(reverted), page(screen))
    let kept = moved |> press("enter")
    assert_eq(kept.model().theme_name, previewed)
    assert_eq(kept.model().gallery, ())
    assert_eq((screen |> press(":") |> type("theme chalk") |> press("enter")).model().theme_name, "chalk")
}

test "a theme file is a palette; a wrong one says what is wrong; the theme line is written in place" {
    use tui.theme { palette_from_toml, PALETTES }
    use core.config { config_text_with_value }
    let colours = PALETTES[0].colours
    let text = "side = \"dark\"\ntitle = \"Dusk\"\n" + str.join(map(map_keys(colours), (token) => token + " = \"" + colours[token] + "\""), "\n")
    let palette = unwrap(palette_from_toml("dusk", text))
    assert_eq(palette.title, "Dusk")
    assert_eq(palette.colours, colours)
    let wrong = match palette_from_toml("dusk", "side = \"dark\"\nfg = \"red\"") { Err(why) => why, Ok(_) => "" }
    assert(str.contains(wrong, "must each be a colour"))
    assert_eq(config_text_with_value("# hi\ntheme = \"auto\"\n\n[hn]\nstories = 3", "theme", "moss"), "# hi\ntheme = \"moss\"\n\n[hn]\nstories = 3")
    assert_eq(config_text_with_value("[hn]\nstories = 3", "theme", "moss"), "theme = \"moss\"\n\n[hn]\nstories = 3")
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
    assert_eq((screen |> press("6")).focused(), "panel:feeds")
    assert_eq((screen |> press("2")).focused(), "panel:todos")
}

test "a to-do is captured from the command line and undone with u" {
    // a adds what the focused panel holds: in To-dos, a to-do.
    let added = started() |> press("2") |> press("a") |> type("call the dentist tomorrow !1") |> press("enter")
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
    let narrowed = started() |> press("ctrl+f") |> type("Secondh") |> press("backspace") |> press("enter")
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

test "a feed entry whose link is on Hacker News is shown there only" {
    let same_link = new_item({ id: "feed:x#1", kind: "feed", title: "Dropbox screencast", url: "https://getdropbox.com/u/2/screencast.html?utm_source=rss", source: "Lamplight Notes", folder: "Blogs", time: NOW - 60, seen_at: NOW - 60 })
    let other = new_item({ id: "feed:x#2", kind: "feed", title: "Something else", url: "https://lamplight.example/else", source: "Lamplight Notes", folder: "Blogs", time: NOW - 60, seen_at: NOW - 60 })
    let screen = drive(ohmen_program({ ...TEST_BOOT, items: [same_link, other] }), #{ "size": (120, 40), "effects": STUBS }) |> settle()
    let feed_ids = map(screen.model().rows.feeds, (row) => row.id)
    assert(!contains(feed_ids, "feed:x#1"))
    assert(contains(feed_ids, "feed:x#2"))
}

test "papers have a tab of their own, and stay out of All" {
    let paper = new_item({ id: "feed:https://rss.arxiv.org/rss/cs.HC#1", kind: "feed", title: "A study of terminals", url: "https://arxiv.org/abs/1", folder: "Research", time: NOW, seen_at: NOW })
    let boot = { ...TEST_BOOT, items: [paper], feeds: TEST_BOOT.feeds + [new_stored_feed({ url: "https://rss.arxiv.org/rss/cs.HC", folder: "Research", next_at: NOW + 9000 })] }
    let screen = drive(ohmen_program(boot), #{ "size": (180, 45), "effects": STUBS }) |> settle() |> press("6")
    let shown = (driver) => any(driver.model().rows.feeds, (row) => row.id == paper.id)
    assert(!shown(screen))
    let research = screen |> press("[")
    assert_eq(research.model().feed_folder, "Research")
    assert(shown(research))
    // the chosen tab stays in the edge however narrow the panel is
    assert(str.contains(screen_text(research |> resize(100, 30) |> settle()), "Research"))
}

test "a wrong setting is named on the status bar" {
    let screen = drive(ohmen_program({ ...TEST_BOOT, config_problem: "layout is wide: use one of overview, reading, markets, focus" }), #{ "size": (120, 40), "effects": STUBS })
    assert(str.contains(screen.text(), "layout is wide"))
}

test "the screens hold at every size" {
    let screen = started()
    let problems = sweep_report(PROGRAM, [screen, screen |> press("enter") |> settle(), screen |> press("?"), screen |> press("2") |> press("a"), screen |> press("3") |> press("a") |> type("apple") |> advance(300) |> settle(), screen |> press("g s") |> settle(), screen |> press("g s") |> settle() |> press("enter") |> settle()])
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

test "every hint on the bottom line names a key that works where it shows" {
    use tui.keys { OHMEN_KEYS }
    let screen = started_hearing((180, 45))
    let places = [
        ("hacker news", screen),
        ("headlines", screen |> press("5")),
        ("feeds", screen |> press("6")),
        ("markets", screen |> press("3")),
        ("to-dos", screen |> press("2")),
        ("zoom", screen |> press("z")),
        ("reader", screen |> press("enter") |> settle()),
        ("symbol page", market_page(screen)),
        ("add a symbol", screen |> press("3") |> press("a")),
        ("command", screen |> press(":")),
        ("search", screen |> press("/")),
        ("commands", screen |> press("ctrl+p")),
        ("actions", screen |> press(".")),
        ("help", screen |> press("?")),
        ("tour", screen |> press("g t")),
        ("recent places", screen |> press("g r")),
        ("system panel", screen |> press("8")),
        ("system view", screen |> press("g s") |> settle()),
        ("process detail", screen |> press("g s") |> settle() |> press("enter") |> settle()),
        ("stop a process", screen |> press("g s") |> settle() |> press("x")),
    ]
    for (place, at) in places {
        let hints = hints_for(at.model())
        assert(len(hints) >= 2, place + " has hints")
        if at.model().command == () && at.model().help == () && at.model().find_box == () && at.model().command_box == () => assert_eq(last(hints).verb, "keys")
        for hint in hints {
            let chord = hint.chords[0]
            let (after, heard) = heard_after(at, chord)
            let program_tags = map(filter(OHMEN_KEYS, (binding) => binding.hint != () && binding.hint.verb == hint.verb), (binding) => tag_of_message(binding.msg))
            let worked = any(heard, (tag) => contains(program_tags, tag))
                || (hint.verb == "close" && after.model().find_box == () && after.model().command_box == () && after.model().menu == ())
                || (hint.verb == "keys" && after.model().help != ())
                // Heddle scrolls the help itself
                || (hint.verb == "scroll" && at.model().help != ())
                || (hint.verb == "close" && (after.model().overlay == () || after.model().tour == ()))
                || (contains(["panel", "move"], hint.verb) && chord == "tab" && focused(after) != focused(at))
                || (hint.verb == "choose" || hint.verb == "run")
            assert(worked, `${place}: ${chord} ${hint.verb} heard ${show(heard)}`)
        }
    }
}

test "? opens the help on the view you are in, and closing it goes back there" {
    let screen = started((180, 45))
    let page = market_page(screen)
    let places = [
        ("hn", screen), ("headlines", screen |> press("5")), ("feeds", screen |> press("6")), ("markets", screen |> press("3")), ("todos", screen |> press("2")), ("system", screen |> press("8")),
        ("system", screen |> press("g s") |> settle()), ("system", screen |> press("g s") |> settle() |> press("enter") |> settle()), ("reader", screen |> press("enter") |> settle()),
        ("chart", page), ("chart", page |> press("w")), ("symbol", page |> press("3") |> settle()), ("symbol", page |> press("6") |> settle()),
        ("general", screen |> press("g r")), ("dialogs", screen |> press("g t")), ("dialogs", screen |> press("g c")),
    ]
    for (index, place) in enumerate(places) {
        let (tab, at) = place
        let helped = at |> press("?")
        assert_eq((index, helped.model().help), (index, tab))
        for chord in ["?", "esc"] {
            let closed = helped |> press(chord)
            assert_eq((index, closed.model().help, closed.model().mode, focused(closed)), (index, (), at.model().mode, focused(at)))
        }
    }
    assert_eq((screen |> press("3") |> press("a") |> press("?")).model().help, (), "where you type, ? is a letter")
}

test "the help shows one view at a time, and its keys stay in it" {
    use tui.help { help_tabs }
    let chart = market_page(started((180, 45))) |> press("?")
    assert(str.contains(chart.text(), "Measure from the cursor") && !str.contains(chart.text(), "Sort by CPU"))
    let system = chart |> press("8")
    assert(str.contains(system.text(), "Sort by CPU") && !str.contains(system.text(), "Measure from the cursor"))
    for tab in help_tabs(default_config().views) { assert_eq((chart |> press(tab.digit)).model().help, tab.name) }
    assert_eq(map(["right", "tab", "left", "shift+tab"], (chord) => (chart |> press(chord)).model().help), ["general", "general", "symbol", "symbol"])
    assert_eq((chart |> press("i") |> press("right")).model().help, "today", "around the end")
    let (x, y) = find(chart, "r Reader")
    assert_eq((chart |> click((x + 3, y))).model().help, "reader")
    // x, n and enter do something on the page under it
    let after = fold(["x", "n", "enter", "z"], chart, (screen, chord) => screen |> press(chord))
    assert_eq((after.model().help, after.model().command, after.model().market.view, after.model().mode), ("chart", (), chart.model().market.view, "detail"))
}

test "every key is on some tab of the help, and a long tab scrolls to its end" {
    use tui.help { help_tabs, help_groups }
    use tui.keys { OHMEN_KEYS }
    let listed = flatten(map(help_tabs(default_config().views), (tab) => flatten(map(help_groups(tab.name), (group) => map(group.rows, (entry) => entry[1])))))
    let missing = filter(OHMEN_KEYS, (binding) => !binding.hidden && !contains(["page.tab", "reader.link", "toggle", "todo.edit", "help.more"], binding.msg.tag) && !contains(listed, binding.desc))
    assert_eq(map(missing, (binding) => binding.desc), [])
    let chart = market_page(started((120, 35))) |> press("?")
    let last_words = "Copy the quote page's link"
    assert(!str.contains(chart.text(), last_words))
    assert(str.contains((fold(0..4, chart, (screen, unused) => screen |> press("ctrl+d"))).text(), last_words))
    // a small window has pages: each fits, and together they have every key
    for tab in help_tabs(default_config().views) {
        let first_page = fold([tab.digit], started((80, 24)) |> press("?"), (screen, digit) => if tab.name == "general" => screen |> press("e") else => screen |> press(digit))
        let count = first_page.model().help_pages
        assert(count <= (if tab.name == "dialogs" => 6 else if tab.name == "notebook" => 4 else => 3), `${tab.name} has ${count} pages`)
        let pages = fold(1..count, [first_page], (all, unused) => all + [last(all) |> press("space")])
        let words = str.join(map(pages, (page) => page.text()), "\n")
        for group in help_groups(tab.name) { for (keys, does) in group.rows { assert(str.contains(words, first(str.split(first(str.split(first(str.split(first(str.split(does, ": ")), ", ")), "; ")), " (")) |> str.substring(0, 30)), does) } }
        assert_eq((last(pages) |> press("space")).model().help_page, 0)
    }
}

test "the keys line keeps ? keys and drops the least used first as it narrows" {
    use tui.hints { hint_spans }
    let hints = hints_for(started().model())
    let wide = str.join(map(hint_spans(hints, 200), (span) => span[0]), "")
    let narrow = str.join(map(hint_spans(hints, 24), (span) => span[0]), "")
    assert(str.ends_with(str.trim(wide), "keys"))
    assert(str.ends_with(str.trim(narrow), "keys"))
    assert(len(narrow) < len(wide))
    assert(str.contains(narrow, "move"))
}

test "on a symbol's page arrows and brackets pick the range, a tab click too" {
    let page = market_page(started((180, 45)))
    assert_eq(page.model().mode, "detail")
    assert_eq(page.model().quote_range, "1d")
    let five_days = page |> press("right") |> settle()
    assert_eq(five_days.model().quote_range, "5d")
    assert(any(performed(five_days), (effect) => show(effect.tag) == "detail.fetched"))
    assert_eq((five_days |> press("h")).model().quote_range, "1d")
    assert_eq((page |> press("left")).model().quote_range, "1d")
    let year = fold(0..4, five_days, (screen, unused) => screen |> press("]")) |> settle()
    assert_eq(year.model().quote_range, "1y")
    assert(str.contains(year.text(), "over 1Y"))
    let (x, y) = find(page, "YTD")
    assert_eq((page |> click((x, y)) |> settle()).model().quote_range, "ytd")
}

test "on a symbol's page the arrows and j step through the list; Esc goes back to it" {
    let page = market_page(started())
    let first_symbol = page.model().detail_symbol
    let next = page |> press("j")
    assert(next.model().detail_symbol != first_symbol)
    assert_eq(next.model().selected.markets, next.model().detail_symbol)
    assert_eq((next |> press("up")).model().detail_symbol, first_symbol)
    let back = next |> press("esc")
    assert_eq(back.model().mode, "dashboard")
    assert_eq(back.model().focus, "markets")
    assert_eq(back.model().selected.markets, next.model().detail_symbol)
}

test "a symbol's chart says what its prices are measured against" {
    let page = market_page(started((180, 45)))
    let text = page.text()
    assert(str.contains(text, "last close 332.67"))
    assert(str.contains(text, "14:30") && str.contains(text, "21:00"), "the times run from the open to the close")
}

test "k, l and e change how the chart is drawn, and the symbol keeps it" {
    let page = market_page(started((180, 45)))
    let drawn = page |> press("k") |> press("l") |> press("e")
    assert(str.contains(drawn.text(), "candles   log scale   events hidden"))
    assert(len(filter(["╽", "╿", "┃"], (glyph) => str.contains(drawn.text(), glyph))) == 3, "candles are drawn")
    let other = drawn |> press("down") |> settle()
    assert_eq(other.model().market.view.style, "line")
    let again = other |> press("up") |> press("esc") |> press("enter") |> settle()
    let view = again.model().market.view
    assert_eq((view.style, view.is_log, view.shows_events), ("candles", true, false))
}

test "i goes through the studies and back to none" {
    let page = market_page(started((180, 45)))
    let trend = page |> press("i")
    assert(str.contains(trend.text(), "VWAP"))
    let momentum = trend |> press("i")
    assert(str.contains(momentum.text(), "RSI 14"))
    let none = fold(0..3, momentum, (screen, unused) => screen |> press("i"))
    assert_eq(none.model().market.view.study, "")
}

test "c compares: the picker suggests, Enter adds and takes off, and the lines are percentages" {
    // The first on the list may be the index itself, which is not offered.
    let first_page = market_page(started((180, 45)))
    let page = if first_page.model().detail_symbol == "^GSPC" => first_page |> press("j") |> settle() else => first_page
    let open = page |> press("c") |> settle()
    assert_eq(open.focused(), "picker")
    assert(str.contains(open.text(), "S&P 500") && str.contains(open.text(), "the market"), open.text())
    let one = open |> press("enter") |> settle()
    assert_eq(one.model().market.view.compares, ["^GSPC"])
    let compared = one |> press("esc") |> settle()
    assert(str.contains(compared.text(), "ahead of ^GSPC by 0.0 points"), compared.text())
    assert_eq((compared |> press("c") |> press("enter")).model().market.view.compares, [])
    let typed = open |> type("apple") |> advance(300) |> settle()
    assert(any(typed.model().market.picker.found, (choice) => choice.symbol == "AAPL"), "the search answered")
    assert_eq((open |> press("esc")).focused(), "detail")
}

test "w says why it moved, and Esc goes back to the chart" {
    let page = market_page(started((180, 45)))
    let why = page |> press("w") |> settle()
    assert(str.contains(why.text(), "Why " + page.model().detail_symbol + " moved"))
    assert(str.contains(why.text(), "What happened") || str.contains(why.text(), "daily prices"))
    let back = why |> press("esc")
    assert_eq((back.model().market.is_explaining, back.focused(), back.model().mode), (false, "detail", "detail"))
}

test "1 to 3 and a click on the edge change the page's tab, which the symbol keeps; chart keys wait on the chart" {
    let page = market_page(started((180, 45)))
    let financials = page |> press("2") |> settle()
    assert_eq(financials.model().market.view.tab, "financials")
    assert(!str.contains(financials.text(), "last close"), "the chart is gone")
    assert_eq((financials |> press("i")).model().market.view.study, "")
    assert_eq((financials |> press("q")).model().market.view.is_yearly, true)
    let (x, y) = find(financials, "Earnings")
    let earnings = financials |> click((x, y)) |> settle()
    assert_eq(earnings.model().market.view.tab, "earnings")
    assert_eq((earnings |> press("esc") |> press("enter") |> settle()).model().market.view.tab, "earnings")
    assert_eq((earnings |> press("down") |> settle()).model().market.view.tab, "earnings", "the next symbol opens on the same tab")
    assert_eq((earnings |> press("1")).model().market.view.tab, "chart")
}

test "p picks the peers of a symbol, s sorts them; picking them leaves the comparisons alone" {
    let page = market_page(started((180, 45))) |> press("4") |> settle()
    let picked = page |> press("p") |> settle() |> press("enter") |> press("esc") |> settle()
    let view = picked.model().market.view
    assert_eq((len(view.peers), view.compares), (1, []))
    assert(str.contains(picked.text(), view.peers[0]) && str.contains(picked.text(), "Median"))
    assert_eq((picked |> press("s")).model().market.view.peer_sort, "earnings")
}

test "the risk page has the falls, the days and the months, and scrolls" {
    let page = market_page(started((100, 30))) |> press("5") |> settle()
    assert(str.contains(page.text(), "Below its highest close"))
    let down = page |> press("ctrl+d")
    assert(down.model().market.scroll > 0 && !str.contains(down.text(), "Below its highest close"))
    assert_eq((down |> press("ctrl+u")).model().market.scroll, 0)
}

test "a note is kept on its day with its price, changed, deleted and brought back" {
    let page = market_page(started((180, 45)))
    let symbol = page.model().detail_symbol
    let notes_in = (app) => map(app.model().market.notes[symbol] ?? [], (note) => note.words)
    let noted = page |> press(",") |> press(",") |> press("n") |> type("sold half") |> press("esc") |> settle()
    let drawing = noted.model().market.drawing
    assert_eq(notes_in(noted), ["sold half"])
    assert_eq(noted.model().market.notes[symbol][0].price, drawing.quote.points[len(drawing.quote.points) - 2])
    assert(any(drawing.markers ?? [], (marker) => marker.sign == "N") || str.contains(noted.text(), "N"), "the chart marks it")
    let tab = noted |> press("6") |> settle()
    assert(str.contains(tab.text(), "sold half"))
    // Enter has it in the Notebook, and Esc comes back to the page
    let opened = tab |> press("enter")
    assert_eq((opened.model().mode, focused(opened)), ("notebook", "note:body"))
    let changed = opened |> press("tab") |> type(" at noon") |> press("esc") |> press("esc") |> settle()
    assert_eq((notes_in(changed), changed.model().mode), (["sold half at noon"], "detail"))
    let deleted = changed |> press("x") |> settle()
    assert_eq((notes_in(deleted), notes_in(deleted |> press("u") |> settle())), ([], ["sold half at noon"]))
}

test "a starts an alert at the price under the cursor, and the page shows it" {
    let page = market_page(started((180, 45)))
    let symbol = page.model().detail_symbol
    let set = page |> press(",") |> press("a") |> press("enter") |> settle()
    let drawing = page.model().market.drawing
    assert_eq(map(filter(set.model().alerts, (alert) => alert.symbol == symbol), (alert) => math.round(alert.value)), [math.round(last(drawing.quote.points))])
    assert(str.contains(set.text(), "Alert "))
}

test "m measures from the cursor to where it goes next, either way, and m ends it" {
    let page = market_page(started((180, 45)))
    let measured = page |> press(".") |> press("m") |> press(",") |> press(",")
    assert(str.contains(measured.text(), "measured") && str.contains(measured.text(), "min"))
    assert_eq(measured.model().market.anchor, measured.model().chart_cursor + 2)
    assert_eq((measured |> press("m")).model().market.anchor, ())
    assert_eq((measured |> press("right") |> settle()).model().market.anchor, (), "another range has other points")
}

test "the chart's cursor moves with , and . and the wheel, and lands where clicked" {
    let page = market_page(started((180, 45)))
    assert_eq(page.model().chart_cursor, ())
    let placed = page |> press(".")
    assert(placed.model().chart_cursor != ())
    let earlier = placed |> press(",") |> press("shift+left")
    assert_eq(earlier.model().chart_cursor, placed.model().chart_cursor - 2)
    assert(str.contains(earlier.text(), "from the range's start") || str.contains(earlier.text(), "from the last close"))
    let wheeled = earlier |> wheel("detail:chart", "up")
    assert(wheeled.model().chart_cursor != earlier.model().chart_cursor, "the wheel moves the cursor")
    let (x, y) = find(page, "┤")
    let clicked = page |> click((x + 4, y))
    assert(clicked.model().chart_cursor != (), "a click places the cursor")
    assert(clicked.model().chart_cursor < 3, `a click near the left edge lands near the start: ${clicked.model().chart_cursor}`)
}

test "s sorts the list by move, by name, then back to your order, and remembers" {
    let markets = started() |> press("3")
    let symbols = (screen) => map(filter(screen.model().rows.markets, (row) => row.kind == "quote"), (row) => row.id)
    let by_move = markets |> press("s")
    assert_eq(by_move.model().market_sort, "change")
    assert(str.contains(by_move.text(), "by move"))
    let by_name = by_move |> press("s")
    assert_eq(symbols(by_name), col.sort_by(symbols(by_name), (symbol) => str.to_lower(by_name.model().quotes[symbol].name)))
    assert_eq((by_name |> press("s")).model().market_sort, "custom")
}

test "the tour steps with arrows, closes with Esc, and g t brings it back" {
    use tui.tour { tour_cards }
    let tour = started() |> press("g t")
    assert_eq(tour.model().tour, 0)
    assert(str.contains(tour.text(), "The panels"))
    let second = tour |> press("right")
    assert_eq(second.model().tour, 1)
    assert_eq((second |> press("left")).model().tour, 0)
    let done = fold(tour_cards(default_config().views), tour, (screen, unused) => screen |> press("enter"))
    assert_eq(done.model().tour, ())
    let closed = second |> press("esc")
    assert_eq(closed.model().tour, ())
    assert_eq(closed.model().mode, "dashboard")
    assert_eq((started() |> press(":") |> type("tour") |> press("enter")).model().tour, 0)
}

test "a first run opens the tour once; closing it remembers" {
    use core.store { open_store }
    let store = unwrap(open_store(":memory:"))
    let first_run = drive(ohmen_program({ ...TEST_BOOT, store: store }), #{ "size": (120, 40), "effects": #{ ...STUBS, "stored": run_task } }) |> settle()
    assert_eq(first_run.model().tour, 0)
    let closed = first_run |> press("esc")
    assert_eq(closed.model().tour, ())
    use core.store { load_meta }
    assert_eq(load_meta(store, "tour_seen"), true)
    let seen = drive(ohmen_program({ ...TEST_BOOT, store: store, meta: #{ "tour_seen": load_meta(store, "tour_seen") } }), #{ "size": (120, 40), "effects": #{ ...STUBS, "stored": run_task } }) |> settle()
    assert_eq(seen.model().tour, ())
}

test "Esc never quits: on the dashboard it does nothing" {
    let screen = started()
    let pressed = screen |> press("esc") |> press("esc")
    assert_eq(pressed.model().mode, "dashboard")
    assert(!any(performed(pressed), (effect) => effect.fx == "quit"))
}

test "a click on a panel's row selects it, a second opens it; a click on a tab picks it" {
    let screen = started((180, 45))
    let (x, y) = find(screen, "Second story")
    let selected = screen |> click((x, y))
    assert_eq(selected.model().focus, "hn")
    assert_eq(selected.model().selected.hn, selected.model().rows.hn[1].id)
    let opened = selected |> click((x, y)) |> settle()
    assert_eq(opened.model().mode, "reader")
    let (tab_x, tab_y) = find(screen, "Best")
    assert_eq((screen |> click((tab_x, tab_y)) |> settle()).model().hn_tab, "best")
}

test "a right-click selects the row and opens its actions; picking one does what its key does" {
    let screen = started((180, 45))
    let menu = screen |> right_click(find(screen, "Second story"))
    assert_eq(menu.model().selected.hn, menu.model().rows.hn[1].id)
    assert(menu.model().menu != ())
    assert_eq(focused(menu), "menu:entry:0")
    assert(find(menu, "Save, or unsave") != ())
    let saved = menu |> click(find(menu, "Save, or unsave")) |> settle()
    assert_eq(saved.model().menu, ())
    assert_eq(saved.model().items[saved.model().rows.hn[1].id].state, "saved")
    // the same menu from the keyboard; Esc closes it
    let closed = screen |> press(".") |> press("esc")
    assert_eq(closed.model().menu, ())
    assert_eq(focused(closed), "panel:hn")
}

test "hover lights a row and draws only when the row changes; a hint click does its key" {
    let screen = started((180, 45))
    let (x, y) = find(screen, "Second story")
    let lit = screen |> hover((x, y))
    assert_eq(lit.model().hover, { place: "hn", index: 1 })
    let frames = runtime_of(lit).frames
    let along = lit |> hover((x + 3, y))
    assert_eq(runtime_of(along).frames, frames)
    assert_eq((along |> hover((x, 0))).model().hover, ())
    let read_hint = first(filter(0..12, (index) => str.contains(show(node(screen, "hint:" + to_string(index))), " open\"")))
    assert_eq((screen |> click("hint:" + to_string(read_hint)) |> settle()).model().mode, "reader")
}

test "each panel's title starts with the digit that focuses it, at every width; the focused one's digit is lit with it" {
    use tui.model { PANELS, PANEL_TITLES }
    use tui.view_names { digit_of_view }
    use heddle.lib.theme { style_attrs, BOLD }
    for size in [(180, 45), (120, 35), (80, 24)] {
        let screen = started(size)
        let shown = filter(PANELS, (panel) => find(screen, PANEL_TITLES[panel]) != ())
        assert(contains(shown, "hn"), `${show(size)}: Hacker News is on screen`)
        for panel in shown {
            let digit = digit_of_view(default_config().views, panel)
            assert(find(screen, digit + " " + PANEL_TITLES[panel]) != (), `${show(size)}: ${panel} shows ${digit}`)
            assert_eq((screen |> press(digit)).model().focus, panel)
        }
    }
    let screen = started((180, 45))
    // under the strip of views, which has the same words
    let in_the_panels = (words) => first(filter(map(2..45, (y) => (str.index_of(screen_line(screen, y), words), y)), (place) => place[0] != ()))
    let (focused_x, focused_y) = in_the_panels("4 Hacker News")
    let (other_x, other_y) = in_the_panels("5 Headlines")
    let grid = cells(screen)
    // the focused digit is in the title's light; another's is quiet, not bold
    assert_eq(grid.st[focused_y][focused_x], grid.st[focused_y][focused_x - 1])
    assert(grid.st[other_y][other_x] != grid.st[other_y][other_x + 2])
    assert_eq(style_attrs(grid.st[other_y][other_x]) / BOLD % 2, 0)
}

test "j in Hacker News leaves every other panel's memo inputs as they were" {
    use tui.view { panel_inputs }
    let screen = started((180, 45))
    let moved = screen |> press("j")
    assert(panel_inputs(moved.model(), "hn", 60, 40) != panel_inputs(screen.model(), "hn", 60, 40))
    for panel in ["headlines", "feeds", "markets", "todos", "system"] {
        assert_eq(panel_inputs(moved.model(), panel, 60, 20), panel_inputs(screen.model(), panel, 60, 20))
    }
}

// What screen row `y` shows in the column of Hacker News: its text, and the
// style of every cell but a blank one (a space's colour shows nothing,
// and Heddle may leave one there from before).
fn row_cells(screen, y) = {
    use tui.plan { plan_columns }
    use heddle.lib.theme { style_bg }
    let plan = plan_columns(screen.model())
    let (start, width) = (plan[0].width + 1, plan[1].width)
    let grid = cells(screen)
    let characters = take(skip(str.chars((screen_text(screen) |> str.lines())[y]), start), width)
    str.join(characters, "") + show(map(0..len(characters), (x) => if characters[x] == " " => style_bg(grid.st[y][start + x]) else => grid.st[y][start + x]))
}

test "the focused list keeps its rows only while they stay: read, saved, an age, the theme and a column's width show on the next frame" {
    use tui.plan { plan_columns }
    let screen = started((180, 45))
    let (_, second_y) = find(screen, "Second story")
    let before = row_cells(screen, second_y)
    // the second row as a program started on the same model draws it
    let fresh = (driver) => row_cells(drive({ ...PROGRAM, init: (args) => (driver.model(), [focus("panel:hn")]) }, #{ "size": (180, 45), "effects": STUBS }), second_y)
    let shows = (driver, what) => {
        assert(row_cells(driver, second_y) != before, what + " changes the row")
        assert_eq((what, row_cells(driver, second_y)), (what, fresh(driver)))
    }
    // each changed on the second row, then the selection moved: only the
    // selection moved last, and the second row is not the selected one
    shows(screen |> press("j") |> press("m") |> press("k"), "read")
    shows(screen |> press("j") |> press("s") |> press("k"), "saved")
    // 1h34m old at the start: 26 minutes on it reads 2h
    let later = screen |> send({ tag: "now", result: NOW + 26 * 60 }) |> settle() |> press("j") |> press("k")
    assert(str.contains(row_cells(later, second_y), "2h"), "the age ticks over")
    shows(later, "the age")
    shows(screen |> press(":") |> type("theme stark") |> press("enter") |> press("j") |> press("k"), "the theme")
    let gutter_x = plan_columns(screen.model())[0].width
    shows(screen |> drag((gutter_x, 10), (gutter_x - 12, 10)) |> press("j") |> press("k"), "the width")
}

test "the gap between columns drags to resize them, kept per layout; = puts them back" {
    use tui.plan { plan_columns }
    let screen = started((180, 45))
    let before = map(plan_columns(screen.model()), (placed) => placed.width)
    let gutter_x = plan_columns(screen.model())[0].width
    let dragged = screen |> drag((gutter_x, 10), (gutter_x + 12, 10))
    let after = map(plan_columns(dragged.model()), (placed) => placed.width)
    assert_eq(after[0], before[0] + 12)
    assert_eq(after[1], before[1] - 12)
    // kept as shares: the same split at another width, the keys too
    let wider = dragged |> resize(200, 45)
    assert(plan_columns(wider.model())[0].width > plan_columns(started((200, 45)).model())[0].width)
    assert_eq(map(plan_columns((dragged |> press("=")).model()), (placed) => placed.width), before)
    let widened = screen |> press(">")
    assert_eq(plan_columns(widened.model())[1].width, before[1] + 4)
}

test "/ searches everything as you type, a typo too; Enter opens it and keeps the search" {
    let screen = started((180, 45))
    let box = screen |> press("/")
    assert_eq(focused(box), "find")
    let typed = box |> type("secnod") |> settle()
    assert_eq(typed.model().find_box.found[0].candidate.title, "Second story")
    assert(find(typed, "Hacker News") != ())
    let opened = typed |> press("enter") |> settle()
    assert_eq(opened.model().mode, "reader")
    assert_eq(opened.model().reader.item_id, typed.model().find_box.found[0].candidate.ref)
    assert_eq(opened.model().searches, ["secnod"])
    // the recent search shows on an empty line; Enter there searches it again
    let again = opened |> press("esc") |> press("/")
    assert(find(again, "secnod") != ())
    assert_eq((again |> press("enter") |> settle()).model().find_box.query, "secnod")
}

test "a scope narrows the search; Tab filters the panel instead; Esc closes" {
    let screen = started((180, 45))
    let scoped = screen |> press("/") |> type("todo: story") |> settle()
    assert(all(scoped.model().find_box.found, (found) => found.candidate.kind == "todo"))
    let narrowed = screen |> press("/") |> type("second") |> settle() |> press("tab")
    assert_eq(narrowed.model().find_box, ())
    assert_eq(narrowed.model().filters.hn, "second")
    assert_eq(len(narrowed.model().rows.hn), 1)
    let closed = screen |> press("/") |> type("x") |> press("esc")
    assert_eq(closed.model().find_box, ())
    assert_eq(focused(closed), "panel:hn")
}

test "the System panel sums up the machine; Enter opens the System view" {
    let screen = started((180, 45)) |> advance(1000)
    assert(str.contains(screen.text(), "System"))
    for words in ["CPU ", "Memory ", "disk "] { assert(str.contains(screen.text(), words), screen.text()) }
    let view = screen |> press("8") |> press("enter") |> settle()
    assert_eq(view.model().mode, "system")
    assert(str.contains(view.text(), "PID"))
    assert(str.contains(view.text(), "WindowServer"))
    assert(str.contains(view.text(), "battery 64%"))
    assert_eq((view |> press("esc")).model().mode, "dashboard")
}

test "the process table sorts by c m p n and by a heading click, filters, and nests" {
    let view = started((180, 45)) |> press("g s") |> settle()
    let first_pid = (screen) => {
        use tui.system_actions { shown_processes }
        shown_processes(screen.model())[0].process.pid
    }
    assert_eq(first_pid(view), 900)
    assert_eq(first_pid(view |> press("m")), 412)
    assert_eq(first_pid(view |> press("p")), 1)
    assert_eq(first_pid(view |> press("n")), 412)
    let (x, y) = find(view, "PID")
    assert_eq((view |> click((x, y))).model().system.sort, "pid")
    let filtered = view |> press("ctrl+f") |> type("helper") |> press("enter")
    assert_eq(first_pid(filtered), 415)
    assert(str.contains(filtered.text(), "/helper"))
    assert_eq((filtered |> press("esc")).model().filters.system, "")
    let tree = view |> press("p") |> press("t")
    assert(str.contains(tree.text(), "└ Editor"))
}

test "j and k and the wheel move the selection; Enter or a second click shows the detail" {
    let view = started((180, 45)) |> press("g s") |> settle()
    let moved = view |> press("j")
    assert_eq(moved.model().system.selected, 412)
    assert_eq((moved |> press("k")).model().system.selected, 900)
    assert_eq((view |> wheel("system:page", "down")).model().system.selected, 1)
    let detail = moved |> press("enter") |> settle()
    assert_eq(detail.model().system.detail_pid, 412)
    assert(str.contains(detail.text(), "127.0.0.1:5173"))
    assert(str.contains(detail.text(), "Editor Helper 415"))
    let closed = detail |> press("esc")
    assert_eq(closed.model().system.detail_pid, ())
    assert_eq(closed.model().mode, "system")
    let (x, y) = find(view, "412 Editor")
    let clicked = view |> click((x, y))
    assert_eq(clicked.model().system.selected, 412)
    assert_eq((clicked |> click((x, y)) |> settle()).model().system.detail_pid, 412)
}

test "x asks before stopping a process: TERM first, then KILL is offered" {
    let view = started((180, 45)) |> press("g s") |> settle() |> press("j")
    let asked = view |> press("x")
    assert_eq(asked.model().system.stopping.signal, "TERM")
    assert(str.contains(asked.text(), "Ask Editor (412) to stop?"), "the question shows")
    assert_eq((asked |> press("esc")).model().system.stopping, ())
    assert(!any(performed(asked |> press("esc")), (effect) => show(effect.tag) == "system.signalled"))
    let sent = asked |> press("shift+tab") |> press("enter") |> settle()
    assert(any(performed(sent), (effect) => show(effect.tag) == "system.signalled"), "the signal is sent: " + show(sent.model().notice))
    assert(str.contains(sent.model().notice, "Asked Editor (412) to stop"), sent.model().notice)
    let again = sent |> press("x")
    assert_eq(again.model().system.stopping.signal, "KILL")
    assert(str.contains(again.text(), "Force quit"), "force is offered")
}

test "the machine is sampled each second while System shows, every ten seconds while not" {
    let overview = started((180, 45))
    let sampled = (screen) => len(filter(performed(screen), (effect) => show(effect.tag) == "system.sampled"))
    assert(sampled(overview |> advance(3000)) >= 2)
    let reading = overview |> press("L") |> settle()
    let before = sampled(reading)
    assert_eq(sampled(reading |> advance(9000)), before)
    assert_eq(sampled(reading |> advance(10500)), before + 1)
    // the graphs kept their minute
    assert(len((reading |> advance(10500)).model().system.history.memory) > 0)
}

test "on macOS iostat's line each second brings the CPU and asks for the rest" {
    use heddle.test { stream_line, stream_running }
    let mac = drive(ohmen_program({ ...TEST_BOOT, macos: true }), #{ "size": (180, 45), "effects": STUBS }) |> settle() |> press("g s") |> settle()
    assert(stream_running(mac, "system.iostat"))
    let header = mac |> stream_line("system.iostat", "      cpu    load average")
    let sampled = (screen) => len(filter(performed(screen), (effect) => show(effect.tag) == "system.sampled"))
    let before = sampled(header)
    let reading = header |> stream_line("system.iostat", "  20  5 75  2.73 3.10 2.68") |> settle()
    assert_eq(sampled(reading), before + 1)
    assert_eq(reading.model().system.cpu, 0.25)
    assert(str.contains(reading.text(), "25%"))
    assert(!stream_running(reading |> press("esc") |> press("L") |> settle(), "system.iostat"))
}

test "z on the System panel opens the full page at every size: tiles, detail and the table" {
    for (size, has_detail) in [((180, 45), true), ((120, 35), true), ((90, 30), true), ((60, 24), false)] {
        let page = started(size) |> advance(1000) |> press("8") |> press("z") |> settle() |> advance(1000)
        assert_eq(page.model().mode, "system")
        let words = page.text()
        assert(str.contains(words, "PID"), show(size) + ": the table's heading")
        use tui.system_actions { shown_processes }
        assert(str.contains(words, shown_processes(page.model())[0].process.name), show(size) + ": a process row")
        assert(str.contains(words, "Memory") && str.contains(words, "Network") && str.contains(words, "Disk"), show(size) + ": the tiles")
        assert_eq(str.contains(words, "compressed"), has_detail)
        assert(!str.contains(words, "enter for more"))
        assert_eq((page |> press("z")).model().mode, "dashboard")
    }
}

fn symbols_shown(screen) = map(filter(screen.model().rows.markets, (entry) => entry.kind == "quote"), (entry) => entry.id)

test "Markets has an overview: indices, rates, sectors by their move, the day's movers; Enter opens any of them" {
    let overview = started() |> press("3") |> press("z") |> press("]") |> settle()
    assert_eq(overview.model().market_tab, "overview")
    let text = overview.text()
    assert(str.contains(text, "Nasdaq") && str.contains(text, "10-year yield"), text)
    assert_eq(len(symbols_shown(overview)), 5 + 5 + 11 + 6)
    assert(any(overview.model().rows.markets, (entry) => entry.kind == "note" && str.contains(entry.text, "fred_key")), "without a key it says how to have the economic figures")
    let mover = overview |> press("G")
    let page = mover |> press("enter") |> settle()
    assert_eq(page.model().mode, "detail")
    assert_eq(page.model().detail_symbol, last(symbols_shown(overview)))
    assert_eq((page |> press("esc")).model().market_tab, "overview")
}

test "the watchlist as a table: s sorts it by its columns, S turns it round, a heading click sorts too" {
    let table = started() |> press("3") |> press("z") |> press("]") |> press("]") |> settle()
    assert(str.contains(table.text(), "Off high"), table.text())
    assert_eq(len(symbols_shown(table)), len(table.model().watchlist))
    let sorted = table |> press("s")
    assert_eq(sorted.model().table_sort, { column: "last", is_reversed: false })
    assert((sorted |> press("S")).model().table_sort.is_reversed)
    let (x, y) = find(table, "1M")
    assert_eq((table |> click((x, y))).model().table_sort.column, "month")
    let columns = table |> press(":") |> type("columns last volume") |> press("enter")
    assert(str.contains(columns.text(), "Volume") && !str.contains(columns.text(), "Off high"))
}

test "a screen is a tab of the table with the symbols that pass it, until it is dropped" {
    let markets = started() |> press("3") |> press("z")
    let screened = markets |> press("v") |> type("rising percent > 50") |> press("enter") |> settle()
    assert_eq(screened.model().market_tab, "screen:rising")
    assert_eq(symbols_shown(screened), [])
    assert(str.contains(screened.text(), "None of your symbols has percent > 50 now"))
    let falling = screened |> press("v") |> type("falling percent < 0") |> press("enter") |> settle()
    assert_eq(len(symbols_shown(falling)), len(falling.model().watchlist))
    let dropped = falling |> press(":") |> type("screen remove rising") |> press("enter")
    assert_eq(map(dropped.model().screens, (screen) => screen.name), ["falling"])
}

test "Filings lists what the watchlist filed; a filing opens in the browser, or in the reader with the SEC's contact set" {
    let filings = started() |> press("3") |> press("z") |> press("[") |> settle()
    assert(str.contains(filings.text(), "Quarterly report to 2026-10-31"), filings.text())
    let browsed = filings |> press("enter")
    assert(any(performed(browsed), (effect) => effect.tag == "opened"))
    assert_eq(len((filings |> press("t")).model().todos), 1)
    let config = default_config()
    let with_contact = ohmen_program({ ...TEST_BOOT, config: { ...config, markets: { ...config.markets, sec_contact: "A Reader reader@example.com" } } })
    let read = drive(with_contact, #{ "size": (120, 40), "effects": STUBS }) |> settle() |> press("3") |> press("z") |> press("[") |> settle() |> press("enter") |> settle()
    assert_eq(read.model().mode, "reader")
    assert(str.contains(read.text(), "The quarterly report itself."), read.text())
}

test "7 on a company's page is what it filed and its insiders; . and Enter open one" {
    let markets = started() |> press("3")
    let page = fold(0..len(filter(take(markets.model().rows.markets, col.index_of(map(markets.model().rows.markets, (entry) => entry.id), "AAPL")), (entry) => entry.kind == "quote")), markets, (screen, unused) => screen |> press("j")) |> press("enter") |> settle() |> press("7") |> settle()
    let text = page.text()
    assert(str.contains(text, "Insiders, 90 days") && str.contains(text, "2 reports of trades") && str.contains(text, "Results"), text)
    let next = page |> press(".")
    assert_eq(next.model().market.filing_at, 1)
    assert(any(performed(next |> press("enter")), (effect) => effect.tag == "opened"))
    assert_eq(len((next |> press("t")).model().todos), 1)
}

test "F gives a to-do the window: its time counts down, also from elsewhere, and its notes are kept" {
    let working = started() |> press("2") |> press("a") |> type("write the report fri") |> press("enter") |> press("F") |> settle() |> send({ tag: "now", result: NOW })
    assert_eq(working.model().mode, "work")
    let text = working.text()
    assert(str.contains(text, "write the report") && str.contains(text, "25:00") && str.contains(text, "No notes yet"), text)
    assert(!str.contains(text, "Second story"), "the panels are gone")
    let counted = working |> send({ tag: "now", result: NOW + 90 })
    assert(str.contains(counted.text(), "23:30"), counted.text())
    let noted = counted |> press("n") |> type("ask Ada for the numbers") |> press("enter") |> press("n") |> type("then the summary") |> press("enter")
    assert_eq(noted.model().todos[0].notes, ["ask Ada for the numbers", "then the summary"])
    let changed = noted |> press("k") |> press("enter") |> type(" today") |> press("enter")
    assert_eq(changed.model().todos[0].notes[0], "ask Ada for the numbers today")
    assert_eq((changed |> press("x")).model().todos[0].notes, ["then the summary"])
    assert_eq((changed |> press("x") |> press("u")).model().todos[0].notes, changed.model().todos[0].notes)
    let stopped = changed |> press("space") |> send({ tag: "now", result: NOW + 600 })
    assert(str.contains(stopped.text(), "23:30"), "a stopped clock stands")
    let away = changed |> press("esc") |> send({ tag: "notice.clear" }) |> send({ tag: "now", result: NOW + 300 })
    assert_eq(away.model().mode, "dashboard")
    assert(str.contains(away.text(), "20 min left"), away.text())
    let over = away |> send({ tag: "now", result: NOW + 1600 })
    assert(str.contains(over.text(), "25 minutes are up"), over.text())
    let done = changed |> press("d")
    assert_eq((done.model().mode, done.model().todos[0].done_at > 0, done.model().work), ("dashboard", true, ()))
}

// Row `y` of the screen as text, a character a cell.
fn screen_line(screen, y) = str.join(cells(screen).ch[y], "")

// Today's rows of one kind.
fn today_rows_of(screen, kind) = filter(screen.model().rows.today, (entry) => entry.kind == kind)

// Down the page to its first row of a kind.
fn at_today(screen, kind) = {
    let rows = filter(screen.model().rows.today, (entry) => entry.id != ())
    let steps = col.index_of(map(rows, (entry) => entry.kind), kind)
    fold(0..steps, screen |> press("g") |> press("g"), (moved, unused) => moved |> press("j"))
}

test "g d is the day's brief, each line opening what it is about, Esc coming back to it" {
    let brief = started() |> press("2") |> press("a") |> type("write the report today") |> press("enter") |> press("g") |> press("d") |> settle()
    let text = brief.text()
    for words in ["To-dos due", "write the report", "Biggest moves on your list", "Hacker News, the last day", "Starred feeds"] { assert(str.contains(text, words), words + " in " + text) }
    let symbol = brief |> at_today("quote") |> press("enter") |> settle()
    assert_eq(symbol.model().mode, "detail")
    assert_eq((symbol |> press("esc")).model().mode, "today", "back to the brief")
    let story = brief |> at_today("item") |> press("enter") |> settle()
    assert_eq((story.model().mode, (story |> press("esc")).model().mode), ("reader", "today"))
    let done = brief |> at_today("todo") |> press("space")
    assert(done.model().todos[0].done_at > 0)
    assert_eq(len((brief |> at_today("item") |> press("t")).model().todos), 2)
    assert_eq((brief |> press("esc")).model().mode, "dashboard")
    assert_eq((brief |> press("3")).model().mode, "dashboard", "a digit goes to its panel")
    assert_eq((brief |> press("?")).model().help, "today")
}

test "the Agenda has what is dated by week, month and day" {
    let agenda = started() |> press("2") |> press("a") |> type("write the report today") |> press("enter") |> press("g") |> press("d") |> press("]") |> settle()
    assert(str.contains(agenda.text(), "14 Dec to 20 Dec 2026") && str.contains(agenda.text(), "Tue 15 Dec, today"), agenda.text())
    assert_eq(len(today_rows_of(agenda, "todo")), 1)
    assert_eq(len(today_rows_of(agenda |> press("right"), "todo")), 0)
    assert_eq(len(today_rows_of(agenda |> press("right") |> press("0"), "todo")), 1)
    let month = agenda |> press("v") |> settle()
    assert(str.contains(month.text(), "Dec 2026") && str.contains(month.text(), "Mon    Tue    Wed"), month.text())
    assert_eq(len(today_rows_of(month, "week")), 5)
    assert(str.contains((month |> press("right")).text(), "Jan 2027"))
    assert(str.contains((month |> press("v")).text(), "Tue 15 Dec 2026"))
}

test "a place added to Today's weather has its hours and its week, and d drops it" {
    let weather = started() |> press("g") |> press("d") |> press("[") |> press("a") |> type("Boston") |> press("enter") |> settle()
    assert_eq((weather.model().today_tab, weather.model().weather_places), ("weather", ["Boston"]))
    let text = weather.text()
    assert(str.contains(text, "Boston, the next 24 hours") && str.contains(text, "Rain %") && str.contains(text, "The week"), text)
    assert_eq(len(today_rows_of(weather, "weather_day")), 7)
    assert_eq((weather |> press("d")).model().weather_places, [])
    let unknown = weather |> press("a") |> type("Nowhereville") |> press("enter") |> settle()
    assert(str.contains(unknown.text(), "no such place"), unknown.text())
}

test "an alert that went off is on Today, f in Feeds stars a feed for it, and ohmen can open on it" {
    let alerted = started() |> press(":") |> type("watch AAPL above 1") |> press("enter") |> send({ tag: "quotes.fetched", result: Ok({ quotes: map_values(started().model().quotes), failures: [], range: "1d" }) })
    assert_eq(map(alerted.model().alerts_fired, (fired) => fired.symbol), ["AAPL"])
    assert_eq(len(today_rows_of(alerted |> press("g") |> press("d") |> settle(), "alert")), 1)
    let starred = started() |> press("6") |> press("f")
    assert_eq(starred.model().starred_feeds, [FEED_URL])
    let on_today = drive(ohmen_program({ ...TEST_BOOT, config: { ...default_config(), layout: "today" } }), #{ "size": (80, 24), "effects": STUBS }) |> settle()
    assert_eq((on_today.model().mode, (on_today |> press("esc")).model().mode), ("today", "dashboard"))
}

fn topics_rows_of(screen, kind) = filter(screen.model().rows.topics, (entry) => entry.kind == kind)

test "g w lists the topics; a word, a phrase or an industry is followed, changed and dropped" {
    let topics = started() |> press("g") |> press("w") |> settle()
    assert_eq(map(topics_rows_of(topics, "topic"), (entry) => entry.text), ["CX / CRM"])
    let followed = topics |> press("a") |> type("Second story") |> press("enter") |> settle()
    assert_eq((followed.model().keywords, followed.model().topic_name), (["second story"], "second story"))
    assert(str.contains(followed.text(), "Second story") && str.contains(followed.text(), "Mentions a day"), followed.text())
    assert_eq(len(topics_rows_of(followed, "item")), 1, "the one that mentions it")
    let noted = followed |> press("n") |> type("ask who wrote it") |> press("esc")
    assert_eq(map(noted.model().notebook.notes, (note) => (note.link, note.title)), [("topic:second story", "ask who wrote it")], "n writes a note about the topic")
    let list = noted |> press("esc")
    assert_eq((list.model().mode, list.model().topic_name, len(topics_rows_of(list, "topic"))), ("topics", (), 2))
    let dropped = followed |> press("g") |> press("g") |> press("d")
    assert_eq(dropped.model().keywords, [])
    assert_eq((dropped |> press("u")).model().keywords, ["second story"])
    let industry = topics |> press("a") |> type("Chips: gpu, chip maker; NVDA aapl") |> press("enter") |> settle()
    assert_eq(last(industry.model().industries), { name: "Chips", words: ["gpu", "chip maker"], symbols: ["NVDA", "AAPL"] })
    assert_eq((industry |> press("right")).model().topic_name, "CX / CRM")
    assert_eq((topics |> press("?")).model().help, "topics")
}

test "an industry's page has its companies, set against the S&P 500; Enter opens one and Esc comes back" {
    let page = started() |> press("g") |> press("w") |> settle() |> press("enter") |> settle()
    let text = page.text()
    for words in ["Companies", "HUBS", "FRSH", "The group", "S&P 500", "a month"] { assert(str.contains(text, words), words + " in " + text) }
    assert_eq(len(topics_rows_of(page, "company")), 7)
    let company = page |> press("enter") |> settle()
    assert_eq((company.model().mode, company.model().detail_symbol), ("detail", "SAP"))
    let back = company |> press("esc")
    assert_eq((back.model().mode, back.model().topic_name), ("topics", "CX / CRM"))
}

test "Saved has what you saved with its time, tags and whether it is finished" {
    let saved = started() |> press("s") |> press("g") |> press("w") |> press("]") |> settle()
    assert_eq((saved.model().topics_tab, len(topics_rows_of(saved, "saved"))), ("saved", 1))
    let id = topics_rows_of(saved, "saved")[0].id
    let tagged = saved |> press("e") |> type("later #AI") |> press("enter")
    assert_eq(tagged.model().library[id].tags, ["later", "ai"])
    assert(str.contains(tagged.text(), "#later #ai"), tagged.text())
    let finished = tagged |> press("m")
    assert(finished.model().library[id].finished_at > 0 && finished.model().items[id].state == "saved", "still saved")
    assert_eq((finished |> press("m")).model().library[id].finished_at, 0)
    let to_read = finished |> press("v")
    assert_eq((to_read.model().saved_show, len(topics_rows_of(to_read, "saved"))), ("to_read", 0))
    assert(str.contains((fold(0..5, saved, (screen, unused) => screen |> press("v"))).text(), "Opened, by source"))
}

test "v in the reader highlights a paragraph, with a note, and Saved lists it" {
    let reader = started() |> press("6") |> press("enter") |> settle()
    let marking = reader |> press("v")
    assert_eq(marking.model().marking, 0)
    let id = reader.model().reader.item_id
    let highlighted = marking |> press("enter")
    let kept = highlighted.model().library[id].highlights
    assert_eq((len(kept), highlighted.model().items[id].state), (1, "saved"))
    assert_eq(len((highlighted |> press("enter")).model().library[id].highlights), 0, "Enter again takes it back")
    let noted = marking |> press("n") |> type("worth quoting") |> press("enter")
    assert_eq(map(noted.model().library[id].highlights, (highlight) => highlight.words), ["worth quoting"])
    let stopped = noted |> press("esc")
    assert_eq((stopped.model().marking, stopped.model().mode), ((), "reader"))
    let listed = fold(0..3, stopped |> press("g") |> press("w") |> press("]"), (screen, unused) => screen |> press("v"))
    assert(str.contains(listed.text(), "worth quoting"), listed.text())
}

test "every view is on the line under the top bar, a click or its digit away, at every width" {
    use tui.view_names { digit_of_view }
    let views = default_config().views
    let place_of_screen = (screen) => if contains(["today", "topics"], screen.model().mode) => screen.model().mode else => screen.model().focus
    for size in [(160, 45), (120, 40), (80, 24), (60, 20)] {
        let screen = started(size)
        let strip = screen_line(screen, 1)
        for name in views {
            let digit = digit_of_view(views, name)
            assert(str.contains(strip, digit), `${show(size)}: ${name} in ${strip}`)
            assert_eq(place_of_screen(screen |> press(digit)), name)
            let x = str.index_of(strip, digit)
            assert_eq(place_of_screen(screen |> click((x, 1))), name)
        }
        if size[0] >= 80 => { assert(str.contains(strip, "7 Topics"), strip) }
    }
    let page = market_page(started((80, 24)))
    assert(!str.contains(screen_line(page, 1), "7 Topics"), "7 is Filings there")
    assert_eq((page |> click(find(page, "Topics"))).model().mode, "topics")
}

test "the palette and the search go to Today, Topics and Saved" {
    for (words, mode) in [("go to today", "today"), ("go to topics", "topics"), ("go to saved", "topics")] {
        assert_eq((started() |> press("ctrl+p") |> type(words) |> press("enter")).model().mode, mode, words)
    }
    for (words, mode, tab) in [("today", "today", "brief"), ("brief", "today", "brief"), ("agenda", "today", "agenda"), ("topics", "topics", "topics"), ("saved", "topics", "saved"), ("library", "topics", "saved")] {
        let model = (started() |> press("/") |> type(words) |> settle() |> press("enter")).model()
        assert_eq((model.mode, if mode == "today" => model.today_tab else => model.topics_tab), (mode, tab), words)
    }
    assert_eq((started() |> press("/") |> type("salesforce") |> settle() |> press("enter")).model().topic_name, "CX / CRM")
}

test "W opens the topic a story or a symbol belongs to, and Esc comes back" {
    let following = started() |> press(":") |> type("watch second story") |> press("enter")
    let topic = following |> press("j") |> press("W")
    assert_eq((topic.model().mode, topic.model().topic_name), ("topics", "second story"))
    assert_eq((topic |> press("esc")).model().focus, "hn")
    let nothing = following |> press("W")
    assert_eq(nothing.model().mode, "dashboard")
    assert(str.contains(nothing.text(), "In none of your topics"), nothing.text())
    let symbol = fold(0..4, started() |> press("3"), (screen, unused) => if screen.model().selected.markets == "MSFT" => screen else => screen |> press("j")) |> press("enter") |> settle()
    assert(str.contains(symbol.text(), "CX / CRM  W"), symbol.text())
    assert_eq((symbol |> press("W")).model().topic_name, "CX / CRM")
}

test "after g a panel lists what can follow, once the pause is over; a key typed at once never shows it" {
    use tui.prefix { PREFIX_PAUSE_MS }
    for size in [(160, 45), (80, 24)] {
        let screen = started(size)
        let before = screen_line(screen, 5)
        let waiting = screen |> press("g")
        assert(!str.contains(waiting.text(), "g then"), "not before the pause")
        let shown = waiting |> advance(PREFIX_PAUSE_MS + 1)
        for words in ["g then", "Go to Today", "Go to Topics", "Recent places", "Themes", "esc cancel"] { assert(str.contains(shown.text(), words), `${show(size)} ${words}: ${shown.text()}`) }
        assert_eq(screen_line(shown, 5), before, "the page behind stays put")
        assert_eq((shown |> press("d")).model().mode, "today")
        for chord in ["esc", "x", "down"] {
            let closed = shown |> press(chord)
            assert_eq((chord, closed.model().prefix, closed.model().mode, focused(closed), closed.model().items), (chord, (), "dashboard", "panel:hn", screen.model().items))
            assert(!str.contains(closed.text(), "g then"))
        }
        let typed = screen |> press("g w") |> advance(PREFIX_PAUSE_MS + 1)
        assert_eq((typed.model().mode, typed.model().prefix), ("topics", ()))
    }
    let screen = started()
    // a wait given up is not the next one's
    let again = screen |> press("g") |> advance(200) |> press("esc") |> press("g") |> advance(200)
    assert_eq(again.model().prefix, { chord: "g", is_shown: false })
    assert_eq((screen |> press("g") |> click("views:topics")).model().mode, "topics")
    // the keys are the place's own: g g is the first row, and the reader's top
    let down = screen |> press("j") |> press("g") |> advance(PREFIX_PAUSE_MS + 1)
    assert(str.contains(down.text(), "First"))
    assert_eq((down |> press("g")).model().at.hn, screen.model().at.hn)
    let read = screen |> press("enter") |> settle() |> press("g") |> advance(PREFIX_PAUSE_MS + 1)
    assert(str.contains(read.text(), "Top"), read.text())
    assert_eq((read |> press("esc")).model().mode, "reader")
    // where you type, g is a letter
    for chord in [":", "/", "ctrl+f"] { assert_eq((chord, (screen |> press(chord) |> type("g") |> advance(PREFIX_PAUSE_MS + 1)).model().prefix), (chord, ())) }
}

test "views are hidden, ordered and numbered in a list, and the whole program follows" {
    let editing = started() |> press("g v")
    assert_eq(focused(editing), "views:list")
    for words in ["[x] 0  Today", "[x] 1  Notebook", "[x] 7  Topics", "space show or hide", "enter", "esc cancel"] { assert(str.contains(str.replace(editing.text(), "↵", "enter"), words), words + editing.text()) }
    let asked = editing |> press("?")
    assert_eq((asked.model().help, focused(asked |> press("esc"))), ("dialogs", "views:list"))
    // Markets first, To-dos and System hidden
    let moved = editing |> press("j j j") |> press("K K K") |> press("j j j") |> press("space") |> press("j j j j j") |> press("space")
    assert(str.contains(screen_line(moved, 1), "0 Markets  1 Today  2 Notebook  3 Hacker News  4 Headlines  5 Feeds  6 Topics"), "the line shows the result as you go: " + screen_line(moved, 1))
    assert_eq((moved |> press("esc")).model().config.views, default_config().views)
    let kept = moved |> press("enter")
    assert_eq(kept.model().config.views, ["markets", "today", "notebook", "hn", "headlines", "feeds", "topics"])
    assert_eq((focused(kept), (kept |> press("0")).model().focus, (kept |> press("1")).model().mode, (kept |> press("6")).model().mode), ("panel:hn", "markets", "today", "topics"))
    assert_eq((kept |> press("7")).model(), kept.model(), "no view has 7 now")
    for words in ["0 Markets", "2 Notebook", "3 Hacker News", "4 Headlines", "5 Feeds"] { assert(str.contains(kept.text(), words), words) }
    assert(!str.contains(kept.text(), "To-dos") && !str.contains(kept.text(), "System"), kept.text())
    let helped = kept |> press("?")
    assert_eq((helped.model().help, (helped |> press("0")).model().help, (helped |> press("6")).model().help), ("hn", "markets", "topics"))
    assert(str.contains((kept |> press("g t")).text(), "0 is Markets"))
    // a hidden view is still found, marked, and shows on its own; Esc comes back
    let searching = kept |> press("/") |> type("to-dos") |> settle()
    assert(str.contains(searching.text(), "hidden"), searching.text())
    let todos = searching |> press("enter")
    assert_eq((todos.model().mode, todos.model().focus, focused(todos)), ("zoom", "todos", "panel:todos"))
    assert(str.contains(screen_line(todos, 1), "6 Topics  To-dos"), screen_line(todos, 1))
    assert_eq((todos |> press("esc")).model().mode, "dashboard")
    assert(contains(["hn", "markets"], (todos |> press("z")).model().focus))
    // L passes over a layout with a hidden panel: focus has the to-dos
    assert_eq(fold(0..3, kept, (screen, unused) => screen |> press("L")).model().layout, "overview")
}

test "the mouse shows, hides and drags views; one always stays" {
    let editing = started((80, 24)) |> press(":") |> type("views") |> press("enter")
    let (x, y) = find(editing, "[x] 5")
    let hidden = editing |> click((x + 1, y))
    assert(str.contains(hidden.text(), "[ ]    Headlines"), hidden.text())
    let dragged = editing |> drag((x + 8, y), (x + 8, y - 5))
    assert_eq(map(take(dragged.model().view_choices.entries, 3), (entry) => entry.name), ["headlines", "today", "notebook"])
    let one = fold(0..9, editing, (screen, unused) => screen |> press("space") |> press("j")) |> press("space")
    assert(str.contains(one.text(), "One view has to stay."), one.text())
    assert_eq((one |> press("enter")).model().config.views, ["system"])
}

test "ohmen starts where the views allow, and with no panels the first page is home" {
    let with_views = (views, size = (120, 40)) => drive(ohmen_program({ ...TEST_BOOT, config: { ...default_config(), views: views } }), #{ "size": size, "effects": STUBS }) |> settle()
    let no_hn = with_views(["today", "feeds", "markets"])
    assert_eq((no_hn.model().mode, no_hn.model().focus, focused(no_hn)), ("dashboard", "feeds", "panel:feeds"))
    assert(!str.contains(no_hn.text(), "Hacker News"))
    let pages = with_views(["topics", "today"])
    assert_eq((pages.model().mode, (pages |> press("1")).model().mode, (pages |> press("1") |> press("esc")).model().mode, (pages |> press("L")).model().mode), ("topics", "today", "topics", "topics"))
    for size in [(160, 45), (80, 24)] {
        let found = with_views(["topics"], size) |> press("/") |> type("markets") |> settle() |> press("enter")
        assert_eq((found.model().mode, found.model().focus), ("zoom", "markets"))
        assert_eq((found |> press("esc")).model().mode, "topics")
    }
}

// The setup over a store and a settings folder of its own, as a first
// run or with settings there already; `with_folder` gets both and the
// folder goes afterwards.
fn with_setup_home(config_text: String | (), check: (Any, Map) -> Any) = {
    use core.store { open_store, save_feed, load_feeds }
    use core.config { DEFAULT_FEEDS }
    let folder = fs.join([os.temp_dir(), "ohmen-setup-test-" + to_string(os.pid())])
    unwrap(fs.create_dir_all(folder))
    let path = fs.join([folder, "config.toml"])
    if config_text != () => { unwrap(fs.write_file(path, config_text)) }
    let store = unwrap(open_store(":memory:"))
    // a first run follows nothing yet
    if config_text != () => { for feed in DEFAULT_FEEDS { unwrap(save_feed(store, new_stored_feed({ ...feed, kind: "feed" }))) } }
    let config = if config_text == () => default_config() else => unwrap(config_from_text(config_text))
    let boot = { ...TEST_BOOT, config: config, config_path: path, store: store, feeds: load_feeds(store), meta: #{ "tour_seen": config_text != () }, setup: if config_text == () => "first" else => () }
    let place = { path: path, store: store }
    for size in [(80, 24), (150, 45)] {
        if config_text == () && fs.exists(path) => { unwrap(fs.remove_file(path)) }
        check(drive(ohmen_program(boot), #{ "size": size, "effects": #{ ...STUBS, "stored": run_task, "config.saved": run_task } }) |> settle(), place)
    }
    unwrap(fs.remove_dir_all(folder))
}

// The search's pause over and its answer in.
fn searched(screen) = screen |> advance(260) |> settle()

test "a first run is set up in five steps, then opens where you chose with everything written" {
    use core.store { load_meta }
    with_setup_home((), (screen, place) => {
        for words in ["Set up ohmen", "City   Interests   Stocks   Views   Look", "Where are you?", "[ Next ]", "next", "esc close"] { assert(str.contains(screen.text(), words), words + screen.text()) }
        assert_eq((focused(screen), fs.exists(place.path), screen.model().tour), ("setup:box", false, ()))
        let found = screen |> type("Boston") |> searched()
        assert(str.contains(found.text(), "Massachusetts, United States"), found.text())
        // Enter adds it, Enter again goes on
        let city = found |> press("enter")
        assert(str.contains(city.text(), "weather and first clock"), city.text())
        let interests = city |> press("enter")
        assert_eq(focused(interests), "setup:interests")
        for words in ["[ ] CX / CRM", "space ticks, Enter continues"] { assert(str.contains(interests.text(), words), interests.text()) }
        assert(!str.contains(interests.text(), "[x]"), "nothing is ticked to start with")
        let stocks = interests |> press("j j j") |> press("space") |> press("tab")
        // backspace on an empty box drops what is selected, a search adds
        let picked = stocks |> press("backspace") |> type("apple") |> press("enter") |> searched()
        assert_eq(map(picked.model().setup.stocks, (stock) => stock.symbol), ["^IXIC", "^DJI", "MSFT", "NVDA", "BTC-USD", "AAPL"])
        let views = picked |> press("enter")
        assert_eq(focused(views), "views:list")
        let hidden = views |> press("j j j j j j j j") |> press("space")
        assert(!str.contains(screen_line(hidden, 1), "System"), screen_line(hidden, 1))
        let look = hidden |> press("enter") |> press("space") |> press("j")
        assert_eq((look.model().look.name, str.contains(look.text(), "[ Finish ]")), ("ink", true))
        let done = look |> press("enter") |> settle()
        let model = done.model()
        assert_eq((model.setup, model.mode, focused(done), model.theme_name), ((), "today", "panel:today", "ink"))
        assert(str.contains(done.text(), "Press ? for the keys"), done.text())
        assert_eq((len(filter(model.feeds, (feed) => feed.folder == "CX / CRM")), len(filter(model.feeds, (feed) => feed.title == "Quanta Magazine"))), (0, 1))
        assert_eq(map(model.industries, (topic) => topic.name), ["Space"])
        assert_eq((load_meta(place.store, "tour_seen"), len(load_meta(place.store, "topics"))), (true, 1))
        // the file says the same, and explains itself as before
        let text = unwrap(fs.read_file(place.path))
        assert_eq(unwrap(config_from_text(text)), model.config)
        assert_eq((model.config.weather.place, model.config.weather.units, model.config.clocks, model.config.layout), ("Boston", "fahrenheit", [{ label: "Boston", zone: "America/New_York" }], "today"))
        assert(str.contains(text, "# Yahoo Finance symbols"))
    })
}

test "the setup stops at any point: keep what was chosen, or nothing; the mouse does it too" {
    with_setup_home((), (screen, place) => {
        let chosen = screen |> type("Boston") |> searched() |> press("enter") |> press("esc")
        assert(str.contains(chosen.text(), "Keep what you chose so far?"), chosen.text())
        assert_eq(focused(chosen |> press("esc")), "setup:box")
        let dropped = chosen |> press("d") |> settle()
        assert_eq((dropped.model().config, unwrap(config_from_text(unwrap(fs.read_file(place.path)))), focused(dropped)), (default_config(), default_config(), "panel:hn"))
        unwrap(fs.remove_file(place.path))
        let kept = chosen |> press("enter") |> settle()
        assert_eq((kept.model().config.weather.place, unwrap(config_from_text(unwrap(fs.read_file(place.path)))).weather.place, kept.model().mode), ("Boston", "Boston", "dashboard"))
        // passing over every step keeps the defaults and follows nothing
        unwrap(fs.remove_file(place.path))
        let passed = fold(0..5, screen, (each, unused) => each |> press("tab")) |> settle()
        assert_eq((passed.model().config, passed.model().setup, passed.model().feeds, passed.model().industries), (default_config(), (), [], []))
        assert_eq((dropped.model().feeds, dropped.model().industries), ([], []))
        // by mouse: a step's name, a tick, Back, a theme, Finish
        let ticked = screen |> click("setup:step:1") |> click("setup:interest:0")
        assert_eq((ticked.model().setup.interests[0].is_on, ticked.model().setup.step, (ticked |> click("setup:back")).model().setup.step), (true, 1, 0))
        let finished = ticked |> click("setup:step:4") |> click("setup:theme:2") |> click("setup:next") |> settle()
        assert_eq((finished.model().theme_name, finished.model().setup), ("paper", ()))
    })
}

test "set up again it starts from your settings, asks before writing and keeps the rest of the file" {
    let mine = "# my own\ntheme = \"moss\"\n\n[markets]\nwatchlist = [\n  \"SAP\",\n  \"CRM\",\n]\nfavourites = [\"CRM\"]\n\n[weather]\nplace = \"Berlin\"\nlatitude = 52.5\nlongitude = 13.4\n\n# home\n[[clocks]]\nlabel = \"Berlin\"\nzone = \"Europe/Berlin\"\n\n[[clocks]]\nlabel = \"Tokyo\"\nzone = \"Asia/Tokyo\"\n\n[hn]\nstories = 12\n"
    with_setup_home(mine, (screen, place) => {
        unwrap(fs.write_file(place.path, mine))
        assert_eq(screen.model().setup, ())
        let opened = screen |> press("g o")
        for words in ["Berlin", "Tokyo"] { assert(str.contains(opened.text(), words), words) }
        assert_eq((map(opened.model().setup.stocks, (stock) => stock.symbol), opened.model().setup.theme, any(opened.model().setup.interests, (interest) => interest.is_on)), (["SAP", "CRM"], "moss", false))
        // nothing chosen, nothing asked and nothing written
        assert_eq((opened |> press("esc")).model().setup, ())
        let passed = fold(0..5, opened, (each, unused) => each |> press("tab"))
        assert_eq((passed.model().setup, passed.model().feeds, unwrap(fs.read_file(place.path))), ((), screen.model().feeds, mine))
        let asked = opened |> press("down") |> press("backspace") |> type("Boston") |> searched() |> press("enter") |> press("tab tab") |> press("backspace") |> press("tab tab tab")
        assert(str.contains(asked.text(), "Write what you chose"), asked.text())
        assert_eq(unwrap(fs.read_file(place.path)), mine, "not before the answer")
        let unused = asked |> press("enter") |> settle()
        let written = mine |> str.replace("watchlist = [\n  \"SAP\",\n  \"CRM\",\n]", "watchlist = [\"CRM\"]") |> str.replace("label = \"Tokyo\"\nzone = \"Asia/Tokyo\"", "label = \"Boston\"\nzone = \"America/New_York\"")
        assert_eq(unwrap(fs.read_file(place.path)), written)
    })
}

test "ohmen setup starts when a city, clocks and stocks are picked already" {
    let settings = "[markets]\nwatchlist = [\"SAP\", \"CRM\"]\n\n[weather]\nplace = \"Berlin\"\nlatitude = 52.5\nlongitude = 13.4\n\n[[clocks]]\nlabel = \"Berlin\"\nzone = \"Europe/Berlin\"\n\n[[clocks]]\nlabel = \"Tokyo\"\nzone = \"Asia/Tokyo\"\n"
    let boot = { ...TEST_BOOT, config: unwrap(config_from_text(settings)), meta: #{ "tour_seen": true }, setup: "again" }
    for size in [(80, 24), (150, 45)] {
        let opened = drive(ohmen_program(boot), #{ "size": size, "effects": STUBS }) |> settle()
        assert_eq((focused(opened), opened.model().setup.home.name, opened.model().setup.is_first), ("setup:box", "Berlin", false))
        let clocks = (screen) => map(screen.model().setup.clocks, (clock) => clock.label)
        assert_eq((clocks(opened), clocks(opened |> press("down") |> press("backspace"))), (["Tokyo"], []))
        // a blank typed is the box's to delete
        let blank = opened |> press("space") |> press("backspace")
        assert_eq((blank.model().setup.box.value, blank.model().setup.home.name), ("", "Berlin"))
    }
}

test "the setup says what a search did not find, has room for three clocks and is found by name" {
    let opened = started((80, 24)) |> press(":") |> type("setup") |> press("enter")
    let nowhere = opened |> type("Xyzzy") |> searched()
    assert(str.contains(nowhere.text(), "Nothing found for"), nowhere.text())
    assert_eq((nowhere |> press("enter")).model().setup.home, ())
    let boston = (screen) => screen |> type("Boston") |> searched() |> press("enter")
    let full = opened |> press("tab") |> press("shift+tab") |> boston() |> boston() |> boston() |> boston()
    assert_eq(len(full.model().setup.clocks), 2)
    assert(str.contains(full.text(), "room for three clocks"), full.text())
    // the letters typed are the box's, also g and ?
    assert_eq((opened |> type("g?")).model().setup.box.value, "g?")
    assert_eq(focused(opened |> press("tab") |> press("?") |> press("esc")), "setup:interests")
    assert_eq((opened |> press("tab") |> press("q")).model().setup, ())
    for step in 0..5 {
        let line = screen_line(fold(0..step, opened, (each, unused) => each |> press("tab")), 23)
        for words in ["next", "esc close"] { assert(str.contains(line, words), line) }
    }
    let found = started() |> press("/") |> type("set up ohmen") |> settle() |> press("enter")
    assert_eq((found.model().setup.step, focused(found)), (0, "setup:box"))
}

test "an interest left out takes its feeds with it unless another has them too" {
    use core.interests { INTERESTS, interest_choices, interest_changes }
    use core.topics { FIRST_INDUSTRIES }
    let all_urls = flatten(map(INTERESTS, (interest) => map(interest.feeds, (feed) => feed.url)))
    assert_eq(len(all_urls), len(col.unique(all_urls)), "each feed belongs to one interest")
    let followed = map(INTERESTS[0].feeds, (feed) => feed.url)
    let again = interest_choices(followed, [INTERESTS[0].topic] + FIRST_INDUSTRIES)
    assert_eq(map(filter(again, (choice) => choice.is_on), (choice) => choice.name), ["Tech"])
    let untouched = interest_changes(again, followed, FIRST_INDUSTRIES)
    assert_eq((untouched.added, untouched.dropped, untouched.industries), ([], [], FIRST_INDUSTRIES))
    let off = interest_changes(map(again, (choice) => { ...choice, is_on: false }), followed, [INTERESTS[0].topic] + FIRST_INDUSTRIES)
    assert_eq((len(off.dropped), off.industries), (len(followed), FIRST_INDUSTRIES))
}

// A start with two hours old data in the cache and every request
// answered by `failed`.
fn started_failing(failed, boot = #{}) = {
    let held = started().model()
    let then = NOW - 7200
    let cached = {
        ...TEST_BOOT, get: (url, headers) => failed, items: map_values(held.items), lists: #{ "top": { ids: [8863, 8864], fetched_at: then } },
        quotes: fold(map_keys(held.quotes), #{}, (all, symbol) => map_set(all, symbol, { ...held.quotes[symbol], fetched_at: then })),
        feeds: map(TEST_BOOT.feeds, (feed) => { ...feed, fetched_at: then }), ...boot,
    }
    drive(ohmen_program(cached), #{ "size": (120, 40), "effects": STUBS }) |> settle()
}

test "with no connection, a timeout or an HTTP error every panel shows the cache and since when, and none is blank" {
    use sources.net { plain_reason }
    assert_eq(plain_reason("GET request failed: error sending request for url (https://a.example/x): client error (Connect): dns error: failed to lookup address"), "no connection")
    assert_eq(plain_reason("timed out"), "timed out")
    for (failed, why) in [(Err("no connection"), "no connection"), (Err("timed out"), "timed out"), (Ok({ status: 503, body: "", headers: #{} }), "HTTP 503")] {
        let screen = started_failing(failed)
        let text = screen.text()
        assert(str.contains(text, "Second story"), why)
        assert(len(str.split(text, "from 15:27")) > 3, why + "\n" + text)
        assert(str.contains(text, if why == "no connection" => "Offline, data from" else => "sources failing"), why + "\n" + text)
        let empty = started_failing(failed, { items: [], lists: #{}, quotes: #{} }).text()
        assert(str.contains(empty, "Hacker News: " + why + ". Trying again"), empty)
        assert(str.contains(empty, "Feeds: " + why + ". Trying again"), empty)
        let reading = screen |> press("j") |> press("enter") |> settle()
        assert(str.contains(reading.text(), "Could not load: " + why + ". r tries again"), reading.text())
        assert(reading.model().reader.loading == false && (reading |> press("r")).model().reader.error == ())
    }
}

test "a source out of reach is tried again soon, longer each time, and one that answers clears it" {
    let screen = started_failing(Err("no connection"))
    let waits = (model) => model.slots.hn.next_at - model.now
    assert_eq(waits(screen.model()), 30)
    let later = screen |> send({ tag: "now", result: Ok(NOW + 31) })
    assert(later.model().slots.hn.failures >= 1)
    let again = screen |> send({ tag: "hn.fetched", error: (), result: Err("no connection") })
    assert_eq(waits(again.model()), 60)
    let back = again |> send({ tag: "hn.fetched", error: (), result: Ok({ tab: "top", ids: [8863], stories: [] }) })
    assert_eq(back.model().slots.hn.failures, 0)
    assert_eq(back.model().failures["Hacker News"], ())
}

test "a topic is found in the article too, after the titles that name it, and marked" {
    use core.store { open_store, save_items, save_reading }
    use core.html { html_to_document }
    let store = unwrap(open_store(":memory:"))
    let story = (id, title, summary) => new_item({ id: "feed:" + id, kind: "feed", title: title, source: "Lamplight Notes", folder: "Blogs", url: "https://a.example/" + id, time: NOW - 60, seen_at: NOW - 60, state: "unread", summary: summary })
    let items = [story("a", "A quiet week", "<p>The bank moved its <b>help desk</b> to C++.</p>"), story("b", "Help desk prices rise", ""), story("c", "Nothing to see", "<p>A desk that helps.</p>"), story("d", "A page read", "")]
    unwrap(save_items(store, items))
    unwrap(save_reading(store, "feed:d", "article", { document: html_to_document("<p>Every help desk knows this.</p>") }, NOW))
    let boot = { ...TEST_BOOT, store: store, items: map(items, (item) => { ...item, summary: "" }), meta: #{ "tour_seen": true, "keywords": ["help desk"] } }
    let page = drive(ohmen_program(boot), #{ "size": (120, 40), "effects": #{ ...STUBS, "topics.texts": run_task, "stored": Ok("") } }) |> settle() |> press("g") |> press("w") |> settle()
    assert_eq(page.model().topic_texts["help desk"] |> col.sort, ["feed:a", "feed:d"])
    let topic = page |> press("j") |> press("enter") |> settle()
    assert_eq(map(topics_rows_of(topic, "item"), (entry) => entry.id), ["feed:b", "feed:a", "feed:d"])
    assert(str.contains(topic.text(), "New, named in the article"), topic.text())
    // looked at once, they are earlier ones, and each row says it
    let again = topic |> press("esc") |> send({ tag: "now", result: Ok(NOW + 60) }) |> press("enter") |> settle()
    assert_eq(map(topics_rows_of(again, "item"), (entry) => (entry.id, entry.in_text)), [("feed:b", false), ("feed:a", true), ("feed:d", true)])
    assert_eq(len(str.split(again.text(), "in the article")), 3, again.text())
}

test "an alert that would have gone off while ohmen was closed is told with its time, once" {
    let quote = started().model().quotes["AAPL"]
    let level = quote.points[len(quote.points) / 2]
    let alert = { symbol: "AAPL", kind: "above", value: level }
    // the fixture's day crosses the level as it goes
    let low_at = quote.times[0]
    let opened = (since, get) => drive(ohmen_program({ ...TEST_BOOT, get: get, meta: #{ "tour_seen": true, "alerts": [alert], "alerts_checked_at": since } }), #{ "size": (120, 40), "effects": #{ ...STUBS, "alerts.missed": run_task } }) |> settle()
    let late = opened(low_at - 7200, fixture_get)
    let fired = late.model().alerts_fired
    assert_eq((len(fired), fired[0].while_closed, fired[0].time < NOW - 1800), (1, true, true), show(fired))
    assert(str.contains(late.text(), "while closed"), late.text())
    assert(str.contains((late |> press("g") |> press("d") |> settle()).text(), "while closed, "), "Today says when")
    assert_eq((late.model().alerts_since, len((late |> press("r") |> settle()).model().alerts_fired)), ((), 1))
    // closed for a moment only: nothing to look up, the quote decides
    assert_eq(map(opened(NOW - 60, fixture_get).model().alerts_fired, (each) => each.while_closed), if quote.price >= level => [false] else => [])
    // the closed time's prices do not come: the check stays open and the alerts still work
    let month_out = (url, headers) => if str.contains(url, "range=1mo") => Err("timed out") else => fixture_get(url, headers)
    assert_eq(opened(low_at - 7200, month_out).model().alerts_since, low_at - 7200)
}

test "ctrl+p has every command and view, and says which go to a hidden view" {
    let with_views = (views) => drive(ohmen_program({ ...TEST_BOOT, config: { ...default_config(), views: views } }), #{ "size": (120, 40), "effects": STUBS }) |> settle()
    let screen = with_views(["hn", "markets"]) |> press("ctrl+p") |> type("go to today")
    assert(str.contains(screen.text(), "hidden"), screen.text())
    assert_eq((screen |> press("enter")).model().mode, "today")
    let shown = with_views(["hn", "markets"]) |> press("ctrl+p") |> type("go to markets")
    assert(!str.contains(shown.text(), "hidden"), shown.text())
    assert_eq((shown |> press("enter")).model().focus, "markets")
    let closed = started() |> press("ctrl+p") |> press("down") |> press("esc")
    assert_eq((closed.model().command_box, focused(closed)), ((), "panel:hn"))
    let none = started() |> press("ctrl+p") |> type("zzzz") |> press("enter")
    assert(str.contains(none.text(), "No command has those words."), none.text())
}

// Each view and dialog, and the keys that reach it from the dashboard.
let VIEW_KEYS = [
    ("today", ["0"]), ("agenda", ["0", "]"]), ("weather", ["0", "]", "]"]), ("hn", ["4"]), ("headlines", ["5"]), ("feeds", ["6"]), ("markets", ["3"]), ("overview", ["3", "]"]),
    ("table", ["3", "]", "]"]), ("to-dos", ["2"]), ("system", ["8"]), ("system page", ["g", "s"]), ("topics", ["7"]), ("a topic", ["7", "enter"]), ("saved", ["7", "]"]),
    ("reader", ["4", "enter"]), ("comments", ["4", "enter", "c"]), ("highlighting", ["4", "enter", "v"]), ("recent", ["g", "r"]), ("zoom", ["4", "z"]), ("help", ["?"]),
    ("search", ["/"]), ("commands", ["ctrl+p"]), ("command line", [":"]), ("filter", ["ctrl+f"]), ("themes", ["g", "c"]), ("views", ["g", "v"]), ("actions", ["."]),
    ("setup", ["g", "o"]), ("setup interests", ["g", "o", "tab"]), ("setup stocks", ["g", "o", "tab", "tab"]), ("setup views", ["g", "o", "tab", "tab", "tab"]), ("setup look", ["g", "o", "tab", "tab", "tab", "tab"]),
]

test "every view's keys line reads the same way: move, Enter, its own keys, the way out, ? keys" {
    use tui.hints { kept_hints }
    let small = started((80, 24))
    let press_all = (screen, keys) => fold(keys, screen, (each, chord) => each |> press(chord) |> settle())
    let symbol_tabs = map(1..8, (digit) => ("symbol tab " + to_string(digit), market_page(small) |> press(to_string(digit)) |> settle()))
    let places = map(VIEW_KEYS, ((name, keys)) => (name, press_all(small, keys))) + symbol_tabs
    for (name, screen) in places {
        let hints = hints_for(screen.model())
        let line = name + ": " + str.join(map(hints, (hint) => str.join(hint.chords, " ") + " " + hint.verb), " | ")
        let place = (hint) => if contains(["move", "symbol"], hint.verb) => 0 else if contains(hint.chords, "enter") => 1 else if hint.verb == "keys" => 5 else if hint.verb == "new note" => 4
            else if contains(["back", "close", "cancel"], hint.verb) && contains(hint.chords, "esc") => 3 else => 2
        let places_in_line = map(hints, place)
        assert_eq(places_in_line, col.sort(places_in_line), line)
        let own = filter(hints, (hint) => hint.verb != "keys" && hint.verb != "new note")
        assert(len(own) <= 5 && len(hints) >= 3, line)
        // at 80 columns there are still three, "? keys" among them
        let ways_out = (from) => filter(map(from, (hint) => hint.verb), (verb) => contains(["back", "close", "cancel"], verb))
        assert_eq(ways_out(kept_hints(hints, 46)), ways_out(hints))
        assert(len(kept_hints(hints, 60)) >= 3 && place(last(kept_hints(hints, 60))) == place(last(hints)), line)
        // one word for a key that does one thing
        for hint in hints {
            if contains(hint.chords, "esc") => { assert(place(hint) == 3, line) }
            if hint.chords == ["]"] => { assert_eq(hint.verb, "tab", line) }
            if hint.chords == ["a"] => { assert_eq(hint.verb, "add", line) }
        }
    }
}

test "every view, dialog and tab of a symbol holds at the smallest size and at 80 by 24" {
    let reached = map(VIEW_KEYS, ((name, keys)) => fold(keys, started(), (screen, chord) => screen |> press(chord) |> settle()))
    let tabs = map(1..8, (digit) => market_page(started()) |> press(to_string(digit)) |> settle())
    let waiting = started() |> press("g") |> advance(1000)
    // the dashboard first: the first screen's clicks are held to having a
    // key of the same message, and a list's rows are reached with j and k
    let problems = sweep_report(PROGRAM, [started()] + reached + tabs + [waiting], { sizes: [(40, 12), (80, 24)] })
    assert_eq(map(take(problems, 5), (problem) => `${show(problem.size)} ${problem.kind}: ${problem.detail}`), [])
}

test "a screen reader hears what is selected, a page's lines and each notice" {
    let speaking = drive(ohmen_program({ ...TEST_BOOT, speaks: true }), #{ "size": (80, 24), "effects": STUBS, "mode": "a11y" }) |> settle()
    let heard = (screen, keys) => {
        let after = fold(keys, screen, (each, chord) => each |> press(chord) |> settle())
        str.join(skip(after.lines(), len(screen.lines())), "\n")
    }
    for (keys, words) in [
        (["j"], "2, Second story"), (["0"], "group, Today"), (["7"], "CX / CRM"), (["7", "enter"], "SAP"), (["7", "]"], "Everything"), (["3", "j"], "^IXIC"), (["3", "enter", "5"], "Daily moves"),
        (["ctrl+p", "down"], "Go to Hacker News"), (["g", "v", "j"], "[x] 1, Notebook"), (["g", "o", "tab"], "[ ] Tech"), (["g", "c", "j"], "Ink"), (["?", "space"], "Copy the link"), (["u"], "Nothing to undo"),
    ] {
        let said = heard(speaking, keys)
        assert(str.contains(said, words), `${show(keys)} said: ${said}`)
        assert(!str.contains(said, "┃") && !str.contains(said, "⠀"), said)
    }
    // the same line is not said twice, nor anything to one who sees
    assert_eq(heard(speaking |> press("j"), ["f5"]), "")
    assert_eq(started().model().spoken.lines, [])
}

// ohmen over a notes folder and a store of its own, its files really
// written; the folder goes afterwards.
fn with_notes_home(name: String, check: (Any, String) -> Any) = {
    use core.store { open_store }
    let folder = fs.join([os.temp_dir(), `ohmen-notes-${name}-${os.pid()}`])
    let boot = { ...TEST_BOOT, store: unwrap(open_store(":memory:")), config: { ...default_config(), notes_dir: folder }, meta: #{ "tour_seen": true } }
    check(drive(ohmen_program(boot), #{ "size": (120, 40), "effects": #{ ...STUBS, "note.saved": run_task, "notes.read": run_task, "quit.saved": run_task, "topics.texts": run_task, "stored": Ok(""), "note.copied": Ok("") } }) |> settle(), folder)
    if fs.exists(folder) => { unwrap(fs.remove_dir_all(folder)) }
}

// The pause after typing over, and the file written.
fn written(screen) = screen |> advance(700) |> settle()
fn model_of(screen) = screen.model()
fn note_names(screen) = map(screen.model().rows.notebook, (entry) => entry.text)
fn note_files_in(folder) = sort(filter(unwrap(fs.list_dir(folder)), (name) => str.ends_with(name, ".md")))

test "a note is written in the Notebook and saved as you type, with no key for it" {
    with_notes_home("write", (screen, folder) => {
        let typed = screen |> press("N") |> press("a") |> type("Bread") |> press("enter") |> type("- 500 g flour") |> press("enter") |> type("350 g water") |> written()
        assert_eq((typed.model().mode, focused(typed)), ("notebook", "note:body"))
        assert_eq(note_files_in(folder), ["bread.md"])
        assert_eq(unwrap(fs.read_file(fs.join([folder, "bread.md"]))), "# Bread\n\n- 500 g flour\n- 350 g water\n")
        assert(str.contains(typed.text(), "6 words"), typed.text())
        // undo and redo in the note, a word at a time and the line whole
        let undone = typed |> press("ctrl+z")
        assert(!str.contains(undone.text(), "350 g water"), undone.text())
        assert(str.contains((undone |> press("ctrl+y")).text(), "350 g water"))
        // Esc, and it is in the list; e changes the title and the file's name
        let list = typed |> press("esc")
        assert_eq((note_names(list), focused(list)), (["Bread"], "panel:notebook"))
        let renamed = list |> press("e") |> press("ctrl+u") |> type("Sourdough") |> press("esc") |> settle()
        assert_eq((note_names(renamed), note_files_in(folder)), (["Sourdough"], ["sourdough.md"]))
        // another program's change is read
        unwrap(fs.write_file(fs.join([folder, "Reading list.md"]), "# Reading list\n\nThe history of the pencil\n"))
        let read = renamed |> send({ tag: "notes.changed" }) |> settle()
        assert_eq(sort(note_names(read)), ["Reading list", "Sourdough"])
        assert_eq(note_names(read |> press("ctrl+f") |> type("pencil")), ["Reading list"])
        // pinned is on top; deleted comes back with u
        let pinned = read |> press("g") |> press("g") |> press("j") |> press("p") |> settle()
        assert_eq(note_names(pinned)[0], note_names(read)[1])
        let deleted = pinned |> press("g") |> press("g") |> press("d") |> settle()
        assert_eq((len(note_names(deleted)), len(note_files_in(folder))), (1, 1))
        let back = deleted |> press("u") |> settle()
        assert_eq((note_names(back), len(note_files_in(folder))), (note_names(pinned), 2))
    })
}

test "quitting writes what was typed a moment before" {
    with_notes_home("quit", (screen, folder) => {
        let quitting = screen |> press("ctrl+n") |> type("Last words") |> press("enter") |> type("kept") |> press("ctrl+c") |> settle()
        assert_eq(len(note_files_in(folder)), 1)
        assert(str.contains(unwrap(fs.read_file(fs.join([folder, note_files_in(folder)[0]]))), "kept"))
    })
}

test "ctrl+n writes a note over every view and dialog, and Esc goes back to it as it was" {
    let press_all = (screen, keys) => fold(keys, screen, (each, chord) => each |> press(chord) |> settle())
    let places = map(VIEW_KEYS, ((name, keys)) => (name, press_all(started((80, 24)), keys))) + [("a symbol's page", market_page(started((80, 24)))), ("the Notebook", started((80, 24)) |> press("1"))]
    for (name, screen) in places {
        let noted = screen |> press("ctrl+n")
        assert_eq((name, focused(noted)), (name, "quick:title"))
        assert(str.contains(noted.text(), "Quick note"), name)
        let typed = noted |> type("Call q?") |> press("enter") |> type("0 at nine")
        assert_eq((name, focused(typed), typed.model().notebook.quick.title.value, typed.model().notebook.quick.body.value), (name, "quick:body", "Call q?", "0 at nine"))
        let back = typed |> press("esc")
        assert_eq((name, back.model().notebook.quick, back.model().mode, focused(back)), (name, (), screen.model().mode, focused(screen)))
        assert_eq((name, len(back.model().notebook.notes)), (name, 1))
        assert_eq((name, len((noted |> press("esc")).model().notebook.notes)), (name, 0), "a blank one is not kept")
    }
}

test "a note links to the story, symbol or topic under it, and ctrl+o opens that" {
    let story = started() |> press("ctrl+n")
    assert(str.contains(story.text(), "ctrl+l links it to"), story.text())
    let linked = story |> press("ctrl+l") |> type("Ask about this") |> press("esc")
    let note = linked.model().notebook.notes[0]
    assert(str.starts_with(note.link, "item:"), note.link)
    let opened = linked |> press("N") |> press("o") |> settle()
    assert_eq((opened.model().mode, "item:" + opened.model().reader.item_id), ("reader", note.link))
    let symbol_page = market_page(started())
    let on_symbol = symbol_page |> press("n") |> type("trimmed") |> press("esc")
    assert_eq(on_symbol.model().notebook.notes[0].link, "symbol:" + symbol_page.model().detail_symbol)
    let followed = on_symbol |> press("N") |> press("enter") |> press("ctrl+o") |> settle()
    assert_eq((followed.model().mode, followed.model().detail_symbol), ("detail", symbol_page.model().detail_symbol))
    // D is the day's note, made once
    let day = started() |> press("D")
    assert_eq((day.model().mode, focused(day)), ("notebook", "note:body"))
    let again = day |> type("Rain") |> press("esc") |> press("D")
    assert_eq((len(again.model().notebook.notes), again.model().notebook.editor.body.value), (1, "Rain"))
    // and / finds a note by its words
    let found = again |> press("esc") |> press("/") |> type("rain") |> settle()
    assert(any(found.model().find_box.found, (hit) => hit.candidate.kind == "note"), found.text())
}

test "the dashboard has what is yours on the left and no panel taller than what it lists" {
    use tui.plan { plan_columns }
    let columns_at = (size) => map(plan_columns(started(size).model()), (placed) => map(placed.panels, (spot) => spot.panel))
    assert_eq(columns_at((228, 55)), [["notebook", "todos", "markets", "system"], ["hn", "headlines"], ["feeds"]])
    assert_eq(columns_at((120, 40)), [["notebook", "todos", "markets", "system"], ["hn", "headlines", "feeds"]])
    assert_eq(columns_at((80, 24)), [["hn"]])
    let plan = plan_columns(started((228, 55)).model())
    assert_eq(map(plan, (placed) => sum(map(placed.panels, (spot) => spot.height))), [52, 52, 52])
    assert_eq(plan[1].panels[0].height, 32, "thirty stories and the frame")
    assert_eq(last(plan[0].panels).height, 4)
}

test "n writes a note about any story; the story is kept, its row and the reader show the note, and Saved lists it" {
    with_notes_home("story", (screen, folder) => {
        let story_id = selected_row(screen.model(), "hn").id
        let noted = screen |> press("n")
        assert_eq(focused(noted), "quick:title")
        assert(str.contains(noted.text(), "On "), noted.text())
        let written_note = noted |> type("Worth a reply") |> press("enter") |> type("the third point") |> press("esc") |> written()
        let note = written_note.model().notebook.notes[0]
        assert_eq((note.link, note.title), ("item:" + story_id, "Worth a reply"))
        assert_eq(written_note.model().items[story_id].state, "saved", "a story with a note is kept")
        assert(str.contains(written_note.text(), "✎"), written_note.text())
        let read = written_note |> press("enter") |> settle()
        assert(str.contains(read.text(), "Your note: Worth a reply"), read.text())
        // ctrl+n in the reader is about the page read
        let in_reader = read |> press("ctrl+n")
        assert(str.contains(in_reader.text(), "On "), in_reader.text())
        let saved = in_reader |> press("esc") |> press("esc") |> settle() |> press("7") |> press("]") |> settle()
        let shown = fold(0..6, saved, (each, step) => if each.model().saved_show == "notes" => each else => each |> press("v") |> settle())
        assert_eq(map(topics_rows_of(shown, "linked_note"), (entry) => entry.text), ["Worth a reply"])
    })
}

test ":read opens any page in the reader, and :note with an address writes a note about it" {
    let page = started() |> press(":") |> type("read https://example.com/essay") |> press("enter") |> settle()
    assert_eq((page.model().mode, page.model().reader.item.kind, page.model().reader.item.url), ("reader", "page", "https://example.com/essay"))
    let noted = started() |> press(":") |> type("note https://example.com/essay") |> press("enter") |> settle()
    assert_eq((noted.model().mode, focused(noted)), ("reader", "quick:title"))
    let kept = noted |> type("Read later") |> press("esc")
    assert_eq(kept.model().notebook.notes[0].link, "item:page:" + canonical_url("https://example.com/essay"))
}

// A calendar's meetings: one in three minutes with a call to join, one
// tomorrow, one that repeats each weekday.
let CALENDAR_ICS = str.join(["BEGIN:VCALENDAR",
    "BEGIN:VEVENT", "UID:review", "SUMMARY:Design review", "DTSTART:20261215T173000Z", "DTEND:20261215T180000Z", "LOCATION:https://meet.google.com/abc-defg-hij", "END:VEVENT",
    "BEGIN:VEVENT", "UID:lunch", "SUMMARY:Lunch with Ada", "DTSTART:20261216T120000Z", "DURATION:PT1H", "LOCATION:Corner cafe", "END:VEVENT",
    "BEGIN:VEVENT", "UID:standup", "SUMMARY:Standup", "DTSTART:20261201T090000Z", "DTEND:20261201T091500Z", "RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "END:VEVENT",
    "END:VCALENDAR"], "\r\n")

fn with_calendar() = {
    let get = (url, headers) => if url == "https://calendar.example/work.ics" => ok_response(CALENDAR_ICS) else => fixture_get(url, headers)
    let boot = { ...TEST_BOOT, get: get, config: { ...default_config(), calendars: [{ name: "Work", url: "webcal://calendar.example/work.ics" }] } }
    drive(ohmen_program(boot), #{ "size": (120, 40), "effects": #{ ...STUBS, "calendars.fetched": run_task, "stored": Ok("") } }) |> settle()
}

test "calendars: today's meetings on the Brief, each day's in the Agenda, Enter joins, and one about to start is told" {
    let screen = with_calendar()
    let titles = map(screen.model().meetings, (meeting) => meeting.title)
    assert_eq((len(filter(titles, (title) => title != "Standup")), titles[2]), (2, "Design review"), "the standups of yesterday and today come first")
    assert(str.contains(screen.model().notice, "Design review in 3 min"), screen.model().notice)
    let brief = screen |> press("g") |> press("d") |> settle()
    assert(str.contains(brief.text(), "Calendar"), brief.text())
    assert(str.contains(brief.text(), "17:30 to 18:00"), brief.text())
    assert_eq(map(today_rows_of(brief, "meeting"), (entry) => entry.text), ["Design review"], "the standup is over")
    let joined = brief |> at_today("meeting") |> press("enter")
    assert(any(performed(joined), (effect) => effect.tag == "opened" && contains(effect.argv, "https://meet.google.com/abc-defg-hij")))
    let week = brief |> press("]") |> settle()
    assert_eq(len(today_rows_of(week, "meeting")), 2 + 5, "the review and lunch, and five standups")
    assert(str.contains(week.text(), "Lunch with Ada"), week.text())
}

test "a repeating to-do done comes back on its next day, and u takes both back" {
    let added = started() |> press("2") |> press("a") |> type("water the plants every fri") |> press("enter") |> settle()
    assert(str.contains(added.text(), "↻"), added.text())
    let done = added |> press("space") |> settle()
    let todos = done.model().todos
    assert_eq(map(todos, (todo) => (todo.title, todo.due, todo.done_at > 0)), [("water the plants", "2026-12-18", true), ("water the plants", "2026-12-25", false)])
    assert(str.contains(done.model().notice, "next 25 Dec 2026"), done.model().notice)
    assert_eq(len((done |> press("u")).model().todos), 1)
}

test "comments since you last read a thread: +N on the story, marked new in it, J and K go between them" {
    let fresh = started() |> press("4") |> press("j") |> press("enter") |> settle()
    let story_id = fresh.model().reader.item_id
    assert_eq(fresh.model().reader.kind, "discussion")
    assert_eq(fresh.model().comments_seen[story_id].top, 9001, "the newest comment read is kept")
    assert(!str.contains(fresh.text(), "· new"), "nothing is new the first time")
    // read before, when the story had no comments yet
    let first_id = selected_row(started() |> press("4") |> model_of, "hn").id
    let boot = { ...TEST_BOOT, meta: #{ "comments_seen": #{ (story_id): { top: 9000, count: 0, at: NOW - 3600 }, (first_id): { top: 9000, count: 60, at: NOW - 3600 } } } }
    let again = drive(ohmen_program(boot), #{ "size": (120, 40), "effects": STUBS }) |> settle() |> press("4")
    assert(str.contains(again.text(), "+11"), again.text())
    let opened = again |> press("j") |> press("enter") |> settle()
    assert(str.contains(opened.text(), "· new"), opened.text())
    let jumped = opened |> press("J")
    assert_eq(jumped.model().reader.current, 0)
    assert_eq((started() |> press("4") |> press("j") |> press("enter") |> settle() |> press("J")).model().notice, "The first time you read it: no comment is marked new")
}

test "a topic mentioned far more today than on its usual day is rising on the Brief, and Enter opens it" {
    use core.topics { is_rising, usual_words }
    assert(is_rising([0, 1, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 6]))
    assert(!is_rising([2, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 6]), "6 is not three times 2.5")
    assert(!is_rising([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4]), "four is too few")
    assert_eq(map([[0, 0, 5], [1, 0, 5], [2, 4, 5]], usual_words), ["none before", "under one a day before", "about 3 a day before"])
    let stories = map(0..6, (index) => new_item({ id: `feed:${FEED_URL}#p${index}`, kind: "feed", title: `The parser rewrite, part ${index}`, url: `https://lamplight.example/${index}`, source: "Lamplight", time: NOW - 600 * index, seen_at: NOW - 600 * index, state: "unread" }))
    let boot = { ...TEST_BOOT, items: stories, meta: #{ "keywords": ["parser"] } }
    let brief = drive(ohmen_program(boot), #{ "size": (120, 40), "effects": STUBS }) |> settle() |> press("g") |> press("d") |> settle()
    assert(str.contains(brief.text(), "Rising today"), brief.text())
    assert(str.contains(brief.text(), "6 today, none before"), brief.text())
    let opened = brief |> at_today("topic") |> press("enter") |> settle()
    assert_eq((opened.model().mode, opened.model().topic_name), ("topics", "parser"))
}

test "to-dos another program writes show as the clock ticks, and u leaves them alone" {
    use core.store { load_todos, open_store, save_todo }
    use core.todo { parse_todo }
    let path = fs.join([os.temp_dir(), `ohmen-todos-${os.pid()}.db`])
    let (ours, theirs) = (unwrap(open_store(path)), unwrap(open_store(path)))
    let boot = { ...TEST_BOOT, store: ours, meta: #{ "tour_seen": true } }
    let titles = (screen) => map(screen.model().todos, (todo) => todo.title)
    let ticked = (screen) => screen |> send({ tag: "now", result: NOW }) |> settle()
    let screen = drive(ohmen_program(boot), #{ "size": (120, 40), "effects": #{ ...STUBS, "todos.read": run_task, "stored": run_task, "notes.read": Ok({ notes: [] }) } }) |> settle() |> ticked()
    let typed = screen |> press(":") |> type("add todo water the plants") |> press("enter") |> settle()
    unwrap(save_todo(theirs, unwrap(parse_todo("from an agent", 20000, 1700000000000))))
    // the first tick lets what was just typed reach the store
    let first_tick = typed |> ticked()
    assert_eq(titles(first_tick), ["water the plants"])
    let read = first_tick |> ticked()
    assert_eq(titles(read), ["from an agent", "water the plants"])
    assert_eq(titles(read |> press("u") |> settle()), ["from an agent", "water the plants"])
    assert_eq(len(load_todos(ours)), 2)
    for ending in ["", "-wal", "-shm"] { if fs.exists(path + ending) => { unwrap(fs.remove_file(path + ending)) } }
}

test "an agent shows in the status bar while it is connected and as it works" {
    use core.store { open_store }
    use tui.view { status_spans }
    let boot = { ...TEST_BOOT, store: unwrap(open_store(":memory:")), meta: #{ "tour_seen": true } }
    let screen = drive(ohmen_program(boot), #{ "size": (160, 40), "effects": #{ ...STUBS, "stored": Ok(""), "todos.read": Ok({ writes: 1, before: [], todos: () }) } }) |> settle()
    let someone = [{ who: "Claude Code", access: "write", started_at: NOW, seen_at: NOW }]
    let call = (tool, about, at_ms) => { who: "Claude Code", tool: tool, ok: true, about: about, at_ms: at_ms }
    let read = (each, connected, calls) => each |> send({ tag: "agents.read", result: { connected: connected, calls: calls } }) |> settle()
    let bar = (each) => str.join(map(status_spans(each.model()), (span) => span[0]), "")
    // what was done before ohmen started is not news
    let here = read(screen, someone, [call("search", "", 1)])
    assert(str.contains(bar(here), "○ Claude Code connected") && !str.contains(bar(here), "searched"), bar(here))
    assert(str.contains(here.text(), "○ Claude Code connected"), here.text())
    let searching = read(here, someone, [call("search", "", 1), call("search", "", 2)])
    assert(str.contains(searching.text(), "● Claude Code searched"), searching.text())
    assert(str.contains(bar(searching |> advance(7000) |> settle()), "○ Claude Code connected"))
    // a change is a notice too
    let added = read(here, someone, [call("add_todo", "call Ada", 3)])
    assert_eq(added.model().notice, "Claude Code added a to-do: call Ada")
    // gone
    assert(!str.contains(bar(read(here, [], [])), "Claude"))
}
