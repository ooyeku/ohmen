//! activity: which agents are connected and what they did, for the open
//! ohmen's status bar and `ohmen mcp status`. Each `ohmen mcp` keeps a
//! file of its own in the `agents` folder beside the store while it runs,
//! and all of them add a line for each call to one log there
//! (agents/presence.ol writes both). Here they are read and put in words.

use core.store { data_folder }

/// An agent's connection: `seen_at` is moved on while it lasts.
share type Connection = { who: String, access: String, started_at: Int, seen_at: Int }

/// One use of a tool. `about` is the to-do or note a change was to, `ok`
/// is false for one refused or failed.
share type Call = { who: String, tool: String, ok: Bool, about: String, at_ms: Int }

/// What the folder says: the connections alive, and the last calls, the
/// newest last.
share type Activity = { connected: [Connection], calls: [Call] }

/// Nobody connected and nothing done.
share let NO_ACTIVITY = { connected: [], calls: [] }

let LOG_NAME = "calls.jsonl"
/// The ending of a connection's file.
share let CONNECTION_ENDING = ".json"
// A program that was killed leaves its file: one not moved on for this
// long is taken for gone.
let GONE_SECONDS = 35

/// The folder the connections and the log are in.
share fn activity_folder() -> String = fs.join([data_folder(), "agents"])

/// The log of the calls.
share fn call_log(folder: String) -> String = fs.join([folder, LOG_NAME])

/// What `folder` says at `now`, with the last `most` calls.
share fn read_activity(folder: String, now: Int, most: Int) -> Activity = {
    if !fs.exists(folder) => return NO_ACTIVITY
    let files = filter(unwrap_or(fs.list_dir(folder), []), (path) => str.ends_with(path, CONNECTION_ENDING))
    let connections = flatten(map(files, (path) => match json.parse(unwrap_or(fs.read_file(fs.join([folder, fs.basename(path)])), "")) {
        Ok(read) if read.seen_at != () && now - read.seen_at <= GONE_SECONDS => [{ who: read.who, access: read.access, started_at: read.started_at, seen_at: read.seen_at }],
        _ => [],
    }))
    let lines = filter(str.split(unwrap_or(fs.read_file(call_log(folder)), ""), "\n"), (line) => line != "")
    let calls = flatten(map(skip(lines, max(0, len(lines) - most)), (line) => match json.parse(line) {
        Ok(read) if read.at_ms != () => [{ who: read.who, tool: read.tool, ok: read.ok, about: read.about, at_ms: read.at_ms }],
        _ => [],
    }))
    { connected: col.sort_by(connections, (each) => each.started_at), calls: calls }
}

let DONE_WORDS = #{
    "brief": "read the brief", "search": "searched", "read_item": "read a story", "read_quote": "read a price", "list_todos": "read the to-dos",
    "list_news": "read the news", "list_saved": "read what you saved", "list_meetings": "read the meetings", "list_notes": "read the list of notes", "read_note": "read a note", "add_todo": "added a to-do", "finish_todo": "finished a to-do",
    "reopen_todo": "reopened a to-do", "change_todo": "changed a to-do",
    "write_note": "wrote a note", "add_to_note": "added to a note",
}

/// The tools that change something.
share let CHANGING_TOOLS = ["add_todo", "change_todo", "finish_todo", "reopen_todo", "write_note", "add_to_note"]

/// A call in words: `Claude Code added a to-do: call Ada`.
share fn call_words(call: Call) -> String = {
    if !call.ok => return `${call.who} tried ${call.tool} and was refused`
    let done = `${call.who} ${DONE_WORDS[call.tool] ?? "used " + call.tool}`
    if call.about == "" => done else => `${done}: ${call.about}`
}

/// Who is connected, in words, or `""`.
share fn connected_words(connections: [Connection]) -> String = {
    let names = col.unique(map(connections, (each) => each.who))
    if len(names) == 0 => "" else if len(names) == 1 => `${names[0]} connected` else => `${len(names)} agents connected`
}
