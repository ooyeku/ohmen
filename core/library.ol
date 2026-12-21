//! library: what is kept about a saved item beside the item itself: its
//! tags, the passages highlighted with their notes, how many words its
//! article has and when it was finished. Also the Markdown that saved
//! things and topics are written as. Pure.

use core.item { Item }
use core.html { Document, document_lines, READING_MEASURE }
use core.times { day_number_to_date, local_day_number }
use core.topics { Topic, TopicNote }
use core.notes { Note, title_of, moment_of_note }

/// A passage highlighted, when, and the note on it (`""` for none).
share type Highlight = { time: Int, text: String, words: String }

/// What is kept about an item. `word_count` is `()` until its article was
/// counted, and `finished_at` 0 until it was read to the end.
share type LibraryEntry = { tags: [String], highlights: [Highlight], word_count: Int | (), finished_at: Int, saved_at: Int }

share let NEW_ENTRY: LibraryEntry = { tags: [], highlights: [], word_count: (), finished_at: 0, saved_at: 0 }

// How fast most people read prose on a screen.
let WORDS_A_MINUTE = 230

/// What is kept about `id`.
share fn entry_of(library: Map<String, LibraryEntry>, id: String) -> LibraryEntry = { ...NEW_ENTRY, ...(library[id] ?? {}) }

/// When an item was saved; one saved before that was kept, when it came
/// out.
share fn saved_moment(entry: LibraryEntry, item: Item) -> Int = if entry.saved_at == 0 => item.time else => entry.saved_at

/// The words of an article.
share fn count_words(document: Document) -> Int = fold(document_lines(document, READING_MEASURE), 0, (total, line) => total + len(str.words(line.text)))

/// The minutes an article takes, or `()` when it was not counted.
share fn reading_minutes(entry: LibraryEntry) -> Int | () = if entry.word_count == () || entry.word_count == 0 => () else => max(1, (entry.word_count + WORDS_A_MINUTE / 2) / WORDS_A_MINUTE)

/// The paragraphs of a page's lines: each the first line and the line
/// after its last, blank lines parting them, and a comment from the next.
share fn paragraphs_of(lines: [Any]) -> [(Int, Int)] = {
    let mut paragraphs = []
    let mut start = ()
    for (index, line) in enumerate(lines) {
        let is_break = str.trim(line.text) == "" || line.is_header
        let is_next_comment = index > 0 && line.comment != lines[index - 1].comment
        if start != () && (is_break || is_next_comment) => {
            paragraphs = paragraphs + [(start, index)]
            start = ()
        }
        if start == () && !is_break => { start = index }
    }
    if start == () => paragraphs else => paragraphs + [(start, len(lines))]
}

/// A paragraph's words on one line, whatever width they were laid out at.
share fn paragraph_text(lines: [Any], paragraph: (Int, Int)) -> String = str.join(str.words(str.join(map(paragraph[0]..paragraph[1], (index) => lines[index].text), " ")), " ")

// ── Markdown ────────────────────────────────────────────────────────

fn date_of(moment: Int, offset: Int) -> String = day_number_to_date(local_day_number(moment, offset))

// Brackets in a title would end the link early.
fn linked(item: Item) -> String = {
    let title = str.replace(str.replace(item.title, "[", "("), "]", ")")
    if item.url == "" => title else => `[${title}](${item.url})`
}

fn item_lines(item: Item, entry: LibraryEntry, offset: Int) -> [String] = {
    let tags = str.join(map(entry.tags, (tag) => " #" + tag), "")
    let passages = flatten(map(entry.highlights, (highlight) => ["  > " + highlight.text] + (if highlight.words == "" => [""] else => ["", "  " + highlight.words, ""])))
    [`- ${linked(item)}, ${item.source}, ${date_of(item.time, offset)}${tags}`] + passages
}

/// Saved items, each with its tags, highlights and the notes about it,
/// then the notes about symbols and topics, as Markdown. `about` says
/// what a note is about.
share fn saved_markdown(items: [Item], library: Map<String, LibraryEntry>, notes: [Note], about: (Note) -> String, offset: Int) -> String = {
    let on_item = (item) => filter(notes, (note) => note.link == "item:" + item.id)
    let note_lines = (note) => [`  - ${title_of(note)}, ${date_of(moment_of_note(note), offset)}`] + (if note.body == "" => [] else => map(str.split(note.body, "\n"), (line) => "    " + line))
    let others = filter(notes, (note) => !str.starts_with(note.link, "item:"))
    let other_lines = flatten(map(others, (note) => [`- ${about(note)}: ${title_of(note)}, ${date_of(moment_of_note(note), offset)}`] + (if note.body == "" => [] else => map(str.split(note.body, "\n"), (line) => "  " + line))))
    let item_part = flatten(map(items, (item) => item_lines(item, entry_of(library, item.id), offset) + flatten(map(on_item(item), note_lines))))
    str.join(["# Saved", ""] + item_part + (if len(other_lines) == 0 => [] else => ["", "## Notes", ""] + other_lines), "\n") + "\n"
}

/// A topic with its notes and the items that mention it, as Markdown.
share fn topic_markdown(topic: Topic, notes: [TopicNote], items: [Item], offset: Int) -> String = {
    let companies = if len(topic.symbols) == 0 => [] else => ["Companies: " + str.join(topic.symbols, ", "), ""]
    let noted = if len(notes) == 0 => [] else => ["## Notes", ""] + map(notes, (note) => `- ${date_of(note.time, offset)}: ${note.words}`) + [""]
    str.join(["# " + topic.name, "", "Words: " + str.join(topic.words, ", "), ""] + companies + noted + ["## Mentions", ""] + map(items, (item) => `- ${linked(item)}, ${item.source}, ${date_of(item.time, offset)}`), "\n") + "\n"
}
