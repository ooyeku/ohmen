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
//!     olang main.ol mcp                  for an AI agent: see mcp help
use heddle { run, program_args }
use cli.boot { read_boot }
use cli.commands { run_command_line, USAGE }
use tui.model { Boot }

let arguments = program_args(skip(os.args(), 1))

// A screen reader's mode, asked for the way every Heddle program is.
let SPEAKS = unwrap_or(os.get_env("HEDDLE_A11Y"), "") == "1" || contains(os.args(), "--heddle-a11y")

// In a pipe or a terminal that can't move its cursor there is no
// dashboard to draw: the brief is printed instead.
let HAS_NO_SCREEN = !SPEAKS && (!os.is_tty() || unwrap_or(os.get_env("TERM"), "") == "dumb")

// The opening mark plays only in a terminal, when nothing is cached yet
// (a first start) and it is not turned off with animation = false under
// [ui]: any later start shows the dashboard at once, from the cache.
// Heddle stops it when the person asked for less motion
// (HEDDLE_REDUCED_MOTION=1).
fn wants_animation(boot: Boot) -> Bool = os.is_tty() && boot.config.ui.animation && len(boot.items) == 0

// The dashboard's screens take most of the memory ohmen needs, so they
// are loaded only when it is asked for.
fn load_dashboard() -> (Boot) -> Map = {
    use tui.app { ohmen_program }
    ohmen_program
}

// An agent's requests: what it needs is loaded only for them.
fn run_for_agent(rest: [String]) -> () = {
    use agents.command { run_agent_command }
    let (code, output) = run_agent_command(rest)
    if output != "" => {
        let text = if str.ends_with(output, "\n") => output else => output + "\n"
        // standard output is the protocol's when an agent started this
        if code == 0 => print(text) else => eprintln(str.trim_end(text))
    }
    os.exit(code)
}

if first(arguments) == "mcp" => run_for_agent(skip(arguments, 1))

// Loaded before the store is read: olang 1.1.3 took over 45 seconds to
// load the screens after it (OL-803). 1.2.0 and later take about 0.2 seconds, but
// the cause isn't known, so the order stays.
let WANTS_DASHBOARD = !HAS_NO_SCREEN && (len(arguments) == 0 || arguments == ["setup"])
let dashboard_program = if WANTS_DASHBOARD => load_dashboard() else => ()

match read_boot() {
    Err(why) => {
        eprintln(`ohmen: could not open its store: ${show(why)}`)
        os.exit(1)
    },
    Ok(boot) => if HAS_NO_SCREEN && (len(arguments) == 0 || arguments == ["setup"]) => {
        if len(arguments) > 0 => {
            eprintln("ohmen: the setup needs a terminal")
            os.exit(1)
        }
        print(run_command_line(boot, ["brief"])[1])
    } else if len(arguments) == 0 => run(dashboard_program({ ...boot, animate: !SPEAKS && wants_animation(boot), speaks: SPEAKS }))
    else if arguments == ["setup"] => run(dashboard_program({ ...boot, animate: false, speaks: SPEAKS, setup: boot.setup ?? "again" })) else => {
        let (code, output) = run_command_line(boot, arguments)
        if output != "" => print(if str.ends_with(output, "\n") => output else => output + "\n")
        os.exit(code)
    },
}
