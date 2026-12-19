//! page_topics: g w, the words, phrases and industries you follow. The
//! list has a line a topic; Enter opens its page: mentions a day, the
//! companies of an industry against the S&P 500, what is new since you
//! last looked and your notes. The page's other tab is Saved
//! (tui/page_saved.ol).

use heddle { pad_left, pad_right, truncate, focus, task }
use core.company { next_report }
use core.factors { move_between }
use core.headlines { top_stories, telling_words }
use core.item { Item, age_words }
use core.library { topic_markdown }
use core.providers.quotes { price_words, signed_percent_words }
use core.store { save_meta }
use core.times { day_number_to_date, local_day_number, relative_day_words }
use core.article_texts { index_articles, items_saying, is_last_batch }
use core.topics { company_word, Topic, TopicNote, TOPIC_USAGE, title_text, has_words, names_company, first_words_pattern, all_topics, topic_named, mentions_by_day, parse_industry, industry_to_typed }
use tui.chart_drawing { direction_style }
use tui.common { fetched_value, with_notice, with_undo, store_effect, next_in }
use tui.frame { Span, spans_with_right }
use tui.market_company { page_quarters }
use tui.market_export { write_export }
use tui.market_lists { overview_row }
use tui.market_state { data_of }
use tui.model { Boot, Message, Model, Row, chart_quote, index_of_selection, selected_row, today_of }
use tui.page_saved { saved_rows, saved_row }
use tui.rows { row_content }

/// The page's tabs: each with its name and what it is called.
share let TOPICS_TABS = [("topics", "Topics"), ("saved", "Saved")]

/// What a group of companies is set against.
share let MARKET_INDEX = "^GSPC"

let DAYS_COUNTED = 14
let MOST_STORIES = 12
let MOST_A_SOURCE = 8
let MOST_EARLIER = 20
let MOST_RELATED = 5
let WIDEST_ROW = 120
let SECONDS_A_DAY = 86400
let BLOCKS = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
// Where a topic's kinds of source are listed, in this order.
let SOURCE_KINDS = [("hn", "Hacker News"), ("headline", "Headlines"), ("feed", "Feeds")]

/// The command line's purpose for a topic's note: a new one, or after the
/// colon the place of the one to change.
let TOPIC_NOTE = "topic-note:"
/// Its purpose for an industry being changed: after the colon its name.
let TOPIC_WAS = "topic-was:"

/// Is the command line open for a topic?
share fn is_topic_purpose(purpose: String | ()) -> Bool = purpose != () && (str.starts_with(purpose, TOPIC_NOTE) || str.starts_with(purpose, TOPIC_WAS))

/// What the command line asks for a topic.
share fn topic_prompt(model: Model) -> String = if str.starts_with(model.command_purpose, TOPIC_NOTE) => "Note " else => "Topic "

/// Every topic there is.
share fn topics_of(model: Model) -> [Topic] = all_topics(model.industries, model.keywords)

/// The topic whose page is open, or `()`.
share fn open_topic_of(model: Model) -> Topic | () = if model.topic_name == () => () else => topic_named(topics_of(model), model.topic_name)

// The topic a key acts on: the one open, else the one selected.
fn topic_at(model: Model) -> Topic | () = {
    let row = selected_row(model, "topics")
    open_topic_of(model) ?? (if row == () || row.kind != "topic" => () else => topic_named(topics_of(model), row.text))
}

// ── opening and moving ──────────────────────────────────────────────

/// The page as a place names it: "topics", "saved" or "topic:NAME".
share fn topics_page(model: Model) -> String = if model.topics_tab == "topics" && model.topic_name != () => "topic:" + model.topic_name else => model.topics_tab

/// The page opened where `page` says. A topic's page shows what came
/// since it was last open.
share fn open_topics(boot: Boot, model: Model, page: String) -> (Model, [Map]) = {
    let name = if str.starts_with(page, "topic:") => str.substring(page, 6, str.length(page)) else => ()
    let shown = { ...model, mode: "topics", focus: "topics", topics_tab: if name == () => page else => "topics", topic_name: name, reader: (), command: (), filter: (), page_rows_key: () }
    if name == () || name == model.topic_name && model.mode == "topics" => return (shown, [focus("panel:topics")])
    let looked = map_set(model.topic_looked, name, model.now)
    ({ ...shown, topic_looked: looked, topic_since: model.topic_looked[name] ?? 0 }, [focus("panel:topics")] + store_effect(boot, (store) => save_meta(store, "topic_looked", looked)))
}

/// [ and ]: Topics or Saved.
share fn step_topics_tab(boot: Boot, model: Model, step: Int) -> (Model, [Map]) = open_topics(boot, model, next_in(map(TOPICS_TABS, (tab) => tab[0]), model.topics_tab, step))

/// ← and →: the topic before or after the one open.
share fn step_topic(boot: Boot, model: Model, step: Int) -> (Model, [Map]) =
    if model.topics_tab != "topics" || model.topic_name == () => (model, []) else => open_topics(boot, model, "topic:" + next_in(map(topics_of(model), (topic) => topic.name), model.topic_name, step))

/// The topic the story or the symbol in hand belongs to, or `()`: the one
/// whose words its title has, or whose companies it is one of.
share fn topic_of_this(model: Model) -> Topic | () = {
    let row = if model.mode == "detail" => { kind: "quote", id: model.detail_symbol } else if model.mode == "reader" => { kind: "item", id: model.reader.item_id } else => selected_row(model, model.focus)
    if row == () => return ()
    let item = model.items[row.id] ?? (if model.mode == "reader" => model.reader.item else => ())
    let symbol = if contains(["quote", "company", "alert"], row.kind) => row.id else if row.kind == "filing" => row.text else => ()
    let text = if item == () => "" else => title_text(item.title)
    first(filter(topics_of(model), (topic) => contains(topic.symbols, symbol) || any(topic.words, (words) => has_words(text, words))))
}

/// W: that topic's page.
share fn open_topic_of_this(boot: Boot, model: Model) -> (Model, [Map]) = {
    let topic = topic_of_this(model)
    if topic == () => with_notice(model, "In none of your topics. 7 lists them, and a there adds one") else => open_topics(boot, model, "topic:" + topic.name)
}

// ── adding, changing, dropping ──────────────────────────────────────

/// An industry as typed, kept in place of the one called `was` or of one
/// with its name, and its page opened.
share fn keep_industry(boot: Boot, model: Model, typed: String, was: String = "") -> (Model, [Map]) = match parse_industry(typed) {
    Err(why) => with_notice(model, why),
    Ok(industry) => {
        let replaced = filter([topic_named(model.industries, was), topic_named(model.industries, industry.name)], (topic) => topic != ())
        let industries = filter(model.industries, (topic) => !contains(replaced, topic)) + [industry]
        let remembered = with_undo(model, { kind: "topics", before: topics_before(model) })
        let (kept, effects) = with_topics(boot, remembered, { ...topics_before(model), industries: industries }, "Following " + industry.name)
        let (opened, open_effects) = open_topics(boot, kept, "topic:" + industry.name)
        (opened, effects + open_effects)
    },
}

/// What u puts back: the industries, the watched words and the notes.
share fn topics_before(model: Model) -> Map = { industries: model.industries, keywords: model.keywords, notes: model.topic_notes }

/// The industries, words and notes replaced and saved.
share fn with_topics(boot: Boot, model: Model, topics: Map, words: String) -> (Model, [Map]) = {
    let (noticed, effects) = with_notice({ ...model, industries: topics.industries, keywords: topics.keywords, topic_notes: topics.notes, page_rows_key: () }, words)
    (noticed, effects + flatten(map([("topics", topics.industries), ("keywords", topics.keywords), ("topic_notes", topics.notes)], ((key, value)) => store_effect(boot, (store) => save_meta(store, key, value)))))
}

/// e: the selected note to change, else the topic.
share fn change_selected(model: Model) -> (String, String) | () = {
    let row = selected_row(model, "topics")
    if row != () && row.kind == "topic_note" => return (TOPIC_NOTE + to_string(row.data.at), row.text)
    let topic = topic_at(model)
    if topic == () || topic_named(model.industries, topic.name) == () => () else => (TOPIC_WAS + topic.name, industry_to_typed(topic))
}

/// n: the purpose of a new note, or `()` with no topic to write on.
share fn note_purpose(model: Model) -> String | () = if topic_at(model) == () => () else => TOPIC_NOTE

/// Enter on the command line for a topic.
share fn keep_topic_words(boot: Boot, model: Model, purpose: String, typed: String) -> (Model, [Map]) = {
    if typed == "" => return (model, [])
    if str.starts_with(purpose, TOPIC_WAS) => return keep_industry(boot, model, typed, str.replace(purpose, TOPIC_WAS, ""))
    let topic = topic_at(model)
    if topic == () => return (model, [])
    let notes = notes_on(model, topic)
    let changed_at = unwrap_or(str.parse_int(str.replace(purpose, TOPIC_NOTE, "")), -1)
    let kept = if changed_at < 0 => [{ time: model.now, words: typed }] + notes else => map(enumerate(notes), ((index, note)) => if index == changed_at => { ...note, words: typed } else => note)
    keep_notes(boot, model, topic, kept, "Note kept")
}

fn notes_on(model: Model, topic: Topic) -> [TopicNote] = model.topic_notes[topic.name] ?? []

fn keep_notes(boot: Boot, model: Model, topic: Topic, notes: [TopicNote], words: String) -> (Model, [Map]) = {
    let before = topics_before(model)
    with_topics(boot, with_undo(model, { kind: "topics", before: before }), { ...before, notes: map_set(before.notes, topic.name, notes) }, words)
}

/// d: the selected note dropped, or the topic.
share fn drop_selected(boot: Boot, model: Model) -> (Model, [Map]) = {
    let (row, topic) = (selected_row(model, "topics"), topic_at(model))
    if topic == () => return (model, [])
    if row != () && row.kind == "topic_note" => {
        let notes = notes_on(model, topic)
        return keep_notes(boot, model, topic, take(notes, row.data.at) + skip(notes, row.data.at + 1), "Note deleted · u to undo")
    }
    drop_topic(boot, model, topic.name)
}

/// A topic dropped, back on the list.
share fn drop_topic(boot: Boot, model: Model, name: String) -> (Model, [Map]) = {
    let before = topics_before(model)
    let is_other = (known) => str.to_lower(known) != str.to_lower(name)
    let kept = { ...before, industries: filter(before.industries, (topic) => is_other(topic.name)), keywords: filter(before.keywords, is_other) }
    if kept == before => return with_notice(model, `${name} is not a topic`)
    with_topics(boot, with_undo({ ...model, topic_name: () }, { kind: "topics", before: before }), kept, `Dropped ${name} · u to undo`)
}

/// E on Topics: the topic as Markdown, in `exports`.
share fn export_topic(model: Model) -> (Model, [Map]) = {
    let topic = topic_at(model)
    if topic == () => return with_notice(model, "Select a topic to write it as a file")
    let offset = model.offsets.local ?? 0
    let text = topic_markdown(topic, notes_on(model, topic), map(mentions_of(model, topic, shown_items(model)), (mention) => mention.item), offset)
    let file_name = str.join(str.words(unwrap(re.replace("[^\\p{L}\\p{N}]", str.to_lower(topic.name), " "))), "-")
    (model, [task("page.exported", () => write_export(`topic-${file_name}-${day_number_to_date(today_of(model))}.md`, text))])
}

// ── the rows ────────────────────────────────────────────────────────

/// An item with its title ready to be searched.
type TitledItem = { item: Item, text: String }

fn titled_item(item: Item) -> TitledItem = { item: item, text: title_text(item.title) }
fn shown_items(model: Model) -> [Item] = filter(map_values(model.items), (item) => item.state != "dismissed")

/// An item that mentions a topic, and whether only its article does.
type Mention = { item: Item, in_text: Bool }

// The items that mention a topic: those whose title does, newest first,
// then those whose article does. A topic is found by its words, and an
// industry by its companies' names too.
fn mentions_of(model: Model, topic: Topic, items: [Item]) -> [Mention] = {
    let companies = map(topic.symbols, (symbol) => (symbol, company_name(model, symbol)))
    let pattern = first_words_pattern(phrases_of(model, topic) + topic.symbols)
    let titled = map(filter(items, (item) => re.is_match(pattern, item.title) == Ok(true)), titled_item)
    let found = filter(titled, (each) => any(topic.words, (words) => has_words(each.text, words)) || any(companies, ((symbol, name)) => names_company(each.item.title, each.text, symbol, name)))
    let in_titles = fold(found, #{}, (all, each) => map_set(all, each.item.id, true))
    let texts = filter(map(filter(model.topic_texts[topic.name] ?? [], (id) => in_titles[id] == ()), (id) => model.items[id]), (item) => item != () && item.state != "dismissed")
    let newest = (items) => col.sort_by(items, (item) => 0 - item.time)
    map(newest(map(found, (each) => each.item)), (item) => { item: item, in_text: false }) + map(newest(texts), (item) => { item: item, in_text: true })
}

// What a topic is looked for by in an article: its words, and the word
// each of its companies is known by.
fn phrases_of(model: Model, topic: Topic) -> [String] =
    col.unique(topic.words + filter(map(topic.symbols, (symbol) => company_word(company_name(model, symbol))), (word) => word != ""))

/// On Topics, the articles that mention each one looked for again when a
/// topic, a feed or an article read is new since the last time: a task
/// brings the index up to date and asks it. The titles show meanwhile.
share fn with_texts_asked(boot: Boot, model: Model) -> (Model, [Map]) = {
    if boot.store == () || model.mode != "topics" || model.topics_tab != "topics" => return (model, [])
    let asked = map(topics_of(model), (topic) => (topic.name, phrases_of(model, topic)))
    let key = [asked, model.refreshed.feeds, last(model.reading_order)]
    if key == model.topic_texts_key => return (model, [])
    let (store, now) = (boot.store, model.now)
    ({ ...model, topic_texts_key: key }, [task("topics.texts", () => {
        let found = () => fold(asked, #{}, (all, (name, phrases)) => map_set(all, name, items_saying(store, phrases)))
        let indexed = unwrap_or(index_articles(store, now), 0)
        { found: found(), is_done: is_last_batch(indexed) }
    }, { key: "topics.texts" })])
}

/// The articles that mention each topic came; asked for again while there
/// is more to read into the index.
share fn on_texts_found(model: Model, message: Message) -> (Model, [Map]) = match fetched_value(message, ["found"]) {
    Err(_) => (model, []),
    Ok(answer) => ({ ...model, topic_texts: answer.found, topic_texts_key: if answer.is_done => model.topic_texts_key else => () }, []),
}

fn company_name(model: Model, symbol: String) -> String = (chart_quote(model, symbol, "1d") ?? { name: "" }).name ?? ""

/// `model` with the page's rows, worked out again only when something
/// they are read from changed.
share fn with_topics_rows(model: Model) -> Model = {
    if model.mode != "topics" => return model
    let key = ["topics", topics_page(model), model.topic_since, model.topic_texts, model.items, model.industries, model.keywords, model.topic_notes, model.topic_looked, model.library, model.saved_show, model.market.notes,
        model.quotes, model.charts, model.market.answers, model.market.errors, model.filters.topics, model.offsets, model.now / 60]
    if key == model.page_rows_key => return model
    let topic = open_topic_of(model)
    let rows = if model.topics_tab == "saved" => saved_rows(model) else if topic == () => list_rows(model) else => topic_rows(model, topic)
    { ...model, page_rows_key: key, rows: map_set(model.rows, "topics", rows), at: map_set(model.at, "topics", index_of_selection(rows, model.selected.topics)) }
}

fn is_wanted(model: Model, words: String) -> Bool = str.contains(str.to_lower(words), str.to_lower(model.filters.topics ?? ""))

fn list_rows(model: Model) -> [Row] = {
    let items = shown_items(model)
    let rows = map(filter(topics_of(model), (topic) => is_wanted(model, topic.name)), (topic) => {
        let mentions = mentions_of(model, topic, items)
        let looked = model.topic_looked[topic.name] ?? 0
        let counts = mentions_by_day(map(mentions, (mention) => mention.item), today_of(model), DAYS_COUNTED, model.offsets.local ?? 0)
        { kind: "topic", id: "topic:" + topic.name, text: topic.name, data: { counts: counts, fresh: len(filter(mentions, (mention) => mention.item.seen_at > looked)), companies: len(topic.symbols) } }
    })
    let hint = if len(model.keywords) > 0 => [] else => [{ kind: "note", text: "a follows a word or a phrase, or an industry with its companies." }]
    [{ kind: "topic_heads", text: "" }] + rows + hint
}

fn section(title: String, rows: [Row]) -> [Row] = if len(rows) == 0 => [] else => [{ kind: "group", text: title }] + rows
fn item_rows(mentions: [Mention]) -> [Row] = map(mentions, (mention) => { kind: "item", id: mention.item.id, in_text: mention.in_text })

fn topic_rows(model: Model, topic: Topic) -> [Row] = {
    let offset = model.offsets.local ?? 0
    let mentions = filter(mentions_of(model, topic, shown_items(model)), (mention) => is_wanted(model, mention.item.title + " " + mention.item.source))
    let (fresh, earlier) = (filter(mentions, (mention) => mention.item.seen_at > model.topic_since), filter(mentions, (mention) => mention.item.seen_at <= model.topic_since))
    let today = today_of(model)
    let days = { counts: mentions_by_day(map(mentions, (mention) => mention.item), today, DAYS_COUNTED, offset), today: today }
    let since = if model.topic_since == 0 => "New" else => "New since " + relative_day_words(local_day_number(model.topic_since, offset), today)
    let notes = map(enumerate(notes_on(model, topic)), ((index, note)) => { kind: "topic_note", id: `note:${index}`, text: note.words, data: { at: index, time: note.time } })
    let (by_title, by_text) = (filter(fresh, (mention) => !mention.in_text), filter(fresh, (mention) => mention.in_text))
    let titled = if len(topic.symbols) > 0 => section(since + ", the most carried first", ranked_rows(model, map(by_title, (mention) => mention.item)))
        else => flatten(map(SOURCE_KINDS, ((kind, title)) => section(since + ", " + title, item_rows(take(filter(by_title, (mention) => mention.item.kind == kind), MOST_A_SOURCE)))))
    let news = titled + section(since + ", named in the article", map(item_rows(take(by_text, MOST_A_SOURCE)), (entry) => { ...entry, in_text: false }))
    [{ kind: "group", text: "Mentions a day, two weeks" }, { kind: "topic_days", text: "", data: days }, { kind: "topic_dates", text: "", data: days }]
        + company_rows(model, topic, filter(mentions, (mention) => !mention.in_text))
        + (if len(fresh) == 0 => [{ kind: "note", text: if len(mentions) == 0 => "Nothing kept mentions it yet." else => since + ": nothing." }] else => news)
        + section("Earlier", item_rows(take(earlier, MOST_EARLIER)))
        + (if len(topic.symbols) > 0 => [] else => section("On your list, named with it", related_rows(model, map(mentions, (mention) => mention.item))))
        + section("Notes", if len(notes) == 0 => [{ kind: "note", text: "n writes one." }] else => notes)
}

// Stories several sources carry first, as Headlines ranks them.
fn ranked_rows(model: Model, items: [Item]) -> [Row] = map(top_stories(items, model.now, MOST_STORIES, (item) => model.headline_words[item.id] ?? telling_words(item.title)), (story) =>
    { kind: "story", id: story.lead.id, ids: map(story.items, (item) => item.id), sources: len(story.sources) })

// The symbols on the list that the mentions name, most often first.
fn related_rows(model: Model, mentions: [Item]) -> [Row] = {
    let titled = map(mentions, titled_item)
    let counted = map(filter(model.watchlist, (symbol) => !str.contains(symbol, "^")), (symbol) => {
        let name = company_name(model, symbol)
        (symbol, name, len(filter(titled, (each) => names_company(each.item.title, each.text, symbol, name))))
    })
    map(take(col.sort_by(filter(counted, (each) => each[2] > 0), (each) => 0 - each[2]), MOST_RELATED), (each) => { kind: "quote", id: each[0], text: each[1] })
}

fn company_rows(model: Model, topic: Topic, mentions: [Mention]) -> [Row] = {
    if len(topic.symbols) == 0 => return []
    let titled = map(mentions, (mention) => titled_item(mention.item))
    let rows = map(topic.symbols, (symbol) => {
        let name = company_name(model, symbol)
        let named = filter(titled, (each) => names_company(each.item.title, each.text, symbol, name))
        let newest = last(col.sort_by(named, (each) => each.item.time))
        { kind: "company", id: symbol, text: name, data: if newest == () => "" else => newest.item.title }
    })
    [{ kind: "group", text: "Companies" }, { kind: "company_heads", text: "" }] + rows + [group_move(model, "The group", topic.symbols), group_move(model, "S&P 500", [MARKET_INDEX])]
}

// The average move of some symbols over a day, a month and a year.
fn group_move(model: Model, title: String, symbols: [String]) -> Row = {
    let quotes = filter(map(symbols, (symbol) => chart_quote(model, symbol, "1d")), (quote) => quote != ())
    let over = (days) => average(map(quotes, (quote) => {
        let history = data_of(model.market, "history", quote.symbol)
        if history == () => () else => move_between(history, model.now - days * SECONDS_A_DAY, model.now, quote.price)
    }))
    { kind: "group_move", text: title, data: [("today", average(map(quotes, (quote) => quote.change_percent))), ("a month", over(30)), ("a year", over(365))] }
}

fn average(values: [Float | ()]) -> Float | () = {
    let known = filter(values, (value) => value != ())
    if len(known) == 0 => () else => sum(known) / to_float(len(known))
}

// ── drawing ─────────────────────────────────────────────────────────

let NAME_CELLS = 22
let DAY_CELLS = 4
// At the end of a row whose title does not say why it is there.
let IN_THE_ARTICLE = "  in the article"
let IN_THE_ARTICLE_CELLS = 16
// From this width a company's row has its newest headline.
let NEWS_FROM = 100

/// A row of the page.
share fn topics_row(model: Model, entry: Row, row_width: Int) -> [Span] = {
    let width = min(row_width, WIDEST_ROW)
    match entry.kind {
        "group" => [(entry.text, { fg: "heading", bold: true })],
        "note" => [("  " + truncate(entry.text, width - 2), "muted")],
        "topic_heads" => [("  " + pad_right("Topic", NAME_CELLS) + pad_right("two weeks", DAYS_COUNTED + 2) + pad_left("today", 6) + pad_left("7 days", 8) + pad_left("new", 6), "muted")],
        "topic" => topic_row(entry, width),
        "topic_days" => [("  ", ())] + map(entry.data.counts, (count) => (pad_left(if count == 0 => "·" else => to_string(count), DAY_CELLS), if count == 0 => "border" else => "fg")) + [("   " + bars_of(entry.data.counts), "accent")],
        "topic_dates" => [("  " + str.join(map(0..DAYS_COUNTED, (index) => pad_left(str.substring(day_number_to_date(entry.data.today - DAYS_COUNTED + 1 + index), 8, 10), DAY_CELLS)), ""), "muted")],
        "company_heads" => [("  " + pad_right("", 7) + pad_left("price", 10) + pad_left("today", 9) + pad_left("reports", 11) + "   " + pad_right("last filing", 13) + (if width < NEWS_FROM => "" else => "newest headline"), "muted")],
        "company" => company_row(model, entry, width),
        "group_move" => [("  " + pad_right(entry.text, 17), { fg: "fg", bold: true })] + flatten(map(entry.data, ((period, move)) =>
            [(pad_left(if move == () => "-" else => signed_percent_words(move), 9), if move == () => "muted" else => direction_style(move)), (" " + pad_right(period, 7), "muted")])),
        "quote" => overview_row(model, entry, width),
        "topic_note" => spans_with_right([("  " + entry.text, "fg")], [(age_words(entry.data.time, model.now), "muted")], width),
        "item" => if entry.in_text != true => row_content(model, "feeds", entry, width)
            else => row_content(model, "feeds", entry, width - IN_THE_ARTICLE_CELLS) + [(IN_THE_ARTICLE, "muted")],
        "story" => row_content(model, "headlines", entry, width),
        _ => saved_row(model, entry, width),
    }
}

// Counts as a run of blocks, the most the tallest.
fn bars_of(counts: [Int]) -> String = {
    let most = max([1] + counts)
    str.join(map(counts, (count) => BLOCKS[(count * 8 + most - 1) / most]), "")
}

fn topic_row(entry: Row, width: Int) -> [Span] = {
    let counts = entry.data.counts
    let fresh = entry.data.fresh
    let companies = if entry.data.companies == 0 => "" else => `   ${entry.data.companies} companies`
    [("  " + pad_right(truncate(entry.text, NAME_CELLS - 2), NAME_CELLS), { fg: "fg", bold: fresh > 0 }), (pad_right(bars_of(counts), DAYS_COUNTED + 2), "accent"),
        (pad_left(to_string(last(counts)), 6), "fg"), (pad_left(to_string(sum(skip(counts, DAYS_COUNTED - 7))), 8), "fg"), (pad_left(if fresh == 0 => "-" else => to_string(fresh), 6), if fresh == 0 => "muted" else => "accent"), (companies, "muted")]
}

fn company_row(model: Model, entry: Row, width: Int) -> [Span] = {
    let quote = chart_quote(model, entry.id, "1d")
    let ticker = ("  " + pad_right(entry.id, 7), { fg: "fg", bold: true })
    if quote == () => return [ticker, (if model.chart_errors[entry.id + " 1d"] == () => "loading…" else => "no quote", "muted")]
    let due = next_report(page_quarters(model, entry.id), model.now)
    let reports = if due == () => "-" else => `in ${local_day_number(due, 0) - local_day_number(model.now, 0)} days`
    let filed = first((data_of(model.market, "filings", entry.id) ?? { filings: [] }).filings)
    let filing = if filed == () => "-" else => `${filed.form} ${age_words(filed.moment, model.now)}`
    let news = if width < NEWS_FROM => [] else => [(truncate(entry.data, width - 53), "fg")]
    [ticker, (pad_left(price_words(quote.price), 10), "fg"), (pad_left(signed_percent_words(quote.change_percent), 9), direction_style(quote.change)), (pad_left(reports, 11), "fg"), ("   " + pad_right(truncate(filing, 12), 13), "muted")] + news
}
