//! ohmen: an always-open terminal dashboard. With no arguments it takes
//! the terminal; the commands print and exit.
//!
//!     olang main.ol                      the dashboard
//!     olang main.ol setup                the dashboard, opening on its setup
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

let arguments = program_args(skip(os.args(), 1))

// The opening mark plays only in a terminal, when nothing is cached yet
// (a first start) and it is not turned off with animation = false under
// [ui]: any later start shows the dashboard at once, from the cache.
// Heddle stops it when the person asked for less motion
// (HEDDLE_REDUCED_MOTION=1).
fn wants_animation(boot: Boot) -> Bool = os.is_tty() && boot.config.ui.animation && len(boot.items) == 0

match read_boot() {
    Err(why) => {
        eprintln(`ohmen: could not open its store: ${show(why)}`)
        os.exit(1)
    },
    Ok(boot) => if len(arguments) == 0 => run(ohmen_program({ ...boot, animate: wants_animation(boot) }))
    else if arguments == ["setup"] => run(ohmen_program({ ...boot, animate: false, setup: boot.setup ?? "again" })) else => {
        let (code, output) = run_command_line(boot, arguments)
        if output != "" => print(if str.ends_with(output, "\n") => output else => output + "\n")
        os.exit(code)
    },
}
