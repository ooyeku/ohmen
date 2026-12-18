//! plan: where each panel goes and how big it is, worked out from the
//! terminal's size, the layout and the focus. The view draws from it and
//! `update` keeps each list's scroll from it, so the two never disagree.
//! Three columns from 160 wide, two from 100, one panel with a strip of
//! the panels above it below that.

use tui.model { Model, PANELS, is_page }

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
share let SYSTEM_PANEL_LINES = 5

/// A panel's place in a column: which panel and its rows.
share type PanelPlace = { panel: String, height: Int }

/// A column of the dashboard: its width and its panels, top to bottom.
share type ColumnPlan = { width: Int, panels: [PanelPlace] }

// Each layout's panels: by column when there is room for columns.
let LAYOUT_PANELS = #{
    "overview": [["hn"], ["headlines", "feeds"], ["markets", "system", "todos"]],
    "reading": [["hn"], ["feeds"]],
    "markets": [["markets"], ["chart"]],
    "focus": [["todos"], ["headlines"]],
}

/// The panels a layout shows, in the order Tab walks them.
share fn layout_panels(layout: String) -> [String] =
    flatten(LAYOUT_PANELS[layout] ?? LAYOUT_PANELS.overview) |> filter((panel) => contains(PANELS, panel))

/// Rows the symbol box's suggestions take under the panels: all of them
/// when the panels keep room for a frame and two rows, else the body.
share fn suggestion_rows(model: Model) -> Int = {
    if model.command_purpose != "symbol" => return 0
    let available = max(FRAME_ROWS + 1, model.size[1] - CHROME_ROWS)
    let wanted = max(1, len(model.symbol_choices ?? [])) + FRAME_ROWS
    // The narrow view's strip of panels takes a row of the body too.
    if available - wanted >= LEAST_PANEL_ROWS + 1 => wanted else => available
}

/// The rows under the top bar left for panels.
share fn body_rows(model: Model) -> Int = max(0, model.size[1] - CHROME_ROWS - suggestion_rows(model))

/// The dashboard's columns: each `{ width, panels: [{ panel, height }] }`.
/// One column holding one panel when the window is narrow or zoomed.
share fn plan_columns(model: Model) -> [ColumnPlan] = {
    let (width, height) = (model.size[0], body_rows(model))
    if model.mode == "zoom" || is_page(model.mode) => return [{ width: width, panels: [{ panel: model.focus, height: height }] }]
    let columns = LAYOUT_PANELS[model.layout] ?? LAYOUT_PANELS.overview
    let count = if width >= THREE_COLUMNS_FROM => 3 else if width >= TWO_COLUMNS_FROM => 2 else => 1
    if count == 1 => {
        let panels = layout_panels(model.layout)
        let shown = if contains(PANELS, model.focus) => model.focus else => first(panels) ?? "hn"
        return [{ width: width, panels: [{ panel: shown, height: max(LEAST_PANEL_ROWS, height - 1) }] }]
    }
    let regrouped = regroup_columns(columns, count)
    let widths = column_widths(len(regrouped), width, (model.splits ?? #{})[split_key(model.layout, len(regrouped))])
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
share let DEFAULT_SHARES = #{ "3": [400, 330, 270], "2": [550, 450] }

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

// Panels one above another in a column: markets as tall as its symbols,
// the System panel as tall as its summary, the rest sharing what is left.
fn stack_heights(model: Model, every_panel: [String], height: Int) -> [PanelPlace] = {
    let panels = panels_that_fit(every_panel, model.focus, height)
    let others_least = (len(panels) - 1) * LEAST_PANEL_ROWS
    let markets_rows = clamp(len(model.watchlist) + FRAME_ROWS, LEAST_PANEL_ROWS, max(LEAST_PANEL_ROWS, min(height / 2, height - others_least)))
    // The System panel keeps its summary's height only when the others
    // keep a frame and two rows each beside it.
    let system_rows = SYSTEM_PANEL_LINES + FRAME_ROWS
    let system_fits = height - markets_rows - system_rows >= (len(panels) - 2) * LEAST_PANEL_ROWS
    let fixed = map(panels, (panel) => if len(panels) == 1 => 0 else => match panel {
        "markets" => markets_rows,
        "system" => if system_fits => system_rows else => 0,
        _ => 0,
    })
    let flexible = len(filter(fixed, (rows) => rows == 0))
    let share_each = if flexible == 0 => 0 else => (height - sum(fixed)) / flexible
    let mut heights = map(fixed, (rows) => if rows > 0 => rows else => share_each)
    // The last flexible panel takes the rows the division left over.
    let leftover = height - sum(heights)
    let last_flexible = last(filter(0..len(panels), (index) => fixed[index] == 0))
    if last_flexible != () => { heights = col.set(heights, last_flexible, heights[last_flexible] + leftover) }
    map(enumerate(panels), ((index, panel)) => { panel: panel, height: max(LEAST_PANEL_ROWS, heights[index]) })
}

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
        let list_rows = max(1, sizes[panel][1] - FRAME_ROWS)
        let count = len(model.rows[panel] ?? [])
        map_set(all, panel, scrolled_top(all[panel] ?? 0, model.at[panel] ?? 0, list_rows, count))
    })
    if tops == model.tops => model else => { ...model, tops: tops }
}
