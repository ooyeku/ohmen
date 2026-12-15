//! ohmen in the terminal. The dashboard is built over core/; until then
//! the window says what it is and quits on q.
use heddle { run, column, text, key, quit }

let KEYS = [key(["q"], "Quit", "quit")]

fn update(model, message) = match message.tag {
    "quit" => (model, [quit()]),
    _ => (model, []),
}

fn view(model) = column([text("title", "ohmen"), text("help", "q quits")], { gap: 1 })

/// The program: what `run` runs and what tests drive.
share let PROGRAM = { name: "ohmen", init: (args) => ({}, []), update: update, view: view, keys: KEYS }

/// Takes the terminal until q.
share fn run_app() = run(PROGRAM)
