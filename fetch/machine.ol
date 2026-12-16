//! machine: runs the machine's own tools and reads its files for a
//! sample (core/system.ol reads what they say). macOS: sysctl, vm_stat,
//! netstat and ps each sample; iostat runs on its own as a stream and
//! gives the CPU and the disks every second. Linux: /proc and ps. `run`
//! and `read` are passed in, so the tests answer from fixtures.

use core.system { Sample, Process, Battery, Volume, parse_vm_stat, with_swap_and_pressure, parse_load, parse_boot_time, parse_netstat_interfaces, parse_ps, parse_proc_stat, parse_meminfo, parse_proc_net_dev, parse_diskstats, parse_proc_loadavg, parse_pmset, parse_df, parse_ioreg_disks, parse_iostat_line, parse_linux_battery, PS_COLUMNS_MACOS, PS_COLUMNS_LINUX }

/// A program run to the end: its output, or why it couldn't run.
share type Runner = ([String]) -> Result<String, String>

/// A file read whole.
share type Reader = (String) -> Result<String, String>

/// The iostat the System view streams on macOS: a line a second with
/// each disk's rate, the CPU and the load, for up to four disks.
// iostat every second for the CPU and the load: the disks come from
// ioreg, which counts reads and writes apart.
share let IOSTAT_ARGV = ["iostat", "-w", "1", "-n", "0"]
// One second of it, for a sample taken while the view is hidden.
let IOSTAT_ONCE_ARGV = ["iostat", "-w", "1", "-c", "2", "-n", "0"]
let IOREG_DISKS_ARGV = ["ioreg", "-c", "IOBlockStorageDriver", "-r", "-w", "0", "-k", "Statistics"]

let SYSCTL_NAMES = ["hw.memsize", "vm.swapusage", "kern.memorystatus_level", "vm.loadavg", "kern.boottime", "hw.ncpu"]

/// Is this machine macOS?
share fn is_macos() -> Bool = os.os_type() == "macos"

/// Run `argv` with a few seconds' limit: its output, or why not.
share fn run_tool(argv: [String]) -> Result<String, String> = match os.exec(argv, { timeout_ms: TOOL_TIMEOUT_MS }) {
    Ok(run) if run.code == 0 => Ok(run.stdout),
    Ok(run) => Err(argv[0] + " failed: " + str.trim(run.stderr)),
    Err(why) => Err(why),
}

let TOOL_TIMEOUT_MS = 4000

/// A file's text, or why not.
share fn read_text(path: String) -> Result<String, String> = fs.read_file(path)

/// What a sample reads beyond the memory, the load and the network: the
/// processes (ps is the dearest part), the disks (ioreg next) and, on
/// macOS, a second of iostat for the CPU.
share type SampleParts = { processes: Bool, disks: Bool, cpu: Bool }

/// Every part.
share let WHOLE_SAMPLE = { processes: true, disks: true, cpu: false }

/// A sample of the machine at `at` (seconds, with a fraction), reading
/// `parts`. `offset` is the local zone's seconds, for ps's start times.
share fn sample_system(run: Runner, read: Reader, at: Float, offset: Int, parts: SampleParts, macos: Bool) -> Sample =
    if macos => sample_macos(run, at, offset, parts) else => sample_linux(run, read, at, offset, parts.processes)

fn sample_macos(run: Runner, at: Float, offset: Int, parts: SampleParts) -> Sample = {
    let sysctl = str.lines(unwrap_or(run(["sysctl", "-n"] + SYSCTL_NAMES), ""))
    let line = (index) => if index < len(sysctl) => sysctl[index] else => ""
    let memory_size = unwrap_or(str.parse_int(str.trim(line(0))), 0)
    let vm_stat = unwrap_or(run(["vm_stat"]), "")
    let memory = if memory_size == 0 => () else => with_swap_and_pressure(parse_vm_stat(vm_stat, memory_size), line(1), unwrap_or(str.parse_int(str.trim(line(2))), 100))
    {
        at: at, cpu: (), cpu_user: (), cpu_system: (), cores: [], ticks: (),
        load: parse_load(line(3)), memory: memory,
        interfaces: parse_netstat_interfaces(unwrap_or(run(["netstat", "-ibn"]), "")),
        disks: if parts.disks => parse_ioreg_disks(unwrap_or(run(IOREG_DISKS_ARGV), "")) else => [],
        processes: if parts.processes => parse_ps(unwrap_or(run(["ps", "-axo", PS_COLUMNS_MACOS]), ""), false, offset) else => [],
        core_count: unwrap_or(str.parse_int(str.trim(line(5))), 1),
        booted_at: parse_boot_time(line(4)),
        iostat: if parts.cpu => parse_iostat_line(last(str.lines(unwrap_or(run(IOSTAT_ONCE_ARGV), ""))) ?? "", []) else => (),
    }
}

fn sample_linux(run: Runner, read: Reader, at: Float, offset: Int, with_processes: Bool) -> Sample = {
    let ticks = parse_proc_stat(unwrap_or(read("/proc/stat"), ""))
    let uptime = to_float(first(str.words(unwrap_or(read("/proc/uptime"), "0"))) ?? "0")
    {
        at: at, cpu: (), cpu_user: (), cpu_system: (), cores: [], ticks: ticks,
        load: parse_proc_loadavg(unwrap_or(read("/proc/loadavg"), "")),
        memory: parse_meminfo(unwrap_or(read("/proc/meminfo"), ""), unwrap_or(read("/proc/pressure/memory"), "")),
        interfaces: parse_proc_net_dev(unwrap_or(read("/proc/net/dev"), "")),
        disks: parse_diskstats(unwrap_or(read("/proc/diskstats"), "")),
        processes: if with_processes => parse_ps(unwrap_or(run(["ps", "-axo", PS_COLUMNS_LINUX]), ""), true, offset) else => [],
        core_count: max(1, len(ticks.cores)),
        booted_at: to_int(at - uptime),
        iostat: (),
    }
}

/// The battery and the volumes: these change slowly, so they are read
/// less often.
share type SlowSample = { battery: Battery | (), volumes: [Volume] }

/// The battery and volumes now.
share fn sample_slow(run: Runner, read: Reader, macos: Bool) -> SlowSample = {
    let battery = if macos => parse_pmset(unwrap_or(run(["pmset", "-g", "batt"]), ""))
        else => parse_linux_battery(unwrap_or(read("/sys/class/power_supply/BAT0/capacity"), ""), unwrap_or(read("/sys/class/power_supply/BAT0/status"), ""))
    { battery: battery, volumes: parse_df(unwrap_or(run(["df", "-k", "-l"]), "")) }
}

/// What the process detail shows beyond the table: the whole command
/// line, the working folder and the ports it listens on (lsof, when it
/// answers quickly).
share type ProcessDetail = { pid: Int, command: String, folder: String, ports: [String] }

/// `pid`'s detail now.
share fn process_detail(run: Runner, pid: Int) -> ProcessDetail = {
    let id = to_string(pid)
    let command = str.trim(unwrap_or(run(["ps", "-o", "command=", "-p", id]), ""))
    let folder_lines = filter(str.lines(unwrap_or(run(["lsof", "-a", "-p", id, "-d", "cwd", "-Fn"]), "")), (line) => str.starts_with(line, "n"))
    let port_lines = filter(str.lines(unwrap_or(run(["lsof", "-a", "-p", id, "-iTCP", "-sTCP:LISTEN", "-P", "-n", "-Fn"]), "")), (line) => str.starts_with(line, "n"))
    {
        pid: pid, command: command,
        folder: if len(folder_lines) == 0 => "" else => str.substring(folder_lines[0], 1, len(folder_lines[0])),
        ports: col.unique(map(port_lines, (line) => str.substring(line, 1, len(line)))),
    }
}

/// Send `signal` ("TERM" or "KILL") to `pid`.
share fn signal_process(run: Runner, pid: Int, signal: String) -> Result<String, String> = run(["kill", "-" + signal, to_string(pid)])
