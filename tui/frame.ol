//! frame: a panel's rounded frame with its title set into the top edge
//! and its facts at the right of it, and the line helpers every part of
//! the view lays text out with. The focused panel's frame is in the
//! accent; the others' in the quiet border colour. A list that scrolls
//! keeps its scroll bar on the frame's right edge, so the frame and the
//! bar are one line.

use heddle { column, row, text, rich, spacer, text_width, truncate }

/// Columns a framed list's rows lose to the frame: the edges, a column
/// of padding each side, and the list's marker.
share let FRAME_COLUMNS = 6

/// Rows the frame takes: its top and bottom edges.
share let FRAME_ROWS = 2

let TOP_LEFT = "╭"
let TOP_RIGHT = "╮"
let BOTTOM_LEFT = "╰"
let BOTTOM_RIGHT = "╯"
let ACROSS = "─"
let DOWN = "│"

/// A framed panel `size` cells big: `title` (spans) set into the top
/// edge, `facts` (spans) at the right of it, and `body` inside, a column
/// of padding each side. With `scrolls`, `body` is a list whose scroll
/// bar takes the right edge's place. `context` names the panel for the
/// key table.
share fn framed(key: String, title, facts, size, focused: Bool, scrolls: Bool, body, context = ()) = {
    let (width, height) = size
    let edge = edge_style(focused)
    let inner_height = max(0, height - FRAME_ROWS)
    let side = (name) => text(key + ":" + name, str.join(map(0..inner_height, (unused) => DOWN), "\n"), { style: edge, width: 1, height: inner_height })
    let inside = if scrolls => [side("left"), spacer(1), body]
        else => [side("left"), spacer(1), body, spacer(1), side("right")]
    column([
        rich(top_edge(title, facts, width, edge), { key: key + ":top", truncate: "end", width: width, height: 1 }),
        row(inside, { height: inner_height }),
        text(key + ":bottom", BOTTOM_LEFT + str.repeat(ACROSS, max(0, width - 2)) + BOTTOM_RIGHT, { style: edge, truncate: "end", width: width, height: 1 }),
    ], { key: key + ":frame", width: width, height: height, context: context })
}

/// The width a framed list gets: all but the edges and their padding.
/// A list that scrolls also takes the right edge's column for its bar.
share fn framed_body_width(width: Int, scrolls: Bool) -> Int = max(1, width - (if scrolls => 2 else => 4))

/// The width a framed list's rows lay their text out in.
share fn framed_row_width(width: Int) -> Int = max(4, width - FRAME_COLUMNS)

fn edge_style(focused: Bool) = if focused => "focus" else => "border"

// "╭─ Title ─────────── facts ─╮", `width` cells, the title truncated
// first when there is no room.
fn top_edge(title, facts, width: Int, edge) = {
    let facts_width = spans_width(facts)
    let facts_part = if facts_width == 0 => [] else => [(" ", ())] + facts + [(" ", ())]
    let fixed = 4 + 2 + spans_width(facts_part) + 1
    let title_room = max(0, width - fixed)
    let title_part = [(" ", ())] + truncate_spans(title, title_room) + [(" ", ())]
    let fill = max(0, width - 2 - spans_width(title_part) - spans_width(facts_part) - 2)
    [(TOP_LEFT + ACROSS, edge)] + title_part + [(str.repeat(ACROSS, fill), edge)] + facts_part + [(ACROSS + TOP_RIGHT, edge)]
}

/// The cells `spans` take.
share fn spans_width(spans) -> Int = sum(map(spans, (span) => text_width(span[0])))

/// `spans` cut to `width` cells, an ellipsis on the last piece kept.
share fn truncate_spans(spans, width: Int) = {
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
share fn spans_with_right(left, right, width: Int) = {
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
