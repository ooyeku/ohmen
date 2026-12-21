//! todo_look: the to-dos another program wrote while ohmen is open
//! (`ohmen add`, an agent through `ohmen mcp`), taken in as the clock
//! ticks.

use core.store { Todo, load_todos, outside_writes }
use heddle { task }
use tui.model { Boot, Message, Model, with_rows }

/// The store asked whether another program wrote to it, once the to-dos
/// have been still for a tick: a change made here a moment ago may not be
/// in the store yet, and would be lost to what it still says.
share fn look_at_todos(boot: Boot, model: Model) -> (Model, [Map]) = {
    if boot.store == () => return (model, [])
    if model.todos != model.todos_ticked => return ({ ...model, todos_ticked: model.todos }, [])
    let (known, shown) = (model.todos_writes, model.todos)
    (model, [task("todos.read", () => {
        let writes = outside_writes(boot.store)
        { writes: writes, before: shown, todos: if writes == known => () else => load_todos(boot.store) }
    })])
}

/// The to-dos as the store has them. What u would put back is from before
/// them, and would undo the other program's work with it: it goes.
share fn on_todos_read(model: Model, message: Message) -> (Model, [Map]) = {
    let read = message.result
    if message.error != () || read.todos == () || model.todos != read.before => return (model, [])
    let looked = { ...model, todos_writes: read.writes }
    if read.todos == model.todos => return (looked, [])
    let kept = filter(model.undo, (step) => step.kind != "todos")
    (with_rows({ ...looked, todos: read.todos, todos_ticked: read.todos, undo: kept }), [])
}
