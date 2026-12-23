//! System: macOS's and Linux's tools and files read into samples, and the
//! rates and orders the System view shows.
use core.system { parse_vm_stat, with_swap_and_pressure, parse_load, parse_boot_time, parse_netstat_interfaces, parse_iostat_line, iostat_disk_names, parse_pmset, parse_df, parse_ps, sorted_processes, process_tree, processes_matching, parse_proc_stat, cpu_between, parse_meminfo, parse_proc_net_dev, parse_diskstats, parse_proc_loadavg, parse_linux_battery, interface_rates, disk_rates, bytes_words, rate_words, percent_words, uptime_words, level_of, kept_history, kept_points, graph_columns, area_rows, parse_ioreg_disks }

let FIXTURES = "tests/fixtures/system/"
let GIGABYTE = 1073741824

fn fixture(name) = unwrap(fs.read_file(FIXTURES + name))

test "vm_stat and sysctl read into memory: used, cached, swap and pressure" {
    let memory = with_swap_and_pressure(parse_vm_stat(fixture("macos_vm_stat.txt"), 24 * GIGABYTE), "total = 2048.00M  used = 828.62M  free = 1219.38M  (encrypted)", 73)
    let page = 16384
    assert_eq(memory.wired, 215850 * page)
    assert_eq(memory.compressed, 181423 * page)
    assert_eq(memory.used, (586597 - 17773) * page + 215850 * page + 181423 * page)
    assert_eq(memory.cached, (421379 + 17773) * page)
    assert_eq(memory.swap_total, 2048 * 1048576)
    assert_eq(memory.swap_used, to_int(828.62 * 1048576.0))
    assert_eq(memory.pressure, 27)
}

test "sysctl's load and boot time" {
    assert_eq(parse_load("{ 3.28 2.23 1.74 }"), (3.28, 2.23, 1.74))
    assert_eq(parse_boot_time("{ sec = 1797052932, usec = 925567 } Fri Dec 11 23:22:12 2026"), 1797052932)
}

test "netstat's link rows give each interface's bytes; the loopback and idle ones are left out" {
    assert_eq(parse_netstat_interfaces(fixture("macos_netstat.txt")), [{ name: "en0", received: 6000000000, sent: 900000000 }])
}

test "an iostat line gives the CPU, each disk's rate and the load" {
    let lines = str.lines(fixture("macos_iostat.txt"))
    let disks = iostat_disk_names(lines[0])
    assert_eq(disks, ["disk0", "disk4"])
    assert_eq(iostat_disk_names(lines[1]), ())
    assert_eq(parse_iostat_line(lines[1], disks), ())
    let reading = parse_iostat_line(lines[2], disks)
    assert_eq(reading.cpu_user, 0.08)
    assert_eq(percent_words(reading.cpu), "10%")
    assert_eq(reading.load, (3.31, 2.21, 1.73))
    assert_eq(reading.disks[0].name, "disk0")
    assert_eq(reading.disks[0].read, to_int(9.97 * 1048576.0))
}

test "pmset's battery, df's volumes" {
    assert_eq(parse_pmset(fixture("macos_pmset.txt")), { percent: 64, charging: false, on_power: false })
    assert_eq(parse_pmset("Now drawing from 'AC Power'\n"), ())
    assert_eq(map(parse_df(fixture("macos_df.txt")), (volume) => volume.mount), ["/", "/Volumes/Back Up"])
    assert_eq(parse_df(fixture("macos_df.txt"))[0].used, 18331760 * 1024)
}

test "ps rows become processes with a start time, a name and a state word" {
    let processes = parse_ps(fixture("macos_ps.txt"), false, 0)
    assert_eq(len(processes), 5)
    let editor = processes[1]
    assert_eq(editor.pid, 412)
    assert_eq(editor.user, "ada")
    assert_eq(editor.cpu, 12.5)
    assert_eq(editor.memory, 512000 * 1024)
    assert_eq(editor.state, "running")
    assert_eq(editor.name, "Editor")
    assert_eq(processes[2].name, "Editor Helper")
    assert_eq(processes[4].state, "zombie")
    // Mon 14 Dec 2026 09:00:00 UTC.
    assert_eq(editor.started, 1797238800)
    assert_eq(parse_ps(fixture("macos_ps.txt"), false, 3600)[1].started, 1797238800 - 3600)
    let linux = parse_ps(fixture("linux_ps.txt"), true, 0)
    assert_eq(linux[1].threads, 24)
    assert_eq(linux[1].command, "/usr/bin/editor --wait")
}

test "a / in a process's name on Linux is part of the name" {
    let thread = "   14     2 root      0.0     0 S    Fri Dec 11 23:22:13 2026     1 ksoftirqd/0"
    assert_eq(parse_ps(thread, true, 0)[0].name, "ksoftirqd/0")
}

test "processes sort by cpu, memory, pid and name, filter, and nest as a tree" {
    let processes = parse_ps(fixture("macos_ps.txt"), false, 0)
    assert_eq(map(sorted_processes(processes, "cpu"), (process) => process.pid), [900, 412, 415, 1, 1200])
    assert_eq(first(sorted_processes(processes, "memory")).pid, 412)
    assert_eq(map(sorted_processes(processes, "name"), (process) => process.name), ["Editor", "Editor Helper", "launchd", "WindowServer", "zombie-child"])
    assert_eq(map(processes_matching(processes, "editor"), (process) => process.pid), [412, 415])
    assert_eq(map(processes_matching(processes, "900"), (process) => process.pid), [900])
    let tree = process_tree(processes, "pid")
    assert_eq(map(tree, (entry) => (entry.process.pid, entry.depth)), [(1, 0), (412, 1), (415, 2), (1200, 2), (900, 1)])
}

test "Linux: /proc/stat's ticks give the CPU and each core between two samples" {
    let before = parse_proc_stat(fixture("linux_proc_stat_before.txt"))
    let after = parse_proc_stat(fixture("linux_proc_stat_after.txt"))
    assert_eq(len(after.cores), 2)
    let (machine, cores) = cpu_between(before, after)
    assert_eq(percent_words(machine), "44%")
    assert_eq(map(cores, percent_words), ["60%", "25%"])
}

test "Linux: meminfo, pressure, network, disks, load and battery" {
    let memory = parse_meminfo(fixture("linux_meminfo.txt"), fixture("linux_pressure_memory.txt"))
    assert_eq(memory.total, 16000000 * 1024)
    assert_eq(memory.used, 10000000 * 1024)
    assert_eq(memory.swap_used, 500000 * 1024)
    assert_eq(memory.pressure, 12)
    assert_eq(parse_proc_net_dev(fixture("linux_net_dev.txt")), [{ name: "eth0", received: 50000000, sent: 7000000 }])
    assert_eq(map(parse_diskstats(fixture("linux_diskstats.txt")), (disk) => disk.name), ["sda", "nvme0n1"])
    assert_eq(parse_diskstats(fixture("linux_diskstats.txt"))[0].written, 400000 * 512)
    assert_eq(parse_proc_loadavg("0.52 0.40 0.31 2/900 12345"), (0.52, 0.4, 0.31))
    assert_eq(parse_linux_battery("81\n", "Charging\n"), { percent: 81, charging: true, on_power: true })
    assert_eq(parse_linux_battery("", ""), ())
}

test "rates come from the difference between two samples" {
    let before = [{ name: "en0", received: 1000, sent: 500 }]
    let after = [{ name: "en0", received: 3000, sent: 1500 }, { name: "en1", received: 9, sent: 9 }]
    assert_eq(interface_rates(before, after, 2.0), [{ name: "en0", received: 1000.0, sent: 500.0 }])
    assert_eq(disk_rates([{ name: "sda", read: 0, written: 0 }], [{ name: "sda", read: 2048, written: 1024 }], 1.0, false), [{ name: "sda", received: 2048.0, sent: 1024.0 }])
    assert_eq(disk_rates([], [{ name: "disk0", read: 100, written: 0 }], 1.0, true)[0].received, 100.0)
}

test "words: bytes, rates, percents, uptime; levels and history" {
    assert_eq(bytes_words(512.0), "512 B")
    assert_eq(bytes_words(14540.0), "14.2 KB")
    assert_eq(rate_words(3250585.0), "3.10 MB/s")
    assert_eq(bytes_words(24.0 * 1073741824.0), "24.0 GB")
    assert_eq(uptime_words(3 * 86400 + 4 * 3600 + 60), "3d 4h")
    assert_eq(uptime_words(840), "14m")
    assert_eq(level_of(0.5, 0.75, 0.9), "ok")
    assert_eq(level_of(0.8, 0.75, 0.9), "warn")
    assert_eq(level_of(0.95, 0.75, 0.9), "danger")
    assert_eq(kept_history([1.0, 2.0, 3.0], 4.0, 3), [2.0, 3.0, 4.0])
}

test "ioreg gives each disk's bytes read and written; idle ones are left out" {
    let disks = parse_ioreg_disks(fixture("macos_ioreg.txt"))
    assert_eq(map(disks, (disk) => disk.read), [1668899348480, 120826880])
    assert_eq(disks[0].written, 1952419753984)
}

test "a graph's history keeps a minute, fills from the right and draws as an area" {
    let points = fold(0..70, [], (kept, second) => kept_points(kept, to_float(second), to_float(second), 60.0))
    assert_eq(first(points)[0], 8.0)
    assert_eq(last(points), (69.0, 69.0))
    // two readings a minute wide: only the right of the graph has them
    let columns = graph_columns([(100.0, 1.0), (101.0, 2.0)], 101.0, 60.0, 60, 2.0)
    assert_eq(take(columns, 3), [(), (), ()])
    assert_eq(skip(columns, 58), [1.0, 2.0])
    // a reading every 5 s draws without gaps
    let sparse = graph_columns([(90.0, 1.0), (95.0, 1.0), (100.0, 1.0)], 100.0, 10.0, 10, 6.0)
    assert_eq(len(filter(sparse, (value) => value == ())), 0)
    assert_eq(area_rows([1.0, 0.5, (), 0.0], 1, 1.0, false), ["⣧ "])
    assert_eq(area_rows([1.0, 0.5], 2, 1.0, false), ["⡇", "⣿"])
    assert_eq(area_rows([1.0, 0.5], 2, 1.0, true), ["⣿", "⡇"])
}
