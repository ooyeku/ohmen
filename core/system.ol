//! system: what the machine is doing, read from the text macOS's and
//! Linux's own tools and files give (ps, vm_stat, sysctl, iostat,
//! netstat, pmset, df; /proc and /sys), and the rates worked out from two
//! samples a second apart. Pure: sources/machine.ol runs the tools.

/// A process as ps lists it. `threads` is 0 where ps doesn't say (macOS),
/// `started` seconds since the epoch.
share type Process = {
    pid: Int, parent: Int, user: String, cpu: Float, memory: Int,
    threads: Int, state: String, started: Int, name: String, command: String,
}

/// Memory in bytes. `pressure` is how much the system is straining for
/// memory, 0 (none) to 100.
share type Memory = {
    total: Int, used: Int, cached: Int, compressed: Int, wired: Int,
    swap_total: Int, swap_used: Int, pressure: Int,
}

/// One network interface's totals since boot, in bytes.
share type InterfaceTotals = { name: String, received: Int, sent: Int }

/// One disk's work: bytes read and written since boot where the system
/// counts them apart (Linux), or a rate in bytes a second where it
/// gives only that (macOS's iostat).
share type DiskWork = { name: String, read: Int, written: Int }

/// The CPU as the kernel counts it: busy and total ticks since boot, for
/// the machine and each core.
share type CpuTicks = { busy: Int, total: Int, cores: [(Int, Int)] }

/// A mounted volume: where, its size and what is used, in bytes.
share type Volume = { mount: String, size: Int, used: Int }

/// The battery: its charge in percent and whether it is charging or on
/// mains power.
share type Battery = { percent: Int, charging: Bool, on_power: Bool }

/// One sample of the machine. `cpu` and `cores` are fractions of 1 (from
/// iostat on macOS, from tick deltas on Linux); a field the platform
/// doesn't give is `()` or empty.
share type Sample = {
    at: Float,
    cpu: Float | (),
    cpu_user: Float | (),
    cpu_system: Float | (),
    cores: [Float],
    ticks: CpuTicks | (),
    load: (Float, Float, Float),
    memory: Memory | (),
    interfaces: [InterfaceTotals],
    disks: [DiskWork],
    processes: [Process],
    core_count: Int,
    booted_at: Int,
    // macOS, when the System view isn't showing: a second of iostat taken
    // with the sample (its CPU and load), as `parse_iostat_line` gives it
    iostat: Map | (),
}

/// How a figure reads against its limits: "ok", "warn" or "danger".
share fn level_of(value: Float, warn_from: Float, danger_from: Float) -> String =
    if value >= danger_from => "danger" else if value >= warn_from => "warn" else => "ok"

/// `values` with `value` added at the end, the oldest dropped past `keep`.
share fn kept_history(values: [Float], value: Float, keep: Int) -> [Float] = {
    let added = values + [value]
    if len(added) > keep => skip(added, len(added) - keep) else => added
}

// ── history and graphs ──────────────────────────────────────────────

/// A reading at a time: (seconds since 1970, value).
share type Point = (Float, Float)

/// `points` with (`at`, `value`) added and those older than `seconds`
/// before it dropped (one older kept, so a graph's left edge has a value).
share fn kept_points(points: [Point], at: Float, value: Float, seconds: Float) -> [Point] = {
    let added = points + [(at, value)]
    let recent = filter(enumerate(added), ((index, point)) => point[0] >= at - seconds || (index + 1 < len(added) && added[index + 1][0] >= at - seconds))
    map(recent, ((index, point)) => point)
}

/// The values a graph `columns` wide shows of the `seconds` before `now`,
/// oldest at the left: each column has the latest reading at or before its
/// moment, or `()` where there is none within `gap` seconds (before the
/// first reading, so a graph fills from the right).
share fn graph_columns(points: [Point], now: Float, seconds: Float, columns: Int, gap: Float) -> [Float | ()] = {
    let step = seconds / to_float(max(1, columns))
    let mut values = []
    let mut next = 0
    let mut latest = ()
    for column in 0..columns {
        let moment = now - seconds + to_float(column + 1) * step
        while next < len(points) && points[next][0] <= moment + 0.001 {
            latest = points[next]
            next = next + 1
        }
        values = values + [if latest == () || moment - latest[0] > gap => () else => latest[1]]
    }
    values
}

// Braille dots from the top of a cell down: the left column's, then the
// right's.
let LEFT_DOTS = [0x01, 0x02, 0x04, 0x40]
let RIGHT_DOTS = [0x08, 0x10, 0x20, 0x80]
let BRAILLE_BLANK = 0x2800

/// An area graph `rows` tall of `values` (two a cell, so `values` is
/// twice the width), scaled so `top` fills it: filled up from the bottom,
/// or down from the top when `downward` (the second of two mirrored
/// series). A value above nothing shows as one dot; `()` is blank.
share fn area_rows(values: [Float | ()], rows: Int, top: Float, downward: Bool) -> [String] = {
    let dots_tall = rows * 4
    let heights = map(values, (value) => {
        if value == () || value <= 0.0 || top <= 0.0 => 0
        else => clamp(to_int(math.round(value / top * to_float(dots_tall))), 1, dots_tall)
    })
    let cells = (len(heights) + 1) / 2
    map(0..rows, (row) => {
        let line = map(0..cells, (cell) => {
            let left = heights[cell * 2]
            let right = if cell * 2 + 1 < len(heights) => heights[cell * 2 + 1] else => 0
            let bits = fold(0..4, 0, (sum_bits, dot) => {
                // the dot's depth from the graph's top, and its height from the bottom
                let depth = row * 4 + dot
                let filled = (height) => if downward => depth < height else => dots_tall - depth <= height
                sum_bits + (if filled(left) => LEFT_DOTS[dot] else => 0) + (if filled(right) => RIGHT_DOTS[dot] else => 0)
            })
            if bits == 0 => " " else => str.from_char_code(BRAILLE_BLANK + bits)
        })
        str.join(line, "")
    })
}

// ── macOS ───────────────────────────────────────────────────────────

/// vm_stat's pages and `memory_size` (sysctl hw.memsize) read into
/// Memory: used is what apps hold, wired and compressed; cached is the
/// file-backed pages the system can drop. Swap and pressure come from
/// sysctl and are filled in by `with_swap_and_pressure`.
share fn parse_vm_stat(text: String, memory_size: Int) -> Memory = {
    let page_size = match captured("page size of ([0-9]+) bytes", text) { groups if groups != () => to_int(groups[1]), _ => 4096 }
    let pages = fold(str.lines(text), #{}, (counts, line) => match captured("^\"?([^\":]+)\"?:\\s+([0-9]+)\\.?$", line) {
        groups if groups != () => map_set(counts, str.trim(groups[1]), to_int(groups[2])),
        _ => counts,
    })
    let page_count = (name) => (pages[name] ?? 0) * page_size
    let wired = page_count("Pages wired down")
    let compressed = page_count("Pages occupied by compressor")
    let anonymous = page_count("Anonymous pages") - page_count("Pages purgeable")
    let cached = page_count("File-backed pages") + page_count("Pages purgeable")
    let used = clamp(anonymous + wired + compressed, 0, memory_size)
    { total: memory_size, used: used, cached: cached, compressed: compressed, wired: wired, swap_total: 0, swap_used: 0, pressure: 0 }
}

/// `memory` with swap from sysctl vm.swapusage ("total = 2048.00M used =
/// 828.62M ...") and the pressure from kern.memorystatus_level (the
/// percent of memory free for use: pressure is the rest).
share fn with_swap_and_pressure(memory: Memory, swap_usage: String, free_level: Int) -> Memory = {
    let size_of = (name) => match captured(name + " = ([0-9.]+)([KMG])", swap_usage) {
        groups if groups != () => to_int(to_float(groups[1]) * to_float(unit_bytes(groups[2]))),
        _ => 0,
    }
    { ...memory, swap_total: size_of("total"), swap_used: size_of("used"), pressure: clamp(100 - free_level, 0, 100) }
}

fn unit_bytes(unit: String) -> Int = match unit {
    "K" => 1024,
    "M" => 1024 * 1024,
    "G" => 1024 * 1024 * 1024,
    "T" => 1024 * 1024 * 1024 * 1024,
    _ => 1,
}

/// sysctl's `{ 3.28 2.23 1.74 }` (vm.loadavg) as three numbers.
share fn parse_load(text: String) -> (Float, Float, Float) = {
    let numbers = map(found_all("[0-9]+\\.[0-9]+", text), to_float)
    if len(numbers) < 3 => (0.0, 0.0, 0.0) else => (numbers[0], numbers[1], numbers[2])
}

/// sysctl kern.boottime's `{ sec = 1797052932, usec = ... }` as seconds.
share fn parse_boot_time(text: String) -> Int = match captured("sec = ([0-9]+)", text) {
    groups if groups != () => to_int(groups[1]),
    _ => 0,
}

/// netstat -ibn's link rows: each interface's bytes in and out. The
/// loopback and interfaces that moved nothing are left out.
share fn parse_netstat_interfaces(text: String) -> [InterfaceTotals] = {
    let rows = filter(map(skip(str.lines(text), 1), str.words), (words) => len(words) >= 10 && str.starts_with(words[2], "<Link"))
    let totals = map(rows, (words) => { name: words[0], received: to_int(words[6]), sent: to_int(words[9]) })
    filter(totals, (interface) => interface.name != "lo0" && interface.received + interface.sent > 0)
}

/// One line of `iostat -w 1 -n N`: each disk's rate (macOS gives reads
/// and writes together, in MB/s, kept as `read`), the CPU's user, system
/// and idle percents, and the load. `disk_names` come from the header.
/// A header line answers `()`.
share fn parse_iostat_line(line: String, disk_names: [String]) -> Map | () = {
    let words = str.words(line)
    let expected = len(disk_names) * 3 + 6
    if len(words) != expected || !matches("^[0-9.]+$", words[0]) => return ()
    let disks = map(enumerate(disk_names), ((index, name)) => {
        let rate = to_int(to_float(words[index * 3 + 2]) * 1048576.0)
        { name: name, read: rate, written: 0 }
    })
    let cpu_at = len(disk_names) * 3
    let user = to_float(words[cpu_at]) / 100.0
    let system = to_float(words[cpu_at + 1]) / 100.0
    let idle = to_float(words[cpu_at + 2]) / 100.0
    { disks: disks, cpu: clamp_fraction(1.0 - idle), cpu_user: user, cpu_system: system, load: (to_float(words[cpu_at + 3]), to_float(words[cpu_at + 4]), to_float(words[cpu_at + 5])) }
}

/// iostat's first header line's disk names ("disk0  disk4  cpu  load
/// average"), or `()` when `line` is not that header.
share fn iostat_disk_names(line: String) -> [String] | () = {
    let words = str.words(line)
    if !contains(words, "cpu") => return ()
    filter(words, (word) => word != "cpu" && word != "load" && word != "average")
}

/// pmset -g batt's battery line, or `()` with no battery.
share fn parse_pmset(text: String) -> Battery | () = match captured("([0-9]+)%;\\s*([^;]+);", text) {
    groups if groups != () => {
        let state = str.trim(groups[2])
        { percent: to_int(groups[1]), charging: state == "charging", on_power: str.contains(text, "'AC Power'") || state == "charged" || state == "AC attached" }
    },
    _ => (),
}

/// df -k's volumes worth showing: the startup disk and anything under
/// /Volumes or /mnt or /media, or / and /home on Linux.
share fn parse_df(text: String) -> [Volume] = {
    let rows = filter(map(skip(str.lines(text), 1), str.words), (words) => len(words) >= 6)
    let volumes = map(rows, (words) => { mount: str.join(skip(words, mount_column(words)), " "), size: to_int(words[1]) * 1024, used: to_int(words[2]) * 1024 })
    filter(volumes, (volume) => volume.size > 0 && is_shown_mount(volume.mount))
}

// macOS's df has inode columns before the mount; Linux's has none.
fn mount_column(words: [String]) -> Int = if len(words) >= 9 && str.ends_with(words[7], "%") => 8 else => 5

fn is_shown_mount(mount: String) -> Bool =
    mount == "/" || mount == "/home" || str.starts_with(mount, "/Volumes/") || str.starts_with(mount, "/mnt/") || str.starts_with(mount, "/media/")

/// Each disk's bytes read and written since boot, from
/// `ioreg -c IOBlockStorageDriver -r -w 0 -k Statistics` (no root needed).
/// Disks that have done nothing are left out.
share fn parse_ioreg_disks(text: String) -> [DiskWork] = {
    let lines = filter(str.lines(text), (line) => str.contains(line, "\"Statistics\""))
    let counted = map(enumerate(lines), ((index, line)) => {
        let read = captured("\"Bytes \\(Read\\)\"=([0-9]+)", line)
        let written = captured("\"Bytes \\(Write\\)\"=([0-9]+)", line)
        {
            name: "disk" + to_string(index),
            read: if read == () => 0 else => unwrap_or(str.parse_int(read[1]), 0),
            written: if written == () => 0 else => unwrap_or(str.parse_int(written[1]), 0),
        }
    })
    filter(counted, (disk) => disk.read + disk.written > 0)
}

// ── ps (both) ───────────────────────────────────────────────────────

/// The ps columns each platform is asked for, in order.
share let PS_COLUMNS_MACOS = "pid=,ppid=,user=,pcpu=,rss=,state=,lstart=,comm="
share let PS_COLUMNS_LINUX = "pid=,ppid=,user=,pcpu=,rss=,state=,lstart=,nlwp=,comm="

let MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

/// ps's rows read into processes. `with_threads` when the columns hold
/// nlwp (Linux). The start time is read as UTC and shifted by `offset`
/// seconds (the machine's zone), since ps prints local time.
share fn parse_ps(text: String, with_threads: Bool, offset: Int) -> [Process] = {
    let rows = filter(map(str.lines(text), str.words), (words) => len(words) >= (if with_threads => 13 else => 12))
    map(rows, (words) => {
        let command_at = if with_threads => 12 else => 11
        let command = str.join(skip(words, command_at), " ")
        {
            pid: to_int(words[0]), parent: to_int(words[1]), user: words[2], cpu: to_float(words[3]), memory: to_int(words[4]) * 1024,
            threads: if with_threads => to_int(words[11]) else => 0, state: state_words(words[5]),
            started: started_seconds(take(skip(words, 6), 5)) - offset,
            // macOS gives the program's path, Linux its bare name, where a / is part of it ("ksoftirqd/0")
            name: if with_threads => command else => last(str.split(command, "/")) ?? command, command: command,
        }
    })
}

// "Fri Dec 11 23:22:13 2026" as seconds, read as UTC.
fn started_seconds(words: [String]) -> Int = {
    let month = first(filter(0..12, (index) => MONTHS[index] == words[1]))
    let clock = map(str.split(words[3], ":"), to_int)
    if month == () || len(clock) != 3 => return 0
    days_from_civil(to_int(words[4]), month + 1, to_int(words[2])) * 86400 + clock[0] * 3600 + clock[1] * 60 + clock[2]
}

// Days since 1970-01-01 of a date (Howard Hinnant's days_from_civil).
fn days_from_civil(year_in: Int, month: Int, day: Int) -> Int = {
    let year = if month <= 2 => year_in - 1 else => year_in
    let era = (if year >= 0 => year else => year - 399) / 400
    let year_of_era = year - era * 400
    let day_of_year = (153 * (if month > 2 => month - 3 else => month + 9) + 2) / 5 + day - 1
    let day_of_era = year_of_era * 365 + year_of_era / 4 - year_of_era / 100 + day_of_year
    era * 146097 + day_of_era - 719468
}

// ps's state letters as a word: the first letter says it.
fn state_words(state: String) -> String = match str.substring(state, 0, 1) {
    "R" => "running",
    "S" => "sleeping",
    "I" => "idle",
    "D" => "waiting",
    "U" => "waiting",
    "T" => "stopped",
    "Z" => "zombie",
    _ => "other",
}

/// The process table's orders: by CPU, memory, pid or name.
share let PROCESS_SORTS = #{ "c": "cpu", "m": "memory", "p": "pid", "n": "name" }

/// `processes` in the order `sort` names, busiest first for cpu and
/// memory.
share fn sorted_processes(processes: [Process], sort: String) -> [Process] = match sort {
    "memory" => col.sort_by(processes, (process) => -process.memory),
    "pid" => col.sort_by(processes, (process) => process.pid),
    "name" => col.sort_by(processes, (process) => str.to_lower(process.name)),
    _ => col.sort_by(processes, (process) => -process.cpu),
}

/// A process placed in the tree: how deep it sits under its parents.
share type TreeEntry = { process: Process, depth: Int }

/// `processes` as a tree: each under its parent, siblings in the order
/// `sort` names. A process whose parent isn't listed starts a tree.
share fn process_tree(processes: [Process], sort: String) -> [TreeEntry] = {
    let pids = fold(processes, #{}, (known, process) => map_set(known, to_string(process.pid), true))
    let children = fold(processes, #{}, (by_parent, process) => {
        let parent_key = if pids[to_string(process.parent)] == true && process.parent != process.pid => to_string(process.parent) else => "root"
        map_set(by_parent, parent_key, (by_parent[parent_key] ?? []) + [process])
    })
    tree_under(children, "root", sort, 0)
}

fn tree_under(children: Map<String, [Process]>, parent_key: String, sort: String, depth: Int) -> [TreeEntry] =
    flatten(map(sorted_processes(children[parent_key] ?? [], sort), (process) =>
        [{ process: process, depth: depth }] + tree_under(children, to_string(process.pid), sort, depth + 1)))

/// `processes` whose name, command or user holds `query` (any case), or
/// whose pid is it.
share fn processes_matching(processes: [Process], query: String) -> [Process] = {
    let wanted = str.to_lower(str.trim(query))
    if wanted == "" => return processes
    filter(processes, (process) => str.contains(str.to_lower(process.command), wanted) || str.contains(str.to_lower(process.user), wanted) || to_string(process.pid) == wanted)
}

// ── Linux ───────────────────────────────────────────────────────────

/// /proc/stat's cpu lines as busy and total ticks, the machine's and
/// each core's.
share fn parse_proc_stat(text: String) -> CpuTicks = {
    let lines = filter(map(str.lines(text), str.words), (words) => len(words) >= 5 && str.starts_with(words[0], "cpu"))
    let ticks_of = (words) => {
        let numbers = map(skip(words, 1), to_int)
        let total = sum(numbers)
        let idle = numbers[3] + (if len(numbers) > 4 => numbers[4] else => 0)
        (total - idle, total)
    }
    let machine = first(filter(lines, (words) => words[0] == "cpu"))
    let (busy, total) = if machine == () => (0, 0) else => ticks_of(machine)
    { busy: busy, total: total, cores: map(filter(lines, (words) => words[0] != "cpu"), ticks_of) }
}

/// How busy the CPU was between two tick counts: the machine and each
/// core, as fractions of 1.
share fn cpu_between(before: CpuTicks, after: CpuTicks) -> (Float, [Float]) = {
    let fraction = (earlier, later) => {
        let total = later[1] - earlier[1]
        if total <= 0 => 0.0 else => clamp_fraction(to_float(later[0] - earlier[0]) / to_float(total))
    }
    let cores = if len(before.cores) != len(after.cores) => [] else => map(0..len(after.cores), (index) => fraction(before.cores[index], after.cores[index]))
    (fraction((before.busy, before.total), (after.busy, after.total)), cores)
}

/// /proc/meminfo read into Memory (kB fields); pressure from
/// /proc/pressure/memory's `some avg10`, when given.
share fn parse_meminfo(text: String, pressure_text: String) -> Memory = {
    let fields = fold(str.lines(text), #{}, (known, line) => match captured("^([A-Za-z_()0-9]+):\\s+([0-9]+)", line) {
        groups if groups != () => map_set(known, groups[1], to_int(groups[2]) * 1024),
        _ => known,
    })
    let total = fields.MemTotal ?? 0
    let available = fields.MemAvailable ?? fields.MemFree ?? 0
    let cached = (fields.Cached ?? 0) + (fields.Buffers ?? 0)
    let pressure = match captured("some avg10=([0-9.]+)", pressure_text) { groups if groups != () => to_int(to_float(groups[1])), _ => 0 }
    {
        total: total, used: max(0, total - available), cached: cached, compressed: 0, wired: 0,
        swap_total: fields.SwapTotal ?? 0, swap_used: max(0, (fields.SwapTotal ?? 0) - (fields.SwapFree ?? 0)), pressure: clamp(pressure, 0, 100),
    }
}

/// /proc/net/dev's interfaces and their bytes; the loopback left out.
share fn parse_proc_net_dev(text: String) -> [InterfaceTotals] = {
    let rows = filter(map(skip(str.lines(text), 2), (line) => str.words(str.replace(line, ":", " "))), (words) => len(words) >= 10)
    filter(map(rows, (words) => { name: words[0], received: to_int(words[1]), sent: to_int(words[9]) }), (interface) => interface.name != "lo")
}

/// /proc/diskstats' whole disks (not partitions) and their bytes read
/// and written (sectors of 512 bytes).
share fn parse_diskstats(text: String) -> [DiskWork] = {
    let rows = filter(map(str.lines(text), str.words), (words) => len(words) >= 10 && is_whole_disk(words[2]))
    map(rows, (words) => { name: words[2], read: to_int(words[5]) * 512, written: to_int(words[9]) * 512 })
}

fn is_whole_disk(name: String) -> Bool =
    matches("^(sd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$", name)

/// /proc/loadavg's three numbers.
share fn parse_proc_loadavg(text: String) -> (Float, Float, Float) = {
    let words = str.words(text)
    if len(words) < 3 => (0.0, 0.0, 0.0) else => (to_float(words[0]), to_float(words[1]), to_float(words[2]))
}

/// A battery's capacity and status files (/sys/class/power_supply/BAT*).
share fn parse_linux_battery(capacity: String, status: String) -> Battery | () = {
    let percent = str.trim(capacity)
    if !matches("^[0-9]+$", percent) => return ()
    let state = str.trim(status)
    { percent: to_int(percent), charging: state == "Charging", on_power: state != "Discharging" }
}

// ── rates ───────────────────────────────────────────────────────────

/// A rate between two samples: bytes a second.
share type Rate = { name: String, received: Float, sent: Float }

/// Each interface's bytes a second between two samples `seconds` apart.
share fn interface_rates(before: [InterfaceTotals], after: [InterfaceTotals], seconds: Float) -> [Rate] = {
    if seconds <= 0.0 => return []
    filter(map(after, (interface) => {
        let earlier = first(filter(before, (each) => each.name == interface.name))
        if earlier == () => () else => {
            name: interface.name,
            received: to_float(max(0, interface.received - earlier.received)) / seconds,
            sent: to_float(max(0, interface.sent - earlier.sent)) / seconds,
        }
    }), (rate) => rate != ())
}

/// Each disk's bytes a second read and written between two samples.
/// macOS's iostat already gives a rate: `already_rates` passes it on.
share fn disk_rates(before: [DiskWork], after: [DiskWork], seconds: Float, already_rates: Bool) -> [Rate] = {
    if already_rates => return map(after, (disk) => { name: disk.name, received: to_float(disk.read), sent: to_float(disk.written) })
    if seconds <= 0.0 => return []
    filter(map(after, (disk) => {
        let earlier = first(filter(before, (each) => each.name == disk.name))
        if earlier == () => () else => {
            name: disk.name,
            received: to_float(max(0, disk.read - earlier.read)) / seconds,
            sent: to_float(max(0, disk.written - earlier.written)) / seconds,
        }
    }), (rate) => rate != ())
}

// ── words ───────────────────────────────────────────────────────────

/// Bytes in the fewest digits: 512 B, 14.2 KB, 3.1 MB, 1.20 GB.
share fn bytes_words(bytes: Float) -> String = {
    let sizes = [("TB", 1099511627776.0), ("GB", 1073741824.0), ("MB", 1048576.0), ("KB", 1024.0)]
    let unit = first(filter(sizes, (size) => bytes >= size[1]))
    if unit == () => to_string(to_int(bytes)) + " B"
    else => {
        let value = bytes / unit[1]
        (if value >= 100.0 => to_string(to_int(math.round(value))) else if value >= 10.0 => str.fixed(value, 1) else => str.fixed(value, 2)) + " " + unit[0]
    }
}

/// A rate: bytes a second as "3.1 MB/s".
share fn rate_words(bytes_a_second: Float) -> String = bytes_words(bytes_a_second) + "/s"

/// A fraction of 1 as a whole percent: "42%".
share fn percent_words(fraction: Float) -> String = to_string(to_int(math.round(fraction * 100.0))) + "%"

/// How long since `seconds` ago: "3d 4h", "5h 12m", "14m".
share fn uptime_words(seconds: Int) -> String = {
    let days = seconds / 86400
    let hours = (seconds % 86400) / 3600
    let minutes = (seconds % 3600) / 60
    if days > 0 => `${days}d ${hours}h` else if hours > 0 => `${hours}h ${minutes}m` else => `${minutes}m`
}

// A pattern's capture groups in `text`, or `()` when it doesn't match.
fn captured(pattern: String, text: String) -> [Any] | () = match re.captures(pattern, text) {
    Ok(groups) => groups,
    Err(_) => (),
}

fn found_all(pattern: String, text: String) -> [String] = unwrap_or(re.find_all(pattern, text), [])

fn matches(pattern: String, text: String) -> Bool = unwrap_or(re.is_match(pattern, text), false)

/// The sum of `values`, 0.0 when there are none.
share fn total_of(values: [Float]) -> Float = fold(values, 0.0, (sum_so_far, value) => sum_so_far + value)

fn clamp_fraction(value: Float) -> Float = math.max(0.0, math.min(1.0, value))
