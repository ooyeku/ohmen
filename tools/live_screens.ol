//! live_screens: run ohmen for real in a pseudo-terminal, feed what it
//! writes to olang's terminal emulator (the one Olang Studio's terminal
//! uses) and save the screen as text at each `shot`. This is the screen
//! a person sees, not the frame ohmen meant to draw.
//!
//!     olang tools/live_screens.ol <out folder> <cols>x<rows> <step> ...
//!
//! Steps: `wait:<ms>`, `key:<text>` (`\t`, `\r` and `\e` spelled so),
//! `resize:<cols>x<rows>`, `shot:<name>`. It uses OHMEN_HOME as it is
//! and goes to the network as ohmen does: run it by hand, never in tests.

let READ_SLICE_MS = 20

fn size_of(words: String) = {
    let parts = str.split(words, "x")
    (to_int(parts[0]), to_int(parts[1]))
}

fn unescaped(text: String) = text |> str.replace("\\t", "\t") |> str.replace("\\r", "\r") |> str.replace("\\e", "\u{1b}")

// Read what ohmen writes for `ms`, feeding the emulator and answering
// what it asks the terminal.
fn pump(terminal, screen, ms: Int) = {
    let until = time.monotonic() + to_float(ms)
    while time.monotonic() < until {
        match pty.read(terminal, { timeout_ms: READ_SLICE_MS }) {
            Ok(output) => if output != () => {
                let reply = vt.feed(screen, output)
                if reply != "" => { let _written = pty.write(terminal, reply) }
            },
            Err(why) => return (),
        }
    }
}

fn screen_text(screen) = {
    let info = vt.info(screen)
    str.join(map(0..info.rows, (row) => {
        let line = vt.line(screen, info.screen + row)
        if line == () => "" else => str.trim_end(line.text)
    }), "\n") + "\n"
}

let arguments = skip(os.args(), 1)
let out_folder = arguments[0]
let (columns, rows) = size_of(arguments[1])
unwrap(fs.create_dir_all(out_folder))
let environment = #{ "TERM": "xterm-256color", "LANG": os.env("LANG") ?? "en_US.UTF-8", "OHMEN_HOME": os.env("OHMEN_HOME"), "HEDDLE_REDUCED_MOTION": os.env("HEDDLE_REDUCED_MOTION") }
let terminal = unwrap(pty.spawn(["olang", "main.ol"], { cwd: os.cwd(), rows: rows, cols: columns, env: environment }))
let screen = vt.new(rows, columns)
for step in skip(arguments, 2) {
    let at = str.index_of(step, ":") ?? str.length(step)
    let (kind, value) = (str.substring(step, 0, at), str.substring(step, min(str.length(step), at + 1), str.length(step)))
    match kind {
        "wait" => pump(terminal, screen, to_int(value)),
        "key" => { let _typed = pty.write(terminal, unescaped(value)); pump(terminal, screen, 120) },
        "resize" => {
            let (new_columns, new_rows) = size_of(value)
            vt.resize(screen, new_rows, new_columns)
            unwrap(pty.resize(terminal, new_rows, new_columns))
            pump(terminal, screen, 300)
        },
        "shot" => { unwrap(fs.write_file(fs.join(out_folder, value + ".txt"), screen_text(screen))) },
        _ => eprintln("live_screens: no step " + step),
    }
}
let _quit = pty.write(terminal, "q")
pump(terminal, screen, 300)
let _closed = pty.close(terminal)
