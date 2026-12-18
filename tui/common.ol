//! common: what the parts of the program share: notices, undo, writes
//! to the store, items' states, a fetcher's answer read safely.

use heddle { task, cmd, after }
use core.item { Item, item_with_state }
use core.store { save_item_states, save_items }
use tui.model { Boot, Model, Message, UndoStep, with_rows }

let NOTICE_MS = 5000

share let SECONDS_A_MINUTE = 60

share let SECONDS_AN_HOUR = 3600

let MOST_UNDO_STEPS = 50

share let YAHOO_QUOTE_PAGE = "https://finance.yahoo.com/quote/"

share fn open_url_effect(model: Model, url: String) -> Map = {
    let opener = if model.config.open_command != "" => str.words(model.config.open_command)
        else if os.os_type() == "macos" => ["open"]
        else => ["xdg-open"]
    cmd("opened", opener + [url], { timeout_ms: 10000 })
}

// `model` with the items' states set by `state_of(item)`, written to the
// store, and (with `undoable`) the old states kept for `u`.
share fn with_states(boot: Boot, model: Model, ids: [String], state_of: (Item) -> String, undoable: Bool) -> (Model, [Map]) = {
    let known_ids = filter(ids, (id) => model.items[id] != ())
    if len(known_ids) == 0 => return (model, [])
    let before = fold(known_ids, #{}, (states, id) => map_set(states, id, model.items[id].state))
    let items = fold(known_ids, model.items, (all, id) => map_set(all, id, item_with_state(all[id], state_of(all[id]))))
    let changed = with_rows({ ...model, items: items })
    let remembered = if undoable => with_undo(changed, { kind: "states", before: before }) else => changed
    let by_state = group_ids_by_state(known_ids, items)
    let writes = map(map_keys(by_state), (state) => store_effect(boot, (store) => save_item_states(store, by_state[state], state)))
    // An item only a search found, or a filing, is not in the store yet: write it first.
    let searched = filter(known_ids, (id) => items[id].folder == "search" || items[id].kind == "filing")
    let search_writes = if len(searched) == 0 => [] else => store_effect(boot, (store) => save_items(store, map(searched, (id) => items[id])))
    (remembered, search_writes + flatten(writes))
}

share fn group_ids_by_state(ids: [String], items: Map<String, Item>) -> Map<String, [String]> = fold(ids, #{}, (groups, id) => map_set(groups, items[id].state, (groups[items[id].state] ?? []) + [id]))

// A task's answer as a Result: its value (itself a Result from a
// fetcher), or the error the task raised.
// A fetcher's answer, or why there is none. `fields` are what the answer
// must carry: anything else (a fetcher that changed, a bad stub) is an
// error the panel shows, never a raise.
share fn fetched_value(message: Message, fields: [String] = []) -> Result<Any, String> = {
    if message.error != () => return Err(show(message.error))
    let value = match message.result {
        Ok(inner) => inner,
        Err(why) => return Err(show(why)),
        inner => inner,
    }
    if len(fields) > 0 && !has_fields(value, fields) => return Err("the answer was not understood")
    Ok(value)
}

fn has_fields(value: Any, fields: [String]) -> Bool =
    typeof(value) == "Object" && all(fields, (field) => map_has_key(value, field))

share fn with_undo(model: Model, step: UndoStep) -> Model = { ...model, undo: take([step] + model.undo, MOST_UNDO_STEPS) }

share fn with_notice(model: Model, words: String) -> (Model, [Map]) = ({ ...model, notice: words }, [after(NOTICE_MS, { tag: "notice.clear" })])

share fn with_notice_text(model: Model, words: String) -> Model = { ...model, notice: words }

// A write to the store, on a task; nothing at all when there is no store.
share fn store_effect(boot: Boot, write: (Any) -> Any) -> [Map] = if boot.store == () => [] else => [task("stored", () => write(boot.store))]

share fn filter_failures(failures: Map<String, String>, keep: (String) -> Bool) -> Map<String, String> = fold(map_keys(failures), #{}, (all, name) => if keep(name) => map_set(all, name, failures[name]) else => all)

share fn next_in(values: [String], current: String, step: Int = 1) -> String = {
    if len(values) == 0 => return current
    let index = col.index_of(values, current) ?? 0
    values[(index + step + len(values)) % len(values)]
}

share fn strip_word(text_value: String, word: String) -> String = if str.starts_with(text_value, word + " ") => str.substring(text_value, str.length(word) + 1, str.length(text_value)) else => text_value
