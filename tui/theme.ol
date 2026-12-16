//! theme: how ohmen looks. Ink is the dark face and Paper the light one;
//! `auto` lets Heddle pick between them by the terminal's background,
//! and `ink` or `paper` pins one, its own page colour painted under it. One accent
//! marks what has the focus and what is unread; green and red appear
//! only on signed numbers (a price's move), amber only on what is late.
//! The `terminal` theme pins every token to one of the terminal's own
//! sixteen colours.

use heddle { theme }

// The page Ink and Paper are drawn on when one of them is pinned.
let PAGE = { light: "#fbfaf7", dark: "#15191e" }

// Ink's and Paper's tokens: each a light and a dark colour.
let INK_AND_PAPER_TOKENS = {
    fg: { light: "#24292f", dark: "#d5d9de" },
    quiet: { light: "#3f4750", dark: "#b4bbc3" },
    muted: { light: "#626a73", dark: "#8b939c" },
    accent: { light: "#1d5fa6", dark: "#7eb0e6", dark16: 12, light16: 4 },
    ok: { light: "#22743a", dark: "#86c48f", dark16: 10, light16: 2 },
    warn: { light: "#8a5300", dark: "#e2b45c", dark16: 11, light16: 3 },
    danger: { light: "#b3302b", dark: "#ef8a82", dark16: 9, light16: 1 },
    border: { light: "#868e96", dark: "#5f6873", dark16: 8, light16: 8 },
    selection: { light: "#c9dcf3", dark: "#283a55" },
    hover: { light: "#ecebe6", dark: "#1f262e", dark16: 0, light16: 7 },
    focus: { light: "#1d5fa6", dark: "#7eb0e6", dark16: 12, light16: 4 },
    heading: { light: "#24292f", dark: "#eef1f4" },
    code: { light: "#4b5560", dark: "#b8c0c8" },
}

/// Ink (on dark) and Paper (on light), on the terminal's own background.
share let INK_AND_PAPER = theme(INK_AND_PAPER_TOKENS)

/// Ink or Paper pinned, on its own page colour.
share let PINNED_INK_AND_PAPER = theme({ ...INK_AND_PAPER_TOKENS, bg: PAGE })

/// The terminal's own sixteen colours: each token pinned to an ANSI
/// entry, so the terminal's colour scheme decides how ohmen looks.
share let TERMINAL_COLOURS = theme({
    fg: "default",
    quiet: { light: "#606060", dark: "#c0c0c0", dark16: 7, light16: 8 },
    muted: { light: "#808080", dark: "#808080", dark16: 8, light16: 8 },
    accent: { light: "#0000ff", dark: "#5c5cff", dark16: 12, light16: 4 },
    ok: { light: "#00a000", dark: "#00ff00", dark16: 10, light16: 2 },
    warn: { light: "#a0a000", dark: "#ffff00", dark16: 11, light16: 3 },
    danger: { light: "#c00000", dark: "#ff5555", dark16: 9, light16: 1 },
    border: { light: "#808080", dark: "#808080", dark16: 8, light16: 8 },
    selection: { light: "#c0c0c0", dark: "#404040", dark16: 8, light16: 7 },
    hover: { light: "#e0e0e0", dark: "#262626", dark16: 0, light16: 7 },
    focus: { light: "#0000ff", dark: "#5c5cff", dark16: 12, light16: 4 },
    heading: "default",
    code: { light: "#808080", dark: "#c0c0c0", dark16: 7, light16: 8 },
})

/// The theme a setting names.
share fn theme_named(name: String) -> Map = match name {
    "terminal" => TERMINAL_COLOURS,
    "ink" => PINNED_INK_AND_PAPER,
    "paper" => PINNED_INK_AND_PAPER,
    _ => INK_AND_PAPER,
}

/// The side of the theme a setting pins: `"dark"` for Ink, `"light"`
/// for Paper, `()` to follow the terminal.
share fn pinned_background(name: String) -> String | () = match name {
    "ink" => "dark",
    "paper" => "light",
    _ => (),
}
