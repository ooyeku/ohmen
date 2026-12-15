//! ohmen in the terminal: the keys, the messages and the view, over
//! core/model.ol.
use heddle { run, column, text, key, quit }
use core.model { new_model, with_one_more, count_words }

let KEYS = [
    key(["space"], "Add one", "inc"),
    key(["q"], "Quit", "quit")]

fn update(model, message) = match message.tag {
    "inc" => (with_one_more(model), []),
    "quit" => (model, [quit()]),
    _ => (model, [])
}

fn view(model) = column([
    text("title", "ohmen"),
    text("count", count_words(model)),
    text("help", "space adds one, q quits")], #{ "gap": 1 })

/// The program: what `run` runs and what tests drive.
share let PROGRAM = #{ "name": "ohmen", "init": (args) => (new_model(), []), "update": update, "view": view, "keys": KEYS }

/// Takes the terminal until q.
share fn run_app() = run(PROGRAM)
