//! topics: the words, phrases and industries you follow. A watched word
//! or phrase is a topic of one; an industry has several words and the
//! companies in it. A title mentions a topic when it holds one of its
//! words as a word; the articles behind the titles are searched by
//! core/article_texts.ol. Pure.

use core.item { Item }
use core.times { local_day_number }

/// A topic: what it is called, the words and phrases that mention it, in
/// lower case, and its companies' symbols (none for a watched word).
share type Topic = { name: String, words: [String], symbols: [String] }

/// A note about a topic, as its page shows it: when, its title, its text
/// and which note it is.
share type TopicNote = { time: Int, words: String, text: String, id: String }

/// The industries there before any is added or dropped. Zendesk is no
/// longer listed; Freshworks, which sells the same, stands in for it.
share let FIRST_INDUSTRIES: [Topic] = [{
    name: "CX / CRM",
    words: ["crm", "customer experience", "customer service", "salesforce", "servicenow", "hubspot", "zendesk", "freshworks"],
    symbols: ["SAP", "CRM", "NOW", "ORCL", "MSFT", "HUBS", "FRSH"],
}]

share let TOPIC_USAGE = "a word or phrase, or an industry as name: words, more words; SYMBOLS"

// Too common at the start of a company's name to find it by.
let COMMON_NAME_WORDS = ["the", "first", "general", "american", "united", "international", "national", "global", "advanced", "applied", "digital", "meta", "block", "target", "visa", "gap", "unity", "snap"]

/// A title ready to be searched for words: lower case, no punctuation, a
/// space around every word.
share fn title_text(title: String) -> String =
    " " + str.join(str.words(unwrap(re.replace("[^\\p{L}\\p{N}\\s+#.-]|[.-]+(?:\\s|$)", str.to_lower(title), " "))), " ") + " "

/// Does a title's text hold a word or phrase?
share fn has_words(text: String, words: String) -> Bool = str.contains(text, " " + words + " ")

/// A pattern that a title which holds one of `phrases` matches, by the
/// first word of each: one look at a title rules most of them out.
share fn first_words_pattern(phrases: [String]) -> String = {
    let first_words = filter(map(phrases, (phrase) => first(str.split(phrase, " ")) ?? ""), (word) => word != "")
    "(?i)" + str.join(map(col.unique(first_words), (word) => word |> str.replace(".", "\\.") |> str.replace("+", "\\+")), "|")
}

/// The word a company is found by: the first of its name, or `""` when
/// that is too short or too common.
share fn company_word(name: String) -> String = {
    let word = str.replace(first(str.words(str.to_lower(name))) ?? "", ",", "")
    if str.length(word) >= 4 && !contains(COMMON_NAME_WORDS, word) => word else => ""
}

/// Does a title name a company, by its ticker in capitals or the first
/// word of its name?
share fn names_company(title: String, text: String, symbol: String, name: String) -> Bool = {
    let name_word = company_word(name)
    let by_name = name_word != "" && has_words(text, name_word)
    by_name || str.length(symbol) >= 3 && str.contains(" " + title + " ", " " + symbol + " ")
}

/// Every topic: the industries, then each watched word.
share fn all_topics(industries: [Topic], keywords: [String]) -> [Topic] = industries + map(keywords, (word) => { name: word, words: [word], symbols: [] })

/// The topic called `name`, or `()`.
share fn topic_named(topics: [Topic], name: String) -> Topic | () = first(filter(topics, (topic) => str.to_lower(topic.name) == str.to_lower(name)))

/// How many items came out on each of the `days` days up to `today`, the
/// oldest first.
share fn mentions_by_day(items: [Item], today: Int, days: Int, offset: Int) -> [Int] = {
    let counts = fold(items, #{}, (all, item) => {
        let day = to_string(local_day_number(item.time, offset))
        map_set(all, day, (all[day] ?? 0) + 1)
    })
    map(0..days, (index) => counts[to_string(today - days + 1 + index)] ?? 0)
}

/// The fewest mentions in a day for a topic to be rising, and how many
/// times its usual day it has to be.
share let RISING_LEAST = 5
share let RISING_TIMES = 3

/// Is a topic rising: today's mentions (the last of `counts`, a day
/// each) at least RISING_LEAST and RISING_TIMES its average day before?
share fn is_rising(counts: [Int]) -> Bool = {
    let today = last(counts) ?? 0
    let before = take(counts, max(0, len(counts) - 1))
    let average = if len(before) == 0 => 0.0 else => to_float(sum(before)) / to_float(len(before))
    today >= RISING_LEAST && to_float(today) >= to_float(RISING_TIMES) * average
}

/// The average mentions a day before today, said: `about 2 a day`,
/// `under one a day`, `none before`.
share fn usual_words(counts: [Int]) -> String = {
    let before = take(counts, max(0, len(counts) - 1))
    let total = sum(before)
    if total == 0 => "none before"
    else if total < len(before) => "under one a day before"
    else => `about ${to_int(math.round(to_float(total) / to_float(len(before))))} a day before`
}

/// An industry as typed: `CX / CRM: crm, customer experience; SAP CRM`.
share fn parse_industry(typed: String) -> Result<Topic, String> = {
    let at = str.index_of(typed, ":")
    if at == () => return Err(TOPIC_USAGE)
    let name = str.trim(str.substring(typed, 0, at))
    let parts = str.split(str.substring(typed, at + 1, str.length(typed)), ";")
    let words = filter(map(str.split(parts[0], ","), (word) => str.trim(title_text(word))), (word) => word != "")
    let symbols = if len(parts) < 2 => [] else => col.unique(str.words(str.to_upper(str.replace(parts[1], ",", " "))))
    if name == "" || len(words) + len(symbols) == 0 => Err(TOPIC_USAGE) else => Ok({ name: name, words: col.unique(words), symbols: symbols })
}

/// An industry as it would be typed.
share fn industry_to_typed(topic: Topic) -> String = `${topic.name}: ${str.join(topic.words, ", ")}; ${str.join(topic.symbols, " ")}`
