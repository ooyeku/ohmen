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

// Ink's and Paper's tokens: each a light and a dark colour. With sixteen
// colours Paper leaves out green and yellow, too pale on a light page.
let INK_AND_PAPER_TOKENS = {
    fg: { light: "#24292f", dark: "#d5d9de" },
    quiet: { light: "#3f4750", dark: "#b4bbc3" },
    muted: { light: "#626a73", dark: "#8b939c" },
    accent: { light: "#1d5fa6", dark: "#7eb0e6", dark16: 12, light16: 4 },
    ok: { light: "#22743a", dark: "#86c48f", dark16: 10, light16: 4 },
    warn: { light: "#8a5300", dark: "#e2b45c", dark16: 11 },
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

// ── the gallery's palettes ──────────────────────────────────────────

/// A palette: a page and the colours drawn on it, for one side (dark or
/// light), with the sixteen-colour entries the accent and the signed
/// colours keep at that depth. `words` says what it looks like.
share type Palette = { name: String, title: String, side: String, words: String, colours: Map<String, String>, sixteen: Map<String, Int> }

/// The tokens a palette sets, every one: the page (`bg`), text from
/// strongest to faintest (`heading`, `fg`, `quiet`, `muted`), `code` in
/// the reader,
/// the one `accent` (the focus too), `ok` and `danger` for a price up and
/// down (blue and orange, told apart by those who don't tell red from
/// green, and always beside a sign), `warn` for what is late, `border`,
/// `selection` and `hover`.
share let PALETTE_TOKENS = ["bg", "fg", "quiet", "muted", "accent", "ok", "warn", "danger", "border", "selection", "hover", "heading", "code"]

/// The palettes beyond Ink and Paper, each on its own page.
share let PALETTES: [Palette] = [
    { name: "harbour", title: "Harbour", side: "dark", words: "Night water: a blue-green page, sea-green accent",
      colours: #{ "bg": "#102028", "fg": "#d8e4e8", "quiet": "#b5c6cc", "muted": "#8fa6ae", "accent": "#5fc4b8", "ok": "#6cb6f0", "warn": "#e3b35a", "danger": "#f08a5d", "border": "#4a6470", "selection": "#1f3d4a", "hover": "#172d37", "heading": "#eef5f7", "code": "#b9cdd3" },
      sixteen: #{ "accent": 14, "ok": 12, "warn": 11, "danger": 9, "border": 8 } },
    { name: "ember", title: "Ember", side: "dark", words: "Warm charcoal with an amber accent",
      colours: #{ "bg": "#1c1714", "fg": "#e8ddd3", "quiet": "#c7b9ad", "muted": "#a89a8e", "accent": "#e9a53f", "ok": "#7fb4e3", "warn": "#d8c46a", "danger": "#ec7a66", "border": "#5a4d44", "selection": "#3a2e26", "hover": "#26201b", "heading": "#f5ede6", "code": "#cdbfb3" },
      sixteen: #{ "accent": 3, "ok": 12, "warn": 11, "danger": 9, "border": 8 } },
    { name: "moss", title: "Moss", side: "dark", words: "Dark green-grey with a lime accent",
      colours: #{ "bg": "#141a14", "fg": "#d9e2d3", "quiet": "#b6c2ae", "muted": "#919e8a", "accent": "#a8cf6a", "ok": "#74b3e8", "warn": "#e2b65c", "danger": "#f0876b", "border": "#4e5c4a", "selection": "#28351f", "hover": "#1c241a", "heading": "#eef3ea", "code": "#bccab4" },
      sixteen: #{ "accent": 10, "ok": 12, "warn": 11, "danger": 9, "border": 8 } },
    { name: "graphite", title: "Graphite", side: "dark", words: "Neutral grey with a rose accent",
      colours: #{ "bg": "#1b1d21", "fg": "#dcdfe4", "quiet": "#babfc7", "muted": "#959ca6", "accent": "#ee8fab", "ok": "#6fb2ee", "warn": "#e4b860", "danger": "#f2915e", "border": "#565c66", "selection": "#30343c", "hover": "#24272c", "heading": "#f0f2f5", "code": "#c0c5cc" },
      sixteen: #{ "accent": 13, "ok": 12, "warn": 11, "danger": 9, "border": 8 } },
    { name: "lantern", title: "Lantern", side: "dark", words: "Near-black brown with a gold accent",
      colours: #{ "bg": "#17130c", "fg": "#ebe2cf", "quiet": "#cbbfa8", "muted": "#a3977d", "accent": "#e8c547", "ok": "#7db7e8", "warn": "#e89b52", "danger": "#f07c6c", "border": "#5c5240", "selection": "#33291a", "hover": "#221c12", "heading": "#f6efe0", "code": "#d0c5ae" },
      sixteen: #{ "accent": 11, "ok": 12, "warn": 3, "danger": 9, "border": 8 } },
    { name: "stark", title: "Stark", side: "dark", words: "Black and white, a yellow accent: the most contrast",
      colours: #{ "bg": "#000000", "fg": "#ffffff", "quiet": "#e6e6e6", "muted": "#c8c8c8", "accent": "#ffd84a", "ok": "#63c7ff", "warn": "#ffb347", "danger": "#ff7a7a", "border": "#9a9a9a", "selection": "#24324a", "hover": "#1a1a1a", "heading": "#ffffff", "code": "#e0e0e0" },
      sixteen: #{ "accent": 11, "ok": 14, "warn": 3, "danger": 9, "border": 7 } },
    { name: "linen", title: "Linen", side: "light", words: "Warm off-white with a wine accent",
      colours: #{ "bg": "#f7f2ea", "fg": "#2b2622", "quiet": "#463f38", "muted": "#665c52", "accent": "#8e3b5d", "ok": "#1f5fa6", "warn": "#7d5209", "danger": "#9c3a17", "border": "#9a8f82", "selection": "#e6dac8", "hover": "#efe7da", "heading": "#1d1916", "code": "#4a423a" },
      sixteen: #{ "accent": 5, "ok": 4, "danger": 1, "border": 8 } },
    { name: "chalk", title: "Chalk", side: "light", words: "Cool white with a teal accent",
      colours: #{ "bg": "#f3f5f6", "fg": "#1f2529", "quiet": "#3c454c", "muted": "#58636b", "accent": "#0d6e74", "ok": "#1b5fae", "warn": "#7f5300", "danger": "#a8440f", "border": "#8a959c", "selection": "#d6e5e7", "hover": "#e7ecee", "heading": "#13181b", "code": "#3f494f" },
      sixteen: #{ "ok": 4, "danger": 1, "border": 8 } },
    { name: "sand", title: "Sand", side: "light", words: "Beige paper with a forest accent",
      colours: #{ "bg": "#f4ecdc", "fg": "#2a241a", "quiet": "#463d2f", "muted": "#635946", "accent": "#1e5434", "ok": "#1c5aa0", "warn": "#7a4f05", "danger": "#953a16", "border": "#988a70", "selection": "#e6d9be", "hover": "#ece1cb", "heading": "#1c1811", "code": "#4a412f" },
      sixteen: #{ "ok": 4, "danger": 1, "border": 8 } },
    { name: "fog", title: "Fog", side: "light", words: "Pale grey with a raspberry accent",
      colours: #{ "bg": "#eceef0", "fg": "#22262a", "quiet": "#3d434a", "muted": "#575e66", "accent": "#a02a5f", "ok": "#1d5aa3", "warn": "#7a5000", "danger": "#953f0a", "border": "#8b939b", "selection": "#d8dce1", "hover": "#e1e4e7", "heading": "#16191c", "code": "#40464d" },
      sixteen: #{ "accent": 5, "ok": 4, "danger": 1, "border": 8 } },
]

/// The settings that need no palette: the terminal's side, pinned Ink
/// or Paper, the terminal's own colours.
share let BUILT_IN_THEMES = [
    { name: "auto", title: "Auto", words: "Ink on a dark terminal, Paper on a light one" },
    { name: "ink", title: "Ink", words: "Ink on its own dark page" },
    { name: "paper", title: "Paper", words: "Paper on its own light page" },
    { name: "terminal", title: "Terminal", words: "The terminal's own sixteen colours" },
]

/// A palette as a Heddle theme: the same colours on either side, since
/// its page is painted whatever the terminal's is.
share fn palette_theme(palette: Palette) -> Map = theme(fold(map_keys(palette.colours), #{}, (tokens, token) => {
    let colour = palette.colours[token]
    let pinned = palette.sixteen[token]
    map_set(tokens, token, if pinned == () => { light: colour, dark: colour } else => { light: colour, dark: colour, light16: pinned, dark16: pinned })
}) |> with_focus_as_accent(palette))

// The focus is the accent: one colour marks what is chosen.
fn with_focus_as_accent(tokens: Map, palette: Palette) -> Map = {
    let accent = palette.colours.accent
    let pinned = palette.sixteen.accent
    map_set(tokens, "focus", if pinned == () => { light: accent, dark: accent } else => { light: accent, dark: accent, light16: pinned, dark16: pinned })
}

/// The palette called `name` among `palettes`, or `()`.
share fn palette_named(palettes: [Palette], name: String) -> Palette | () = first(filter(palettes, (palette) => palette.name == name))

/// The theme a setting names: a built-in, or a palette (ohmen's or one
/// of `customs`, from ~/.config/ohmen/themes); Ink and Paper otherwise.
share fn theme_named(name: String, customs: [Palette] = []) -> Map = match name {
    "terminal" => TERMINAL_COLOURS,
    "ink" => PINNED_INK_AND_PAPER,
    "paper" => PINNED_INK_AND_PAPER,
    "auto" => INK_AND_PAPER,
    _ => {
        let palette = palette_named(PALETTES + customs, name)
        if palette == () => INK_AND_PAPER else => palette_theme(palette)
    },
}

/// The side of the theme a setting pins: `"dark"` for Ink, `"light"`
/// for Paper, a palette's own side, `()` to follow the terminal.
share fn pinned_background(name: String, customs: [Palette] = []) -> String | () = match name {
    "ink" => "dark",
    "paper" => "light",
    "auto" => (),
    "terminal" => (),
    _ => {
        let palette = palette_named(PALETTES + customs, name)
        if palette == () => () else => palette.side
    },
}

/// Whether `name` is a theme: a built-in or a palette.
share fn is_theme(name: String, customs: [Palette] = []) -> Bool =
    any(BUILT_IN_THEMES, (built_in) => built_in.name == name) || palette_named(PALETTES + customs, name) != ()

// ── custom themes ───────────────────────────────────────────────────

/// A theme file (~/.config/ohmen/themes/NAME.toml) as a palette: `side`
/// ("dark" or "light"), an optional `title` and `words`, and a colour
/// for every token as "#rrggbb"; `sixteen` an optional table of the
/// tokens' entries (0 to 15). `Err` names what is wrong.
share fn palette_from_toml(name: String, text: String) -> Result<Palette, String> = {
    let table = match toml.parse(text) {
        Ok(parsed) => parsed,
        Err(why) => return Err(`${name}.toml does not parse: ${show(why)}`),
    }
    let side = table.side ?? "dark"
    if side != "dark" && side != "light" => return Err(`${name}.toml: side is ${show(side)}: use "dark" or "light"`)
    let missing = filter(PALETTE_TOKENS, (token) => !is_hex_colour(table[token]))
    if len(missing) > 0 => return Err(`${name}.toml: ${str.join(missing, ", ")} must each be a colour like "#1d5fa6"`)
    let sixteen_table = table.sixteen ?? #{}
    Ok({
        name: name,
        title: if typeof(table.title) == "String" => table.title else => name,
        side: side,
        words: if typeof(table.words) == "String" => table.words else => "Yours, from " + name + ".toml",
        colours: fold(PALETTE_TOKENS, #{}, (colours, token) => map_set(colours, token, str.to_lower(table[token]))),
        sixteen: fold(map_keys(sixteen_table), #{}, (pins, token) => if typeof(sixteen_table[token]) == "Int" => map_set(pins, token, sixteen_table[token]) else => pins),
    })
}

fn is_hex_colour(value: Any) -> Bool = typeof(value) == "String" && unwrap_or(re.is_match("^#[0-9a-fA-F]{6}$", value), false)

// ── the gallery's miniatures ────────────────────────────────────────

/// Every palette's colours as tokens of their own, "harbour:accent" and
/// so on, so the gallery draws each palette's miniature in its colours
/// whatever theme is on.
share fn miniature_tokens(palettes: [Palette]) -> Map = fold(palettes + [INK_PALETTE, PAPER_PALETTE], #{}, (tokens, palette) =>
    fold(map_keys(palette.colours), tokens, (each, token) => map_set(each, palette.name + ":" + token, { light: palette.colours[token], dark: palette.colours[token] })))

// Ink and Paper as palettes, for their miniatures.
fn side_palette(name: String, side: String) -> Palette = {
    name: name, title: name, side: side, words: "", sixteen: #{},
    colours: fold(PALETTE_TOKENS, #{}, (colours, token) => {
        let pair = if token == "bg" => PAGE else if token == "hover" => INK_AND_PAPER_TOKENS.hover else => INK_AND_PAPER_TOKENS[token]
        map_set(colours, token, pair[side])
    }),
}
let INK_PALETTE = side_palette("ink", "dark")
let PAPER_PALETTE = side_palette("paper", "light")

/// The theme `name` names with every palette's miniature tokens beside it.
share fn theme_with_miniatures(name: String, customs: [Palette]) -> Map = {
    let tokens = miniature_tokens(PALETTES + customs)
    fold(map_keys(tokens), theme_named(name, customs), (with_tokens, token) => map_set(with_tokens, token, tokens[token]))
}

/// What Heddle draws in for `name`: the theme (with every palette's
/// miniature colours beside it) and the side it pins, if any.
share fn look_of(name: String, customs: [Palette]) -> Map = {
    let background = pinned_background(name, customs)
    if background == () => { name: name, theme: theme_with_miniatures(name, customs) }
    else => { name: name, theme: theme_with_miniatures(name, customs), background: background }
}
