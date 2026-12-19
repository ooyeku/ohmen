//! start_bench: how long ohmen takes to show its first frame and its
//! first stories, in a real pseudo-terminal over the store in
//! OHMEN_HOME. Run it alone, with a scratch copy of a store:
//!
//!     OHMEN_HOME=/tmp/ohmen-bench olang tools/start_bench.ol [rounds]
//!
//! HEDDLE_REDUCED_MOTION=1 leaves the opening mark out.

let ROWS = 40
let COLUMNS = 120
let LONGEST_MS = 15000
let FIRST_WORDS = "ohmen"
let STORY_ROW = "Hacker News"

fn environment() = fold(["OHMEN_HOME", "HEDDLE_REDUCED_MOTION", "PATH", "HOME"], #{ "TERM": "xterm-256color", "LANG": "en_US.UTF-8" }, (all, name) => match os.get_env(name) {
    Ok(value) => map_set(all, name, value),
    _ => all,
})

// One start: the ms to the first words drawn and to the first panel.
fn one_start() = {
    let started = time.monotonic()
    let terminal = unwrap(pty.spawn(["olang", "main.ol"], { cwd: os.cwd(), rows: ROWS, cols: COLUMNS, env: environment() }))
    let screen = vt.new(ROWS, COLUMNS)
    let mut first_frame = ()
    let mut stories = ()
    while stories == () && time.monotonic() - started < to_float(LONGEST_MS) {
        match pty.read(terminal, { timeout_ms: 5 }) {
            Ok(output) => if output != () => {
                let reply = vt.feed(screen, output)
                if reply != "" => { let unused = pty.write(terminal, reply) }
                let info = vt.info(screen)
                let text = str.join(map(0..ROWS, (row) => (vt.line(screen, info.screen + row) ?? { text: "" }).text), "\n")
                if first_frame == () && str.trim(text) != "" => { first_frame = time.monotonic() - started }
                if str.contains(text, STORY_ROW) && str.contains(text, "Markets") => { stories = time.monotonic() - started }
            },
            Err(why) => break,
        }
    }
    let unused = pty.write(terminal, "q")
    let closed = pty.read(terminal, { timeout_ms: 300 })
    (first_frame, stories)
}

let rounds = unwrap_or(str.parse_int(last(os.args()) ?? ""), 10)
let times = map(0..rounds, (round) => one_start())
let middle = (values) => sort(values)[len(values) / 2]
println(`first frame  median ${str.fixed(middle(map(times, (pair) => pair[0])), 0)} ms`)
println(`dashboard    median ${str.fixed(middle(map(times, (pair) => pair[1])), 0)} ms`)
