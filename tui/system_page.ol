//! system_page: the System view and its panel on the dashboard. The
//! view: four tiles (CPU, Memory, Network, Disk), each a figure and a
//! minute's area graph (the network's and the disks' in and out mirrored
//! about the middle); the CPU per core (or user, system, idle) and the
//! memory's parts; then the process table, which sorts by its columns,
//! filters and nests as a tree, and takes the rows left. A process's
//! detail and the question before stopping one are dialogs. Warn and
//! danger colours show only past the limits below.

use heddle { box, column, row, text, rich, dialog, memo, list_view, text_width, pad_right, pad_left, truncate }
use core.system { total_of, Process, TreeEntry, Point, Sample, level_of, bytes_words, rate_words, percent_words, uptime_words, graph_columns, area_rows }
use tui.model { Model }
use tui.frame { lit_if, Span, framed, framed_row_width, spans_with_right, truncate_spans, spans_width, joined_spans }
use tui.system_actions { shown_processes, selected_index }

// The limits past which a figure turns amber, then red.
let CPU_WARN = 0.75
let CPU_DANGER = 0.9
let MEMORY_WARN = 0.85
let MEMORY_DANGER = 0.95
let PRESSURE_WARN = 50.0
let PRESSURE_DANGER = 80.0
// A process on one core: past 50% it is busy, past 90% it is all of one.
let PROCESS_CPU_WARN = 50.0
let PROCESS_CPU_DANGER = 90.0

let TILE_GAP = 3
// The tiles' label and figure lines, over their graphs.
let TILE_TEXT_ROWS = 2
// Four tiles across from this inner width; two by two under it.
let TILES_ACROSS_FROM = 76
// The CPU and memory detail under the tiles, from this inner width.
let DETAIL_FROM = 70
let DETAIL_ROWS = 5
let DETAIL_GAP = 4
let BAR_FULL = "━"
let BAR_EMPTY = "─"
// The graphs: a minute, and a reading that old still drawn (samples come
// every 10 s while the view is hidden).
let GRAPH_SECONDS = 60.0
let GRAPH_GAP_SECONDS = 11.5
// A rate graph's scale is the minute's peak, at least this (bytes a
// second), so a quiet minute draws low.
let RATE_SCALE_LEAST = 64.0 * 1024.0

// The table keeps at least this many rows, and two fifths of the page
// when it can: the parts above give way first (the graphs shrink, the
// detail goes, then the graphs, then the tiles).
let LEAST_TABLE_ROWS = 6

/// How the top of the System view is laid out on a page `size` big
/// (inside the top and bottom bars): the tiles four across or two by two,
/// their graphs' rows, and whether the CPU and memory detail shows. With
/// no room, `tiles` is false and only the table shows.
share type TopPlan = { tiles: Bool, across: Int, graph_rows: Int, detail: Bool }

share fn top_plan(size: (Int, Int)) -> TopPlan = {
    let inner_width = framed_row_width(size[0])
    let inner_height = size[1] - 2
    let across = if inner_width >= TILES_ACROSS_FROM => 4 else => 2
    let can_detail = inner_width >= DETAIL_FROM
    let candidates = filter([(5, true), (4, true), (3, true), (2, true), (3, false), (2, false), (1, false), (0, false)], ((graph_rows, detail)) => can_detail || !detail)
    let plans = map(candidates, ((graph_rows, detail)) => { tiles: true, across: across, graph_rows: graph_rows, detail: detail })
    let fits = (least) => first(filter(plans, (plan) => inner_height - top_rows(plan) >= least))
    fits(max(LEAST_TABLE_ROWS, inner_height * 2 / 5)) ?? fits(LEAST_TABLE_ROWS) ?? { tiles: false, across: across, graph_rows: 0, detail: false }
}

// The rows above the table's rows: the tiles, the detail, the gaps
// between, and the table's heading.
fn top_rows(plan: TopPlan) -> Int = {
    if !plan.tiles => return 1
    let tile_rows = TILE_TEXT_ROWS + plan.graph_rows
    let tiles = if plan.across == 4 => tile_rows else => tile_rows * 2 + 1
    tiles + 1 + (if plan.detail => DETAIL_ROWS + 1 else => 0) + 1
}

/// The rows above the process table (the heading's row, from the frame's
/// inside) on a page `size` big.
share fn rows_above_table(size: (Int, Int)) -> Int = top_rows(top_plan(size)) - 1

/// The rows the process table has on a page `size` big.
share fn table_rows(size: (Int, Int)) -> Int = max(1, size[1] - 2 - top_rows(top_plan(size)))

// The table's columns: (sort letter, heading, width), name takes the rest.
let PID_WIDTH = 7
let USER_WIDTH = 10
let CPU_WIDTH = 7
let MEMORY_WIDTH = 9
let THREADS_WIDTH = 5
let STATE_WIDTH = 10
let STARTED_WIDTH = 8

/// The process table's columns as they sit on the heading: each its
/// heading, its sort letter (or `()`), its first cell and its width, from
/// the table's left. The threads column shows only where ps counts them
/// (Linux). The name takes what is left, up to a point: past it the
/// room goes to the table's count at the right.
share fn table_columns(width: Int, with_threads: Bool) -> [(String, String | (), Int, Int)] = {
    let threads = if with_threads => [("Thr", (), THREADS_WIDTH)] else => []
    let bar = if width >= CPU_BAR_FROM => [("", (), CPU_BAR_WIDTH)] else => []
    let every = [("PID", "p", PID_WIDTH), ("User", (), USER_WIDTH), ("CPU%", "c", CPU_WIDTH)] + bar + [("Memory", "m", MEMORY_WIDTH)] + threads + [("State", (), STATE_WIDTH), ("Started", (), STARTED_WIDTH)]
    // on a narrow table these go first, so the names keep some room
    let others = fold(NARROW_DROPS, every, (kept, heading) => if width - columns_width(kept) >= NAME_KEPT => kept else => filter(kept, (entry) => entry[0] != heading))
    let room = width - columns_width(others)
    // the count at the heading's right gives way before the names do
    let name_width = if room - COUNT_ROOM >= NAME_WITH_COUNT_LEAST => min(room - COUNT_ROOM, NAME_MOST) else => clamp(room, NAME_LEAST, NAME_MOST)
    let widths = [others[0], ("Name", "n", name_width)] + skip(others, 1)
    let mut start = 2
    let mut placed = []
    for (heading, letter, column_width) in widths {
        placed = placed + [(heading, letter, start, column_width)]
        start = start + column_width
    }
    placed
}

let NARROW_DROPS = ["Started", "Thr", "User", "State"]
let NAME_KEPT = 18

fn columns_width(columns: [(String, String | (), Int)]) -> Int = sum(map(columns, (entry) => entry[2])) + 2

// A bar of each process's share of a core beside its CPU%, on wide tables.
let CPU_BAR_FROM = 140
let CPU_BAR_WIDTH = 14
let NAME_LEAST = 8
let NAME_WITH_COUNT_LEAST = 24
let NAME_MOST = 44
// Room kept at the heading's right for "tree  /filter  835 processes".
let COUNT_ROOM = 24

/// Does any process have a thread count (Linux's ps gives one)?
share fn has_threads(model: Model) -> Bool = model.system.sample != () && any(model.system.sample.processes, (process) => process.threads > 0)

/// The sort letter of the heading column at `column`, or `()`.
share fn sort_at_column(width: Int, with_threads: Bool, column: Int) -> String | () = {
    let hit = first(filter(table_columns(width, with_threads), (entry) => column >= entry[2] && column < entry[2] + entry[3]))
    if hit == () => () else => hit[1]
}

/// The System view, the whole window.
share fn draw_system_page(model: Model, size: (Int, Int)) -> [Map] = {
    let (width, height) = size
    let inner = framed_row_width(width)
    let system = model.system
    let plan = top_plan(size)
    let title = [(" System ", { fg: "focus", reverse: true, bold: true })]
    let body = if system.sample == () && system.cpu == ()
        => column([text("system:waiting", "Reading the machine…", { style: "muted" })], { key: "system:body" })
        else => column([
            // Drawn again only when what each part shows changes: a key that
            // moves the selection leaves the top be, a sample the table.
            memo("system:top:memo", [system.history, system.cpu, system.cpu_user, system.cpu_system, system.cores, system.load, system.interfaces, system.disks, if system.sample == () => () else => system.sample.memory, inner, plan],
                () => column(top_parts(model, inner, plan), { key: "system:top" })),
            memo("system:table:memo", [system.shown, system.sort, system.tree, model.filters.system, system.selected, system.top, inner, size, model.now / 60,
                if model.hover != () && model.hover.place == "system:page" => model.hover.index else => ()],
                () => column(table(model, inner, table_rows(size)), { key: "system:table", width: inner, height: table_rows(size) + 1 })),
        ], { key: "system:body", width: inner, height: "fill" })
    [framed("system:page", title, page_facts(model), (width, height), true, body, { context: "system:page", label: "System", on_click: "system.click", on_wheel: "system.wheel", on_right_click: "menu.open", on_hover: "pointer.hover" })] + dialogs(model)
}

fn page_facts(model: Model) -> [Span] = {
    let sample = model.system.sample
    let (load_1, load_5, load_15) = model.system.load
    let up = if sample == () || sample.booted_at == 0 => [] else => ["up " + uptime_words(model.now - sample.booted_at)]
    let load = if sample == () => [] else => [`load ${str.fixed(load_1, 2)} ${str.fixed(load_5, 2)} ${str.fixed(load_15, 2)}`]
    let slow = model.system.slow
    let battery = if slow == () || slow.battery == () => [] else => [battery_words(slow.battery)]
    let words = up + load + battery
    if len(words) == 0 => [] else => [(str.join(words, " · "), "muted")]
}

fn battery_words(battery: Map) -> String =
    "battery " + to_string(battery.percent) + "%" + (if battery.charging => ", charging" else if battery.on_power => ", on power" else => "")

fn top_parts(model: Model, inner: Int, plan: TopPlan) -> [Map] = {
    if !plan.tiles => return []
    let detail = if plan.detail => [row([cpu_detail(model, (inner - DETAIL_GAP) / 2), memory_detail(model, inner - DETAIL_GAP - (inner - DETAIL_GAP) / 2)], { key: "system:detail", gap: DETAIL_GAP, height: DETAIL_ROWS }), text("system:gap:2", "")] else => []
    tiles(model, inner, plan) + [text("system:gap:1", "")] + detail
}

// ── tiles ───────────────────────────────────────────────────────────

// A tile's graph: one series filling up from the bottom, or two sharing a
// scale, the first up from the middle and the second down from it.
type Graph = { first: [Point], second: [Point] | (), top: Float, first_style: String, second_style: String }

/// One tile: its label, its figure in the level's colour, a note in one
/// or two parts beside it, and its graph.
type Tile = { key: String, label: String, figure: [Span], note: [Span], graph: Graph }

fn tiles(model: Model, width: Int, plan: TopPlan) -> [Map] = {
    let all = tile_list(model)
    let now = if model.system.sample == () => to_float(model.now) else => model.system.sample.at
    let rows_each = TILE_TEXT_ROWS + plan.graph_rows
    let draw = (tile, tile_width) => draw_tile(tile, tile_width, plan.graph_rows, now)
    if plan.across == 4 => {
        let tile_width = (width - TILE_GAP * 3) / 4
        [row(map(all, (tile) => draw(tile, tile_width)), { key: "system:tiles", gap: TILE_GAP, height: rows_each })]
    } else => {
        let tile_width = (width - TILE_GAP) / 2
        [
            row(map(take(all, 2), (tile) => draw(tile, tile_width)), { key: "system:tiles:1", gap: TILE_GAP, height: rows_each }),
            text("system:tiles:gap", ""),
            row(map(skip(all, 2), (tile) => draw(tile, tile_width)), { key: "system:tiles:2", gap: TILE_GAP, height: rows_each }),
        ]
    }
}

fn tile_list(model: Model) -> [Tile] = {
    let system = model.system
    let sample = system.sample
    let cpu = system.cpu ?? 0.0
    let cpu_level = level_style(level_of(cpu, CPU_WARN, CPU_DANGER))
    let memory = if sample == () => () else => sample.memory
    let memory_used = if memory == () || memory.total == 0 => 0.0 else => to_float(memory.used) / to_float(memory.total)
    let memory_level = if memory == () => "accent" else => level_style(worse(level_of(memory_used, MEMORY_WARN, MEMORY_DANGER), level_of(to_float(memory.pressure), PRESSURE_WARN, PRESSURE_DANGER)))
    let received = total_of(map(system.interfaces, (rate) => rate.received))
    let sent = total_of(map(system.interfaces, (rate) => rate.sent))
    let read = total_of(map(system.disks, (rate) => rate.received))
    let written = total_of(map(system.disks, (rate) => rate.sent))
    let history = system.history
    let cpu_note = if system.cpu_user == () => (if len(system.cores) > 0 => to_string(len(system.cores)) + " cores" else => "") else => `user ${percent_words(system.cpu_user)} · system ${percent_words(system.cpu_system ?? 0.0)}`
    [
        { key: "cpu", label: "CPU", figure: [(if system.cpu == () => "…" else => percent_words(cpu), figure_style(cpu_level))], note: [(cpu_note, "muted")],
          graph: { first: history.cpu, second: (), top: share_scale(history.cpu), first_style: cpu_level, second_style: cpu_level } },
        { key: "memory", label: "Memory", figure: [(if memory == () => "…" else => bytes_words(to_float(memory.used)), figure_style(memory_level))],
          note: [(if memory == () => "" else => `of ${bytes_words(to_float(memory.total))} · pressure ${memory.pressure}%`, "muted")],
          graph: { first: history.memory, second: (), top: 1.0, first_style: memory_level, second_style: memory_level } },
        { key: "network", label: "Network", figure: [("↓ " + rate_words(received), { fg: "accent", bold: true })], note: [("↑ " + rate_words(sent), { fg: "quiet", bold: true })],
          graph: { first: history.received, second: history.sent, top: rate_scale(history.received + history.sent), first_style: "accent", second_style: "quiet" } },
        { key: "disk", label: "Disk", figure: [("read " + rate_words(read), { fg: "accent", bold: true })], note: [("write " + rate_words(written), { fg: "quiet", bold: true })],
          graph: { first: history.read, second: history.written, top: rate_scale(history.read + history.written), first_style: "accent", second_style: "quiet" } },
    ]
}

fn level_style(level: String) -> String = match level { "danger" => "danger", "warn" => "warn", _ => "accent" }

fn figure_style(style: String) -> Map = { fg: if style == "accent" => "heading" else => style, bold: true }

// The CPU graph's top: the minute's peak with room above, in steps of a
// tenth, and never under a fifth, so a quiet machine still draws a shape.
fn share_scale(points: [Point]) -> Float = {
    let peak = fold(points, 0.0, (top, point) => math.max(top, point[1]))
    clamp(math.ceil(peak * 1.25 * 10.0) / 10.0, 0.2, 1.0)
}

fn rate_scale(points: [Point]) -> Float = fold(points, RATE_SCALE_LEAST, (top, point) => math.max(top, point[1]))

fn worse(first_level: String, second_level: String) -> String =
    if first_level == "danger" || second_level == "danger" => "danger" else if first_level == "warn" || second_level == "warn" => "warn" else => "ok"

// A tile: the label with the graph's scale at the right, the figure and
// its note, then the graph across the tile's width.
fn draw_tile(tile: Tile, width: Int, graph_rows: Int, now: Float) -> Map = {
    let graph = tile.graph
    let scale_words = if graph.second != () => "peak " + rate_words(graph.top) else if graph.top < 1.0 => "to " + percent_words(graph.top) else => ""
    // the scale shows where it fits beside the label
    let scale = if scale_words == "" || text_width(tile.label) + 2 + text_width(scale_words) > width => [] else => [(scale_words, "muted")]
    let lines = graph_lines(graph, width, graph_rows, now)
    column([
        rich(spans_with_right([(tile.label, "muted")], if graph_rows == 0 => [] else => scale, width), { key: "system:tile:" + tile.key + ":label", width: width }),
        rich(truncate_spans(tile.figure + [("  ", ())] + tile.note, width), { key: "system:tile:" + tile.key + ":figure", width: width }),
    ] + map(enumerate(lines), ((index, (line, style))) => text("system:tile:" + tile.key + ":graph:" + to_string(index), line, { style: style, width: width })), { key: "system:tile:" + tile.key, width: width })
}

// The graph's lines and their styles: a single series fills all the rows;
// two share them, the first above the middle, the second below.
fn graph_lines(graph: Graph, width: Int, rows: Int, now: Float) -> [(String, String)] = {
    if rows == 0 => return []
    let columns = (points) => graph_columns(points, now, GRAPH_SECONDS, width * 2, GRAPH_GAP_SECONDS)
    if graph.second == () || rows < 2 => {
        let series = if graph.second == () => graph.first else => merged_points(graph.first, graph.second)
        return map(area_rows(columns(series), rows, graph.top, false), (line) => (line, graph.first_style))
    }
    let upper = (rows + 1) / 2
    map(area_rows(columns(graph.first), upper, graph.top, false), (line) => (line, graph.first_style))
        + map(area_rows(columns(graph.second), rows - upper, graph.top, true), (line) => (line, graph.second_style))
}

// Two series' readings added, matched by time.
fn merged_points(first_points: [Point], second_points: [Point]) -> [Point] =
    map(first_points, (point) => (point[0], point[1] + ((first(filter(second_points, (other) => other[0] == point[0])) ?? (0.0, 0.0))[1])))

// ── CPU and memory detail ───────────────────────────────────────────

// The CPU in five lines: a bar for each core where the system counts
// them (Linux), else user, system and idle, the load and the count.
fn cpu_detail(model: Model, width: Int) -> Map = {
    let system = model.system
    let lines = if len(system.cores) > 0 => core_grid(system.cores, width) else => {
        let sample = system.sample
        let label = (words) => (pad_right(words, 8), "muted")
        let bar_width = clamp(width - 8 - 6, 6, 40)
        [
            [label("user")] + fraction_bar(system.cpu_user ?? 0.0, bar_width, "ok") + [(pad_left(percent_words(system.cpu_user ?? 0.0), 6), "fg")],
            [label("system")] + fraction_bar(system.cpu_system ?? 0.0, bar_width, "ok") + [(pad_left(percent_words(system.cpu_system ?? 0.0), 6), "fg")],
            [label("idle")] + fraction_bar(1.0 - (system.cpu ?? 0.0), bar_width, "ok") + [(pad_left(percent_words(1.0 - (system.cpu ?? 0.0)), 6), "fg")],
            [label("busiest")] + busiest_spans(sample),
            [label("cores"), (if sample == () => "…" else => to_string(sample.core_count), "fg"), (if sample == () => "" else => `   ${len(sample.processes)} processes`, "muted")],
        ]
    }
    column(map(enumerate(lines), ((index, spans)) => rich(truncate_spans(spans, width), { key: "system:detail:cpu:" + to_string(index) })), { key: "system:detail:cpu", width: width })
}

// The two processes using the most CPU, with their share of a core.
fn busiest_spans(sample: Sample | ()) -> [Span] = {
    if sample == () => return [("…", "muted")]
    let busiest = take(col.sort_by(sample.processes, (process) => -process.cpu), 2)
    flatten(map(enumerate(busiest), ((index, process)) => [(if index == 0 => "" else => "   ", ()), (process.name, "fg"), (" " + str.fixed(process.cpu, 0) + "%", "muted")]))
}

// Each core as "03 ████░░ 45%", in columns down the five lines; past
// what fits, the last cell counts the rest.
fn core_grid(cores: [Float], width: Int) -> [[Span]] = {
    let cell_width = 16
    let columns = max(1, (width + 2) / cell_width)
    let slots = columns * DETAIL_ROWS
    let shown = if len(cores) > slots => take(cores, slots - 1) else => cores
    let cell = (index) => {
        if index >= len(shown) => return if index == slots - 1 && len(cores) > slots => [(pad_right(`+${len(cores) - slots + 1} more`, cell_width), "muted")] else => []
        let fraction = shown[index]
        [(pad_left(to_string(index + 1), 2) + " ", "muted")] + fraction_bar(fraction, 6, level_of(fraction, CPU_WARN, CPU_DANGER)) + [(pad_left(percent_words(fraction), 5) + "  ", "fg")]
    }
    // down each column, then across
    map(0..DETAIL_ROWS, (line) => flatten(map(0..columns, (column) => cell(column * DETAIL_ROWS + line))))
}

// Memory in five lines, each a share of the whole: what apps use, wired,
// compressed, cached files, and swap (of the swap there is).
fn memory_detail(model: Model, width: Int) -> Map = {
    let sample = model.system.sample
    let memory = if sample == () => () else => sample.memory
    let label_width = 12
    let figure_width = 20
    let bar_width = clamp(width - label_width - figure_width, 6, 40)
    let lines = if memory == () || memory.total == 0 => [[("…", "muted")]] else => {
        let total = to_float(memory.total)
        let apps = max(0, memory.used - memory.wired - memory.compressed)
        let part = (label, bytes) => [(pad_right(label, label_width), "muted")] + fraction_bar(to_float(bytes) / total, bar_width, "ok") + [("  " + bytes_words(to_float(bytes)), "fg")]
        let swap_fraction = if memory.swap_total == 0 => 0.0 else => to_float(memory.swap_used) / to_float(memory.swap_total)
        [
            part("apps", apps),
            part("wired", memory.wired),
            part("compressed", memory.compressed),
            part("cached", memory.cached),
            [(pad_right("swap", label_width), "muted")] + fraction_bar(swap_fraction, bar_width, "ok") + [("  " + bytes_words(to_float(memory.swap_used)), "fg"), (" of " + bytes_words(to_float(memory.swap_total)), "muted")],
        ]
    }
    column(map(enumerate(lines), ((index, spans)) => rich(truncate_spans(spans, width), { key: "system:detail:memory:" + to_string(index) })), { key: "system:detail:memory", width: width })
}

// ── the table ───────────────────────────────────────────────────────

// The processes are a list_view: Heddle lays out only the rows on screen,
// marks the selected one, and keeps it in view the way the model's `top`
// does (tui/system_actions.ol), so a click finds the row it hit. While
// `rows_key` stays, a moved selection draws only the rows it left and
// came to.
fn table(model: Model, width: Int, rows: Int) -> [Map] = {
    let entries = shown_processes(model)
    let at = selected_index(model, entries)
    let columns = table_columns(width, has_threads(model))
    let row_width = width - MARKER_WIDTH
    let hovered = if model.hover != () && model.hover.place == "system:page" => model.hover.index else => ()
    let rows_key = [model.system.shown, model.system.sort, model.system.tree, model.filters.system, width, model.now / 60, hovered, model.theme_name]
    // Heddle measures a list by reading its first 100 rows on every frame
    // (HED-52). Only the rows within a screen of the selection can be
    // drawn, so the rest answer blank and cost nothing.
    let near = (index) => abs(index - (at ?? 0)) < rows
    let list = list_view("system:rows", (), at ?? 0, { count: len(entries), row: (index) => if !near(index) => [] else => joined_spans(lit_if(hovered == index && index != at, process_spans(model, entries[index], row_width, columns), row_width)),
        rows_key: rows_key, scrollbar: false, focusable: false, width: width, height: rows, on_wheel: "system.wheel" })
    let body = if len(entries) == 0 => text("system:table:empty", if (model.filters.system ?? "") != "" => "No process matches \"" + model.filters.system + "\"" else => "Reading the processes…", { style: "muted" }) else => list
    [heading_row(model, width, len(entries)), box({ key: "system:list", height: rows, width: width }, [body])]
}

// The cells a list row's marker takes: Heddle's "› ".
let MARKER_WIDTH = 2

fn heading_row(model: Model, width: Int, count: Int) -> Map = {
    let sort_letter = first(filter(["c", "m", "p", "n"], (letter) => sort_name(letter) == model.system.sort))
    let spans = flatten(map(table_columns(width, has_threads(model)), (entry) => {
        let (heading, letter, start, column_width) = entry
        let sorted = letter != () && letter == sort_letter
        let label = heading + (if sorted => " ▾" else => "")
        let cell = if contains(RIGHT_ALIGNED, heading) => pad_left(label, column_width - 1) + " " else => pad_right(label, column_width)
        [(cell, if sorted => { fg: "accent", bold: true } else => "muted")]
    }))
    let filter_words = model.filters.system ?? ""
    let marks = (if model.system.tree => [("tree  ", "accent")] else => []) + (if filter_words == "" => [] else => [("/" + filter_words + "  ", "accent")])
    let headings = [("  ", ())] + spans
    // the count, then the marks, give way before a heading does
    let room = width - spans_width(headings) - 1
    let with_count = marks + [(to_string(count) + " processes", "muted")]
    let facts = if spans_width(with_count) <= room => with_count else if spans_width(marks) <= room => marks else => []
    rich(spans_with_right(headings, facts, width), { key: "system:table:heading", truncate: "end", width: width })
}

let RIGHT_ALIGNED = ["PID", "CPU%", "Memory", "Thr"]

fn sort_name(letter: String) -> String = match letter { "c" => "cpu", "m" => "memory", "p" => "pid", _ => "name" }

// A process's cells, fitted to `width` (the row less its marker).
fn process_spans(model: Model, entry: TreeEntry, width: Int, columns: [(String, String | (), Int, Int)]) -> [Span] = {
    let process = entry.process
    let indent = if entry.depth == 0 => "" else => str.repeat("  ", min(entry.depth - 1, 6)) + "└ "
    let cpu_level = level_of(process.cpu, PROCESS_CPU_WARN, PROCESS_CPU_DANGER)
    let cpu_style = match cpu_level { "danger" => "danger", "warn" => "warn", _ => "fg" }
    let state_style = if process.state == "running" || process.state == "zombie" || process.state == "stopped" => "fg" else => "muted"
    let cell = (heading, column_width) => match heading {
        "PID" => [(pad_left(to_string(process.pid), column_width - 1) + " ", "muted")],
        "Name" => [(pad_right(truncate(indent + process.name, column_width - 1), column_width), "fg")],
        "User" => [(pad_right(truncate(process.user, column_width - 1), column_width), "muted")],
        "CPU%" => [(pad_left(str.fixed(process.cpu, 1), column_width - 1) + " ", cpu_style)],
        // the filled part only: a track on every row would be a column of lines
        "" => {
            let filled = clamp(to_int(math.round(math.min(1.0, process.cpu / 100.0) * to_float(column_width - 3))), 0, column_width - 3)
            [(str.repeat(BAR_FULL, filled), match cpu_level { "danger" => "danger", "warn" => "warn", _ => "accent" }), (str.repeat(" ", column_width - filled), ())]
        },
        "Memory" => [(pad_left(bytes_words(to_float(process.memory)), column_width - 1) + " ", "fg")],
        "Thr" => [(pad_left(to_string(process.threads), column_width - 1) + " ", "muted")],
        "State" => [(pad_right(process.state, column_width), state_style)],
        _ => [(pad_right(started_words(model, process.started), column_width), "muted")],
    }
    truncate_spans(flatten(map(columns, ((heading, letter, start, column_width)) => cell(heading, column_width))), width)
}

// Today's start as a clock, an older one as the days since.
fn started_words(model: Model, started: Int) -> String = {
    if started <= 0 => return ""
    let local = started + (model.offsets.local ?? 0)
    let now_local = model.now + (model.offsets.local ?? 0)
    if local / 86400 == now_local / 86400 => {
        let seconds = local % 86400
        pad_left(to_string(seconds / 3600), 2) + ":" + pad_left(to_string((seconds % 3600) / 60), 2) |> str.replace(" ", "0")
    } else => to_string(max(1, (model.now - started) / 86400)) + "d ago"
}

// ── dialogs ─────────────────────────────────────────────────────────

let DIALOG_WIDTH = 72

fn dialogs(model: Model) -> [Map] = {
    let system = model.system
    if system.stopping != () => {
        let stopping = system.stopping
        let force = stopping.signal == "KILL"
        let words = if force => `${stopping.name} (${stopping.pid}) was asked to stop and is still running. Force it to stop? It won't get to save anything.`
            else => `Ask ${stopping.name} (${stopping.pid}) to stop? It can save its work and close as it would on quitting.`
        return [dialog(if force => "Force quit" else => "Stop the process", text("system:stop:words", words, { wrap: true }),
            [(if force => "Force quit" else => "Stop", "system.stop.confirm"), ("Cancel", "system.dialog.close")],
            { key: "system:stop", width: DIALOG_WIDTH, modal: true })]
    }
    if system.detail_pid == () => return []
    let process = first(filter(if system.sample == () => [] else => system.sample.processes, (each) => each.pid == system.detail_pid))
    let detail = system.detail
    let children = if system.sample == () => [] else => filter(system.sample.processes, (each) => each.parent == system.detail_pid)
    let line = (label, value) => rich([(pad_right(label, 10), "muted"), (value, "fg")], { key: "system:detail:" + label, wrap: true })
    let lines = if process == () => [text("system:detail:gone", "This process has ended.", { style: "muted" })] else => [
        // a long command line (a browser's helpers have dozens of flags) is cut to three lines
        line("Command", if detail == () => "…" else => truncate(detail.command, (DIALOG_WIDTH - 16) * COMMAND_LINES)),
        line("Folder", if detail == () => "…" else => if detail.folder == "" => "not given" else => detail.folder),
        line("Listening", if detail == () => "…" else => if len(detail.ports) == 0 => "on no port" else => str.join(detail.ports, ", ")),
        line("User", process.user),
        line("Started", started_words(model, process.started)),
        line("Children", if len(children) == 0 => "none" else => str.join(map(take(children, 6), (child) => child.name + " " + to_string(child.pid)), ", ") + (if len(children) > 6 => ` and ${len(children) - 6} more` else => "")),
    ]
    let title = if process == () => "Process " + to_string(system.detail_pid) else => process.name + " · " + to_string(process.pid)
    [dialog(title, column(lines), [("Close", "system.dialog.close"), ("Stop…", "system.stop")], { key: "system:detail", width: DIALOG_WIDTH, modal: true })]
}

let COMMAND_LINES = 3

// ── the dashboard's panel ───────────────────────────────────────────

/// The System panel's two lines: the CPU and the memory with a bar each,
/// then what moves over the network and the disk, the battery and the
/// busiest process, as much as fits.
share fn system_panel_lines(model: Model, width: Int) -> [Map] = {
    let system = model.system
    let sample = system.sample
    if sample == () && system.cpu == () => return [text("system:panel:waiting", "Reading the machine…", { style: "muted" })]
    let bar_width = clamp((width - BAR_LABEL_CELLS) / 2, 4, 14)
    let cpu = system.cpu ?? 0.0
    let memory = if sample == () => () else => sample.memory
    let memory_used = if memory == () || memory.total == 0 => 0.0 else => to_float(memory.used) / to_float(memory.total)
    let received = total_of(map(system.interfaces, (rate) => rate.received))
    let sent = total_of(map(system.interfaces, (rate) => rate.sent))
    let disk = total_of(map(system.disks, (rate) => rate.received + rate.sent))
    let busiest = if sample == () => () else => first(col.sort_by(sample.processes, (process) => -process.cpu))
    let gauge = (label, value, warn, danger) => [(label + " ", "muted")] + fraction_bar(value, bar_width, level_of(value, warn, danger)) + [(" " + pad_left(percent_words(value), 4), "fg")]
    let moving = [
        [("↓ " + rate_words(received), "fg"), ("  ↑ " + rate_words(sent), "fg")],
        [("disk ", "muted"), (rate_words(disk), "fg")],
        if system.slow == () || system.slow.battery == () => [] else => [(battery_words(system.slow.battery), "muted")],
        if busiest == () => [] else => [(busiest.name + " ", "muted"), (str.fixed(busiest.cpu, 0) + "%", "fg")],
    ]
    let fitting = fold(filter(moving, (part) => len(part) > 0), [], (line, part) => {
        let longer = line + (if len(line) == 0 => [] else => [("   ", ())]) + part
        if spans_width(longer) > width => line else => longer
    })
    let lines = [gauge("CPU", cpu, CPU_WARN, CPU_DANGER) + [("   ", ())] + gauge("Memory", memory_used, MEMORY_WARN, MEMORY_DANGER), fitting]
    map(enumerate(lines), ((index, spans)) => rich(truncate_spans(spans, width), { key: "system:panel:" + to_string(index), width: width }))
}

// What the first line takes besides its bars.
let BAR_LABEL_CELLS = 25

fn fraction_bar(fraction: Float, width: Int, level: String) -> [Span] = {
    let filled = clamp(to_int(math.round(fraction * to_float(width))), 0, width)
    let style = match level { "danger" => "danger", "warn" => "warn", _ => "accent" }
    [(str.repeat(BAR_FULL, filled), style), (str.repeat(BAR_EMPTY, width - filled), "border")]
}
