//! store: ohmen's cache on disk, one SQLite file. The window reads only
//! from here (at start, before the first frame) and the fetchers only
//! write to it, so the dashboard paints at once from what was last
//! fetched and a source that is down shows what it last said. It holds
//! the items and their read state, the Hacker News lists, the feeds
//! followed (with their ETag and Last-Modified), quotes, to-dos and a few
//! settings the reader changes as they go.
//!
//! With core/note_files.ol, the one module of core/ that touches the
//! disk: everything here is a function of a connection, so a test opens
//! `:memory:` or a folder of its own (OHMEN_HOME).

use core.feed { RESEARCH_FOLDER }
use core.item { Item, new_item }
use core.market_data { KeptData }
use core.providers.quotes { Quote }
use core.search { Candidate }
use core.tables { ITEMS, LISTS, FEEDS, QUOTES, TODOS, META, READINGS, MARKET_DATA }
use orm {
    Repo, OrmError, SerializationFailure, sqlite_repo, from, where, select, order_by, limit as at_most, all as all_rows, one,
    eq, neq, lt, like, in_list, in_subquery, not_, asc, desc, max_col, as_alias, param,
    new_changeset, cast, upsert, upsert_all, update_all, delete_all, with_retry, format_error,
}

/// A feed followed, as the store keeps it: what the reader set (address,
/// title, folder, whether it is a headline source) and what fetching
/// learned (validators, when it last answered, how often it failed in a row,
/// the last error, the earliest it may run again).
share type StoredFeed = {
    url: String,
    title: String,
    folder: String,
    kind: String,
    etag: String,
    last_modified: String,
    fetched_at: Int,
    failures: Int,
    error: String,
    next_at: Int,
}

/// A to-do as the store keeps it. `due` is an ISO date or `""`;
/// `priority` is `"high"`, `"normal"` or `"low"`; `link` the id of the
/// item it was made from (or `""`); `done_at` 0 while open; `notes` what
/// was written on it, in order.
share type Todo = {
    id: String,
    title: String,
    due: String,
    priority: String,
    tags: [String],
    created_at: Int,
    done_at: Int,
    link: String,
    url: String,
    notes: [String],
    // how it comes back once done: `every fri`, `every 2 weeks`, or ""
    repeat: String,
}

/// A Hacker News list as the store keeps it: the story ids in rank
/// order and when the list was fetched.
share type StoredList = { ids: [Int], fetched_at: Int }

/// What the store says the reader did with an item: its state and when
/// it was first seen.
share type StoredState = { state: String, seen_at: Int }

/// What was read for an item, as the store keeps it: an article's text
/// or a discussion, and when it was fetched.
share type StoredReading = { value: Any, fetched_at: Int }

/// The file the cache lives in, under the data folder.
share let STORE_FILE_NAME = "ohmen.db"

/// How long an item nobody saved is kept after it was first seen.
share let KEEP_ITEMS_DAYS = 30

/// How long a paper nobody saved is kept: a day brings hundreds.
share let KEEP_PAPERS_DAYS = 7

/// How long an article's text or a discussion is kept after it was
/// fetched.
share let KEEP_READINGS_DAYS = 14

/// How long a symbol's history, figures and charts are kept after they
/// were last fetched.
share let KEEP_MARKET_DATA_DAYS = 60

let SECONDS_A_DAY = 86400

// Each version brings the schema one step on; `db.migrate` records where
// a file stands and runs only the steps it has not had.
let MIGRATIONS = [
    [
        "CREATE TABLE items (id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, url TEXT NOT NULL, source TEXT NOT NULL, folder TEXT NOT NULL, time INTEGER NOT NULL, score INTEGER NOT NULL, comments INTEGER NOT NULL, state TEXT NOT NULL, seen_at INTEGER NOT NULL, author TEXT NOT NULL, summary TEXT NOT NULL)",
        "CREATE INDEX items_by_kind_time ON items (kind, time)",
        "CREATE TABLE lists (name TEXT PRIMARY KEY, ids TEXT NOT NULL, fetched_at INTEGER NOT NULL)",
        "CREATE TABLE feeds (url TEXT PRIMARY KEY, title TEXT NOT NULL, folder TEXT NOT NULL, kind TEXT NOT NULL, etag TEXT NOT NULL, last_modified TEXT NOT NULL, fetched_at INTEGER NOT NULL, failures INTEGER NOT NULL, error TEXT NOT NULL, next_at INTEGER NOT NULL, position INTEGER NOT NULL)",
        "CREATE TABLE quotes (symbol TEXT PRIMARY KEY, data TEXT NOT NULL, fetched_at INTEGER NOT NULL)",
        "CREATE TABLE todos (id TEXT PRIMARY KEY, title TEXT NOT NULL, due TEXT NOT NULL, priority TEXT NOT NULL, tags TEXT NOT NULL, created_at INTEGER NOT NULL, done_at INTEGER NOT NULL, link TEXT NOT NULL, url TEXT NOT NULL)",
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)",
    ],
    [
        "CREATE TABLE readings (id TEXT NOT NULL, kind TEXT NOT NULL, data TEXT NOT NULL, fetched_at INTEGER NOT NULL, PRIMARY KEY (id, kind))",
    ],
    [
        "CREATE TABLE market_data (symbol TEXT NOT NULL, kind TEXT NOT NULL, data TEXT NOT NULL, fetched_at INTEGER NOT NULL, PRIMARY KEY (symbol, kind))",
    ],
    [
        "ALTER TABLE todos ADD COLUMN notes TEXT NOT NULL DEFAULT '[]'",
    ],
    [
        "CREATE TABLE notes (id TEXT PRIMARY KEY, file TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, pinned INTEGER NOT NULL, link TEXT NOT NULL, url TEXT NOT NULL, about INTEGER NOT NULL, price REAL NOT NULL, extra TEXT NOT NULL, created_at INTEGER NOT NULL, edited_at INTEGER NOT NULL, modified_ms INTEGER NOT NULL, size INTEGER NOT NULL)",
    ],
    [
        "ALTER TABLE todos ADD COLUMN repeat TEXT NOT NULL DEFAULT ''",
    ],
]

// The source's fields of an item, which a fresh fetch brings up to date;
// `state` and `seen_at` are the reader's.
let FETCHED_ITEM_FIELDS = ["kind", "title", "url", "source", "folder", "time", "score", "comments", "author", "summary"]

/// The folder ohmen keeps its data in: `$OHMEN_HOME` when set (tests),
/// else `$XDG_DATA_HOME/ohmen`, else `~/.local/share/ohmen`.
share fn data_folder() -> String = {
    let home_override = unwrap_or(os.get_env("OHMEN_HOME"), "")
    if home_override != "" => return home_override
    let xdg = unwrap_or(os.get_env("XDG_DATA_HOME"), "")
    if xdg != "" => return fs.join([xdg, "ohmen"])
    fs.join([unwrap_or(os.get_env("HOME"), "."), ".local", "share", "ohmen"])
}

/// Open (or make) the store at `path` and bring its schema up to date.
/// `":memory:"` gives one that lives as long as the connection.
share fn open_store(path: String) -> Result<Any, String> = {
    if path != ":memory:" => { fs.create_dir_all(fs.dirname(path))? }
    let connection = db.open(path)?
    if path != ":memory:" => { db.execute(connection, "PRAGMA journal_mode = WAL")? }
    db.migrate(connection, MIGRATIONS)?
    ensure_search_index(connection)
    Ok(connection)
}

// ── the search index ────────────────────────────────────────────────

// Everything ohmen can find, in one FTS5 table of trigrams: the items,
// the to-dos, the symbols and the notes, kept in step by triggers, so whatever is
// written is found. Each source's rows have their own range of rowids.
let SEARCH_TABLE = "CREATE VIRTUAL TABLE search_index USING fts5(kind UNINDEXED, ref UNINDEXED, title, words, state UNINDEXED, time UNINDEXED, tokenize = 'trigram')"
let TODO_ROWIDS = 2000000000
let QUOTE_ROWIDS = 3000000000
let NOTE_ROWIDS = 4000000000

let ITEM_SEARCH_ROW = "new.kind, new.id, new.title, new.source || ' ' || new.author || ' ' || new.folder, new.state, new.time"
let TODO_SEARCH_ROW = "'todo', new.id, new.title, new.tags || ' ' || new.due, CASE WHEN new.done_at > 0 THEN 'done' ELSE '' END, new.created_at"
let QUOTE_SEARCH_ROW = "'symbol', new.symbol, new.symbol || ' ' || coalesce(json_extract(new.data, '$.name'), ''), coalesce(json_extract(new.data, '$.exchange'), ''), '', 0"

let SEARCH_TRIGGERS = [
    `CREATE TRIGGER items_found_insert AFTER INSERT ON items BEGIN INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (new.rowid, ${ITEM_SEARCH_ROW}); END`,
    `CREATE TRIGGER items_found_update AFTER UPDATE ON items BEGIN DELETE FROM search_index WHERE rowid = old.rowid; INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (new.rowid, ${ITEM_SEARCH_ROW}); END`,
    "CREATE TRIGGER items_found_delete AFTER DELETE ON items BEGIN DELETE FROM search_index WHERE rowid = old.rowid; END",
    `CREATE TRIGGER todos_found_insert AFTER INSERT ON todos BEGIN INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (${TODO_ROWIDS} + new.rowid, ${TODO_SEARCH_ROW}); END`,
    `CREATE TRIGGER todos_found_update AFTER UPDATE ON todos BEGIN DELETE FROM search_index WHERE rowid = ${TODO_ROWIDS} + old.rowid; INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (${TODO_ROWIDS} + new.rowid, ${TODO_SEARCH_ROW}); END`,
    `CREATE TRIGGER todos_found_delete AFTER DELETE ON todos BEGIN DELETE FROM search_index WHERE rowid = ${TODO_ROWIDS} + old.rowid; END`,
    `CREATE TRIGGER quotes_found_insert AFTER INSERT ON quotes BEGIN INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (${QUOTE_ROWIDS} + new.rowid, ${QUOTE_SEARCH_ROW}); END`,
    `CREATE TRIGGER quotes_found_update AFTER UPDATE ON quotes BEGIN DELETE FROM search_index WHERE rowid = ${QUOTE_ROWIDS} + old.rowid; INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (${QUOTE_ROWIDS} + new.rowid, ${QUOTE_SEARCH_ROW}); END`,
    `CREATE TRIGGER quotes_found_delete AFTER DELETE ON quotes BEGIN DELETE FROM search_index WHERE rowid = ${QUOTE_ROWIDS} + old.rowid; END`,
]

// The notes came after the index: their triggers are made on a store that
// has it already.
let NOTE_SEARCH_ROW = "'note', new.id, new.title, new.body, '', new.edited_at"
let NOTE_TRIGGERS = [
    `CREATE TRIGGER IF NOT EXISTS notes_found_insert AFTER INSERT ON notes BEGIN INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (${NOTE_ROWIDS} + new.rowid, ${NOTE_SEARCH_ROW}); END`,
    `CREATE TRIGGER IF NOT EXISTS notes_found_update AFTER UPDATE ON notes BEGIN DELETE FROM search_index WHERE rowid = ${NOTE_ROWIDS} + old.rowid; INSERT INTO search_index (rowid, kind, ref, title, words, state, time) VALUES (${NOTE_ROWIDS} + new.rowid, ${NOTE_SEARCH_ROW}); END`,
    `CREATE TRIGGER IF NOT EXISTS notes_found_delete AFTER DELETE ON notes BEGIN DELETE FROM search_index WHERE rowid = ${NOTE_ROWIDS} + old.rowid; END`,
]

// What is already kept, indexed once when the index is made.
let SEARCH_BACKFILL = [
    "INSERT INTO search_index (rowid, kind, ref, title, words, state, time) SELECT rowid, kind, id, title, source || ' ' || author || ' ' || folder, state, time FROM items",
    `INSERT INTO search_index (rowid, kind, ref, title, words, state, time) SELECT ${TODO_ROWIDS} + rowid, 'todo', id, title, tags || ' ' || due, CASE WHEN done_at > 0 THEN 'done' ELSE '' END, created_at FROM todos`,
    `INSERT INTO search_index (rowid, kind, ref, title, words, state, time) SELECT ${QUOTE_ROWIDS} + rowid, 'symbol', symbol, symbol || ' ' || coalesce(json_extract(data, '$.name'), ''), coalesce(json_extract(data, '$.exchange'), ''), '', 0 FROM quotes`,
]

/// Make the search index, its triggers and its first rows, once. `false`
/// when this SQLite has no FTS5: search then reads the tables directly.
share fn ensure_search_index(connection: Any) -> Bool = {
    if has_search_index(connection) => return add_note_triggers(connection)
    let made = db.transaction(connection, (inside) => {
        db.execute(inside, SEARCH_TABLE)?
        for statement in SEARCH_TRIGGERS + SEARCH_BACKFILL { db.execute(inside, statement)? }
        Ok(true)
    })
    made == Ok(true) && add_note_triggers(connection)
}

fn add_note_triggers(connection: Any) -> Bool = all(map(NOTE_TRIGGERS, (statement) => db.execute(connection, statement)), is_ok)

/// Whether the store has its search index.
share fn has_search_index(connection: Any) -> Bool = match db.query_one(connection, "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'search_index'", []) {
    Ok(row) => row != (),
    _ => false,
}

/// The things that may match `words`, at most `limit`: by any of their
/// trigrams through the index (`expression`, from core/search.ol), or by
/// a word that starts with them when the words are too short for one.
/// `kinds` keeps to those kinds, `()` for all.
share fn search_candidates(connection: Any, words: String, expression: String | (), limit: Int, kinds: [String] | () = ()) -> [Candidate] = {
    let columns = "kind, ref, title, words, state, time"
    let kind_names = kinds ?? []
    let only = if kinds == () => "" else => " AND kind IN (" + str.join(map(kind_names, (unused) => "?"), ", ") + ")"
    let rows = if !has_search_index(connection) => unwrap_or(db.query(connection, `SELECT kind, id AS ref, title, source AS words, state, time FROM items WHERE title LIKE ?${only} ORDER BY time DESC LIMIT ${limit}`, ["%" + words + "%"] + kind_names), [])
        else if expression == () => unwrap_or(db.query(connection, `SELECT ${columns} FROM search_index WHERE (title LIKE ? OR title LIKE ?)${only} ORDER BY time DESC LIMIT ${limit}`, [words + "%", "% " + words + "%"] + kind_names), [])
        else => unwrap_or(db.query(connection, `SELECT ${columns} FROM search_index WHERE search_index MATCH ?${only} ORDER BY bm25(search_index) LIMIT ${limit}`, [expression] + kind_names), [])
    map(rows, (row) => { kind: row.kind, ref: row.ref, title: row.title, words: row.words ?? "", state: row.state ?? "", time: row.time ?? 0 })
}

/// What a write says when another program held the store all along.
share let STORE_IS_BUSY = "another ohmen is using the store"

// Every write goes through here. More than one ohmen may have the store
// open: a second window, `ohmen add`, one `ohmen mcp` for each agent.
// SQLite has a write wait its turn, except in a transaction that has read
// something before another program's write: that one is refused at once
// and has to start over, which `with_retry` does. So `work` may run more
// than once. Begin it with a write where you can, and it waits instead.
fn written(connection: Any, work: (Repo) -> Result<Any, OrmError>) -> Result<Any, String> = match with_retry(sqlite_repo(connection), {}, work) {
    Ok(value) => Ok(value),
    Err(SerializationFailure(_)) => Err(STORE_IS_BUSY),
    Err(why) => Err(format_error(why)),
}

// A row put in `table`, or over the one with the same `conflict` columns.
fn put_row(repo: Repo, table: Any, row: Map, conflict: [String]) -> Result<Any, OrmError> =
    upsert(repo, new_changeset(table, row) |> cast(map_keys(row)), { conflict: conflict })

fn keep_row(connection: Any, table: Any, row: Map, conflict: [String]) -> Result<Int, String> = {
    written(connection, (repo) => put_row(repo, table, row, conflict))?
    Ok(1)
}

/// The items kept, newest first, at most `limit`.
share fn load_items(connection: Any, limit: Int = 5000) -> [Item] =
    unwrap_or(all_rows(sqlite_repo(connection), from(ITEMS) |> order_by([desc(ITEMS.c.time)]) |> at_most(limit)), [])
        |> map(item_from_row)

/// The items as `load_items` answers them, each `summary` left empty: the
/// summaries are most of the store's bytes, and only the reader needs one
/// (`load_summary`). What you saved comes first, so it is never cut off.
share fn load_items_without_summaries(connection: Any, limit: Int = 5000) -> [Item] = {
    let columns = ITEMS.c
    let query = from(ITEMS)
        |> select([columns.id, columns.kind, columns.title, columns.url, columns.source, columns.folder, columns.time, columns.score,
            columns.comments, columns.state, columns.seen_at, columns.author, as_alias(param(""), "summary")])
        |> order_by([desc(eq(columns.state, "saved")), desc(columns.time)])
        |> at_most(limit)
    map(unwrap_or(all_rows(sqlite_repo(connection), query), []), item_from_row)
}

/// The item with this id, its summary with it, or `()`.
share fn load_item(connection: Any, id: String) -> Item | () = match one(sqlite_repo(connection), from(ITEMS) |> where(eq(ITEMS.c.id, id))) {
    Ok(row) if row != () => item_from_row(row),
    _ => (),
}

/// The items with these ids, by id, each `summary` left empty.
share fn load_items_by_id(connection: Any, ids: [String]) -> Map<String, Item> = {
    let columns = ITEMS.c
    let query = from(ITEMS)
        |> select([columns.id, columns.kind, columns.title, columns.url, columns.source, columns.folder, columns.time, columns.score,
            columns.comments, columns.state, columns.seen_at, columns.author, as_alias(param(""), "summary")])
        |> where(in_list(columns.id, ids))
    fold(unwrap_or(all_rows(sqlite_repo(connection), query), []), #{}, (items, row) => map_set(items, row.id, item_from_row(row)))
}

/// One item's summary, or "" when the store has none.
share fn load_summary(connection: Any, id: String) -> String =
    match one(sqlite_repo(connection), from(ITEMS) |> select([ITEMS.c.summary]) |> where(eq(ITEMS.c.id, id))) {
        Ok(row) if row != () => row.summary,
        _ => "",
    }

/// Write fetched items: a new one as it is, a known one with the
/// source's fields brought up to date and the reader's (state, when
/// first seen) left as they were. `Ok(count)`.
share fn save_items(connection: Any, items: [Item]) -> Result<Int, String> =
    written(connection, (repo) => put_items(repo, items))

fn put_items(repo: Repo, items: [Item]) -> Result<Int, OrmError> = upsert_all(repo, ITEMS, map(items, item_row), { set: FETCHED_ITEM_FIELDS })

/// Set the reader's state of the items with these ids.
share fn save_item_states(connection: Any, ids: [String], state: String) -> Result<Int, String> = {
    written(connection, (repo) => update_all(repo, from(ITEMS) |> where(in_list(ITEMS.c.id, ids)), #{ "state": state }))?
    Ok(len(ids))
}

/// Each item's state by id, for the ids given: what the store says the
/// reader did, to keep over a fresh fetch.
share fn item_states(connection: Any, ids: [String]) -> Map<String, StoredState> = {
    let query = from(ITEMS) |> select([ITEMS.c.id, ITEMS.c.state, ITEMS.c.seen_at]) |> where(in_list(ITEMS.c.id, ids))
    fold(unwrap_or(all_rows(sqlite_repo(connection), query), []), #{}, (states, row) => map_set(states, row.id, { state: row.state, seen_at: row.seen_at }))
}

/// Drop what is old and nobody kept: items first seen more than
/// `keep_days` ago that are not saved and that no list still names.
/// `Ok(count dropped)`.
share fn prune_items(connection: Any, now: Int, keep_days: Int = KEEP_ITEMS_DAYS) -> Result<Int, String> = {
    let cutoff = now - keep_days * SECONDS_A_DAY
    let not_saved = from(ITEMS) |> where(neq(ITEMS.c.state, "saved"))
    let papers = not_saved |> where(eq(ITEMS.c.folder, RESEARCH_FOLDER)) |> where(lt(ITEMS.c.seen_at, now - KEEP_PAPERS_DAYS * SECONDS_A_DAY))
    written(connection, (repo) => delete_all(repo, papers))?
    written(connection, (repo) => delete_all(repo, not_saved |> where(neq(ITEMS.c.kind, "todo")) |> where(lt(ITEMS.c.seen_at, cutoff)) |> where(lt(ITEMS.c.time, cutoff))))
}

/// What was read for item `id`: its article's text or its discussion,
/// as `kind` says, kept as `{ value, fetched_at }`, or `()`.
share fn load_reading(connection: Any, id: String, kind: String) -> StoredReading | () = match one(sqlite_repo(connection), from(READINGS) |> where(eq(READINGS.c.id, id)) |> where(eq(READINGS.c.kind, kind))) {
    Ok(row) if row != () => match json.parse(row.data) {
        Ok(value) => { value: value, fetched_at: row.fetched_at },
        _ => (),
    },
    _ => (),
}

/// Keep what was read for item `id`, fetched at `now`.
share fn save_reading(connection: Any, id: String, kind: String, value: Any, now: Int) -> Result<Int, String> =
    keep_row(connection, READINGS, #{ "id": id, "kind": kind, "data": unwrap(json.stringify(value)), "fetched_at": now }, ["id", "kind"])

/// Drop what was read more than `keep_days` ago, but for what is saved. `Ok(count dropped)`.
share fn prune_readings(connection: Any, now: Int, keep_days: Int = KEEP_READINGS_DAYS) -> Result<Int, String> = {
    let saved = from(ITEMS) |> select([ITEMS.c.id]) |> where(eq(ITEMS.c.state, "saved"))
    let old = from(READINGS) |> where(lt(READINGS.c.fetched_at, now - keep_days * SECONDS_A_DAY)) |> where(not_(in_subquery(READINGS.c.id, saved)))
    written(connection, (repo) => delete_all(repo, old))
}

/// The Hacker News lists kept: a map of tab name to `{ ids, fetched_at }`.
share fn load_lists(connection: Any) -> Map<String, StoredList> = {
    let rows = unwrap_or(all_rows(sqlite_repo(connection), from(LISTS)), [])
    fold(rows, #{}, (lists, row) => map_set(lists, row.name, { ids: unwrap_or(json.parse(row.ids), []), fetched_at: row.fetched_at }))
}

/// Keep a list of ids under `name`.
share fn save_list(connection: Any, name: String, ids: [Int], fetched_at: Int) -> Result<Int, String> =
    keep_row(connection, LISTS, #{ "name": name, "ids": unwrap(json.stringify(ids)), "fetched_at": fetched_at }, ["name"])

/// The feeds followed, in the order they were added.
share fn load_feeds(connection: Any) -> [StoredFeed] =
    unwrap_or(all_rows(sqlite_repo(connection), from(FEEDS) |> order_by([asc(FEEDS.c.position), asc(FEEDS.c.url)])), [])
        |> map(feed_from_row)

/// Add or update a feed; one added keeps its place at the end.
share fn save_feed(connection: Any, feed: StoredFeed) -> Result<Int, String> = written(connection, (repo) => put_feed(repo, feed))

/// Keep what a refresh brought: the feeds brought up to date and their
/// entries, all of it or nothing. A feed kept with its new ETag and
/// without the entries would answer "not changed" from then on, and they
/// would never come.
share fn save_refresh(connection: Any, feeds: [StoredFeed], items: [Item]) -> Result<Int, String> = written(connection, (repo) => {
    for feed in feeds { put_feed(repo, feed)? }
    put_items(repo, items)
})

// The update comes first, so the transaction begins with a write: asking
// for the last position first had it refused whenever another ohmen wrote
// in between.
fn put_feed(repo: Repo, feed: StoredFeed) -> Result<Int, OrmError> = {
    let fields = #{
        "title": feed.title, "folder": feed.folder, "kind": feed.kind, "etag": feed.etag, "last_modified": feed.last_modified,
        "fetched_at": feed.fetched_at, "failures": feed.failures, "error": feed.error, "next_at": feed.next_at,
    }
    let known = update_all(repo, from(FEEDS) |> where(eq(FEEDS.c.url, feed.url)), fields)?
    if known > 0 => return Ok(1)
    let last = one(repo, from(FEEDS) |> select([as_alias(max_col(FEEDS.c.position), "position")]))?
    put_row(repo, FEEDS, #{ ...fields, "url": feed.url, "position": (last.position ?? 0) + 1 }, ["url"])?
    Ok(1)
}

/// Stop following a feed; its entries go with it unless saved.
share fn remove_feed(connection: Any, url: String) -> Result<Int, String> = written(connection, (repo) => {
    delete_all(repo, from(FEEDS) |> where(eq(FEEDS.c.url, url)))?
    let entries = from(ITEMS) |> where(in_list(ITEMS.c.kind, ["feed", "headline"])) |> where(neq(ITEMS.c.state, "saved")) |> where(like(ITEMS.c.id, `feed:${url}#%`))
    delete_all(repo, entries)
})

/// A feed record with every field given a value.
share fn new_stored_feed(fields: Map) -> StoredFeed = {
    url: "", title: "", folder: "", kind: "feed", etag: "", last_modified: "",
    fetched_at: 0, failures: 0, error: "", next_at: 0, ...fields,
}

/// The quotes kept: a map of symbol to the quote as it was saved.
share fn load_quotes(connection: Any) -> Map<String, Quote> = {
    let rows = unwrap_or(all_rows(sqlite_repo(connection), from(QUOTES)), [])
    fold(rows, #{}, (quotes, row) => match json.parse(row.data) {
        Ok(quote) => map_set(quotes, row.symbol, quote),
        Err(_) => quotes,
    })
}

/// Keep a quote under its symbol.
share fn save_quote(connection: Any, quote: Quote) -> Result<Int, String> =
    keep_row(connection, QUOTES, #{ "symbol": quote.symbol, "data": unwrap(json.stringify(quote)), "fetched_at": quote.fetched_at ?? 0 }, ["symbol"])

/// What is kept of one kind for a symbol's page, or `()`.
share fn load_market_data(connection: Any, kind: String, symbol: String) -> KeptData | () =
    match one(sqlite_repo(connection), from(MARKET_DATA) |> where(eq(MARKET_DATA.c.symbol, symbol)) |> where(eq(MARKET_DATA.c.kind, kind))) {
        Ok(row) if row != () => match json.parse(row.data) {
            Ok(value) => { kind: kind, symbol: symbol, value: value, fetched_at: row.fetched_at, problem: "" },
            Err(_) => (),
        },
        _ => (),
    }

/// Keep what was fetched for a symbol's page, over what was there.
share fn save_market_data(connection: Any, kept: KeptData) -> Result<Int, String> =
    keep_row(connection, MARKET_DATA, #{ "symbol": kept.symbol, "kind": kept.kind, "data": unwrap(json.stringify(kept.value)), "fetched_at": kept.fetched_at }, ["symbol", "kind"])

/// Drop a symbol's data nobody has fetched again in `keep_days`.
/// `Ok(count dropped)`.
share fn prune_market_data(connection: Any, now: Int, keep_days: Int = KEEP_MARKET_DATA_DAYS) -> Result<Int, String> =
    written(connection, (repo) => delete_all(repo, from(MARKET_DATA) |> where(lt(MARKET_DATA.c.fetched_at, now - keep_days * SECONDS_A_DAY))))

/// A number that is another one once another program has written to the
/// store: `ohmen add` or an agent, never this connection.
share fn outside_writes(connection: Any) -> Int = match db.query(connection, "PRAGMA data_version") {
    Ok(rows) if len(rows) > 0 => rows[0].data_version,
    _ => 0,
}

/// The to-dos, oldest first.
share fn load_todos(connection: Any) -> [Todo] =
    unwrap_or(all_rows(sqlite_repo(connection), from(TODOS) |> order_by([asc(TODOS.c.created_at), asc(TODOS.c.id)])), [])
        |> map(todo_from_row)

/// Add or replace a to-do.
share fn save_todo(connection: Any, todo: Todo) -> Result<Int, String> = keep_row(connection, TODOS, #{
    "id": todo.id, "title": todo.title, "due": todo.due, "priority": todo.priority, "tags": unwrap(json.stringify(todo.tags)),
    "created_at": todo.created_at, "done_at": todo.done_at, "link": todo.link, "url": todo.url, "notes": unwrap(json.stringify(todo.notes)),
    "repeat": todo.repeat ?? "",
}, ["id"])

/// Delete a to-do.
share fn delete_todo(connection: Any, id: String) -> Result<Int, String> =
    written(connection, (repo) => delete_all(repo, from(TODOS) |> where(eq(TODOS.c.id, id))))

/// A setting kept under `key`, read back as the value it was, or `()`.
share fn load_meta(connection: Any, key: String) -> Any = match one(sqlite_repo(connection), from(META) |> where(eq(META.c.key, key))) {
    Ok(row) if row != () => unwrap_or(json.parse(row.value), ()),
    _ => (),
}

/// Keep `value` (anything JSON can say) under `key`.
share fn save_meta(connection: Any, key: String, value: Any) -> Result<Int, String> =
    keep_row(connection, META, #{ "key": key, "value": unwrap(json.stringify(value)) }, ["key"])

fn item_row(item: Item) -> Map = #{
    "id": item.id, "kind": item.kind, "title": item.title, "url": item.url, "source": item.source, "folder": item.folder,
    "time": item.time, "score": item.score, "comments": item.comments, "state": item.state, "seen_at": item.seen_at,
    "author": item.author, "summary": item.summary,
}

fn item_from_row(row: Any) -> Item = new_item({
    id: row.id, kind: row.kind, title: row.title, url: row.url, source: row.source, folder: row.folder,
    time: row.time, score: row.score, comments: row.comments, state: row.state, seen_at: row.seen_at,
    author: row.author, summary: row.summary,
})

fn feed_from_row(row: Any) -> StoredFeed = new_stored_feed({
    url: row.url, title: row.title, folder: row.folder, kind: row.kind, etag: row.etag, last_modified: row.last_modified,
    fetched_at: row.fetched_at, failures: row.failures, error: row.error, next_at: row.next_at,
})

fn todo_from_row(row: Any) -> Todo = {
    id: row.id, title: row.title, due: row.due, priority: row.priority, tags: unwrap_or(json.parse(row.tags), []),
    created_at: row.created_at, done_at: row.done_at, link: row.link, url: row.url, notes: unwrap_or(json.parse(row.notes), []), repeat: row.repeat,
}
