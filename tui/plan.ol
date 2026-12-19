//! plan: where each panel goes and how big it is, worked out from the
//! terminal's size, the layout and the focus. The view draws from it and
//! `update` keeps each list's scroll from it, so the two never disagree.
//! Three columns from 160 wide, two from 100, one panel below that.

use core.config { DEFAULT_VIEWS }
use tui.view_names { shown_panels }
use tui.model { Model, PANELS, is_page }
use core.html { READING_MEASURE }

/// The widest the dashboard is drawn at three columns, and at two.
share let THREE_COLUMNS_FROM = 160
share let TWO_COLUMNS_FROM = 100

/// Rows a panel's frame takes, top and bottom.
share let FRAME_ROWS = 2

// The top bar, the gap under it and the status bar.
share let CHROME_ROWS = 3
share let COLUMN_GAP = 1
// A stacked panel's frame and two rows of its list.
share let LEAST_PANEL_ROWS = FRAME_ROWS + 2

/// The lines the System panel's summary takes.
share let SYSTEM_PANEL_LINES = 2

/// A panel's place in a column: which panel and its rows.
share type PanelPlace = { panel: String, height: Int }

/// A column of the dashboard: its width and its panels, top to bottom.
share type ColumnPlan = { width: Int, panels: [PanelPlace] }

// Each layout's panels: by column when there is room for columns. The
// overview has what is yours down the left, then what there is to read.
let LAYOUT_PANELS = #{
    "overview": [["notebook", "todos", "markets", "system"], ["hn", "headlines"], ["feeds"]],
    "reading": [["hn"], ["headlines", "feeds"]],
    "markets": [["markets"], ["chart"]],
    "focus": [["notebook"], ["todos", "headlines"]],
}

/// The panels a layout shows, in the order Tab walks them.
/// The overview has the views shown; the others are the panels they name.
share fn layout_panels(layout: String, views: [String]) -> [String] =
    flatten(layout_columns(layout, views)) |> filter((panel) => contains(PANELS, panel))

/// The layouts L goes through: those with no hidden panel.
share fn offered_layouts(views: [String]) -> [String] =
    filter(["overview", "reading", "markets", "focus"], (layout) => layout == "overview" || all(layout_panels(layout, views), (panel) => contains(views, panel)))

// A layout's columns. The overview drops what is hidden; with the panels
// in an order of your own it fills its columns in that order.
fn layout_columns(layout: String, views: [String]) -> [[String]] = {
    if layout != "overview" && LAYOUT_PANELS[layout] != () => return LAYOUT_PANELS[layout]
    let panels = shown_panels(views)
    let is_usual_order = panels == shown_panels(filter(DEFAULT_VIEWS, (name) => contains(panels, name)))
    let columns = if is_usual_order => map(LAYOUT_PANELS.overview, (column_panels) => filter(column_panels, (panel) => contains(panels, panel))) else => {
        let others = skip(panels, 1)
        [take(panels, 1), take(others, len(others) / 2), skip(others, len(others) / 2)]
    }
    filter(columns, (column_panels) => len(column_panels) > 0)
}

/// Rows the symbol box's suggestions take under the panels: all of them
/// when the panels keep room for a frame and two rows, else the body.
share fn suggestion_rows(model: Model) -> Int = {
    if model.command_purpose != "symbol" => return 0
    let available = max(FRAME_ROWS + 1, model.size[1] - CHROME_ROWS)
    let wanted = max(1, len(model.symbol_choices ?? [])) + FRAME_ROWS
    if available - wanted >= LEAST_PANEL_ROWS => wanted else => available
}

/// The rows under the top bar left for panels.
share fn body_rows(model: Model) -> Int = max(0, model.size[1] - CHROME_ROWS - suggestion_rows(model))

// ── the Notebook ────────────────────────────────────────────────────

// The list's share of the Notebook beside a note, in thousandths, and
// the widths it keeps to.
let NOTE_LIST_SHARE = 330
let LEAST_NOTE_LIST = 36
let MOST_NOTE_LIST = 60
// A note's title, what is said of it and the line under them.
let NOTE_HEAD_ROWS = 3
let QUICK_WIDTH = 76
let MOST_QUICK_ROWS = 12
// The quick note's edges, title, link line and gaps, and the bars around.
let ROWS_AROUND_QUICK = 10
let SIDE_CELLS = 4

/// The width of the Notebook's list: beside the note from two columns'
/// width, else all of the window.
share fn note_list_width(width: Int) -> Int = if width < TWO_COLUMNS_FROM => width else => clamp(width * NOTE_LIST_SHARE / 1000, LEAST_NOTE_LIST, MOST_NOTE_LIST)

/// The width of the Notebook's note: what the list leaves.
share fn note_pane_width(width: Int) -> Int = if width < TWO_COLUMNS_FROM => width else => width - note_list_width(width) - COLUMN_GAP

/// The cells and rows a note's text has in the Notebook, the last cell
/// left for the cursor at a line's end.
share fn note_text_size(model: Model) -> (Int, Int) =
    (min(READING_MEASURE + SIDE_CELLS * 2, note_pane_width(model.size[0]) - SIDE_CELLS) - 1, max(1, body_rows(model) - FRAME_ROWS - NOTE_HEAD_ROWS))

/// How wide the quick note's box is.
share fn quick_width(size: (Int, Int)) -> Int = min(QUICK_WIDTH, size[0] - SIDE_CELLS)

/// The cells and rows its text has.
share fn quick_text_size(size: (Int, Int)) -> (Int, Int) = (quick_width(size) - SIDE_CELLS - 1, clamp(size[1] - ROWS_AROUND_QUICK, 2, MOST_QUICK_ROWS))

/// The dashboard's columns: each `{ width, panels: [{ panel, height }] }`.
/// One column holding one panel when the window is narrow or zoomed.
share fn plan_columns(model: Model) -> [ColumnPlan] = {
    let (width, height) = (model.size[0], body_rows(model))
    if model.mode == "zoom" || is_page(model.mode) => return [{ width: width, panels: [{ panel: model.focus, height: height }] }]
    if model.mode == "notebook" => return [{ width: note_list_width(width), panels: [{ panel: "notebook", height: height }] }]
    let columns = layout_columns(model.layout, model.config.views)
    let count = if width >= THREE_COLUMNS_FROM => 3 else if width >= TWO_COLUMNS_FROM => 2 else => 1
    if count == 1 => {
        let panels = layout_panels(model.layout, model.config.views)
        let shown = if contains(PANELS, model.focus) => model.focus else => first(panels) ?? "hn"
        return [{ width: width, panels: [{ panel: shown, height: max(LEAST_PANEL_ROWS, height) }] }]
    }
    let regrouped = regroup_columns(columns, count)
    let widths = column_widths(len(regrouped), width, (model.splits ?? #{})[split_key(model.layout, len(regrouped))] ?? DEFAULT_SHARES[split_key(model.layout, len(regrouped))])
    map(enumerate(regrouped), ((index, panels)) => { width: widths[index], panels: stack_heights(model, panels, height) })
}

/// Each shown panel's `(width, height)`.
share fn panel_sizes(model: Model) -> Map<String, (Int, Int)> = fold(plan_columns(model), #{}, (sizes, planned) =>
    fold(planned.panels, sizes, (all, placed) => map_set(all, placed.panel, (planned.width, placed.height))))

// Three columns folded into two: the third's panels go under the second.
fn regroup_columns(columns: [[String]], count: Int) -> [[String]] =
    if len(columns) <= count => columns
    else => take(columns, count - 1) + [flatten(skip(columns, count - 1))]

/// Each column's share of the width, in thousandths, before a gutter
/// is dragged.
share let DEFAULT_SHARES = #{ "3": [290, 380, 330], "2": [450, 550], "overview:2": [400, 600] }

/// The narrowest a column is dragged to.
share let LEAST_COLUMN_WIDTH = 28

/// Where a layout's column shares are kept: per layout and column count.
share fn split_key(layout: String, count: Int) -> String = layout + ":" + to_string(count)

/// The columns' widths: `shares` (thousandths, the gutters dragged) or
/// the defaults, the last column taking what rounding leaves.
share fn column_widths(count: Int, width: Int, shares: [Int] | () = ()) -> [Int] = {
    let usable = width - COLUMN_GAP * (count - 1)
    if count < 2 => return [usable]
    let parts = if shares != () && len(shares) == count => shares else => DEFAULT_SHARES[to_string(count)] ?? map(0..count, (unused) => 1000 / count)
    let leading = map(take(parts, count - 1), (part) => max(LEAST_COLUMN_WIDTH, usable * part / 1000))
    leading + [max(LEAST_COLUMN_WIDTH, usable - sum(leading))]
}

/// Each column's first cell, from the window's left.
share fn column_starts(plan: [ColumnPlan]) -> [Int] = {
    let mut starts = []
    let mut at = 0
    for placed in plan {
        starts = starts + [at]
        at = at + placed.width + COLUMN_GAP
    }
    starts
}

// Panels one above another in a column: To-dos, Markets and Hacker News
// as tall as what they list, up to a share of the column, the System
// panel as tall as its summary, the rest sharing what is left.
fn stack_heights(model: Model, every_panel: [String], height: Int) -> [PanelPlace] = {
    let panels = panels_that_fit(every_panel, model.focus, height)
    let others_least = (len(panels) - 1) * LEAST_PANEL_ROWS
    let listed_rows = (count, share) => clamp(count + FRAME_ROWS, LEAST_PANEL_ROWS, max(LEAST_PANEL_ROWS, min(height * share / 100, height - others_least)))
    let markets_rows = if contains(panels, "markets") => listed_rows(if len(model.rows.markets ?? []) > 0 => len(model.rows.markets) else => len(model.watchlist), MOST_OF_MARKETS) else => 0
    let todos_rows = if contains(panels, "todos") => listed_rows(max(1, len(model.rows.todos ?? [])), MOST_OF_TODOS) else => 0
    // as many as are fetched, so a filter does not move the others
    let hn_rows = if contains(panels, "hn") && len(panels) > 1 => listed_rows(model.config.hn.stories, if len(panels) == 2 => MOST_OF_HN else => MOST_OF_HN_OF_THREE) else => 0
    // The System panel keeps its summary's height only when the others
    // keep a frame and two rows each beside it.
    let system_rows = SYSTEM_PANEL_LINES + FRAME_ROWS
    let system_fits = height - markets_rows - todos_rows - hn_rows - system_rows >= (len(panels) - 3) * LEAST_PANEL_ROWS
    let fixed = map(panels, (panel) => if len(panels) == 1 => 0 else => match panel {
        "markets" => markets_rows,
        "todos" => todos_rows,
        "hn" => hn_rows,
        "system" => if system_fits => system_rows else => 0,
        _ => 0,
    })
    let flexible = len(filter(fixed, (rows) => rows == 0))
    // with none to share it, the first takes what is left
    if flexible == 0 => return map(enumerate(panels), ((index, panel)) => { panel: panel, height: fixed[index] + (if index == 0 => height - sum(fixed) else => 0) })
    let share_each = if flexible == 0 => 0 else => (height - sum(fixed)) / flexible
    let mut heights = map(fixed, (rows) => if rows > 0 => rows else => share_each)
    // The last flexible panel takes the rows the division left over.
    let leftover = height - sum(heights)
    let last_flexible = last(filter(0..len(panels), (index) => fixed[index] == 0))
    if last_flexible != () => { heights = col.set(heights, last_flexible, heights[last_flexible] + leftover) }
    map(enumerate(panels), ((index, panel)) => { panel: panel, height: max(LEAST_PANEL_ROWS, heights[index]) })
}

// The most of a column's rows Markets and To-dos take, in hundredths.
let MOST_OF_MARKETS = 40
let MOST_OF_TODOS = 34
// And Hacker News, over one other panel or more.
let MOST_OF_HN = 62
let MOST_OF_HN_OF_THREE = 42

/// The rows of `panel`'s list in a frame `height` tall: all of it, but on
/// the dashboard the Notebook's list leaves room for the note selected.
share fn list_rows_in(model: Model, panel: String, height: Int) -> Int = {
    let rows = max(1, height - FRAME_ROWS)
    if panel != "notebook" || model.mode == "notebook" || rows < NOTE_SHOWN_FROM => rows else => clamp(len(model.rows.notebook ?? []), 1, rows / 2)
}

// With fewer rows than this the Notebook's panel is its list alone.
let NOTE_SHOWN_FROM = 9

// A column too short for all its panels keeps the focused one and as
// many of the rest, in order, as have room for a frame and two rows;
// the others are still a digit away.
fn panels_that_fit(panels: [String], focus: String, height: Int) -> [String] = {
    let room = max(1, height / LEAST_PANEL_ROWS)
    if len(panels) <= room => return panels
    let others = take(filter(panels, (panel) => panel != focus), if contains(panels, focus) => room - 1 else => room)
    filter(panels, (panel) => panel == focus || contains(others, panel))
}

/// The first row a list shows, kept as a list scrolls: it moves only as
/// far as it must to keep the selection on screen.
share fn scrolled_top(top: Int, at: Int, rows: Int, count: Int) -> Int = {
    let shown_from = if at < top => at else if at >= top + rows => at - rows + 1 else => top
    clamp(shown_from, 0, max(0, count - rows))
}

/// `model` with every shown list's first row kept up to date.
share fn with_tops(model: Model) -> Model = {
    let sizes = panel_sizes(model)
    let tops = fold(map_keys(sizes), model.tops ?? #{}, (all, panel) => {
        let list_rows = list_rows_in(model, panel, sizes[panel][1])
        let count = len(model.rows[panel] ?? [])
        map_set(all, panel, scrolled_top(all[panel] ?? 0, model.at[panel] ?? 0, list_rows, count))
    })
    if tops == model.tops => model else => { ...model, tops: tops }
}
