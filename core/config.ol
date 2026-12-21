//! config: ~/.config/ohmen/config.toml. The setup of a first run
//! writes the file with every setting at its default and a comment on each, so the
//! reader edits a file that explains itself; a setting left out keeps its
//! default, and a value of the wrong kind is named rather than guessed
//! at. Pure: reading and writing the file is the caller's.

/// A clock in the top bar: what it is called and its zone (an IANA name,
/// `America/New_York`, or `local`).
share type Clock = { label: String, zone: String }

/// A calendar the Agenda shows: what it is called and its iCal address
/// (`https://` or `webcal://`, the private one a calendar app gives).
share type CalendarSource = { name: String, url: String }

/// Every setting, defaults filled in.
share type Config = {
    theme: String,
    layout: String,
    views: [String],
    open_command: String,
    notes_dir: String,
    hn: { tabs: [String], stories: Int, refresh_minutes: Int },
    feeds: { refresh_minutes: Int },
    headlines: { enabled: Bool, stories_a_group: Int, refresh_minutes: Int },
    markets: { watchlist: [String], favourites: [String], columns: [String], refresh_seconds: Int, stale_seconds: Int, sec_contact: String, fred_key: String },
    todos: { focus_minutes: Int },
    weather: { place: String, latitude: Float, longitude: Float, units: String, refresh_minutes: Int },
    clocks: [Clock],
    calendars: [CalendarSource],
    watch: { keywords: [String] },
    ui: { animation: Bool, prefetch: Bool, notify: Bool },
}

/// The themes ohmen draws in without a palette. Any other name is a
/// palette's: ohmen's own or a file in ~/.config/ohmen/themes, which
/// the program looks for when it starts.
share let THEMES = ["auto", "ink", "paper", "terminal"]

/// The layouts the dashboard can take.
share let LAYOUTS = ["overview", "reading", "markets", "focus", "today"]

/// Every view, in the order they start in: the first is 0.
share let DEFAULT_VIEWS = ["today", "notebook", "todos", "markets", "hn", "headlines", "feeds", "topics", "system"]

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
    { url: "https://github.com/open-lang/olang/releases.atom", title: "olang", folder: "Releases" },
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

# The views, in order: the first is 0 on the keyboard, the next 1. One
# left out is hidden; / still finds it. g v changes this inside ohmen.
views = [\"today\", \"notebook\", \"todos\", \"markets\", \"hn\", \"headlines\", \"feeds\", \"topics\", \"system\"]

# The command that opens a link. Empty: `open` on macOS, `xdg-open` elsewhere.
open_command = \"\"

# The folder the notebook keeps its notes in, a Markdown file each. Empty:
# notes, in ohmen's data folder (~/.local/share/ohmen).
notes_dir = \"\"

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

# Calendars in Today's Agenda and Brief: each one's private iCal address
# (Google: Settings, the calendar, \"Secret address in iCal format\";
# Outlook: Settings, Shared calendars, Publish; iCloud: Share, Public).
# [[calendars]]
# name = \"Work\"
# url = \"https://calendar.google.com/calendar/ical/.../basic.ics\"

[watch]
# Words to watch for in Hacker News and your feeds. A match is marked
# and counted in the status bar.
keywords = []

[ui]
# The mark drawn on a start with nothing cached. Off as well when HEDDLE_REDUCED_MOTION=1
# is set, or when ohmen is not in a terminal.
animation = true
# Fetch articles and comments ahead, so the reader opens at once.
prefetch = true
# A desktop notice when an alert goes off, a timer ends, a to-do is due
# or a meeting is about to start, while ohmen is not the window in front.
notify = true
"

/// The table's columns until others are chosen.
share let DEFAULT_TABLE_COLUMNS = ["last", "percent", "week", "month", "ytd", "pe", "off_high", "trend"]

let MOST_CLOCKS = 3

/// `text` (a config.toml) with `key` in `[section]` set to the list of
/// `values`.
share fn config_text_with_list(text: String, section: String, key: String, values: [String]) -> String = config_text_with(text, section, key, toml_list(values))

/// `text` with the top-level `key` set to the string `value`.
share fn config_text_with_value(text: String, key: String, value: String) -> String = config_text_with(text, "", key, toml_text(value))

/// `text` with the views shown, in order.
share fn config_text_with_views(text: String, views: [String]) -> String = config_text_with(text, "", "views", toml_list(views))

/// A string and a list of them as TOML writes them.
share fn toml_text(value: String) -> String = "\"" + (value |> str.replace("\\", "\\\\") |> str.replace("\"", "\\\"")) + "\""
share fn toml_list(values: [String]) -> String = "[" + str.join(map(values, toml_text), ", ") + "]"

/// `text` with `key` in `[section]` (`""`: above every section) set to
/// `value`, written as TOML. The setting is replaced where it is, over
/// all its lines when it is a list of several; else it is added under
/// the section's header, in a new section at the end, or above the first
/// one. Every other line, comment and blank is kept as it was.
share fn config_text_with(text: String, section: String, key: String, value: String) -> String = {
    let setting = key + " = " + value
    let lines = str.split(text, "\n")
    let header = "[" + section + "]"
    let header_at = if section == "" => -1 else => first(filter(0..len(lines), (index) => str.trim(lines[index]) == header))
    if header_at == () => return str.trim_end(text) + "\n\n" + header + "\n" + setting + "\n"
    let section_start = header_at + 1
    let section_end = first(filter(section_start..len(lines), (index) => is_header_line(lines, section_start, index))) ?? len(lines)
    let key_at = first(filter(section_start..section_end, (index) => is_setting_line(lines[index], key)))
    let changed = if key_at != () => take(lines, key_at) + [setting] + skip(lines, setting_end(lines, key_at))
        else if section == "" => {
            // above the first section and the comment that goes with it
            let mut place = section_end
            while place > 0 && str.starts_with(str.trim(lines[place - 1]), "#") { place = place - 1 }
            take(lines, place) + [setting, ""] + skip(lines, place)
        } else => take(lines, section_start) + [setting] + skip(lines, section_start)
    str.join(changed, "\n")
}

/// `text` with each setting that differs between `was` and `now` written
/// in: those the setup chooses. The rest of the file is kept.
share fn config_text_updated(text: String, was: Config, now: Config) -> String = {
    let (weather, markets) = (now.weather, now.markets)
    let settings = [
        (now.theme != was.theme, "", "theme", toml_text(now.theme)),
        (now.layout != was.layout, "", "layout", toml_text(now.layout)),
        (now.views != was.views, "", "views", toml_list(now.views)),
        (markets.watchlist != was.markets.watchlist, "markets", "watchlist", toml_list(markets.watchlist)),
        (markets.favourites != was.markets.favourites, "markets", "favourites", toml_list(markets.favourites)),
        (weather.place != was.weather.place, "weather", "place", toml_text(weather.place)),
        (weather.latitude != was.weather.latitude, "weather", "latitude", show(weather.latitude)),
        (weather.longitude != was.weather.longitude, "weather", "longitude", show(weather.longitude)),
        (weather.units != was.weather.units, "weather", "units", toml_text(weather.units)),
    ]
    let written = fold(filter(settings, (setting) => setting[0]), text, (changed, (differs, section, key, value)) => config_text_with(changed, section, key, value))
    if now.clocks == was.clocks => written else => config_text_with_clocks(written, now.clocks)
}

// `text` with its `[[clocks]]` replaced by `clocks`, where the first was,
// or at the end.
fn config_text_with_clocks(text: String, clocks: [Clock]) -> String = {
    let written = str.join(map(clocks, (clock) => str.join([CLOCKS_HEADER, "label = " + toml_text(clock.label), "zone = " + toml_text(clock.zone), ""], "\n")), "\n")
    let mut kept = []
    let mut place = ()
    let mut is_in_clock = false
    for line in str.split(text, "\n") {
        let trimmed = str.trim(line)
        if trimmed == CLOCKS_HEADER => {
            if place == () => { place = len(kept) }
            is_in_clock = true
        } else => {
            // a clock's settings go with it, and the blank line after it
            if is_in_clock && (trimmed == "" || str.starts_with(trimmed, "#") || str.starts_with(trimmed, "[")) => { is_in_clock = false; if trimmed != "" => { kept = kept + [line] } }
            else if !is_in_clock => { kept = kept + [line] }
        }
    }
    if place == () => str.trim_end(text) + "\n\n" + written else => str.join(take(kept, place) + str.split(written, "\n") + skip(kept, place), "\n")
}

let CLOCKS_HEADER = "[[clocks]]"

// A line that starts a section: not one of a list written over several.
fn is_header_line(lines: [String], from: Int, index: Int) -> Bool = str.starts_with(lines[index], "[") && len(filter(from..index, (earlier) => str.contains(lines[earlier], "=") && setting_end(lines, earlier) > index)) == 0

// The line after a setting: past the closing bracket of its list.
fn setting_end(lines: [String], start: Int) -> Int = {
    let value = str.trim(str.join(skip(str.split(lines[start], "="), 1), "="))
    if !str.starts_with(value, "[") || str.starts_with(str.trim(lines[start]), "#") || str.contains(value, "]") => return start + 1
    (first(filter((start + 1)..len(lines), (index) => str.contains(lines[index], "]"))) ?? start) + 1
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
        views: views_setting(table.views)?,
        open_command: string_setting(table.open_command, "open_command", "")?,
        notes_dir: string_setting(table.notes_dir, "notes_dir", "")?,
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
        calendars: calendars_setting(table.calendars)?,
        watch: { keywords: string_list_setting(watch.keywords, "watch.keywords", [])? |> map(str.to_lower) },
        ui: {
            animation: bool_setting(ui.animation, "ui.animation", true)?,
            prefetch: bool_setting(ui.prefetch, "ui.prefetch", true)?,
            notify: bool_setting(ui.notify, "ui.notify", true)?,
        },
    })
}

/// Does the config ask for weather (a place set)?
share fn wants_weather(config: Config) -> Bool = config.weather.latitude != 0.0 || config.weather.longitude != 0.0

fn views_setting(value: Any) -> Result<[String], String> = {
    let views = col.unique(string_list_setting(value, "views", DEFAULT_VIEWS)?)
    let unknown = filter(views, (name) => !contains(DEFAULT_VIEWS, name))
    if len(unknown) > 0 => Err(`views has ${unknown[0]}: use ${str.join(DEFAULT_VIEWS, ", ")}`)
    else if len(views) == 0 => Err("views is empty: one view has to stay")
    else => Ok(views)
}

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

fn calendars_setting(value: Any) -> Result<[CalendarSource], String> = {
    if value == () => return Ok([])
    if typeof(value) != "List" => return Err("calendars must be [[calendars]] tables with a name and a url")
    let mut calendars = []
    for (index, entry) in enumerate(value) {
        let url = string_setting(entry.url, `calendars[${index}].url`, "")?
        if !str.starts_with(url, "https://") && !str.starts_with(url, "http://") && !str.starts_with(url, "webcal://") => return Err(`calendars[${index}].url must be an https:// or webcal:// address`)
        calendars = calendars + [{ name: string_setting(entry.name, `calendars[${index}].name`, "Calendar")?, url: url }]
    }
    Ok(calendars)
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
