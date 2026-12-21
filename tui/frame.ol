//! frame: a panel's frame with its title set into the top edge and its
//! facts at the right of it, and the line helpers every part of the view
//! lays text out with. The focused panel's frame is heavy and in the
//! accent, the others' round and quiet. The frame is Heddle's own border;
//! a list in the focused frame draws its scroll bar on the right edge.

use heddle { box, text_width, truncate }

/// A piece of text and its style (a theme token, a style map, or `()`
/// for none).
share type Span = (String, Any)

// A column of space between the left edge and the text. The right edge
// has none, so a list's scroll bar can stand on it; rows leave that
// column themselves (framed_row_width).
let PADDING = [0, 0, 0, 1]

/// A framed panel `size` cells big: `title` (spans) set into the top
/// edge, `facts` (spans) at the right of it, and `body` inside. The
/// focused panel's frame is heavy and in the accent; the others' round
/// and quiet. `options`: `context` (a key context, which makes the panel
/// focusable), `label`, and `on_click` (a message a click sends, with
/// where it landed in `at`).
share fn framed(key: String, title: [Span], facts: [Span], size: (Int, Int), focused: Bool, body: Map, options: Map = {}) -> Map = {
    let (width, height) = size
    box({
        key: key, dir: "column", width: width, height: height,
        border: if focused => "heavy" else => "round",
        border_style: if focused => { fg: "focus", bold: true } else => "border",
        title: title, title_end: if len(facts) == 0 => () else => facts, pad: PADDING,
        context: options.context, focusable: options.context != (), label: options.label, on_click: options.on_click, on_wheel: options.on_wheel, on_drag: options.on_drag, on_right_click: options.on_right_click, on_hover: options.on_hover,
    }, [body])
}

/// The title of the frame that has the focus: the accent turned over.
share fn focused_title(words: String) -> [Span] = [(" " + words + " ", { fg: "focus", reverse: true, bold: true })]

/// The column of the top edge a frame's title starts at: after the
/// corner, a stroke of the edge and a space.
share let TITLE_COLUMN = 3

/// The width a framed panel's rows lay their text out in: all but the
/// edges and a column of space each side.
share fn framed_row_width(width: Int) -> Int = max(4, width - 4)

/// The lines of a list that show in `room` rows, around the one at `at`.
share fn lines_around(lines: [Any], at: Int, room: Int) -> [Any] = take(skip(lines, clamp(at - room / 2, 0, max(0, len(lines) - room))), max(1, room))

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

/// A row under the pointer, lit with the hover colour across its width.
share fn lit_if(lit: Bool, spans: [(String, Any)], width: Int) -> [(String, Any)] = {
    if !lit => return spans
    let padded = spans + [(str.repeat(" ", max(0, width - spans_width(spans))), ())]
    map(padded, (span) => (span[0], with_hover_background(span[1])))
}

fn with_hover_background(style: Any) -> Any =
    if style == () => { bg: "hover" }
    else if typeof(style) == "String" => { fg: style, bg: "hover" }
    else => { ...style, bg: "hover" }

// Neighbouring spans in one style joined, keeping plain ASCII apart from
// the rest: Heddle measures ASCII natively and anything else a glyph at
// a time.
share fn joined_spans(spans: [(String, Any)]) -> [(String, Any)] = fold(spans, [], (joined, span) => {
    let previous = last(joined)
    if previous != () && previous[1] == span[1] && is_ascii(previous[0]) == is_ascii(span[0]) => col.set(joined, len(joined) - 1, (previous[0] + span[0], span[1]))
    else => joined + [span]
})

fn is_ascii(words: String) -> Bool = str.byte_len(words) == str.length(words)
