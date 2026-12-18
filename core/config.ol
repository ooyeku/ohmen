//! config: ~/.config/ohmen/config.toml. The first run writes the file
//! with every setting at its default and a comment on each, so the
//! reader edits a file that explains itself; a setting left out keeps its
//! default, and a value of the wrong kind is named rather than guessed
//! at. Pure: reading and writing the file is the caller's.

/// A clock in the top bar: what it is called and its zone (an IANA name,
/// `America/New_York`, or `local`).
share type Clock = { label: String, zone: String }

/// Every setting, defaults filled in.
share type Config = {
    theme: String,
    layout: String,
    open_command: String,
    hn: { tabs: [String], stories: Int, refresh_minutes: Int },
    feeds: { refresh_minutes: Int },
    headlines: { enabled: Bool, stories_a_group: Int, refresh_minutes: Int },
    markets: { watchlist: [String], favourites: [String], columns: [String], refresh_seconds: Int, stale_seconds: Int, sec_contact: String, fred_key: String },
    todos: { focus_minutes: Int },
    weather: { place: String, latitude: Float, longitude: Float, units: String, refresh_minutes: Int },
    clocks: [Clock],
    watch: { keywords: [String] },
    ui: { animation: Bool, prefetch: Bool },
}

/// The themes ohmen draws in without a palette. Any other name is a
/// palette's: ohmen's own or a file in ~/.config/ohmen/themes, which
/// the program looks for when it starts.
share let THEMES = ["auto", "ink", "paper", "terminal"]

/// The layouts the dashboard can take.
share let LAYOUTS = ["overview", "reading", "markets", "focus", "today"]

/// The feeds a first run follows, so the Feeds panel is not empty; the
/// reader replaces them with `ohmen import feeds.opml` or `:feed`.
share let DEFAULT_FEEDS = [
    { url: "https://simonwillison.net/atom/everything/", title: "Simon Willison", folder: "Blogs" },
    { url: "https://jvns.ca/atom.xml", title: "Julia Evans", folder: "Blogs" },
    { url: "https://danluu.com/atom.xml", title: "Dan Luu", folder: "Blogs" },
    { url: "https://blog.rust-lang.org/feed.xml", title: "Rust Blog", folder: "Languages" },
    { url: "https://go.dev/blog/feed.atom", title: "The Go Blog", folder: "Languages" },
    { url: "https://github.blog/feed/", title: "The GitHub Blog", folder: "Engineering" },
    { url: "https://blog.cloudflare.com/rss/", title: "The Cloudflare Blog", folder: "Engineering" },
    { url: "https://lwn.net/headlines/rss", title: "LWN.net", folder: "Engineering" },
]

/// The papers and releases followed to start with: arXiv's lists for
/// AI, language and human-computer interaction, and the new versions of
/// a few projects. Edited as any feed is.
share let RESEARCH_AND_RELEASES = [
    { url: "https://rss.arxiv.org/rss/cs.AI", title: "arXiv AI", folder: "Research" },
    { url: "https://rss.arxiv.org/rss/cs.CL", title: "arXiv Language", folder: "Research" },
    { url: "https://rss.arxiv.org/rss/cs.HC", title: "arXiv HCI", folder: "Research" },
    { url: "https://github.com/ooyeku/olang/releases.atom", title: "olang", folder: "Releases" },
    { url: "https://github.com/golang/go/releases.atom", title: "go", folder: "Releases" },
    { url: "https://github.com/rust-lang/rust/releases.atom", title: "rust", folder: "Releases" },
    { url: "https://github.com/ziglang/zig/releases.atom", title: "zig", folder: "Releases" },
    { url: "https://github.com/anthropics/claude-code/releases.atom", title: "claude-code", folder: "Releases" },
]

/// The settings file's text on a first run: every setting at its default,
/// each explained.
share let DEFAULT_CONFIG_TEXT = "# ohmen settings. Saved changes apply while ohmen runs.
# A setting left out keeps its default.

# auto: Ink on a dark terminal, Paper on a light one. ink or paper:
# that one, on its own page colour, whatever the terminal is. terminal:
# the terminal's own sixteen colours, so your colour scheme shows through.
theme = \"auto\"

# The layout ohmen opens in: overview, reading, markets, focus or today.
layout = \"overview\"

# The command that opens a link. Empty: `open` on macOS, `xdg-open` elsewhere.
open_command = \"\"

[hn]
# Hacker News tabs, in order: top, best, new, ask, show, job.
tabs = [\"top\", \"best\", \"new\", \"ask\", \"show\"]
# Stories fetched for each tab.
stories = 30
refresh_minutes = 2

[feeds]
# How often each feed is checked. A feed that fails waits longer each time.
refresh_minutes = 30

[headlines]
enabled = true
stories_a_group = 5
refresh_minutes = 20

[markets]
# Yahoo Finance symbols: indexes start with ^, crypto ends in -USD.
watchlist = [\"^GSPC\", \"^IXIC\", \"^DJI\", \"AAPL\", \"MSFT\", \"NVDA\", \"BTC-USD\"]
# Pinned to the top of the panel with a star. f in the Markets panel
# stars a symbol and keeps this list up to date.
favourites = []
# Quotes refresh only while ohmen is open, and slow to once an hour
# while a market is closed.
refresh_seconds = 30
# A quote older than this is shown as stale, never as live.
stale_seconds = 180
# The table's columns, in order: last, change, percent, week, month, ytd,
# year, off_high, volume, trend, cap, pe, ev, growth, margin, yield, report.
columns = [\"last\", \"percent\", \"week\", \"month\", \"ytd\", \"pe\", \"off_high\", \"trend\"]
# The SEC gives its documents to readers that say who they are. With your
# name and email here, sent to www.sec.gov and nowhere else, filings open
# in the reader and insiders' trades are added up. Empty: the browser.
sec_contact = \"\"
# A free key from fred.stlouisfed.org, for the days economic figures are due.
fred_key = \"\"

[todos]
# The minutes F gives a to-do.
focus_minutes = 25

[weather]
# Leave latitude and longitude at 0 for no weather in the top bar.
# :weather and a town's name adds others to Today.
place = \"\"
latitude = 0.0
longitude = 0.0
# celsius or fahrenheit
units = \"celsius\"
refresh_minutes = 30

# Clocks in the top bar, up to three. zone is an IANA name or \"local\".
[[clocks]]
label = \"Local\"
zone = \"local\"

# [[clocks]]
# label = \"London\"
# zone = \"Europe/London\"

[watch]
# Words to watch for in Hacker News and your feeds. A match is marked
# and counted in the status bar.
keywords = []

[ui]
# The mark drawn as ohmen opens. Off as well when HEDDLE_REDUCED_MOTION=1
# is set, or when ohmen is not in a terminal.
animation = true
# Fetch articles and comments ahead, so the reader opens at once.
prefetch = true
"

/// The table's columns until others are chosen.
share let DEFAULT_TABLE_COLUMNS = ["last", "percent", "week", "month", "ytd", "pe", "off_high", "trend"]

let MOST_CLOCKS = 3

/// `text` (a config.toml) with `key` in `[section]` set to the list of
/// `values`: the line replaced where it is, else added under the
/// section's header, else a new section at the end. Every other line,
/// comment and blank is kept as it was.
share fn config_text_with_list(text: String, section: String, key: String, values: [String]) -> String = {
    let setting = key + " = [" + str.join(map(values, (value) => "\"" + value + "\""), ", ") + "]"
    let lines = str.split(text, "\n")
    let header = "[" + section + "]"
    let header_at = first(filter(0..len(lines), (index) => str.trim(lines[index]) == header))
    if header_at == () => return str.trim_end(text) + "\n\n" + header + "\n" + setting + "\n"
    let section_end = first(filter((header_at + 1)..len(lines), (index) => str.starts_with(str.trim(lines[index]), "["))) ?? len(lines)
    let key_at = first(filter((header_at + 1)..section_end, (index) => is_setting_line(lines[index], key)))
    let changed = if key_at != () => col.set(lines, key_at, setting)
        else => take(lines, header_at + 1) + [setting] + skip(lines, header_at + 1)
    str.join(changed, "\n")
}

/// `text` with the top-level `key` set to the string `value`: the line
/// replaced where it is, else added before the first section. Every
/// other line is kept as it was.
share fn config_text_with_value(text: String, key: String, value: String) -> String = {
    let setting = key + " = \"" + value + "\""
    let lines = str.split(text, "\n")
    let first_section = first(filter(0..len(lines), (index) => str.starts_with(str.trim(lines[index]), "["))) ?? len(lines)
    let key_at = first(filter(0..first_section, (index) => is_setting_line(lines[index], key)))
    let changed = if key_at != () => col.set(lines, key_at, setting)
        else => take(lines, first_section) + [setting, ""] + skip(lines, first_section)
    str.join(changed, "\n")
}

fn is_setting_line(line: String, key: String) -> Bool = {
    let trimmed = str.trim(line)
    str.starts_with(trimmed, key + " ") || str.starts_with(trimmed, key + "=")
}

/// The settings with nothing changed.
share fn default_config() -> Config = unwrap(config_from_text(DEFAULT_CONFIG_TEXT))

/// The settings in `text`, defaults filled in; `Err` names the first
/// setting that is wrong, or where the TOML does not parse.
share fn config_from_text(text: String) -> Result<Config, String> = {
    let table = match toml.parse(text) {
        Ok(parsed) => parsed,
        Err(why) => return Err(`config.toml does not parse: ${show(why)}`),
    }
    let hn = table.hn ?? #{}
    let feeds = table.feeds ?? #{}
    let headlines = table.headlines ?? #{}
    let markets = table.markets ?? #{}
    let weather = table.weather ?? #{}
    let watch = table.watch ?? #{}
    let ui = table.ui ?? #{}
    let theme = string_setting(table.theme, "theme", "auto")?
    if !contains(THEMES, theme) && !unwrap_or(re.is_match("^[a-z0-9_-]+$", theme), false) => return Err(`theme is ${theme}: use one of ${str.join(THEMES, ", ")}, or a palette's name`)
    let layout = string_setting(table.layout, "layout", "overview")?
    if !contains(LAYOUTS, layout) => return Err(`layout is ${layout}: use one of ${str.join(LAYOUTS, ", ")}`)
    Ok({
        theme: theme,
        layout: layout,
        open_command: string_setting(table.open_command, "open_command", "")?,
        hn: {
            tabs: string_list_setting(hn.tabs, "hn.tabs", ["top", "best", "new", "ask", "show"])?,
            stories: whole_setting(hn.stories, "hn.stories", 30, 5, 100)?,
            refresh_minutes: whole_setting(hn.refresh_minutes, "hn.refresh_minutes", 2, 1, 1440)?,
        },
        feeds: { refresh_minutes: whole_setting(feeds.refresh_minutes, "feeds.refresh_minutes", 30, 5, 1440)? },
        headlines: {
            enabled: bool_setting(headlines.enabled, "headlines.enabled", true)?,
            stories_a_group: whole_setting(headlines.stories_a_group, "headlines.stories_a_group", 5, 1, 10)?,
            refresh_minutes: whole_setting(headlines.refresh_minutes, "headlines.refresh_minutes", 20, 5, 1440)?,
        },
        markets: {
            watchlist: string_list_setting(markets.watchlist, "markets.watchlist", [])? |> map(str.to_upper),
            favourites: string_list_setting(markets.favourites, "markets.favourites", [])? |> map(str.to_upper),
            columns: string_list_setting(markets.columns, "markets.columns", DEFAULT_TABLE_COLUMNS)?,
            sec_contact: string_setting(markets.sec_contact, "markets.sec_contact", "")?,
            fred_key: string_setting(markets.fred_key, "markets.fred_key", "")?,
            refresh_seconds: whole_setting(markets.refresh_seconds, "markets.refresh_seconds", 30, 15, 3600)?,
            stale_seconds: whole_setting(markets.stale_seconds, "markets.stale_seconds", 180, 30, 86400)?,
        },
        todos: { focus_minutes: whole_setting((table.todos ?? #{}).focus_minutes, "todos.focus_minutes", 25, 1, 240)? },
        weather: {
            place: string_setting(weather.place, "weather.place", "")?,
            latitude: number_setting(weather.latitude, "weather.latitude", 0.0)?,
            longitude: number_setting(weather.longitude, "weather.longitude", 0.0)?,
            units: string_setting(weather.units, "weather.units", "celsius")?,
            refresh_minutes: whole_setting(weather.refresh_minutes, "weather.refresh_minutes", 30, 10, 1440)?,
        },
        clocks: clocks_setting(table.clocks)?,
        watch: { keywords: string_list_setting(watch.keywords, "watch.keywords", [])? |> map(str.to_lower) },
        ui: {
            animation: bool_setting(ui.animation, "ui.animation", true)?,
            prefetch: bool_setting(ui.prefetch, "ui.prefetch", true)?,
        },
    })
}

/// Does the config ask for weather (a place set)?
share fn wants_weather(config: Config) -> Bool = config.weather.latitude != 0.0 || config.weather.longitude != 0.0

fn clocks_setting(value: Any) -> Result<[Clock], String> = {
    if value == () => return Ok([{ label: "Local", zone: "local" }])
    if typeof(value) != "List" => return Err("clocks must be [[clocks]] tables with a label and a zone")
    let mut clocks = []
    for (index, entry) in enumerate(take(value, MOST_CLOCKS)) {
        let zone = string_setting(entry.zone, `clocks[${index}].zone`, "local")?
        let label = string_setting(entry.label, `clocks[${index}].label`, zone)?
        clocks = clocks + [{ label: label, zone: zone }]
    }
    Ok(clocks)
}

fn string_setting(value: Any, name: String, fallback: String) -> Result<String, String> =
    if value == () => Ok(fallback)
    else if typeof(value) == "String" => Ok(value)
    else => Err(`${name} must be text in quotes`)

fn bool_setting(value: Any, name: String, fallback: Bool) -> Result<Bool, String> =
    if value == () => Ok(fallback)
    else if typeof(value) == "Bool" => Ok(value)
    else => Err(`${name} must be true or false`)

fn number_setting(value: Any, name: String, fallback: Float) -> Result<Float, String> =
    if value == () => Ok(fallback)
    else if typeof(value) == "Int" || typeof(value) == "Float" => Ok(to_float(value))
    else => Err(`${name} must be a number`)

fn whole_setting(value: Any, name: String, fallback: Int, least: Int, most: Int) -> Result<Int, String> =
    if value == () => Ok(fallback)
    else if typeof(value) != "Int" => Err(`${name} must be a whole number`)
    else if value < least || value > most => Err(`${name} must be from ${least} to ${most}`)
    else => Ok(value)

fn string_list_setting(value: Any, name: String, fallback: [String]) -> Result<[String], String> =
    if value == () => Ok(fallback)
    else if typeof(value) == "List" && all(value, (entry) => typeof(entry) == "String") => Ok(value)
    else => Err(`${name} must be a list of text in quotes`)
