//! ohmen: an always-open terminal dashboard. With no arguments it takes
//! the terminal; the commands print and exit.
//!
//!     olang main.ol                      the dashboard
//!     olang main.ol brief                what changed since yesterday
//!     olang main.ol brief --json         the same as JSON
//!     olang main.ol add "ship it fri !high #work"
//!     olang main.ol import feeds.opml    follow the feeds in an OPML file
//!     olang main.ol export               the feeds followed, as OPML
use heddle { run, program_args }
use cli.boot { read_boot }
use cli.commands { run_command_line, USAGE }
use tui.app { ohmen_program }
use tui.model { Boot }
use tui.terminal { ohmen_terminal }

let arguments = program_args(skip(os.args(), 1))

// The opening mark plays only in a terminal, and not when it is turned
// off: OHMEN_NO_ANIMATION=1, or animation = false under [ui].
fn wants_animation(boot: Boot) -> Bool =
    os.is_tty() && (os.env("OHMEN_NO_ANIMATION") ?? "") != "1" && boot.config.ui.animation

match read_boot() {
    Err(why) => {
        eprintln(`ohmen: could not open its store: ${show(why)}`)
        os.exit(1)
    },
    Ok(boot) => if len(arguments) == 0 => run(ohmen_program({ ...boot, animate: wants_animation(boot) }), { backend: ohmen_terminal() }) else => {
        let (code, output) = run_command_line(boot, arguments)
        if output != "" => print(if str.ends_with(output, "\n") => output else => output + "\n")
        os.exit(code)
    },
}
