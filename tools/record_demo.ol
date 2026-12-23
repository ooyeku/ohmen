//! record_demo: run ohmen for real in a pseudo-terminal and keep what it
//! writes as an asciinema recording, with a caption under the screen. The
//! README's demo is made with it, from the steps in tools/demo_steps.txt.
//!
//!     olang tools/record_demo.ol <out.cast> <cols>x<rows> <steps file>
//!     agg --theme asciinema --font-size 16 <out.cast> docs/demo.gif
//!
//! A step a line: `wait <ms>`, `hidden <ms>` (wait, and leave it out of
//! the recording), `key <text>` (`\t`, `\r` and `\e` spelled so), `type
//! <text>` (a letter at a time), `caption <text>`, and `agent <tool>
//! <json>`, which starts `ohmen mcp` as an agent does and uses that tool.
//! A line that starts with `#` is left out.
//!
//! It uses OHMEN_HOME as it is and goes to the network as ohmen does. The
//! agent's calls are real too, so give it a profile of its own.

use core.version { VERSION }

let READ_SLICE_MS = 20
let AFTER_KEY_MS = 120
let AFTER_LETTER_MS = 55
let CAPTION_ROWS = 2

fn size_of(words: String) = {
    let parts = str.split(words, "x")
    (to_int(parts[0]), to_int(parts[1]))
}

fn unescaped(text: String) = text |> str.replace("\\t", "\t") |> str.replace("\\r", "\r") |> str.replace("\\e", "\u{1b}")

// The caption, drawn under ohmen's screen with the cursor put back after.
fn caption_drawn(caption: String, columns: Int, rows: Int) = {
    let left = max(0, (columns - str.length(caption)) / 2)
    let bottom = "\u{1b}[" + to_string(rows + CAPTION_ROWS) + ";1H"
    "\u{1b}7" + bottom + "\u{1b}[0m\u{1b}[2K" + str.repeat(" ", left) + "\u{1b}[1m" + caption + "\u{1b}[0m\u{1b}8"
}

// What an agent sends to use one tool.
fn agent_requests(tool: String, arguments: Any) = str.join(map([
    #{ "jsonrpc": "2.0", "id": 1, "method": "initialize", "params": #{ "protocolVersion": "2025-06-18", "capabilities": #{}, "clientInfo": #{ "name": "record_demo", "version": VERSION } } },
    #{ "jsonrpc": "2.0", "method": "notifications/initialized" },
    #{ "jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": #{ "name": tool, "arguments": arguments } },
], (request) => unwrap(json.stringify(request))), "\n") + "\n"

let arguments = skip(os.args(), 1)
let (columns, rows) = size_of(arguments[1])
let steps = filter(str.split(unwrap(fs.read_file(arguments[2])), "\n"), (line) => str.trim(line) != "" && !str.starts_with(line, "#"))
let environment = #{ "TERM": "xterm-256color", "COLORTERM": "truecolor", "LANG": os.env("LANG") ?? "en_US.UTF-8", "HOME": os.env("HOME"), "PATH": os.env("PATH"), "OHMEN_HOME": os.env("OHMEN_HOME") }
let terminal = unwrap(pty.spawn(["olang", "main.ol"], { cwd: os.cwd(), rows: rows, cols: columns, env: environment }))
// answers what ohmen asks the terminal
let screen = vt.new(rows, columns)
let requests_path = arguments[0] + ".requests"

let events = cell([])
let clock = cell(0.0)
let caption = cell("")
let unread = cell([])

fn event_line(at: Float, text: String) = unwrap(json.stringify([at / 1000.0, "o", text]))

// Read what ohmen writes for `ms`. Its time counts unless `is_hidden`.
fn pump(ms: Int, is_hidden: Bool) = {
    let start = time.monotonic()
    let until = start + to_float(ms)
    while time.monotonic() < until {
        match pty.read(terminal, { timeout_ms: READ_SLICE_MS }) {
            Ok(output) => if output != () => {
                let reply = vt.feed(screen, output)
                if reply != "" => { let _written = pty.write(terminal, reply) }
                cell.set(unread, cell.get(unread) + bytes.to_list(output))
                // a read can end inside a letter: the rest comes with the next
                match bytes.to_string(bytes.from_list(cell.get(unread))) {
                    Ok(text) => {
                        let at = cell.get(clock) + (if is_hidden => 0.0 else => time.monotonic() - start)
                        cell.set(events, cell.get(events) + [event_line(at, text + caption_drawn(cell.get(caption), columns, rows))])
                        cell.set(unread, [])
                    },
                    Err(_) => (),
                }
            },
            Err(_) => return (),
        }
    }
    if !is_hidden => { cell.set(clock, cell.get(clock) + to_float(ms)) }
}

for step in steps {
    let at = str.index_of(step, " ") ?? str.length(step)
    let (kind, value) = (str.substring(step, 0, at), str.substring(step, min(str.length(step), at + 1), str.length(step)))
    match kind {
        "wait" => pump(to_int(value), false),
        "hidden" => pump(to_int(value), true),
        "key" => { let _typed = pty.write(terminal, unescaped(value)); pump(AFTER_KEY_MS, false) },
        "type" => for letter in str.chars(value) { let _typed = pty.write(terminal, letter); pump(AFTER_LETTER_MS, false) },
        "caption" => {
            cell.set(caption, value)
            cell.set(events, cell.get(events) + [event_line(cell.get(clock), caption_drawn(value, columns, rows))])
        },
        "agent" => {
            let space = str.index_of(value, " ") ?? str.length(value)
            let sent = agent_requests(str.substring(value, 0, space), unwrap(json.parse(str.substring(value, space, str.length(value)))))
            unwrap(fs.write_file(requests_path, sent))
            let _started = unwrap(os.exec(["sh", "-c", "(olang main.ol mcp < \"$0\" > \"$0.answers\" 2>&1; rm -f \"$0\") > /dev/null 2>&1 &", requests_path]))
        },
        _ => eprintln("record_demo: no step " + step),
    }
}
let header = unwrap(json.stringify(#{ "version": 2, "width": columns, "height": rows + CAPTION_ROWS }))
// the last picture stays for as long as it did
unwrap(fs.write_file(arguments[0], str.join([header] + cell.get(events) + [event_line(cell.get(clock), "")], "\n") + "\n"))
let _quit = pty.write(terminal, "q")
let _closed = pty.close(terminal)
