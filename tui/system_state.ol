//! system_state: what the System view keeps between samples. How it
//! changes is tui/system_actions.ol; how it is drawn, tui/system_page.ol.

use core.system { Sample, Rate, TreeEntry, Point }
use sources.machine { SlowSample, ProcessDetail }

/// The graphs show a minute: a point a second while the view or its panel
/// shows, one every five seconds while they don't, so a graph is never
/// empty when it opens.
share let HISTORY_SECONDS = 60.0

/// The graphs' minute of readings: CPU and memory as fractions of 1, the
/// network and the disks in bytes a second.
share type SystemHistory = { cpu: [Point], memory: [Point], received: [Point], sent: [Point], read: [Point], written: [Point] }

/// A stop the person is asked to confirm: the process and the signal.
share type PendingStop = { pid: Int, name: String, signal: String }

/// The System view's state.
share type SystemState = {
    sample: Sample | (),
    cpu: Float | (),
    cpu_user: Float | (),
    cpu_system: Float | (),
    cores: [Float],
    load: (Float, Float, Float),
    interfaces: [Rate],
    disks: [Rate],
    // when the kept sample's disks were read: on macOS not every sample
    // reads them
    disks_at: Float,
    history: SystemHistory,
    slow: SlowSample | (),
    ticks: Int,
    sampling: Bool,
    // iostat's latest reading, applied with the next sample so the view
    // changes once a second
    iostat: Map | (),
    sort: String,
    tree: Bool,
    // the table's rows as shown: filtered, sorted, nested; worked out when
    // the processes, the order, the tree or the filter change
    shown: [TreeEntry],
    // the filter `shown` was worked out for
    shown_filter: String,
    selected: Int | (),
    top: Int,
    detail: ProcessDetail | (),
    detail_pid: Int | (),
    stopping: PendingStop | (),
    termed: [Int],
}

/// The System view before its first sample.
share fn new_system_state(sort: String) -> SystemState = {
    sample: (), cpu: (), cpu_user: (), cpu_system: (), cores: [], load: (0.0, 0.0, 0.0),
    interfaces: [], disks: [], disks_at: 0.0, history: { cpu: [], memory: [], received: [], sent: [], read: [], written: [] },
    slow: (), ticks: 0, sampling: false, iostat: (), sort: sort, tree: false, shown: [], shown_filter: "", selected: (), top: 0,
    detail: (), detail_pid: (), stopping: (), termed: [],
}

