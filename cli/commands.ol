//! commands: ohmen from a shell, for a script or a quick look. Each reads
//! the cache (no network, so it answers at once) and prints; `brief`
//! says what changed since yesterday.

use core.item { Item, age_words, short_count }
use core.store { Todo, save_todo, save_feed, new_stored_feed, load_feeds }
use core.todo { parse_todo, todos_in_bucket, is_overdue }
use core.opml { parse_opml, feeds_to_opml }
use core.headlines { headlines_by_group }
use core.times { local_day_number, clock_words, day_words, relative_day_words, date_to_day_number }
use core.providers.quotes { Quote, price_words, signed_percent_words, is_stale }
use core.brand { logo_lines }
use core.version { VERSION }
use tui.model { Boot }

/// What `ohmen help` prints, under the mark.
share let USAGE_TEXT = "ohmen: an always-open terminal dashboard

  ohmen                          the dashboard
  ohmen setup                    choose the city, interests, stocks, views and theme
  ohmen brief [--json]           what changed since yesterday, from the cache
  ohmen add \"<to-do>\"            add a to-do: ship it fri !high #work
  ohmen import <feeds.opml>      follow the feeds in an OPML file
  ohmen export                   the feeds followed, as OPML
  ohmen mcp                      let an AI agent use ohmen: ohmen mcp help
  ohmen --json                   the cache's dashboard as JSON
  ohmen help                     this
  ohmen --version                the version

Settings: ~/.config/ohmen/config.toml. Data: ~/.local/share/ohmen.
"

/// The mark, then the usage.
share let USAGE = str.join(logo_lines(), "\n") + "\n\n" + USAGE_TEXT

let SECONDS_A_DAY = 86400
let BRIEF_STORIES = 5
let BRIEF_ENTRIES = 5

/// A group's top headline in the brief, and how many sources carry it.
share type BriefHeadline = { id: String, group: String, title: String, url: String, sources: Int }

/// What changed since yesterday: the day's best stories, each group's
/// top headline, the newest feed entries (and how many came), the
/// watchlist's quotes, the to-dos due today and how many are late.
share type Brief = {
    at: Int,
    stories: [Item],
    headlines: [BriefHeadline],
    new_entries: Int,
    entries: [Item],
    quotes: [Quote],
    todos_today: [Todo],
    overdue: Int,
}

/// Run the command `arguments` name over `boot`: `(exit code, output)`.
share fn run_command_line(boot: Boot, arguments: [String]) -> (Int, String) = match arguments {
    ["brief"] => (0, brief_text(boot)),
    ["brief", "--json"] => (0, brief_json(boot)),
    ["--json"] => (0, brief_json(boot)),
    ["add", ...words] => add_todo_command(boot, str.join(words, " ")),
    ["import", path] => import_feeds(boot, path),
    ["export"] => (0, feeds_to_opml(map(filter(load_feeds(boot.store), (feed) => feed.kind == "feed"), (feed) => { url: feed.url, title: feed.title, folder: feed.folder }))),
    ["help"] => (0, USAGE),
    ["--version"] => (0, str.join(logo_lines(), "\n") + "\n\nohmen " + VERSION),
    ["version"] => (0, "ohmen " + VERSION),
    ["--help"] => (0, USAGE),
    ["-h"] => (0, USAGE),
    _ => (2, USAGE),
}

/// What changed since yesterday, as a record: the day's best Hacker News
/// stories, the top headline of each group, the newest feed entries,
/// quotes and the to-dos due.
share fn brief_of(boot: Boot) -> Brief = {
    let now = boot.now
    let offset = boot.offsets.local ?? 0
    let since = now - SECONDS_A_DAY
    let today = local_day_number(now, offset)
    let fresh = filter(boot.items, (item) => item.seen_at >= since && item.state != "dismissed")
    let stories = fresh |> filter((item) => item.kind == "hn") |> col.sort_by((item) => 0 - item.score) |> take(BRIEF_STORIES)
    let entries = fresh |> filter((item) => item.kind == "feed") |> col.sort_by((item) => 0 - item.time)
    let headlines = filter(boot.items, (item) => item.kind == "headline")
    let watchlist = boot.meta.watchlist ?? boot.config.markets.watchlist
    {
        at: now,
        stories: stories,
        headlines: map(headlines_by_group(headlines, now, 1), (grouped) => {
            let story = grouped.stories[0]
            { id: story.lead.id, group: grouped.group, title: story.lead.title, url: story.lead.url, sources: len(story.sources) }
        }),
        new_entries: len(entries),
        entries: take(entries, BRIEF_ENTRIES),
        quotes: filter(map(watchlist, (symbol) => boot.quotes[symbol]), (quote) => quote != ()),
        todos_today: todos_in_bucket(boot.todos, "today", today),
        overdue: len(filter(boot.todos, (todo) => is_overdue(todo, today))),
    }
}

/// The brief as text for a terminal.
share fn brief_text(boot: Boot) -> String = {
    let brief = brief_of(boot)
    let offset = boot.offsets.local ?? 0
    let today = local_day_number(boot.now, offset)
    let mut lines = [`ohmen · ${day_words(boot.now, offset)} ${clock_words(boot.now, offset)}`, ""]
    if len(brief.stories) > 0 => {
        lines = lines + ["Hacker News, the last day"] + map(brief.stories, (story) => `  ${str.pad_start(short_count(story.score), 5, " ")}  ${story.title}  (${story.source})`) + [""]
    }
    if len(brief.headlines) > 0 => {
        lines = lines + ["Headlines"] + map(brief.headlines, headline_line) + [""]
    }
    if brief.new_entries > 0 => {
        lines = lines + [`Feeds: ${brief.new_entries} new in the last day`] + map(brief.entries, (entry) => `  ${entry.title} · ${entry.source}`) + [""]
    }
    if len(brief.quotes) > 0 => {
        let stale = any(brief.quotes, (quote) => is_stale(quote, boot.now, boot.config.markets.stale_seconds))
        let heading = if stale => "Markets (cached, not live)" else => "Markets"
        lines = lines + [heading] + map(brief.quotes, (quote) => `  ${str.pad_end(quote.symbol, 9, " ")} ${str.pad_start(price_words(quote.price), 11, " ")} ${str.pad_start(signed_percent_words(quote.change_percent), 8, " ")}`) + [""]
    }
    let todo_lines = map(brief.todos_today, (todo) => {
        let due_day = date_to_day_number(todo.due)
        let when = if due_day == () || due_day == today => "" else => ` (${relative_day_words(due_day, today)})`
        `  ○ ${todo.title}${when}`
    })
    lines = lines + [if len(todo_lines) == 0 => "Nothing due today" else => (if brief.overdue > 0 => `Due today, ${brief.overdue} late` else => "Due today")] + todo_lines
    str.join(lines, "\n") + "\n"
}

/// The brief as JSON, for scripts.
share fn brief_json(boot: Boot) -> String = unwrap(json.prettify(unwrap(json.stringify(brief_shape(brief_of(boot)))))) + "\n"

/// The brief with the fields a script or an agent reads.
share fn brief_shape(brief: Brief) -> Map = #{
    "at": brief.at,
    "stories": map(brief.stories, (story) => { id: story.id, title: story.title, url: story.url, score: story.score, comments: story.comments, source: story.source }),
    "headlines": brief.headlines,
    "new_entries": brief.new_entries,
    "entries": map(brief.entries, (entry) => { id: entry.id, title: entry.title, url: entry.url, source: entry.source, time: entry.time }),
    "quotes": map(brief.quotes, (quote) => { symbol: quote.symbol, price: quote.price, change_percent: quote.change_percent, market_state: quote.market_state, as_of: quote.quote_time }),
    "todos_today": map(brief.todos_today, (todo) => { id: todo.id, title: todo.title, due: todo.due, priority: todo.priority, tags: todo.tags }),
    "overdue": brief.overdue,
}

fn headline_line(headline: BriefHeadline) -> String = {
    let carried = if headline.sources > 1 => " (" + to_string(headline.sources) + " sources)" else => ""
    `  ${str.pad_end(headline.group, 9, " ")} ${headline.title}${carried}`
}

fn add_todo_command(boot: Boot, typed: String) -> (Int, String) = {
    let today = local_day_number(boot.now, boot.offsets.local ?? 0)
    match parse_todo(typed, today, time.now_ms()) {
        Err(why) => (1, `ohmen: ${why}`),
        Ok(todo) => match save_todo(boot.store, todo) {
            Err(why) => (1, `ohmen: could not save it: ${show(why)}`),
            Ok(_) => {
                let due = if todo.due == "" => "" else => " (due " + todo.due + ")"
                (0, `Added: ${todo.title}${due}`)
            },
        },
    }
}

fn import_feeds(boot: Boot, path: String) -> (Int, String) = match fs.read_file(path) {
    Err(why) => (1, `ohmen: could not read ${path}: ${show(why)}`),
    Ok(text) => {
        let feeds = parse_opml(text)
        if len(feeds) == 0 => return (1, `ohmen: no feeds in ${path}`)
        let known = map(load_feeds(boot.store), (feed) => feed.url)
        let added = filter(feeds, (feed) => !contains(known, feed.url))
        for feed in added { save_feed(boot.store, new_stored_feed({ url: feed.url, title: feed.title, folder: feed.folder })) }
        (0, `Following ${len(added)} new feeds (${len(feeds) - len(added)} already followed).`)
    },
}
