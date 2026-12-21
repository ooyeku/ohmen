//! tables: the store's tables as orm schemas, which core/store.ol reads
//! and writes through. The migrations in core/store.ol are what makes the
//! tables; a change to one is a new migration and the same change here
//! (tests/store_test.ol checks the two agree).
//!
//! Values kept as JSON are text here. The store parses each on its own,
//! so one that cannot be read never hides the rows beside it.

use orm { define_table, col_int, col_text }

/// The items: stories, posts, papers and headlines, with the reader's state.
share let ITEMS = define_table({
    table: "items",
    columns: {
        id: col_text({ pk: true }),
        kind: col_text({ not_null: true }),
        title: col_text({ not_null: true }),
        url: col_text({ not_null: true }),
        source: col_text({ not_null: true }),
        folder: col_text({ not_null: true }),
        time: col_int({ not_null: true }),
        score: col_int({ not_null: true }),
        comments: col_int({ not_null: true }),
        state: col_text({ not_null: true }),
        seen_at: col_int({ not_null: true }),
        author: col_text({ not_null: true }),
        summary: col_text({ not_null: true }),
    },
})

/// The Hacker News lists, `ids` a JSON list in rank order.
share let LISTS = define_table({
    table: "lists",
    columns: {
        name: col_text({ pk: true }),
        ids: col_text({ not_null: true }),
        fetched_at: col_int({ not_null: true }),
    },
})

/// The feeds followed, `position` the order they were added in.
share let FEEDS = define_table({
    table: "feeds",
    columns: {
        url: col_text({ pk: true }),
        title: col_text({ not_null: true }),
        folder: col_text({ not_null: true }),
        kind: col_text({ not_null: true }),
        etag: col_text({ not_null: true }),
        last_modified: col_text({ not_null: true }),
        fetched_at: col_int({ not_null: true }),
        failures: col_int({ not_null: true }),
        error: col_text({ not_null: true }),
        next_at: col_int({ not_null: true }),
        position: col_int({ not_null: true }),
    },
})

/// The last quote of each symbol, `data` its JSON.
share let QUOTES = define_table({
    table: "quotes",
    columns: {
        symbol: col_text({ pk: true }),
        data: col_text({ not_null: true }),
        fetched_at: col_int({ not_null: true }),
    },
})

/// The to-dos, `tags` and `notes` JSON lists.
share let TODOS = define_table({
    table: "todos",
    columns: {
        id: col_text({ pk: true }),
        title: col_text({ not_null: true }),
        due: col_text({ not_null: true }),
        priority: col_text({ not_null: true }),
        tags: col_text({ not_null: true }),
        created_at: col_int({ not_null: true }),
        done_at: col_int({ not_null: true }),
        link: col_text({ not_null: true }),
        url: col_text({ not_null: true }),
        notes: col_text({ not_null: true, default: "[]" }),
        repeat: col_text({ not_null: true, default: "" }),
    },
})

/// The settings, `value` JSON.
share let META = define_table({
    table: "meta",
    columns: {
        key: col_text({ pk: true }),
        value: col_text({ not_null: true }),
    },
})

/// Articles and discussions read, one of each kind for an item: the key is
/// `id` with `kind`.
share let READINGS = define_table({
    table: "readings",
    columns: {
        id: col_text({ pk: true }),
        kind: col_text({ pk: true }),
        data: col_text({ not_null: true }),
        fetched_at: col_int({ not_null: true }),
    },
})

/// What a symbol's page shows, one of each kind: the key is `symbol` with
/// `kind`.
share let MARKET_DATA = define_table({
    table: "market_data",
    columns: {
        symbol: col_text({ pk: true }),
        kind: col_text({ pk: true }),
        data: col_text({ not_null: true }),
        fetched_at: col_int({ not_null: true }),
    },
})

/// Every table declared here.
share let TABLES = [ITEMS, LISTS, FEEDS, QUOTES, TODOS, META, READINGS, MARKET_DATA]
