//! rules: what an agent may do and see. The settings decide, read again
//! at every request, so a change there holds at once and a settings file
//! that is wrong lets nothing through. What the command line says
//! (`--read-only`, `--share`) can only take away from that.

use cli.boot { config_path }
use core.config { AGENT_ACCESS, AGENT_PARTS, config_from_text, default_config }

/// `access` is one of AGENT_ACCESS, `share` some of AGENT_PARTS.
share type Rules = { access: String, share: [String] }

/// Everything: what a command line that takes nothing away allows.
share let NO_LIMITS = { access: "write", share: AGENT_PARTS }

/// What both `settings` and `limits` allow.
share fn narrowed(settings: Rules, limits: Rules) -> Rules = {
    access: if level(limits) < level(settings) => limits.access else => settings.access,
    share: filter(settings.share, (part) => contains(limits.share, part)),
}

fn level(rules: Rules) -> Int = first(filter(0..len(AGENT_ACCESS), (index) => AGENT_ACCESS[index] == rules.access)) ?? 0

/// The rules now, or why there are none.
share fn rules_now(limits: Rules) -> Result<Rules, String> = {
    let path = config_path()
    if !fs.exists(path) => return Ok(narrowed(default_config().mcp, limits))
    let text = match fs.read_file(path) {
        Ok(read) => read,
        Err(_) => return Err("ohmen's settings can't be read, so agents are shut out until they can"),
    }
    match config_from_text(text) {
        Ok(config) => Ok(narrowed(config.mcp, limits)),
        // which setting is wrong is the owner's business: ohmen says it
        Err(_) => Err("ohmen's settings file has a mistake in it, so agents are shut out until it is fixed. Start ohmen to see which setting it is"),
    }
}

/// May an agent read one of `parts`, or change it when it `writes`?
/// `Err` says what to tell it.
share fn check_rules(rules: Rules, parts: [String], writes: Bool) -> Result<(), String> =
    if rules.access == "off" => Err("the owner has turned agents off in ohmen's settings")
    else if writes && rules.access != "write" => Err("the owner lets agents read ohmen and change nothing")
    else if len(parts) > 0 && !any(parts, (part) => contains(rules.share, part)) => Err(`the owner does not share ${str.join(parts, " or ")} with agents`)
    else => Ok(())
