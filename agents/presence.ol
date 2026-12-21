//! presence: `ohmen mcp` saying that it runs, for whom, and what was
//! asked of it, in the files agents/activity.ol reads.

use agents.activity { CONNECTION_ENDING, Call, Connection, call_log }

/// What an agent is called when its program can't be told.
share let SOME_AGENT = "An agent"

let BEAT_MS = 10000
let MOST_LINES = 500
let KEPT_LINES = 200
let MOST_ABOUT = 80
let MOST_ANCESTORS = 6

/// Say in `folder` that `who` is connected, until `disconnected`.
share fn connected(folder: String, who: String, access: String) -> () = {
    let _ = fs.create_dir_all(folder)
    trim_log(call_log(folder))
    let started_at = time.now_ms() / 1000
    keep_connection(folder, { who: who, access: access, started_at: started_at, seen_at: started_at })
    let _ = spawn beat(folder, { who: who, access: access, started_at: started_at, seen_at: started_at })
    ()
}

fn beat(folder: String, connection: Connection) -> () = {
    loop {
        time.sleep(BEAT_MS)
        // taken away: this program is on its way out
        if !fs.exists(connection_path(folder)) => return ()
        keep_connection(folder, { ...connection, seen_at: time.now_ms() / 1000 })
    }
}

fn keep_connection(folder: String, connection: Connection) -> () = {
    let _ = fs.write_file(connection_path(folder), unwrap(json.stringify(connection)))
    ()
}

/// The connection is over.
share fn disconnected(folder: String) -> () = {
    if fs.exists(connection_path(folder)) => { let _ = fs.remove_file(connection_path(folder)) }
    ()
}

fn connection_path(folder: String) -> String = fs.join([folder, to_string(os.pid()) + CONNECTION_ENDING])

/// Add a call to the log. One that can't be written is let go: the
/// agent's answer matters more.
share fn keep_call(folder: String, call: Call) -> () = {
    let short = { ...call, about: str.substring(call.about, 0, min(str.length(call.about), MOST_ABOUT)) }
    let _ = fs.append_file(call_log(folder), unwrap(json.stringify(short)) + "\n")
    ()
}

fn trim_log(path: String) -> () = {
    let lines = str.split(str.trim_end(unwrap_or(fs.read_file(path), "")), "\n")
    if len(lines) > MOST_LINES => { let _ = fs.write_file(path, str.join(skip(lines, len(lines) - KEPT_LINES), "\n") + "\n") }
    ()
}

// ── who started this program ────────────────────────────────────────

/// The agent that started this program, by the programs above it.
share fn agent_above() -> String = match os.exec(["ps", "-axo", "pid=,ppid=,comm="], { timeout_ms: 2000 }) {
    Ok(run) if run.code == 0 => agent_in(run.stdout, os.pid()),
    _ => SOME_AGENT,
}

/// The nearest agent above `pid` in what `ps` lists.
share fn agent_in(listing: String, pid: Int) -> String = {
    let programs = fold(str.split(listing, "\n"), #{}, (all, line) => {
        let words = str.words(line)
        if len(words) < 3 => all else => map_set(all, words[0], (words[1], str.join(skip(words, 2), " ")))
    })
    let mut current = programs[to_string(pid)]
    let mut steps = 0
    while current != () && steps < MOST_ANCESTORS {
        let parent = programs[current[0]]
        if parent != () => {
            let name = agent_name(parent[1])
            if name != "" => return name
        }
        current = parent
        steps = steps + 1
    }
    SOME_AGENT
}

fn agent_name(program: String) -> String = {
    let name = str.to_lower(fs.basename(program))
    // the desktop app is Claude.app; the Claude Code it carries is in a
    // claude.app of its own
    if str.contains(program, "/Claude.app/") || str.starts_with(program, "Claude Helper") => "Claude Desktop"
    else if name == "claude" || str.contains(program, "/claude/versions/") => "Claude Code"
    else if str.starts_with(name, "codex") => "Codex"
    else if str.starts_with(name, "cursor") => "Cursor"
    else if str.starts_with(name, "windsurf") => "Windsurf"
    else if str.starts_with(name, "code helper") || name == "code" => "VS Code"
    else if name == "zed" => "Zed"
    else if name == "opencode" => "OpenCode"
    else if str.starts_with(name, "gemini") => "Gemini CLI"
    else => ""
}
