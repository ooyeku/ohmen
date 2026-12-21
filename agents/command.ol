//! command: `ohmen mcp` and what follows it.

use agents.activity { activity_folder, call_words, read_activity }
use agents.connect { connect_agent, entry_of, entry_text, known_agents, start_of }
use agents.rules { NO_LIMITS, Rules, rules_now }
use agents.server { SERVER_PATH, owner_token, serve_address, serve_agent, token_path }
use cli.boot { config_path, read_config }
use core.config { AGENT_PARTS }
use core.item { age_words }
use core.store { STORE_FILE_NAME, data_folder, open_store }

/// What `ohmen mcp help` prints.
share let AGENT_USAGE = "ohmen mcp: let an AI agent use ohmen

  ohmen mcp connect              the agents this can set up
  ohmen mcp connect <agent>      set one up: claude, codex, cursor, vscode, gemini ...
  ohmen mcp status               who is connected, and the last things they did
  ohmen mcp config               the entry for any other agent, to paste
  ohmen mcp serve                listen on this machine, for an agent that needs a URL
  ohmen mcp token [--new]        the token such an agent has to send
  ohmen mcp                      what an agent runs; it talks over stdin and stdout

  --read-only                    it can read and change nothing
  --share news,todos             it sees only these: news, todos, notes, markets, meetings
  --show                         with connect: say what it would do, and do nothing

[mcp] in ohmen's settings holds for every agent, whatever these say.
"

let CALLS_LISTED = 15

/// What was asked for: the words, the limits and the switches.
share type Asked = { words: [String], limits: Rules, is_new: Bool, only_show: Bool }

// The exit code and what to print.
type Answered = (Int, String)

/// The arguments after `ohmen mcp`, read.
share fn read_arguments(arguments: [String]) -> Result<Asked, String> = {
    let mut asked = { words: [], limits: NO_LIMITS, is_new: false, only_show: false }
    let mut rest = arguments
    while len(rest) > 0 {
        let argument = rest[0]
        rest = skip(rest, 1)
        if argument == "--read-only" => { asked = { ...asked, limits: { ...asked.limits, access: "read" } } }
        else if argument == "--new" => { asked = { ...asked, is_new: true } }
        else if argument == "--show" => { asked = { ...asked, only_show: true } }
        else if argument == "--share" => {
            let parts = map(str.split(first(rest) ?? "", ","), str.trim)
            rest = skip(rest, 1)
            let unknown = filter(parts, (part) => !contains(AGENT_PARTS, part))
            if len(unknown) > 0 => return Err(`--share takes some of ${str.join(AGENT_PARTS, ",")}`)
            asked = { ...asked, limits: { ...asked.limits, share: filter(AGENT_PARTS, (part) => contains(parts, part)) } }
        }
        else if str.starts_with(argument, "--") => return Err(`ohmen mcp has no ${argument}`)
        else => { asked = { ...asked, words: asked.words + [argument] } }
    }
    Ok(asked)
}

/// Run what follows `ohmen mcp`: `(exit code, what to print)`. While it
/// serves, only the protocol goes to standard output.
share fn run_agent_command(arguments: [String]) -> (Int, String) = {
    let asked = match read_arguments(arguments) {
        Ok(read) => read,
        Err(why) => return (2, `ohmen: ${why}` + "\n\n" + AGENT_USAGE),
    }
    match asked.words {
        [] => if os.stdin_is_tty() => (0, AGENT_USAGE) else => with_store((store) => {
            serve_agent(store, asked.limits)
            (0, "")
        }),
        ["connect"] => (0, "The agents ohmen can set up:\n\n" + str.join(map(agents_here(), (agent) => `  ${str.pad_end(agent.name, 16, " ")}${agent.title}`), "\n") + "\n\nohmen mcp connect <agent> sets one up. For any other: ohmen mcp config"),
        ["connect", name] => connect_named(name, asked),
        ["config"] => match start_of(asked.limits) {
            Ok(start) => (0, entry_text("mcpServers", entry_of(start))),
            Err(why) => (1, `ohmen: ${why}`),
        },
        ["token"] => match owner_token(asked.is_new) {
            Ok(token) => (0, token),
            Err(why) => (1, `ohmen: could not keep a token: ${why}`),
        },
        ["status"] => (0, status_text(time.now_ms() / 1000)),
        ["serve"] => serve_here(asked.limits),
        ["help"] => (0, AGENT_USAGE),
        _ => (2, AGENT_USAGE),
    }
}

/// What `ohmen mcp status` prints: what is allowed, who is connected and
/// the last calls.
share fn status_text(now: Int) -> String = {
    let allowed = match rules_now(NO_LIMITS) {
        Ok(rules) if rules.access == "off" => "Agents are turned off in the settings.",
        Ok(rules) => `Agents may ${if rules.access == "write" => "read and write" else => "read"}: ${str.join(rules.share, ", ")}.`,
        Err(why) => str.to_upper(str.substring(why, 0, 1)) + str.substring(why, 1, str.length(why)) + ".",
    }
    let activity = read_activity(activity_folder(), now, CALLS_LISTED)
    let connections = if len(activity.connected) == 0 => ["No agent is connected. One starts ohmen itself when it needs it."]
        else => map(activity.connected, (each) => `● ${each.who}, connected ${if now - each.started_at < 60 => "just now" else => age_words(each.started_at, now) + " ago"}${if each.access == "write" => "" else => ", read only"}`)
    let calls = if len(activity.calls) == 0 => ["No agent has used ohmen yet."]
        else => ["The last calls:"] + map(reverse(activity.calls), (call) => `  ${str.pad_end(age_words(call.at_ms / 1000, now), 5, " ")}${call_words(call)}`)
    str.join([allowed, ""] + connections + [""] + calls, "\n")
}

fn agents_here() -> Any = known_agents(unwrap_or(os.get_env("HOME"), "."), unwrap_or(os.get_env("CODEX_HOME"), ""))

fn connect_named(name: String, asked: Asked) -> (Int, String) = {
    let agent = first(filter(agents_here(), (each) => each.name == str.to_lower(name)))
    if agent == () => return (2, `ohmen: it does not know ${name}. Most agents take this entry:` + "\n\n" + run_agent_command(["config"])[1])
    match start_of(asked.limits) {
        Ok(start) => connect_agent(agent, start, read_config(config_path()).config.mcp.port, asked.only_show),
        Err(why) => (1, `ohmen: ${why}`),
    }
}

fn serve_here(limits: Rules) -> (Int, String) = {
    let port = read_config(config_path()).config.mcp.port
    let token = match owner_token() {
        Ok(kept) => kept,
        Err(why) => return (1, `ohmen: could not keep a token: ${why}`),
    }
    println(`ohmen listens for agents at http://localhost:${port}${SERVER_PATH}, on this machine only.`)
    println(`An agent has to send the bearer token in ${token_path()}, which ohmen mcp token prints.`)
    println("ctrl+c stops it.")
    let unused = os.flush()
    with_store((store) => match serve_address(store, limits, port, token) {
        Ok(_) => (0, ""),
        Err(why) => (1, `ohmen: could not listen on ${port}: ${why}. Another port goes in the settings, under [mcp].`),
    })
}

fn with_store(work: (Any) -> Answered) -> (Int, String) = match open_store(fs.join([data_folder(), STORE_FILE_NAME])) {
    Ok(store) => work(store),
    Err(why) => (1, `ohmen: could not open its store: ${show(why)}`),
}
