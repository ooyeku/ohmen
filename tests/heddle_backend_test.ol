//! Heddle's backend seam: what the environment says about colour, Unicode
//! and the mode, what a terminal's replies say about its capabilities, how
//! its events are read, and what the headless backend keeps. No terminal is
//! touched: the environment is a map and the terminal is scripted.
//! (`line_event` is not re-exported by `heddle`, so it is not covered here.)

use heddle { choose_mode, color_depth, detect_caps, headless_backend, headless_log, program_args, tty_event, unicode_ok }

// An `env` function reading `vars`, as a backend's `env` does.
fn env_of(vars) = (name) => map_get(vars, name)

test "NO_COLOR wins over everything, and a pipe has no colour" {
    assert_eq(color_depth(env_of(#{ "NO_COLOR": "1", "COLORTERM": "truecolor", "CLICOLOR_FORCE": "1" }), true), "none")
    assert_eq(color_depth(env_of(#{ "TERM": "xterm-256color" }), false), "none")
    assert_eq(color_depth(env_of(#{ "TERM": "dumb" }), true), "none")
}

test "CLICOLOR_FORCE gives at least 16 colours off a terminal" {
    assert_eq(color_depth(env_of(#{ "CLICOLOR_FORCE": "1" }), false), "16")
    assert_eq(color_depth(env_of(#{ "CLICOLOR_FORCE": "0" }), false), "none")
}

test "COLORTERM and TERM say how deep the colour goes" {
    assert_eq(color_depth(env_of(#{ "COLORTERM": "24bit" }), true), "truecolor")
    assert_eq(color_depth(env_of(#{ "COLORTERM": "TrueColor" }), true), "truecolor")
    assert_eq(color_depth(env_of(#{ "TERM": "xterm-kitty" }), true), "truecolor")
    assert_eq(color_depth(env_of(#{ "TERM": "xterm-256color" }), true), "256")
    assert_eq(color_depth(env_of(#{ "TERM_PROGRAM": "Apple_Terminal", "TERM": "xterm" }), true), "256")
    assert_eq(color_depth(env_of(#{ "TERM": "xterm" }), true), "16")
}

test "Unicode is on for a UTF-8 locale and off for ASCII, the console and HEDDLE_ASCII" {
    assert(unicode_ok(env_of(#{ "LANG": "en_US.UTF-8" })))
    assert(!unicode_ok(env_of(#{ "LANG": "C" })))
    assert(!unicode_ok(env_of(#{ "TERM": "linux", "LANG": "en_US.UTF-8" })))
    assert(!unicode_ok(env_of(#{ "HEDDLE_ASCII": "1", "LANG": "en_US.UTF-8" })))
}

test "the accessible flag wins, then no terminal means plain" {
    let env = env_of(#{ "TERM": "xterm" })
    assert_eq(choose_mode("inline", env, ["--heddle-a11y"], false), "a11y")
    assert_eq(choose_mode("inline", env_of(#{ "HEDDLE_A11Y": "1" }), [], true), "a11y")
    assert_eq(choose_mode("inline", env, [], false), "plain")
    assert_eq(choose_mode("inline", env_of(#{ "TERM": "dumb" }), [], true), "plain")
}

test "the flag, then the environment, then the program choose the mode" {
    let env = env_of(#{ "TERM": "xterm", "HEDDLE_MODE": "plain" })
    assert_eq(choose_mode("inline", env, ["--heddle-mode", "fullscreen"], true), "fullscreen")
    assert_eq(choose_mode((), env_of(#{}), ["--heddle-mode=a11y"], true), "a11y")
    assert_eq(choose_mode("inline", env, [], true), "plain")
    assert_eq(choose_mode("inline", env_of(#{ "TERM": "xterm" }), [], true), "inline")
    assert_eq(choose_mode((), env_of(#{}), [], true), "auto")
}

test "a mode nobody knows is auto" {
    assert_eq(choose_mode("inline", env_of(#{ "HEDDLE_MODE": "bogus" }), [], true), "auto")
}

test "the program's arguments are the ones without Heddle's flags" {
    assert_eq(program_args(["a", "--heddle-mode", "inline", "--heddle-a11y", "b"]), ["a", "b"])
    assert_eq(program_args(["--heddle-mode=plain", "x"]), ["x"])
    assert_eq(program_args([]), [])
}

test "a terminal's replies, asked all at once, say what it can do" {
    let replies = #{
        "\u{1b}[?2026$p": "\u{1b}[?2026;1$y",
        "\u{1b}]11;?\u{1b}\\": "\u{1b}]11;rgb:ffff/ffff/ffff\u{1b}\\",
        "\u{1b}[?u": "\u{1b}[?0u",
        "\u{1b}[c": "\u{1b}[?62;c"
    }
    let terminal = headless_backend(80, 24, [], #{}, replies)
    let caps = detect_caps(env_of(#{ "TERM": "xterm" }), true, terminal.query)
    assert(caps.sync)
    assert(caps.kitty)
    assert_eq(caps.bg, "light")
    assert_eq(caps.depth, "16")
    assert(caps.paste && caps.mouse && caps.focus_events)
}

test "a terminal that answers nothing has no extras, and the background falls back" {
    let silent = (sequence, timeout_ms) => Err("timeout")
    let caps = detect_caps(env_of(#{ "COLORFGBG": "0;15" }), true, silent)
    assert(!caps.sync)
    assert(!caps.kitty)
    assert_eq(caps.bg, "light")
    assert_eq(detect_caps(env_of(#{ "COLORFGBG": "15;0" }), true, silent).bg, "dark")
    assert_eq(detect_caps(env_of(#{}), true, silent).bg, "dark")
}

test "off a terminal nothing is asked, and nothing is offered" {
    let asked = cell([])
    let query = (sequence, timeout_ms) => { cell.update(asked, (seen) => seen + [sequence]); Err("timeout") }
    let caps = detect_caps(env_of(#{}), false, query)
    assert_eq(cell.get(asked), [])
    assert(!caps.paste && !caps.mouse && !caps.focus_events)
    assert_eq(caps.depth, "none")
}

test "reduced motion is asked for in the environment" {
    assert(detect_caps(env_of(#{ "HEDDLE_REDUCED_MOTION": "1" }), false).reduced_motion)
    assert(!detect_caps(env_of(#{}), false).reduced_motion)
}

test "a terminal's events are Heddle's events" {
    assert_eq(tty_event({ kind: "key", chord: "Ctrl+D" }), { type: "key", key: "ctrl+d" })
    assert_eq(tty_event({ kind: "paste", text: "x" }), { type: "paste", text: "x" })
    assert_eq(tty_event({ kind: "resize", cols: 100, rows: 30 }), { type: "resize", cols: 100, rows: 30 })
    assert_eq(tty_event({ kind: "focus", on: true }), { type: "focus", focused: true })
    assert_eq(tty_event({ kind: "signal", name: "term" }), { type: "signal", name: "term" })
    assert_eq(tty_event({ kind: "bogus" }), ())
}

test "the mouse: side buttons are named, a move has no button, a sideways wheel is dropped" {
    assert_eq(tty_event({ kind: "mouse", action: "down", button: "b8", x: 1, y: 2 }), { type: "mouse", action: "press", button: "back", x: 1, y: 2 })
    assert_eq(tty_event({ kind: "mouse", action: "up", button: "b9", x: 1, y: 2 }), { type: "mouse", action: "release", button: "forward", x: 1, y: 2 })
    assert_eq(tty_event({ kind: "mouse", action: "wheel", button: "up", x: 1, y: 2 }), { type: "mouse", action: "wheel", button: "up", x: 1, y: 2 })
    assert_eq(tty_event({ kind: "mouse", action: "wheel", button: "left", x: 1, y: 2 }), ())
    assert_eq(tty_event({ kind: "mouse", action: "move", button: "left", x: 1, y: 2 }), { type: "mouse", action: "move", button: (), x: 1, y: 2 })
}

test "the headless backend keeps what it is written, entered and left" {
    let terminal = headless_backend(10, 4, [], #{ "HOME": "/h" })
    assert_eq(terminal.size(), (10, 4))
    assert_eq(terminal.env("HOME"), "/h")
    assert_eq(terminal.env("MISSING"), ())
    terminal.write("hi")
    terminal.write("there")
    assert(is_ok(terminal.enter({ raw: true })))
    terminal.leave()
    let seen = headless_log(terminal)
    assert_eq(seen.writes, ["hi", "there"])
    assert_eq(seen.entered, 1)
    assert_eq(seen.left, 1)
    assert_eq(seen.opts, { raw: true })
}

test "the headless backend delivers its scripted events when listened to" {
    let terminal = headless_backend(10, 4, [{ type: "key", key: "j" }, { type: "key", key: "k" }])
    let inbox = chan.new()
    terminal.listen(inbox)
    assert_eq(chan.recv(inbox), Ok({ src: "input", event: { type: "key", key: "j" } }))
    assert_eq(chan.recv(inbox), Ok({ src: "input", event: { type: "key", key: "k" } }))
}

test "the headless backend answers a query it holds, and times out on the rest" {
    let terminal = headless_backend(10, 4, [], #{}, #{ "q": "r" })
    assert_eq(terminal.query("q", 10), Ok("r"))
    assert_eq(terminal.query("zz", 10), Err("timeout"))
    assert_eq(terminal.query("", 10), Err("timeout"))
}
