//! connect: setting up an agent to use ohmen. An agent with a command of
//! its own for this is asked through it. For one with a settings file
//! the entry is put in the file, everything else in it kept and the file
//! as it was copied beside it. For the rest, and for a file ohmen can't
//! read, the entry is shown with where it goes.

use agents.rules { Rules, NO_LIMITS }
use agents.server { SERVER_PATH }

/// How an agent is set up: `way` is "command", "json", "toml" or "show";
/// `file` its settings file, `key` where its servers are in it.
share type AgentSetup = { name: String, title: String, way: String, file: String, key: String, words: String }

/// The program an agent starts, what it is told, and what it needs in
/// its environment.
share type Start = { program: String, arguments: [String], environment: Map }

/// What the entry is called in an agent's settings.
share let ENTRY_NAME = "ohmen"

let BACKUP_ENDING = ".before-ohmen"
// What says which data ohmen opens: passed on, as an agent started from
// the desktop has none of the shell's environment.
let PASSED_ON = ["OHMEN_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME"]

/// The agents ohmen knows, with `home` the home folder.
share fn known_agents(home: String, codex_home: String = "") -> [AgentSetup] = {
    let in_home = (parts) => fs.join([home] + parts)
    let codex_folder = if codex_home == "" => in_home([".codex"]) else => codex_home
    let desktop = if os.os_type() == "macos" => in_home(["Library", "Application Support", "Claude"]) else => in_home([".config", "Claude"])
    [
        { name: "claude", title: "Claude Code", way: "command", file: "", key: "", words: "" },
        { name: "claude-desktop", title: "Claude Desktop", way: "json", file: fs.join([desktop, "claude_desktop_config.json"]), key: "mcpServers", words: "Restart Claude Desktop to see it." },
        { name: "codex", title: "Codex", way: "toml", file: fs.join([codex_folder, "config.toml"]), key: "mcp_servers", words: "The Codex command line, editor extension and app read the same file." },
        { name: "cursor", title: "Cursor", way: "json", file: in_home([".cursor", "mcp.json"]), key: "mcpServers", words: "" },
        { name: "gemini", title: "Gemini CLI", way: "json", file: in_home([".gemini", "settings.json"]), key: "mcpServers", words: "" },
        { name: "vscode", title: "VS Code", way: "command", file: "", key: "", words: "" },
        { name: "windsurf", title: "Windsurf", way: "json", file: in_home([".codeium", "windsurf", "mcp_config.json"]), key: "mcpServers", words: "Press refresh in its MCP settings to see it." },
        { name: "zed", title: "Zed", way: "show", file: "", key: "context_servers", words: "In Zed, run `zed: open settings` and put this in the file:" },
        { name: "opencode", title: "OpenCode", way: "show", file: "", key: "mcp", words: "Put this in opencode.json. OpenCode 2 wants the entry one level down, under \"servers\" in \"mcp\", and without \"enabled\":" },
        { name: "joule", title: "Joule Work", way: "show", file: "", key: "", words: "" },
    ]
}

/// How to start `ohmen mcp` from anywhere, within `limits`: this program
/// itself, or olang on ohmen's main.ol when it runs from source.
share fn start_of(limits: Rules) -> Result<Start, String> = {
    let own = os.exe_path()?
    let script = first(os.args()) ?? ""
    let from_source = str.ends_with(script, ".ol")
    let before = if from_source => [fs.real_path(script)?] else => []
    let passed = fold(filter(PASSED_ON, (name) => unwrap_or(os.get_env(name), "") != ""), #{}, (all, name) => map_set(all, name, unwrap(os.get_env(name))))
    Ok({ program: own, arguments: before + ["mcp"] + limit_arguments(limits), environment: passed })
}

/// The arguments that say `limits`.
share fn limit_arguments(limits: Rules) -> [String] =
    (if limits.access == "write" => [] else => ["--read-only"]) + (if limits.share == NO_LIMITS.share => [] else => ["--share", str.join(limits.share, ",")])

/// The entry most agents take: a command, its arguments and its
/// environment.
share fn entry_of(start: Start) -> Map = {
    let entry = #{ "command": start.program, "args": start.arguments }
    if len(map_keys(start.environment)) == 0 => entry else => map_set(entry, "env", start.environment)
}

/// The settings that add ohmen under `key`, as JSON to paste.
share fn entry_text(key: String, entry: Map) -> String = as_json(map_set(#{}, key, map_set(#{}, ENTRY_NAME, entry)))

/// The text of a JSON settings file with ohmen's entry in it, or over the
/// one it has. `Err` when the file is not plain JSON: one with comments
/// would lose them.
share fn json_with_entry(text: String, key: String, entry: Map) -> Result<String, String> = {
    let settings = if str.trim(text) == "" => #{} else => match json.parse(text) {
        Ok(parsed) if is_table(parsed) => as_map(parsed),
        _ => return Err("it is not plain JSON"),
    }
    let servers = map_get(settings, key) ?? #{}
    if !is_table(servers) => return Err(`its ${key} is not a table`)
    Ok(as_json(map_set(settings, key, map_set(as_map(servers), ENTRY_NAME, entry))) + "\n")
}

/// The text of a TOML settings file with ohmen's entry at its end, and
/// without the one it had. Everything else is kept as it is written.
share fn toml_with_entry(text: String, key: String, start: Start) -> Result<String, String> = {
    if !is_ok(toml.parse(text)) => return Err("it does not parse")
    let table = `${key}.${ENTRY_NAME}`
    let mut is_ours = false
    let mut kept = []
    for line in str.split(text, "\n") {
        let trimmed = str.trim(line)
        if str.starts_with(trimmed, "[") => { is_ours = str.starts_with(trimmed, `[${table}]`) || str.starts_with(trimmed, `[${table}.`) }
        if !is_ours => { kept = kept + [line] }
    }
    let quoted = (value) => unwrap(json.stringify(value))
    let environment = map(map_keys(start.environment), (name) => `${name} = ${quoted(start.environment[name])}`)
    let entry = [`[${table}]`, `command = ${quoted(start.program)}`, `args = [${str.join(map(start.arguments, quoted), ", ")}]`]
        + (if len(environment) == 0 => [] else => ["", `[${table}.env]`] + environment)
    let before = str.trim_end(str.join(kept, "\n"))
    let written = (if before == "" => "" else => before + "\n\n") + str.join(entry, "\n") + "\n"
    if map_get(map_get(unwrap_or(toml.parse(written), #{}), key) ?? #{}, ENTRY_NAME) == () => Err(`its ${key} is written in a way ohmen can't add to`) else => Ok(written)
}

/// Set up `agent` to start `start`: `(exit code, what to say)`. With
/// `only_show`, nothing is changed.
share fn connect_agent(agent: AgentSetup, start: Start, port: Int, only_show: Bool) -> (Int, String) = match agent.name {
    "joule" => (0, joule_words(port)),
    "claude" => by_command(agent, "claude", [["mcp", "remove", "--scope", "user", ENTRY_NAME]], claude_arguments(start), only_show),
    "vscode" => by_command(agent, "code", [], ["--add-mcp", unwrap(json.stringify(map_merge(#{ "name": ENTRY_NAME }, entry_of(start))))], only_show),
    "opencode" => (0, agent.words + "\n\n" + entry_text(agent.key, opencode_entry(start))),
    _ => if agent.way == "show" => (0, agent.words + "\n\n" + entry_text(agent.key, entry_of(start))) else => in_file(agent, start, only_show),
}

fn claude_arguments(start: Start) -> [String] = {
    let environment = flatten(map(map_keys(start.environment), (name) => ["-e", `${name}=${start.environment[name]}`]))
    ["mcp", "add", "--scope", "user", ENTRY_NAME] + environment + ["--", start.program] + start.arguments
}

fn opencode_entry(start: Start) -> Map = {
    let entry = #{ "type": "local", "command": [start.program] + start.arguments, "enabled": true }
    if len(map_keys(start.environment)) == 0 => entry else => map_set(entry, "environment", start.environment)
}

fn joule_words(port: Int) -> String = `Joule Work takes an address, so ohmen has to be listening while you use it:

  ohmen mcp serve

Then in Joule Work: Extensions, + New, Add Connector. The name is ohmen, the URL is

  http://localhost:${port}${SERVER_PATH}

and under Advanced Settings the authentication is a bearer token, which this prints:

  ohmen mcp token

This works when Joule connects from this machine. If it connects from SAP's
servers instead, it can't reach ohmen.`

// An agent set up by its own command. What it said when it could not is
// passed on.
fn by_command(agent: AgentSetup, program: String, before: [[String]], arguments: [String], only_show: Bool) -> (Int, String) = {
    let shown = str.join(map([program] + arguments, shell_word), " ")
    if only_show => return (0, shown)
    if !is_ok(os.exec([program, "--version"])) => return (1, `${agent.title}'s command, ${program}, is not on your PATH. Once it is, run this again, or run:` + "\n\n" + shown)
    for each in before { let unused = os.exec([program] + each) }
    match os.exec([program] + arguments) {
        Ok(run) if run.code == 0 => (0, `${agent.title} can use ohmen now. ${rules_words()}`),
        Ok(run) => (1, `${agent.title} would not take it: ${str.trim(run.stderr + "\n" + run.stdout)}`),
        Err(why) => (1, `${program} did not run: ${show(why)}`),
    }
}

/// A word as a shell takes it.
share fn shell_word(word: String) -> String =
    if unwrap(re.is_match("^[A-Za-z0-9_./:=,@%+-]+$", word)) => word else => "'" + str.replace(word, "'", "'\\''") + "'"

fn in_file(agent: AgentSetup, start: Start, only_show: Bool) -> (Int, String) = {
    let entry = if agent.way == "toml" => unwrap(toml_with_entry("", agent.key, start)) else => entry_text(agent.key, entry_of(start))
    let by_hand = `Put this in ${agent.file}:` + "\n\n" + entry
    if only_show => return (0, by_hand)
    if !fs.exists(fs.dirname(agent.file)) => return (1, `${agent.title} does not seem to be on this machine: there is no ${fs.dirname(agent.file)}. ${by_hand}`)
    let is_there = fs.exists(agent.file)
    let written = match if is_there => fs.read_file(agent.file) else => Ok("") {
        Err(why) => Err(show(why)),
        Ok(text) => if agent.way == "toml" => toml_with_entry(text, agent.key, start) else => json_with_entry(text, agent.key, entry_of(start)),
    }
    match written {
        Err(why) => (1, `ohmen left ${agent.file} as it is, because ${why}. ${by_hand}`),
        Ok(text) => match write_over(agent.file, text, is_there) {
            Err(why) => (1, `could not write ${agent.file}: ${why}. ${by_hand}`),
            Ok(_) => {
                let kept = if is_there => ` What it was is in ${fs.basename(agent.file)}${BACKUP_ENDING}.` else => ""
                (0, str.trim_end(`${agent.title} can use ohmen now: it is in ${agent.file}.${kept} ${rules_words()} ${agent.words}`))
            },
        },
    }
}

// Written in place, so the file keeps its owner, its mode and any link
// that leads to it.
fn write_over(path: String, text: String, is_there: Bool) -> Result<(), String> = {
    if is_there => { fs.copy_file(path, path + BACKUP_ENDING)? }
    fs.write_file(path, text)?
    Ok(())
}

fn rules_words() -> String = "What it may see and change is under [mcp] in ohmen's settings."

fn as_json(value: Map) -> String = unwrap(json.prettify(unwrap(json.stringify(value))))
fn is_table(value: Any) -> Bool = contains(["Map", "Object", "JsonObject"], typeof(value))
fn as_map(table: Any) -> Map = fold(map_keys(table), #{}, (all, key) => map_set(all, key, map_get(table, key)))
