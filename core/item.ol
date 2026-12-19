//! item: the one shape every source turns into. A Hacker News story, a
//! feed's entry, a headline and a to-do's link are all an Item, so the
//! store, the panels, the reader and the verbs (read, save, dismiss) work
//! on one thing. Pure: no I/O.

/// What an item is: a story from Hacker News, an entry of a feed the
/// reader follows, a headline from a publisher, or a to-do.
share let ITEM_KINDS = ["hn", "feed", "headline", "todo"]

/// Where an item stands with the reader. `unread` until opened, `read`
/// after, `saved` when kept for later, `dismissed` when put out of sight.
share let ITEM_STATES = ["unread", "read", "saved", "dismissed"]

/// An item from any source. `time` is when the source published it and
/// `seen_at` when ohmen first fetched it, both Unix seconds. `score` and
/// `comments` are Hacker News's counts (0 elsewhere). `summary` is the
/// source's own text (HTML for a feed, the story text for an Ask HN).
share type Item = {
    id: String,
    kind: String,
    title: String,
    url: String,
    source: String,
    folder: String,
    time: Int,
    score: Int,
    comments: Int,
    state: String,
    seen_at: Int,
    author: String,
    summary: String,
}

let SECONDS_A_MINUTE = 60
let SECONDS_AN_HOUR = 3600
let SECONDS_A_DAY = 86400
let SECONDS_A_WEEK = 604800
let SECONDS_A_YEAR = 365 * 86400

/// A new unread item with every field given a value; `fields` names the
/// ones the source knows.
share fn new_item(fields: Map) -> Item = {
    id: "",
    kind: "feed",
    title: "",
    url: "",
    source: "",
    folder: "",
    time: 0,
    score: 0,
    comments: 0,
    state: "unread",
    seen_at: 0,
    author: "",
    summary: "",
    ...fields,
}

/// `item` with its state set, when `state` is one of ITEM_STATES.
share fn item_with_state(item: Item, state: String) -> Item =
    if contains(ITEM_STATES, state) => { ...item, state: state } else => item

/// Is `item` still waiting to be read?
share fn is_unread(item: Item) -> Bool = item.state == "unread"

/// Is `item` out of sight (dismissed)?
share fn is_dismissed(item: Item) -> Bool = item.state == "dismissed"

/// `fresh`, an item just fetched, merged over `known`, the same item as
/// the store has it: the source's fields come from `fresh`, the reader's
/// (state, when first seen) stay as they were.
share fn merge_fetched_item(known: Item | (), fresh: Item) -> Item =
    if known == () => fresh
    else => { ...fresh, state: known.state, seen_at: known.seen_at }

/// The host of `url` without a leading `www.`: `example.com` for
/// `https://www.example.com/a`. Empty for a URL with no host.
share fn domain_of(url: String) -> String = {
    let after_scheme = match str.index_of(url, "://") {
        () => url,
        at => str.substring(url, at + 3, str.length(url)),
    }
    let host = first(str.split(after_scheme, "/")) ?? ""
    let without_port = first(str.split(host, ":")) ?? ""
    let lowered = str.to_lower(without_port)
    if str.starts_with(lowered, "www.") => str.substring(lowered, 4, str.length(lowered)) else => lowered
}

/// How long ago `then` was, at `now` (both Unix seconds), in the fewest
/// characters that say it: `now`, `4m`, `3h`, `2d`, `5w`.
share fn age_words(then: Int, now: Int) -> String = {
    let seconds = max(0, now - then)
    if seconds < SECONDS_A_MINUTE => "now"
    else if seconds < SECONDS_AN_HOUR => `${seconds / SECONDS_A_MINUTE}m`
    else if seconds < SECONDS_A_DAY => `${seconds / SECONDS_AN_HOUR}h`
    else if seconds < SECONDS_A_WEEK => `${seconds / SECONDS_A_DAY}d`
    else if seconds < SECONDS_A_YEAR => `${seconds / SECONDS_A_WEEK}w`
    else => `${seconds / SECONDS_A_YEAR}y`
}

/// A count in at most four characters: `999`, `1.2K`, `12K`.
share fn short_count(count: Int) -> String =
    if count < 1000 => to_string(count)
    else if count < 10000 => {
        let tenths = count / 100
        let whole = tenths / 10
        let fraction = tenths % 10
        if fraction == 0 => `${whole}K` else => `${whole}.${fraction}K`
    }
    else => `${count / 1000}K`

/// Items newest first, by when their source published them.
share fn newest_first(items: [Item]) -> [Item] = col.sort_by(items, (item) => 0 - item.time)
