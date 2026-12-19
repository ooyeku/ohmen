//! turn_bench: what a key costs at 180x45 on a cache the size of a real
//! one (30 stories, 600 feed entries in 24 feeds, 7 quotes, 840
//! processes in the System view), from the key
//! to the bytes of the frame. It prints each action's median and 99th
//! percentile and fails when one is more than twice its baseline in
//! tools/turn_bench_baseline.json. No terminal, no network, no store.
//!
//!     olang tools/turn_bench.ol            check against the baseline
//!     olang tools/turn_bench.ol --write    write the baseline

use heddle.test { drive }
use heddle.lib.engine { run_runtime_turn, drain_runtime_output }
use core.config { default_config }
use core.item { new_item }
use core.store { new_stored_feed }
use tui.app { ohmen_program }
use tui.system_actions { with_shown }
use core.system { parse_ps, parse_vm_stat, parse_netstat_interfaces }

let NOW = 1797355673
let SIZE = (180, 45)
let BASELINE_FILE = "tools/turn_bench_baseline.json"
// How far over its baseline an action may go before the bench fails:
// machines and loads differ, a regression is a step.
let ALLOWED_RATIO = 2.0
let STORY_COUNT = 30
let FEED_COUNT = 24
let ENTRIES_A_FEED = 25
let PROCESS_COUNT = 840
let SYMBOLS = ["^GSPC", "^IXIC", "^DJI", "AAPL", "MSFT", "NVDA", "BTC-USD"]
// Titles with the punctuation real ones have, so text is measured as it
// is in use.
let TITLE_WORDS = ["Researcher’s notes on", "Show HN: a tool for", "Why we moved to", "The cost of", "Ask HN: what is", "A field guide to"]

fn title_of(index: Int) -> String = `${TITLE_WORDS[index % len(TITLE_WORDS)]} item ${index} — and a longer tail that gets cut`

fn story(index: Int) = new_item({
    id: `hn:${9000 + index}`, kind: "hn", title: title_of(index), url: `https://example.com/${index}`,
    source: "example.com", time: NOW - index * 600, seen_at: NOW, score: 900 - index * 25, comments: 400 - index * 10, state: "unread",
})

fn entry(feed_index: Int, index: Int) = new_item({
    id: `feed:${feed_index}:${index}`, kind: "feed", title: title_of(feed_index * ENTRIES_A_FEED + index), url: `https://feed${feed_index}.example/${index}`,
    source: `Feed ${feed_index}`, folder: if feed_index % 2 == 0 => "Blogs" else => "Languages",
    time: NOW - index * 3600 - feed_index * 60, seen_at: NOW, state: if index % 3 == 0 => "read" else => "unread",
})

fn quote(index: Int, symbol: String) = {
    let points = map(0..60, (minute) => 100.0 + to_float(index) + math.sin(to_float(minute) / 6.0))
    { symbol: symbol, name: symbol, price: last(points), previous_close: 100.0, change: last(points) - 100.0, change_percent: last(points) - 100.0,
      currency: "USD", market_state: "REGULAR", fetched_at: NOW, points: points, times: map(0..60, (minute) => NOW - (60 - minute) * 60) }
}

fn bench_boot() = {
    let stories = map(0..STORY_COUNT, story)
    let entries = flatten(map(0..FEED_COUNT, (feed_index) => map(0..ENTRIES_A_FEED, (index) => entry(feed_index, index))))
    let feeds = map(0..FEED_COUNT, (feed_index) => new_stored_feed({ url: `https://feed${feed_index}.example/rss`, title: `Feed ${feed_index}`, folder: if feed_index % 2 == 0 => "Blogs" else => "Languages", kind: "feed" }))
    let config = default_config()
    {
        config: { ...config, markets: { ...config.markets, symbols: SYMBOLS }, ui: { ...config.ui, prefetch: false } },
        config_problem: (), config_path: (), now: NOW,
        items: stories + entries,
        lists: #{ "top": { ids: map(0..STORY_COUNT, (index) => 9000 + index), fetched_at: NOW } },
        feeds: feeds,
        quotes: fold(enumerate(SYMBOLS), #{}, (all, (index, symbol)) => map_set(all, symbol, quote(index, symbol))),
        todos: [], meta: #{}, offsets: #{ "local": 0 }, store: (), get: (url, headers) => Err("no network in the bench"),
    }
}

fn percentile(sorted, fraction: Float) = sorted[min(len(sorted) - 1, to_int(to_float(len(sorted)) * fraction))]

// Each action's keys pressed `rounds` times: (name, median ms, p99 ms).
fn measured(runtime_in, name: String, chords: [String], rounds: Int) = {
    let mut runtime = runtime_in
    let mut times = []
    for round in 0..rounds {
        for chord in chords {
            let started = time.monotonic()
            let (drained, bytes, requests, cancels, lines) = drain_runtime_output(run_runtime_turn(runtime, [{ src: "input", event: { type: "key", key: chord } }]))
            times = times + [time.monotonic() - started]
            runtime = drained
        }
    }
    let sorted = sort(times)
    (runtime, { name: name, median: percentile(sorted, 0.5), p99: percentile(sorted, 0.99) })
}

let ACTIONS = [
    ("hn j and k", ["j", "j", "j", "k", "k", "k"], 15),
    ("tab between panels", ["tab"], 20),
    ("feeds j and k", ["6", "j", "j", "j", "k", "k", "k"], 12),
    ("feeds page down and up", ["ctrl+d", "ctrl+u"], 10),
    ("open and back", ["enter", "h"], 6),
    ("zoom", ["z"], 10),
    ("markets j and k", ["3", "j", "j", "k", "k"], 10),
    ("open a symbol's page", ["enter", "esc"], 6),
    ("symbol page cursor", ["enter", ".", ",", ".", ",", ".", ",", ".", ",", "esc"], 3),
    ("symbol page j and up", ["enter", "j", "up", "j", "up", "esc"], 3),
    ("open Today", ["g", "d", "esc"], 6),
    ("today j and k", ["g", "d", "j", "j", "j", "k", "k", "k"], 5),
    ("today's tabs", ["]"], 12),
    ("open Topics", ["g", "w", "esc"], 6),
    ("topics j and k", ["g", "w", "enter", "j", "j", "j", "k", "k", "k"], 5),
    ("write a quick note", ["ctrl+n", "a", "enter", "b", "c", " ", "d", "up", "down", "esc"], 5),
]

// In the System view, with the machine sampled.
let SYSTEM_ACTIONS = [
    ("system j and k", ["j", "j", "j", "k", "k", "k"], 10),
    ("system sort", ["m", "c"], 10),
]

// The fixture's processes over and over, each with its own pid, as many
// as a busy Mac runs.
fn machine_sample() = {
    let fixture = (name) => unwrap(fs.read_file("tests/fixtures/system/" + name))
    let some = parse_ps(fixture("macos_ps.txt"), false, 0)
    let processes = map(0..PROCESS_COUNT, (index) => { ...some[index % len(some)], pid: 1000 + index, cpu: to_float(index % 97) / 10.0 })
    {
        at: to_float(NOW), cpu: 0.2, cpu_user: 0.15, cpu_system: 0.05, cores: [], ticks: (), load: (2.1, 2.4, 2.6),
        memory: parse_vm_stat(fixture("macos_vm_stat.txt"), 24 * 1073741824), interfaces: parse_netstat_interfaces(fixture("macos_netstat.txt")),
        disks: [], processes: processes, core_count: 18, booted_at: NOW - 360000, iostat: (),
    }
}

// The runtime with the machine sampled, as it is a second after the
// System view opens.
fn with_machine_sampled(runtime) = {
    let model = runtime.model
    let sampled = with_shown({ ...model, system: { ...model.system, sample: machine_sample(), cpu: 0.2 } })
    #{ ...runtime, "model": sampled, "dirty": true }
}

let started_state = drive(ohmen_program({ ...bench_boot(), animate: false }), #{ "size": SIZE, "default_effect": "pending" })
let mut runtime = started_state.state.rt
let mut results = []
for (name, chords, rounds) in ACTIONS {
    let (after, result) = measured(runtime, name, chords, rounds)
    runtime = after
    results = results + [result]
    println(`${str.pad_end(name, 26, " ")} median ${str.fixed(result.median, 1)} ms   p99 ${str.fixed(result.p99, 1)} ms`)
}

let (in_system, unused) = measured(runtime, "open the System view", ["g", "s"], 1)
runtime = with_machine_sampled(in_system)
for (name, chords, rounds) in SYSTEM_ACTIONS {
    let (after, result) = measured(runtime, name, chords, rounds)
    runtime = after
    results = results + [result]
    println(`${str.pad_end(name, 26, " ")} median ${str.fixed(result.median, 1)} ms   p99 ${str.fixed(result.p99, 1)} ms`)
}

if contains(os.args(), "--write") => {
    unwrap(fs.write_file(BASELINE_FILE, unwrap(json.stringify(map(results, (result) => { name: result.name, p99: result.p99 })))))
    println("wrote " + BASELINE_FILE)
} else => {
    let baseline = match fs.read_file(BASELINE_FILE) { Ok(text) => unwrap_or(json.parse(text), []), Err(why) => [] }
    let slower = filter(results, (result) => {
        let known = first(filter(baseline, (line) => line.name == result.name))
        known != () && result.p99 > known.p99 * ALLOWED_RATIO
    })
    if len(slower) > 0 => {
        eprintln("turn_bench: slower than twice the baseline: " + str.join(map(slower, (result) => result.name), ", "))
        os.exit(1)
    }
}
