//! frame: a panel's frame with its title set into the top edge and its
//! facts at the right of it, and the line helpers every part of the view
//! lays text out with. The focused panel's frame is heavy and in the
//! accent, the others' thin and quiet. A list that scrolls keeps its
//! scroll bar on the focused frame's right edge.

use heddle { box, column, row, text, rich, spacer, text_width, truncate }

use tui.plan { FRAME_ROWS }

/// A piece of text and its style (a theme token, a style map, or `()`
/// for none).
share type Span = (String, Any)

/// The characters a frame is drawn in: its corners, across and down.
type FrameLines = { top_left: String, top_right: String, bottom_left: String, bottom_right: String, across: String, down: String }

// The quiet frame of a panel without the focus, and the heavy one of
// the panel with it: corners, across, down.
let THIN = { top_left: "╭", top_right: "╮", bottom_left: "╰", bottom_right: "╯", across: "─", down: "│" }
let HEAVY = { top_left: "┏", top_right: "┓", bottom_left: "┗", bottom_right: "┛", across: "━", down: "┃" }
// The focused frame's right edge doubles as the list's scroll bar: the
// part of the list on screen stays in the accent, the rest of the edge
// turns the quiet border colour.

/// A framed panel `size` cells big: `title` (spans) set into the top
/// edge, `facts` (spans) at the right of it, and `body` inside, a column
/// of padding each side. The focused panel's frame is heavy and in the
/// accent; the others' thin and quiet. `options`: `context` (a key
/// context, which makes the panel focusable), `label`, and `scroll`
/// (`(top, shown, count)` of a list, drawn on the right edge).
share fn framed(key: String, title: [Span], facts: [Span], size: (Int, Int), focused: Bool, body: Map, options: Map = {}) -> Map = {
    let (width, height) = size
    let edge = edge_style(focused)
    let lines = if focused => HEAVY else => THIN
    let inner_height = max(0, height - FRAME_ROWS)
    let left = text(key + ":left", str.join(map(0..inner_height, (unused) => lines.down), "\n"), { style: edge, width: 1, height: inner_height })
    let right = rich(right_edge(lines, inner_height, edge, if focused => options.scroll else => ()), { key: key + ":right", width: 1, height: inner_height })
    let props = {
        key: key, dir: "column", width: width, height: height,
        context: options.context, focusable: options.context != (), label: options.label,
    }
    box(props, [
        rich(top_edge(lines, title, facts, width, edge), { key: key + ":top", truncate: "end", width: width, height: 1 }),
        row([left, spacer(1), body, spacer(1), right], { height: inner_height }),
        text(key + ":bottom", lines.bottom_left + str.repeat(lines.across, max(0, width - 2)) + lines.bottom_right, { style: edge, truncate: "end", width: width, height: 1 }),
    ])
}

/// The width a framed panel's rows lay their text out in: all but the
/// edges and a column of padding each side.
share fn framed_row_width(width: Int) -> Int = max(4, width - 4)

fn edge_style(focused: Bool) -> Any = if focused => { fg: "focus", bold: true } else => "border"

// The right edge as spans, a line a row: a scroll bar when the list
// runs past the frame.
fn right_edge(lines: FrameLines, height: Int, edge: Any, scroll: Any) -> [Span] = {
    let plain = [(str.join(map(0..height, (unused) => lines.down), "\n"), edge)]
    if scroll == () || height == 0 => return plain
    let (top, shown, count) = scroll
    if count <= shown => return plain
    let thumb_size = clamp(height * shown / count, 1, height)
    let thumb_from = min(height - thumb_size, (height - thumb_size) * top / max(1, count - shown))
    let part = (rows, style) => if rows <= 0 => [] else => [(str.join(map(0..rows, (unused) => lines.down), "\n"), style)]
    let breaks = (before) => if before => [("\n", ())] else => []
    let above = part(thumb_from, "border")
    let thumb = part(thumb_size, edge)
    let below = part(height - thumb_from - thumb_size, "border")
    above + breaks(len(above) > 0) + thumb + breaks(len(below) > 0) + below
}

// "╭─ Title ─────────── facts ─╮", `width` cells, the title truncated
// first when there is no room.
fn top_edge(lines: FrameLines, title: [Span], facts: [Span], width: Int, edge: Any) -> [Span] = {
    let facts_width = spans_width(facts)
    let facts_part = if facts_width == 0 => [] else => [(" ", ())] + facts + [(" ", ())]
    let fixed = 4 + 2 + spans_width(facts_part) + 1
    let title_room = max(0, width - fixed)
    let title_part = [(" ", ())] + truncate_spans(title, title_room) + [(" ", ())]
    let fill = max(0, width - 2 - spans_width(title_part) - spans_width(facts_part) - 2)
    [(lines.top_left + lines.across, edge)] + title_part + [(str.repeat(lines.across, fill), edge)] + facts_part + [(lines.across + lines.top_right, edge)]
}

/// The cells `spans` take.
share fn spans_width(spans: [Span]) -> Int = sum(map(spans, (span) => text_width(span[0])))

/// `spans` cut to `width` cells, an ellipsis on the last piece kept.
share fn truncate_spans(spans: [Span], width: Int) -> [Span] = {
    let mut kept = []
    let mut used = 0
    for (piece, style) in spans {
        let piece_width = text_width(piece)
        if used + piece_width <= width => {
            kept = kept + [(piece, style)]
            used = used + piece_width
        } else if used < width => {
            let cut = truncate(piece, width - used)
            kept = kept + [(cut, style)]
            used = used + text_width(cut)
        }
    }
    kept
}

/// `left` and `right` on one line of `width` cells: the left truncated
/// with an ellipsis to leave the right its room, the gap filled.
share fn spans_with_right(left: [Span], right: [Span], width: Int) -> [Span] = {
    let right_width = spans_width(right)
    let room = max(0, width - right_width - (if right_width > 0 => 1 else => 0))
    let kept = truncate_spans(left, room)
    let gap = max(0, width - spans_width(kept) - right_width)
    kept + [(str.repeat(" ", gap), ())] + right
}

/// `label` centred in `width` cells of `fill`.
share fn pad_center_with(label: String, width: Int, fill: String) -> String = {
    let room = max(0, width - text_width(label))
    let left_side = room / 2
    str.repeat(fill, left_side) + label + str.repeat(fill, room - left_side)
}

/// `text_value` broken into lines of at most `width` cells at spaces.
share fn wrap_plain(text_value: String, width: Int) -> [String] = {
    let mut lines = []
    let mut line = ""
    for word in str.words(text_value) {
        let candidate = if line == "" => word else => line + " " + word
        if text_width(candidate) <= width || line == "" => { line = candidate } else => {
            lines = lines + [line]
            line = word
        }
    }
    if line == "" => lines else => lines + [line]
}
