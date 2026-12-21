//! notes: the notebook's notes, each a Markdown file of its own: the
//! title as the first heading, the text under it, and above them, only
//! when there is something to say there, a few lines between `---` marks
//! (pinned, what the note is about). Lines another program wrote there
//! are kept. Here is the note, its file's text both ways, the order,
//! the search and the names; core/note_files.ol reads and writes them.
//! Pure.

use core.times { parse_feed_time, local_fields }

/// A note. `file` is its name in the notes folder, `""` until it is
/// first written; `edited_at` and `created_at` are moments in seconds,
/// `modified_ms` and `size` what the file said when it was last read or
/// written. `link` is what it is about: `symbol:AAPL`, `topic:Chips`,
/// `item:` and a story's id, or `""`; `url` that story's page; `about`
/// the moment it is about, 0 for none, and `price` a symbol's then.
/// `extra` holds the lines between the marks that are not ohmen's.
share type Note = {
    id: String,
    file: String,
    title: String,
    body: String,
    is_pinned: Bool,
    link: String,
    url: String,
    about: Int,
    price: Float,
    extra: String,
    created_at: Int,
    edited_at: Int,
    modified_ms: Int,
    size: Int,
}

/// The ending of a note's file.
share let NOTE_ENDING = ".md"

/// What a note is called with nothing written in it.
share let UNTITLED = "Untitled"

let MARK = "---"
let MOST_SLUG_LETTERS = 60
let MOST_TITLE_LETTERS = 80

/// A note with every field given a value.
share fn new_note(fields: Map) -> Note = {
    id: "", file: "", title: "", body: "", is_pinned: false, link: "", url: "", about: 0, price: 0.0,
    extra: "", created_at: 0, edited_at: 0, modified_ms: 0, size: 0, ...fields,
}

// ── the file ────────────────────────────────────────────────────────

/// A note as its file's text.
share fn note_text(note: Note) -> String = {
    let lines = facts_of(note)
    let head = if len(lines) == 0 => "" else => str.join([MARK] + lines + [MARK, ""], "\n")
    let heading = "# " + title_of(note) + "\n"
    head + heading + (if note.body == "" => "" else => "\n" + note.body + "\n")
}

// The lines between the marks: what differs from a plain note.
fn facts_of(note: Note) -> [String] = {
    let pinned = if note.is_pinned => ["pinned: true"] else => []
    let link = if note.link == "" => [] else => ["link: " + note.link]
    let url = if note.url == "" => [] else => ["url: " + note.url]
    let about = if note.about == 0 => [] else => ["about: " + moment_text(note.about)]
    let price = if note.price == 0.0 => [] else => ["price: " + show(note.price)]
    pinned + link + url + about + price + (if note.extra == "" => [] else => str.split(note.extra, "\n"))
}

/// `note` with what the text of its file says. A file with no heading is
/// called what its name says.
share fn with_text(note: Note, text: String) -> Note = {
    let plain = str.replace(text, "\r\n", "\n")
    let (facts, page) = split_facts(plain)
    let own = fold(facts, #{}, (all, line) => {
        let (name, value) = fact_of(line)
        if contains(OWN_FACTS, name) => map_set(all, name, value) else => all
    })
    let others = filter(facts, (line) => !contains(OWN_FACTS, fact_of(line)[0]))
    let named_title = first(filter(map(others, fact_of), (fact) => fact[0] == "title" && fact[1] != ""))
    let (heading, body) = split_heading(page)
    let is_titled_by_fact = heading == () && named_title != ()
    {
        ...note,
        title: heading ?? (named_title ?? ("", name_without_ending(note.file)))[1],
        body: body,
        is_pinned: own.pinned == "true",
        link: own.link ?? "",
        url: own.url ?? "",
        about: parse_feed_time(own.about ?? "") ?? 0,
        price: unwrap_or(str.parse_float(own.price ?? ""), 0.0),
        // a title named there becomes the heading
        extra: str.join(if is_titled_by_fact => filter(others, (line) => fact_of(line)[0] != "title") else => others, "\n"),
    }
}

let OWN_FACTS = ["pinned", "link", "url", "about", "price"]

// The lines between the marks at the top, and the text after them.
fn split_facts(text: String) -> ([String], String) = {
    let lines = str.split(text, "\n")
    if first(lines) != MARK => return ([], text)
    let closing = first(filter(1..len(lines), (index) => str.trim_end(lines[index]) == MARK))
    if closing == () => ([], text) else => (skip(take(lines, closing), 1), str.join(skip(lines, closing + 1), "\n"))
}

// `name: value`; a line that is none has no name.
fn fact_of(line: String) -> (String, String) = {
    let parts = str.split(line, ":")
    if len(parts) < 2 || str.starts_with(line, " ") => ("", "")
    else => (str.trim(parts[0]), unquoted(str.trim(str.join(skip(parts, 1), ":"))))
}

fn unquoted(value: String) -> String = {
    let length = str.length(value)
    if length >= 2 && str.starts_with(value, "\"") && str.ends_with(value, "\"") => str.substring(value, 1, length - 1) else => value
}

// The heading that starts a page, `()` when it starts with none, and
// what is under it, without the blank line between and the last line's
// end: what `note_text` puts around them.
fn split_heading(page: String) -> (String | (), String) = {
    let lines = str.split(page, "\n")
    let at = first(filter(0..len(lines), (index) => str.trim(lines[index]) != ""))
    if at == () || !str.starts_with(lines[at], "# ") => return ((), without_last_end(page))
    let under = skip(lines, at + 1)
    let body = if len(under) > 1 && str.trim(under[0]) == "" => skip(under, 1) else => under
    (str.trim(str.substring(lines[at], 2, str.length(lines[at]))), without_last_end(str.join(body, "\n")))
}

fn without_last_end(text: String) -> String = if str.ends_with(text, "\n") => str.substring(text, 0, str.length(text) - 1) else => text

/// A moment as 2026-12-18T09:05:00Z.
share fn moment_text(moment: Int) -> String = {
    let fields = local_fields(moment, 0)
    let two = (number) => str.pad_start(to_string(number), 2, "0")
    `${fields.year}-${two(fields.month)}-${two(fields.day)}T${two(fields.hour)}:${two(fields.minute)}:${two(moment % 60)}Z`
}

// ── names ───────────────────────────────────────────────────────────

/// What a note is called: its title, else the start of its first line.
share fn title_of(note: Note) -> String = {
    if str.trim(note.title) != "" => return str.trim(note.title)
    let line = first_line_of(note)
    if line == "" => UNTITLED else => short_title(line)
}

/// `words` as a title: whole, or cut at a word.
share fn short_title(words: String) -> String = {
    if str.length(words) <= MOST_TITLE_LETTERS => return words
    let cut = str.substring(words, 0, MOST_TITLE_LETTERS - 1)
    let whole_words = str.split(cut, " ")
    let kept = if len(whole_words) < 2 => cut else => str.join(take(whole_words, len(whole_words) - 1), " ")
    kept + "…"
}

/// The first line of a note's text with words on it, without Markdown's
/// marks at its start.
share fn first_line_of(note: Note) -> String = {
    let line = first(filter(str.split(note.body, "\n"), (each) => str.trim(each) != "")) ?? ""
    str.trim(unwrap_or(re.replace("^\\s*(#+|[-*+]( \\[[ xX]\\])?|>|\\d+\\.)\\s+", line, ""), line))
}

/// Is there nothing in it?
share fn is_blank(note: Note) -> Bool = str.trim(note.title) == "" && str.trim(note.body) == ""

/// The words in a note's text; a list's dashes are none.
share fn word_count(note: Note) -> Int = len(unwrap_or(re.find_all("\\S*[\\p{L}\\p{N}]\\S*", note.body), []))

/// The file name for a title that none of `taken` has: its words in
/// lower case with dashes between, and a number when another note has it.
share fn file_name_for(title: String, taken: [String]) -> String = {
    let words = str.words(unwrap_or(re.replace("[^\\p{L}\\p{N}]+", str.to_lower(title), " "), ""))
    let whole = str.join(words, "-")
    let cut = str.trim_end(str.substring(whole, 0, min(str.length(whole), MOST_SLUG_LETTERS)))
    let slug = if cut == "" => "note" else if str.ends_with(cut, "-") => str.substring(cut, 0, str.length(cut) - 1) else => cut
    let lowered = map(taken, str.to_lower)
    let mut number = 1
    let mut name = slug + NOTE_ENDING
    while contains(lowered, name) {
        number = number + 1
        name = `${slug}-${number}${NOTE_ENDING}`
    }
    name
}

/// A file's name without its ending.
share fn name_without_ending(file: String) -> String =
    if str.ends_with(str.to_lower(file), NOTE_ENDING) => str.substring(file, 0, str.length(file) - str.length(NOTE_ENDING)) else => file

// ── the list ────────────────────────────────────────────────────────

/// Notes in the notebook's order: the pinned ones, then the rest, each
/// the last edited first.
share fn in_order(notes: [Note]) -> [Note] = {
    let newest_first = col.sort_by(notes, (note) => 0 - note.edited_at)
    filter(newest_first, (note) => note.is_pinned) + filter(newest_first, (note) => !note.is_pinned)
}

/// Does a note hold every one of the words typed, in its title or text?
share fn holds_words(note: Note, typed: String) -> Bool = {
    let wanted = str.words(str.to_lower(typed))
    if len(wanted) == 0 => return true
    let text = str.to_lower(note.title + "\n" + note.body + "\n" + note.link)
    all(wanted, (word) => str.contains(text, word))
}

/// The note with this id, or `()`.
share fn note_with_id(notes: [Note], id: String | ()) -> Note | () = first(filter(notes, (note) => note.id == id))

/// `notes` with one put in, over the one with its id.
share fn with_note(notes: [Note], note: Note) -> [Note] =
    if any(notes, (each) => each.id == note.id) => map(notes, (each) => if each.id == note.id => note else => each) else => notes + [note]

/// The notes about one thing (`symbol:AAPL`), the newest moment first.
share fn notes_about(notes: [Note], link: String) -> [Note] = col.sort_by(filter(notes, (note) => note.link == link), (note) => 0 - moment_of_note(note))

/// The moment a note is about, else when it was made.
share fn moment_of_note(note: Note) -> Int = if note.about > 0 => note.about else => note.created_at

/// What a link is to: its kind (`symbol`, `topic`, `item`) and its name.
share fn link_parts(link: String) -> (String, String) = {
    let parts = str.split(link, ":")
    if len(parts) < 2 => ("", "") else => (parts[0], str.join(skip(parts, 1), ":"))
}

// ── the notes from before the notebook ──────────────────────────────

/// What was kept on symbols and topics before there was a notebook, as
/// notes: the words the title (its start when they are long, the whole
/// the text), the day and the price kept. Each has an id its words give,
/// so the same one is never made twice.
share fn notes_from_before(symbol_notes: Map, topic_notes: Map) -> [Note] = {
    let of = (kind, all) => flatten(map(sort(map_keys(all)), (name) => map(all[name], (old) => {
        let words = str.trim(old.words)
        let title = short_title(words)
        new_note({
            id: `note:before:${kind}:${name}:${old.time}:${words}`, title: title, body: if title == words => "" else => words,
            link: kind + ":" + name, about: old.time, price: old.price ?? 0.0, created_at: old.time, edited_at: old.time,
        })
    })))
    of("symbol", symbol_notes) + of("topic", topic_notes)
}
