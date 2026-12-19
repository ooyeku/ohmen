//! search: finding anything ohmen holds from one line. A query may start
//! with a scope (`hn:`, `feed:`, `todo:`, `$` for a symbol). The store's
//! FTS5 trigram index finds the candidates that share any three letters
//! with the query (core/store.ol); this module ranks them word by word
//! (a word that starts with the query's, holds it, or is a typo from
//! it) and marks what matched.

/// What the query asks for: a scope, or `()` for everything, and the
/// words to find.
share type SearchQuery = { scope: String | (), words: String }

/// Something that can be found: its kind ("hn", "feed", "headline",
/// "todo", "symbol", or a "view" or "topic" of the program), the id it opens by, its title, the other words it
/// is found by (its source, author, a symbol's name), its state
/// ("saved" or not) and when it is from (seconds, 0 for never).
share type Candidate = { kind: String, ref: String, title: String, words: String, state: String, time: Int }

/// A candidate that matched: how well, and the title's matching runs as
/// (start, end) character offsets.
share type Found = { candidate: Candidate, score: Float, lit: [(Int, Int)] }

/// The scopes a query may start with, and the kinds each covers.
share let SEARCH_SCOPES = #{
    "hn:": ["hn"],
    "feed:": ["feed", "headline"],
    "todo:": ["todo"],
    "note:": ["note"],
    "$": ["symbol"],
}

/// The query's scope and words.
share fn parse_search(text: String) -> SearchQuery = {
    let trimmed = str.trim_start(text)
    let lowered = str.to_lower(trimmed)
    for prefix in map_keys(SEARCH_SCOPES) {
        if str.starts_with(lowered, prefix) => return { scope: prefix, words: str.trim(str.substring(trimmed, str.length(prefix), str.length(trimmed))) }
    }
    { scope: (), words: str.trim(trimmed) }
}

/// Whether a candidate of `kind` is in the query's scope.
share fn in_scope(query: SearchQuery, kind: String) -> Bool =
    query.scope == () || contains(SEARCH_SCOPES[query.scope] ?? [], kind)

/// The text's trigrams, lowered: each word's runs of three letters. A
/// word of one or two letters is kept whole.
share fn trigrams_of(text: String) -> [String] = col.unique(flatten(map(str.words(str.to_lower(text)), (word) => {
    let characters = str.chars(word)
    if len(characters) < 3 => [word]
    else => map(0..(len(characters) - 2), (index) => characters[index] + characters[index + 1] + characters[index + 2])
})))

/// The FTS5 query that finds candidates for `words`: any of its trigrams,
/// quoted, so a typo still finds; `()` when it has none (one or two
/// letters), and the store looks by prefix instead.
share fn fts_expression(words: String) -> String | () = {
    let runs = filter(trigrams_of(words), (run) => str.length(run) == 3)
    if len(runs) == 0 => () else => str.join(map(runs, (run) => "\"" + str.replace(run, "\"", "\"\"") + "\""), " OR ")
}

/// How well `candidate` matches `words`: 0.0 when it doesn't. Every
/// word of the query must match a word of the title (or of its other
/// words): where a word starts, 1; inside one, 0.8; one typo off (two
/// for a long word), 0.6; in the other words only, 0.5. The share is
/// the mean, with a point more when the title holds the query as typed.
share fn match_score(candidate: Candidate, words: String) -> Float = {
    // split as a title is, so "to-dos" finds To-dos
    let split_words = words_of(words)
    let wanted = if len(split_words) > 0 => split_words else => str.words(str.to_lower(words))
    if len(wanted) == 0 => return 1.0
    let title_words = words_of(candidate.title)
    let other_words = str.words(str.to_lower(candidate.words))
    let scores = map(wanted, (word) => max(best_word_match(word, title_words), 0.5 * best_word_match(word, other_words)))
    if any(scores, (score) => score == 0.0) => return 0.0
    let typed = str.to_lower(str.trim(words))
    let whole = if str.contains(str.to_lower(candidate.title), typed) => 1.0 else => 0.0
    sum(scores) / to_float(len(scores)) + whole
}

// How well one query word matches the best of `words`: typos are
// looked for only when no word starts with it or holds it.
fn best_word_match(wanted: String, words: [String]) -> Float = {
    let exact = fold(words, 0.0, (best, word) => max(best, word_match(wanted, word)))
    if exact > 0.0 || str.length(wanted) < 4 => exact
    else if any(words, (word) => is_typo_of(wanted, word)) => 0.6
    else => 0.0
}

fn word_match(wanted: String, word: String) -> Float =
    if str.starts_with(word, wanted) => 1.0
    else if str.length(wanted) >= 3 && str.contains(word, wanted) => 0.8
    else => 0.0

// One edit off (a letter changed, added, dropped or two swapped), or
// two for a word of seven letters or more; a word still being typed is
// held against the start of the longer word.
fn is_typo_of(wanted: String, word: String) -> Bool = {
    let size = str.length(wanted)
    if size < 4 || str.length(word) < size - 2 => return false
    let allowed = if size >= 7 => 2 else => 1
    // most words share too few letters to be near: skip the edit count
    let shared = len(filter(str.chars(wanted), (character) => str.contains(word, character)))
    if shared < size - allowed => return false
    let start = str.substring(word, 0, min(str.length(word), size))
    edit_distance(wanted, start) <= allowed || (str.length(word) <= size + allowed && edit_distance(wanted, word) <= allowed)
}

/// The edits from `first_text` to `second_text`: a letter changed,
/// added or dropped, or two neighbours swapped, each one edit.
share fn edit_distance(first_text: String, second_text: String) -> Int = {
    let a = str.chars(first_text)
    let b = str.chars(second_text)
    // two rows back are enough: the one above, and the one above that
    // for a swap
    let mut before = []
    let mut above = map(0..(len(b) + 1), (index) => index)
    for row_index in 1..(len(a) + 1) {
        let mut current = [row_index]
        for column_index in 1..(len(b) + 1) {
            let cost = if a[row_index - 1] == b[column_index - 1] => 0 else => 1
            let mut best = min(min(above[column_index] + 1, current[column_index - 1] + 1), above[column_index - 1] + cost)
            if row_index > 1 && column_index > 1 && a[row_index - 1] == b[column_index - 2] && a[row_index - 2] == b[column_index - 1] => {
                best = min(best, before[column_index - 2] + 1)
            }
            current = current + [best]
        }
        before = above
        above = current
    }
    above[len(b)]
}

// The title's words, lowered, each with where it starts.
share type WordSpan = { word: String, start: Int }

fn word_spans(title: String) -> [WordSpan] = {
    let characters = str.chars(str.to_lower(title))
    let mut spans = []
    let mut current = ""
    let mut start = 0
    for (index, character) in enumerate(characters) {
        if is_word_character(character) => {
            if current == "" => { start = index }
            current = current + character
        } else if current != "" => {
            spans = spans + [{ word: current, start: start }]
            current = ""
        }
    }
    if current != "" => { spans = spans + [{ word: current, start: start }] }
    spans
}

fn is_word_character(character: String) -> Bool = character != " " && !contains(WORD_BREAKS, character)
let WORD_BREAKS = [",", ".", ":", ";", "!", "?", "(", ")", "[", "]", "\"", "'", "/", "-", "|"]

// The title's words, lowered, split where word_spans splits them.
fn words_of(title: String) -> [String] = unwrap_or(re.find_all(WORD_PATTERN, str.to_lower(title)), [])
let WORD_PATTERN = "[^\\s,.:;!?()\\[\\]\"'/|-]+"

/// The runs of `title` the query's words match, as (start, end) offsets
/// in characters: the part of a word it starts or holds, or the whole
/// word a typo is near.
share fn lit_ranges(title: String, words: String) -> [(Int, Int)] = {
    let wanted = str.words(str.to_lower(words))
    let spans = word_spans(title)
    let ranges = flatten(map(spans, (span) => {
        let lit = flatten(map(wanted, (word) =>
            if str.starts_with(span.word, word) => [(span.start, span.start + str.length(word))]
            else if str.length(word) >= 3 && str.contains(span.word, word) => {
                let at = str.index_of(span.word, word)
                [(span.start + at, span.start + at + str.length(word))]
            }
            else if is_typo_of(word, span.word) => [(span.start, span.start + min(str.length(span.word), max(str.length(word), 1)))]
            else => []))
        take(col.sort_by(lit, (range) => range[0] - range[1]), 1)
    }))
    col.sort_by(ranges, (range) => range[0])
}

/// The candidates that match `query`, best first (the newer first among
/// equals), at most `limit`.
share fn ranked(candidates: [Candidate], query: SearchQuery, limit: Int) -> [Found] = {
    let scored = flatten(map(filter(candidates, (candidate) => in_scope(query, candidate.kind)), (candidate) => {
        let score = match_score(candidate, query.words)
        if score == 0.0 => [] else => [{ candidate: candidate, score: score, lit: [] }]
    }))
    let best = take(col.sort_by(scored, (found) => (0.0 - found.score, 0 - found.candidate.time)), limit)
    map(best, (found) => { ...found, lit: lit_ranges(found.candidate.title, query.words) })
}

/// The kinds in the order the results show them, each with its heading.
share let SEARCH_GROUPS = [
    ("view", "Go to"),
    ("topic", "Topics"),
    ("note", "Notes"),
    ("saved", "Saved"),
    ("hn", "Hacker News"),
    ("feed", "Feeds"),
    ("headline", "Headlines"),
    ("todo", "To-dos"),
    ("symbol", "Symbols"),
]

/// The group a found thing shows under: saved things together, the rest
/// by kind.
share fn group_of(found: Found) -> String = if found.candidate.state == "saved" => "saved" else => found.candidate.kind

/// The found things grouped in SEARCH_GROUPS' order, at most
/// `per_group` in each, the groups' order kept within.
share fn grouped(found: [Found], per_group: Int) -> [(String, [Found])] = flatten(map(SEARCH_GROUPS, ((group, heading)) => {
    let members = take(filter(found, (each) => group_of(each) == group), per_group)
    if len(members) == 0 => [] else => [(heading, members)]
}))
