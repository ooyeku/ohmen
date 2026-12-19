//! article_texts: the words inside the articles ohmen has kept, so a
//! topic is found in what a story says as well as in its title. Every
//! article read and every entry's own text goes into a full-text index
//! that keeps the words and not the text, a batch at a time and off the
//! UI turn, and leaves it after KEEP_READINGS_DAYS. Like core/store.ol,
//! every function takes the connection.

use core.html { html_to_plain_text }
use core.store { KEEP_READINGS_DAYS }

let SECONDS_A_DAY = 86400
// Entries read into the index at one go.
let BATCH = 250

// `article_texts` says what is in the index and since when; the index
// itself has only words, under the same number. A word may hold + and #,
// as a topic's may (c++, c#).
let TABLES = [
    "CREATE TABLE IF NOT EXISTS article_texts (number INTEGER PRIMARY KEY, id TEXT NOT NULL, part TEXT NOT NULL, kept_at INTEGER NOT NULL, UNIQUE (id, part))",
    "CREATE VIRTUAL TABLE IF NOT EXISTS article_words USING fts5(words, content = '', contentless_delete = 1, tokenize = \"unicode61 remove_diacritics 0 tokenchars '+#'\")",
]

// What was kept since a moment and is not in the index: an entry's own
// text, then an article's page.
let SUMMARIES_LEFT = "SELECT id, summary AS html, seen_at AS kept_at FROM items WHERE summary != '' AND seen_at >= ? AND id NOT IN (SELECT id FROM article_texts WHERE part = 'summary') LIMIT ?"
let PAGES_LEFT = "SELECT id, data, fetched_at AS kept_at FROM readings WHERE kind = 'article' AND fetched_at >= ? AND id NOT IN (SELECT id FROM article_texts WHERE part = 'page') LIMIT ?"

/// Bring the index up to date at `now`: the next batch in, what is too
/// old out. `Ok(how many went in)`, fewer than a batch when it is done.
share fn index_articles(connection: Any, now: Int) -> Result<Int, String> = {
    for statement in TABLES { db.execute(connection, statement)? }
    let since = now - KEEP_READINGS_DAYS * SECONDS_A_DAY
    let summaries = map(db.query(connection, SUMMARIES_LEFT, [since, BATCH])?, (row) => { id: row.id, part: "summary", kept_at: row.kept_at, words: html_to_plain_text(row.html) })
    let pages = map(db.query(connection, PAGES_LEFT, [since, BATCH])?, (row) => { id: row.id, part: "page", kept_at: row.kept_at, words: page_words(row.data) })
    db.transaction(connection, (inside) => {
        db.execute(inside, "DELETE FROM article_words WHERE rowid IN (SELECT number FROM article_texts WHERE kept_at < ?)", [since])?
        db.execute(inside, "DELETE FROM article_texts WHERE kept_at < ?", [since])?
        for text in summaries + pages {
            db.execute(inside, "INSERT INTO article_texts (id, part, kept_at) VALUES (?, ?, ?)", [text.id, text.part, text.kept_at])?
            db.execute(inside, "INSERT INTO article_words (rowid, words) VALUES (last_insert_rowid(), ?)", [text.words])?
        }
        Ok(())
    })?
    Ok(len(summaries) + len(pages))
}

/// Is a batch of this many the last there is?
share fn is_last_batch(count: Int) -> Bool = count < BATCH

fn page_words(data: String) -> String = match json.parse(data) {
    Ok(value) if value.document != () => str.join(map(value.document.blocks, (block) => block.text), "\n"),
    _ => "",
}

/// The ids of the items whose text holds one of `phrases`, word for word.
share fn items_saying(connection: Any, phrases: [String]) -> [String] = {
    let asked = filter(map(phrases, (phrase) => str.trim(str.replace(phrase, "\"", " "))), (phrase) => phrase != "")
    if len(asked) == 0 => return []
    let expression = str.join(map(asked, (phrase) => "\"" + phrase + "\""), " OR ")
    let rows = db.query(connection, "SELECT DISTINCT article_texts.id AS id FROM article_words JOIN article_texts ON article_texts.number = article_words.rowid WHERE article_words MATCH ?", [expression])
    map(unwrap_or(rows, []), (row) => row.id)
}
