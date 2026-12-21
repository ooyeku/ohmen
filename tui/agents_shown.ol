//! agents_shown: the agents using ohmen, in the status bar: who is
//! connected, what one does as it does it, and a notice of each change.

use agents.activity { CHANGING_TOOLS, Call, activity_folder, call_words, connected_words, read_activity }
use heddle { after, task }
use tui.common { with_notice }
use tui.model { Boot, Message, Model }

// How long a call stays in the status bar.
let CALL_SHOWN_MS = 6000
let CALLS_READ = 20

/// The folder read again: when it changes, and as the clock ticks, for a
/// connection whose program is gone.
share fn look_at_agents(boot: Boot) -> [Map] =
    if boot.store == () => [] else => [task("agents.read", () => read_activity(activity_folder(), time.now_ms() / 1000, CALLS_READ))]

/// What the folder says, taken in: `(model, effects, the calls that are
/// new)`. The calls from before ohmen started are not news.
share fn on_agents_read(model: Model, message: Message) -> (Model, [Map], [Call]) = {
    if message.error != () => return (model, [], [])
    let read = message.result
    let words = connected_words(read.connected)
    let latest = last(read.calls)
    let seen = model.agents.seen_ms
    let at_ms = if latest == () => 0 else => latest.at_ms
    let fresh = if seen == () => [] else => filter(read.calls, (call) => call.at_ms > seen)
    if len(fresh) == 0 => {
        if words == model.agents.connected && seen != () => return (model, [], [])
        return ({ ...model, agents: { ...model.agents, connected: words, seen_ms: max(seen ?? 0, at_ms) } }, [], [])
    }
    let shown = { ...model, agents: { connected: words, doing: call_words(latest), seen_ms: at_ms } }
    let quiet = after(CALL_SHOWN_MS, { tag: "agents.quiet" })
    let change = last(filter(fresh, (call) => call.ok && contains(CHANGING_TOOLS, call.tool)))
    if change == () => return (shown, [quiet], fresh)
    let (noticed, effects) = with_notice(shown, call_words(change))
    (noticed, effects + [quiet], fresh)
}

/// The last call has been shown long enough.
share fn on_agents_quiet(model: Model) -> Model = { ...model, agents: { ...model.agents, doing: "" } }

/// The agents' part of the status bar.
share fn agent_spans(model: Model) -> [(String, String)] =
    if model.agents.doing != "" => [("● ", "accent"), (model.agents.doing, "fg")]
    else if model.agents.connected != "" => [("○ " + model.agents.connected, "muted")]
    else => []
