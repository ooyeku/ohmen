//! system_actions: how the System view's state changes: samples
//! arriving (and the rates and the minute of history they give), iostat's
//! lines, the process table's order, filter, tree and selection, and
//! stopping a process, asked first.

use heddle { task, focus }
use core.system { total_of, Process, TreeEntry, kept_points, cpu_between, interface_rates, disk_rates, parse_iostat_line, sorted_processes, process_tree, processes_matching, PROCESS_SORTS }
use sources.machine { sample_system, sample_slow, process_detail, signal_process, run_tool, read_text, is_macos }
use tui.model { Boot, Model, Message }
use tui.system_state { SystemState, HISTORY_SECONDS }
use tui.common { with_notice, fetched_value }

// Samples between battery and disk readings, and between process lists
// when only the dashboard's panel shows (the view lists them every third
// second: ps is the dearest part of a sample).
let SLOW_EVERY = 30
let PROCESSES_EVERY_IN_VIEW = 3
let PROCESSES_EVERY_IN_PANEL = 5
let DISKS_EVERY_SHOWN = 2

/// A second has passed while the System view or its panel shows (or
/// ten while neither does): a sample is asked for, unless the last is
/// still being taken. Hidden, it is a light one, no processes, with a
/// second of iostat on macOS for the CPU, to keep the graphs' minute.
share fn on_system_tick(boot: Boot, model: Model, showing: Bool) -> (Model, [Map]) = {
    let system = model.system
    if system.sampling => return (model, [])
    let in_view = model.mode == "system"
    let every = if in_view => PROCESSES_EVERY_IN_VIEW else => PROCESSES_EVERY_IN_PANEL
    let with_processes = showing && (system.sample == () || system.ticks % every == 0)
    let offset = model.offsets.local ?? 0
    let macos = boot.macos ?? is_macos()
    // shown, the disks every other second: ioreg costs more than the rest
    let parts = { processes: with_processes, disks: !showing || system.ticks % DISKS_EVERY_SHOWN == 0, cpu: macos && !showing }
    let sampled = task("system.sampled", () => sample_system(run_tool, read_text, to_float(time.now_ms()) / 1000.0, offset, parts, macos), { key: "system" })
    let slow = if system.ticks % SLOW_EVERY == 0 => [task("system.slow", () => sample_slow(run_tool, read_text, macos), { key: "system.slow" })] else => []
    ({ ...model, system: { ...system, sampling: true, ticks: system.ticks + 1 } }, [sampled] + slow)
}

/// A sample arrived: the rates from the one before, a point on each
/// graph, the processes kept from it when this one has none.
share fn on_system_sampled(model: Model, message: Message) -> (Model, [Map]) = {
    let system = { ...model.system, sampling: false }
    let sample = message.result
    if typeof(sample) != "Object" && typeof(sample) != "Map" => return ({ ...model, system: system }, [])
    let previous = system.sample
    let seconds = if previous == () => 0.0 else => sample.at - previous.at
    let has_rates = previous != () && seconds > 0.0
    let (cpu, cores) = if sample.ticks == () || previous == () || previous.ticks == () => (system.cpu, system.cores) else => cpu_between(previous.ticks, sample.ticks)
    let interfaces = if has_rates => interface_rates(previous.interfaces, sample.interfaces, seconds) else => system.interfaces
    // the disks' rates since the last sample that read them
    let read_disks = len(sample.disks) > 0
    let disk_seconds = sample.at - system.disks_at
    let has_disk_rates = read_disks && previous != () && len(previous.disks) > 0 && disk_seconds > 0.0
    let disks = if has_disk_rates => disk_rates(previous.disks, sample.disks, disk_seconds, false) else => system.disks
    let with_processes = if len(sample.processes) == 0 && previous != () => { ...sample, processes: previous.processes } else => sample
    let kept = if !read_disks && previous != () => { ...with_processes, disks: previous.disks } else => with_processes
    let memory_used = if sample.memory == () || sample.memory.total == 0 => 0.0 else => to_float(sample.memory.used) / to_float(sample.memory.total)
    // On macOS iostat brings the CPU; on Linux the ticks between samples.
    let from_ticks = sample.ticks != () && previous != ()
    let at = sample.at
    let add = (points, value) => kept_points(points, at, value, HISTORY_SECONDS)
    let history = system.history
    let with_points = {
        cpu: if from_ticks => add(history.cpu, cpu ?? 0.0) else => history.cpu,
        memory: add(history.memory, memory_used),
        received: if has_rates => add(history.received, total_of(map(interfaces, (rate) => rate.received))) else => history.received,
        sent: if has_rates => add(history.sent, total_of(map(interfaces, (rate) => rate.sent))) else => history.sent,
        read: if has_disk_rates => add(history.read, total_of(map(disks, (rate) => rate.received))) else => history.read,
        written: if has_disk_rates => add(history.written, total_of(map(disks, (rate) => rate.sent))) else => history.written,
    }
    let waiting = if sample.iostat != () => sample.iostat else => system.iostat
    let changed = { ...system, sample: kept, cpu: cpu, cores: cores, load: if from_ticks || system.cpu == () => sample.load else => system.load, interfaces: interfaces, disks: disks, disks_at: if read_disks => sample.at else => system.disks_at, history: with_points, iostat: waiting }
    let updated = { ...model, system: with_selection_kept(with_iostat_applied(changed, at)) }
    (if len(sample.processes) > 0 => with_shown(updated) else => updated, [])
}

/// A line from iostat (macOS): a line of numbers (the CPU and the load)
/// waits for the next sample, so the view changes once a second.
share fn on_iostat_line(model: Model, line: String) -> (Model, [Map]) = {
    let reading = parse_iostat_line(line, [])
    if reading == () => (model, []) else => ({ ...model, system: { ...model.system, iostat: reading } }, [])
}

// iostat's waiting reading applied at `at`: the CPU and the load.
fn with_iostat_applied(system: SystemState, at: Float) -> SystemState = {
    let reading = system.iostat
    if reading == () => return system
    let history = { ...system.history, cpu: kept_points(system.history.cpu, at, reading.cpu, HISTORY_SECONDS) }
    { ...system, iostat: (), cpu: reading.cpu, cpu_user: reading.cpu_user, cpu_system: reading.cpu_system, load: reading.load, history: history }
}

/// The battery and volumes arrived.
share fn on_system_slow(model: Model, message: Message) -> (Model, [Map]) = match fetched_value(message, ["battery", "volumes"]) {
    Err(_) => (model, []),
    Ok(slow) => ({ ...model, system: { ...model.system, slow: slow } }, []),
}

/// The process table as shown: filtered, in its order, nested when the
/// tree is on. Worked out by `with_shown` when any of those change.
share fn shown_processes(model: Model) -> [TreeEntry] = model.system.shown

/// `model` with the table's rows worked out again: after new processes,
/// another order, the tree, or another filter.
share fn with_shown(model: Model) -> Model = {
    let system = model.system
    let query = model.filters.system ?? ""
    let processes = if system.sample == () => [] else => processes_matching(system.sample.processes, query)
    let shown = if system.tree => process_tree(processes, system.sort) else => map(sorted_processes(processes, system.sort), (process) => { process: process, depth: 0 })
    { ...model, system: { ...system, shown: shown, shown_filter: query } }
}

/// `model` with the table worked out again if the filter changed.
share fn with_filter_applied(model: Model) -> Model = if (model.filters.system ?? "") == model.system.shown_filter => model else => with_shown(model)

/// The selected process's place in the table, 0 when none is selected.
share fn selected_index(model: Model, entries: [TreeEntry]) -> Int = {
    let found = first(filter(0..len(entries), (index) => entries[index].process.pid == model.system.selected))
    found ?? 0
}

/// The selected process, or `()`.
share fn selected_process(model: Model) -> Process | () = {
    let entries = shown_processes(model)
    if len(entries) == 0 => () else => entries[selected_index(model, entries)].process
}

// The selection stays on its process; one that ended leaves it on the
// first row.
fn with_selection_kept(system: SystemState) -> SystemState = {
    if system.selected == () || system.sample == () => return system
    let still_there = any(system.sample.processes, (process) => process.pid == system.selected)
    if still_there => system else => { ...system, selected: () }
}

/// The selection moved by `step` rows (or to the top or bottom), the
/// table scrolled to keep it on screen in `rows` rows.
share fn move_process_selection(model: Model, step: Any, rows: Int) -> (Model, [Map]) = {
    let entries = shown_processes(model)
    if len(entries) == 0 => return (model, [])
    let at = selected_index(model, entries)
    let moved = match step {
        "top" => 0,
        "bottom" => len(entries) - 1,
        _ => clamp(at + step, 0, len(entries) - 1),
    }
    (with_selected_at(model, entries, moved, rows), [])
}

/// The process on row `index` selected.
share fn with_selected_at(model: Model, entries: [TreeEntry], index: Int, rows: Int) -> Model = {
    let top = scrolled(model.system.top, index, rows, len(entries))
    { ...model, system: { ...model.system, selected: entries[index].process.pid, top: top } }
}

fn scrolled(top: Int, at: Int, rows: Int, count: Int) -> Int = {
    let shown_from = if at < top => at else if at >= top + rows => at - rows + 1 else => top
    clamp(shown_from, 0, max(0, count - rows))
}

/// The table sorted by the column `letter` names (c, m, p, n).
share fn sort_processes(model: Model, letter: String) -> (Model, [Map]) = {
    let sort = PROCESS_SORTS[letter] ?? letter
    with_notice(with_shown({ ...model, system: { ...model.system, sort: sort, top: 0 } }), "Processes by " + sort)
}

/// The tree on or off.
share fn toggle_tree(model: Model) -> (Model, [Map]) =
    with_notice(with_shown({ ...model, system: { ...model.system, tree: !model.system.tree, top: 0 } }), if model.system.tree => "Processes as a list" else => "Processes as a tree")

/// The selected process's detail: its command line, folder and ports,
/// read in the background.
share fn open_process_detail(model: Model) -> (Model, [Map]) = {
    let process = selected_process(model)
    if process == () => return (model, [])
    let pid = process.pid
    ({ ...model, system: { ...model.system, detail_pid: pid, detail: () } },
     [task("system.detail.fetched", () => process_detail(run_tool, pid), { key: "system.detail" }), focus("system:detail:action:0")])
}

/// The detail arrived.
share fn on_process_detail(model: Model, message: Message) -> (Model, [Map]) =
    if message.result == () || model.system.detail_pid != message.result.pid => (model, [])
    else => ({ ...model, system: { ...model.system, detail: message.result } }, [])

/// Ask before stopping the selected process: TERM first, and KILL once
/// it was sent TERM and is still running.
share fn ask_to_stop(model: Model) -> (Model, [Map]) = {
    let process = selected_process(model)
    if process == () => return (model, [])
    let signal = if contains(model.system.termed, process.pid) => "KILL" else => "TERM"
    ({ ...model, system: { ...model.system, stopping: { pid: process.pid, name: process.name, signal: signal }, detail_pid: () } }, [focus("system:stop:action:1")])
}

/// The confirmed signal sent.
share fn send_stop(model: Model) -> (Model, [Map]) = {
    let stopping = model.system.stopping
    if stopping == () => return (model, [])
    let pid = stopping.pid
    let signal = stopping.signal
    let termed = if signal == "TERM" => col.unique(model.system.termed + [pid]) else => model.system.termed
    let closed = { ...model, system: { ...model.system, stopping: (), termed: termed } }
    let words = if signal == "TERM" => `Asked ${stopping.name} (${pid}) to stop; x again offers to force it` else => `Forced ${stopping.name} (${pid}) to stop`
    let (noticed, effects) = with_notice(closed, words)
    (noticed, effects + [task("system.signalled", () => signal_process(run_tool, pid, signal), { key: "system.signal" }), focus("system:page")])
}

/// A signal's answer: a refusal is named.
share fn on_signalled(model: Model, message: Message) -> (Model, [Map]) = match message.result {
    Err(why) => with_notice(model, "Couldn't stop it: " + why),
    _ => if message.error != () => with_notice(model, "Couldn't stop it: " + show(message.error)) else => (model, []),
}

/// The detail or the stop dialog closed.
share fn close_system_dialog(model: Model) -> (Model, [Map]) =
    ({ ...model, system: { ...model.system, stopping: (), detail_pid: (), detail: () } }, [focus("system:page")])

/// Is a dialog of the System view open?
share fn system_dialog_open(model: Model) -> Bool = model.system.stopping != () || model.system.detail_pid != ()
