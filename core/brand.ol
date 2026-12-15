//! brand: ohmen's mark. An ohm sign drawn in rounded box lines (ohm for
//! the steady current of news, omen for what it tells you) beside the
//! name set in the same lines. The one-line mark leads the top bar; the
//! full logo opens the app and heads `ohmen help`. Lines take the
//! accent, the name the heading colour: both read on Ink, on Paper and
//! in sixteen colours.

/// The mark on one line: the sign and the name.
share let MARK_SIGN = "Ω"
share let MARK_NAME = "ohmen"

/// The sign, four rows.
share let SIGN_LINES = [
    "╭───╮",
    "│   │",
    "╰╮ ╭╯",
    "╶╯ ╰╴",
]

/// The name, three rows, set on the sign's lower three.
share let NAME_LINES = [
    "╭─╮ │   ╭┬╮ ╭─╮ ┌─╮",
    "│ │ ├─╮ │││ ├─┘ │ │",
    "╰─╯ ╵ ╵ ╵╵╵ ╰─╴ ╵ ╵",
]

let NAME_GAP = "   "

/// The logo as plain lines: the sign, the name beside its lower rows.
share fn logo_lines() -> [String] = map(0..len(SIGN_LINES), (row) => {
    let name_row = row - (len(SIGN_LINES) - len(NAME_LINES))
    let name = if name_row < 0 => "" else => NAME_GAP + NAME_LINES[name_row]
    SIGN_LINES[row] + name
})

/// The logo's rows as spans: the sign in the accent, the name in the
/// heading colour, `revealed` columns of it shown (all of it with
/// `revealed` past its width), the column being drawn bold.
share fn logo_spans(revealed: Int) -> [[(String, Map)]] = map(0..len(SIGN_LINES), (row) => {
    let name_row = row - (len(SIGN_LINES) - len(NAME_LINES))
    let sign = SIGN_LINES[row]
    let name = if name_row < 0 => "" else => NAME_GAP + NAME_LINES[name_row]
    let sign_width = str.length(sign)
    let sign_shown = shown_part(sign, revealed)
    let name_shown = shown_part(name, revealed - sign_width)
    [(sign_shown, { fg: "accent", bold: true }), (name_shown, { fg: "heading", bold: true })]
})

/// The logo's width in columns.
share fn logo_width() -> Int = fold(logo_lines(), 0, (widest, line) => max(widest, str.length(line)))

// The first `count` characters of `line`, the rest as spaces so the
// logo keeps its place while it draws.
fn shown_part(line: String, count: Int) -> String = {
    let length = str.length(line)
    let shown = clamp(count, 0, length)
    str.substring(line, 0, shown) + str.repeat(" ", length - shown)
}
