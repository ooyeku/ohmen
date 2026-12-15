//! headlines: the day's top stories from publishers' feeds. Entries that
//! tell the same story in different words are gathered into one, and a
//! story carried by more sources ranks higher: four outlets running it is
//! a better sign of a top story than one outlet's order. The same
//! likeness finds one link shared by Hacker News and a feed. Pure.

use core.item { Item }

/// A story: the entry shown for it (the newest), every entry that tells
/// it, and the sources that carry it.
share type Story = { lead: Item, items: [Item], sources: [String] }

/// A group's top stories, as headlines_by_group answers them.
share type HeadlineGroup = { group: String, stories: [Story] }

/// A story while entries are gathered into it: a Story with the telling
/// words of its first entry, which later entries are compared with.
type GatheringStory = { lead: Item, items: [Item], sources: [String], words: [String] }

/// The groups headlines are shown in, in order.
share let HEADLINE_GROUPS = ["World", "Tech", "Business", "Science"]

/// The publishers' feeds headlines come from, before the reader edits
/// the list: `{ url, title, folder }`, the folder its group.
share let DEFAULT_HEADLINE_SOURCES = [
    { url: "https://feeds.bbci.co.uk/news/world/rss.xml", title: "BBC News", folder: "World" },
    { url: "https://feeds.npr.org/1004/rss.xml", title: "NPR", folder: "World" },
    { url: "https://www.theguardian.com/world/rss", title: "The Guardian", folder: "World" },
    { url: "https://www.aljazeera.com/xml/rss/all.xml", title: "Al Jazeera", folder: "World" },
    { url: "https://feeds.arstechnica.com/arstechnica/index", title: "Ars Technica", folder: "Tech" },
    { url: "https://www.theverge.com/rss/index.xml", title: "The Verge", folder: "Tech" },
    { url: "https://feeds.bbci.co.uk/news/technology/rss.xml", title: "BBC Technology", folder: "Tech" },
    { url: "https://techcrunch.com/feed/", title: "TechCrunch", folder: "Tech" },
    { url: "https://feeds.bbci.co.uk/news/business/rss.xml", title: "BBC Business", folder: "Business" },
    { url: "https://feeds.npr.org/1006/rss.xml", title: "NPR Business", folder: "Business" },
    { url: "https://www.theguardian.com/business/rss", title: "The Guardian Business", folder: "Business" },
    { url: "https://www.cnbc.com/id/100003114/device/rss/rss.html", title: "CNBC", folder: "Business" },
    { url: "https://feeds.bbci.co.uk/news/science_and_environment/rss.xml", title: "BBC Science", folder: "Science" },
    { url: "https://feeds.npr.org/1007/rss.xml", title: "NPR Science", folder: "Science" },
    { url: "https://www.theguardian.com/science/rss", title: "The Guardian Science", folder: "Science" },
    { url: "https://www.sciencedaily.com/rss/top/science.xml", title: "ScienceDaily", folder: "Science" },
]

/// How many stories a group shows.
share let STORIES_A_GROUP = 5

/// How old an entry may be and still make the headlines.
share let HEADLINE_HOURS = 36

// Words too common to tell two headlines apart.
let STOP_WORDS = ["a", "an", "the", "and", "or", "of", "to", "in", "on", "at", "for", "with", "by", "from", "as", "is", "are",
    "was", "were", "be", "it", "its", "this", "that", "after", "over", "into", "about", "says", "say", "said", "new", "how",
    "why", "what", "who", "will", "has", "have", "can", "not", "but", "up", "out", "more", "than", "his", "her", "their"]
let STOP_WORD_SET = fold(STOP_WORDS, #{}, (set, word) => map_set(set, word, true))
// Two headlines tell the same story when they share this many of their
// telling words, and that share is at least this part of the shorter.
let LEAST_SHARED_WORDS = 3
let LEAST_SHARED_PART = 0.5
let SECONDS_AN_HOUR = 3600
let TRACKING_PARAMETER = "(?i)^(utm_[a-z]+|ref|cmpid|ocid|at_medium|at_campaign|fbclid|gclid)="

/// The words of a headline that tell it apart: lowercased, without
/// punctuation or common words, a plural's `s` dropped.
share fn telling_words(title: String) -> [String] = {
    let lowered = str.to_lower(title)
    let letters = unwrap(re.replace("[^\\p{L}\\p{N}\\s]", lowered, " "))
    str.words(letters)
        |> filter((word) => str.length(word) > 1 && !map_has_key(STOP_WORD_SET, word))
        |> map(singular)
        |> col.unique
}

/// Do two headlines tell the same story?
share fn is_same_story(first_words: [String], second_words: [String]) -> Bool =
    shares_enough(len(filter(first_words, (word) => contains(second_words, word))), len(first_words), len(second_words))

/// The top stories of one group's entries at `now`: entries older than
/// HEADLINE_HOURS left out, the rest gathered into stories, ranked by how
/// many sources carry each and then by how recent it is, `limit` of them.
/// `words_of` answers an entry's telling words (a caller that keeps them
/// passes its own).
share fn top_stories(items: [Item], now: Int, limit: Int = STORIES_A_GROUP, words_of: (Item) -> [String] = (item) => telling_words(item.title)) -> [Story] = {
    let recent = filter(items, (item) => item.state != "dismissed" && now - item.time <= HEADLINE_HOURS * SECONDS_AN_HOUR)
    let newest = col.sort_by(recent, (item) => 0 - item.time)
    let mut stories = []
    // Which stories each telling word appears in, so an entry is compared
    // only with the stories it shares a word with.
    let mut stories_by_word = #{}
    for item in newest {
        let words = words_of(item)
        let match_index = first_story_told(stories, stories_by_word, words)
        if match_index == () => {
            let index = len(stories)
            stories = stories + [{ lead: item, items: [item], sources: [item.source], words: words }]
            stories_by_word = fold(words, stories_by_word, (by_word, word) => map_set(by_word, word, (by_word[word] ?? []) + [index]))
        } else => {
            let story = stories[match_index]
            let sources = if contains(story.sources, item.source) => story.sources else => story.sources + [item.source]
            stories = col.set(stories, match_index, { ...story, items: story.items + [item], sources: sources })
        }
    }
    stories
        |> col.sort_by((story) => (0 - len(story.sources), 0 - story.lead.time))
        |> take(limit)
        |> map((story) => { lead: story.lead, items: story.items, sources: story.sources })
}

/// Each group's top stories, `{ group, stories }` in HEADLINE_GROUPS
/// order (a group with none left out). A story a group earlier in the
/// order already shows is not shown again: the same news filed under
/// World and Science appears once.
share fn headlines_by_group(items: [Item], now: Int, limit: Int = STORIES_A_GROUP, words_of: (Item) -> [String] = (item) => telling_words(item.title)) -> [HeadlineGroup] = {
    let mut shown_words = []
    let mut groups = []
    for group in HEADLINE_GROUPS {
        let ranked = top_stories(filter(items, (item) => item.folder == group), now, limit * 2, words_of)
        let fresh = ranked
            |> filter((story) => !any(shown_words, (words) => is_same_story(words, words_of(story.lead))))
            |> take(limit)
        shown_words = shown_words + map(fresh, (story) => words_of(story.lead))
        if len(fresh) > 0 => { groups = groups + [{ group: group, stories: fresh }] }
    }
    groups
}

// The first story (in the order they were found) that `words` tell, or ().
fn first_story_told(stories: [GatheringStory], stories_by_word: Map<String, [Int]>, words: [String]) -> Int | () = {
    let shared_counts = fold(words, #{}, (counts, word) =>
        fold(stories_by_word[word] ?? [], counts, (tally, index) => map_set(tally, to_string(index), (tally[to_string(index)] ?? 0) + 1)))
    let told = map_keys(shared_counts)
        |> map((key) => to_int(key))
        |> filter((index) => shares_enough(shared_counts[to_string(index)], len(stories[index].words), len(words)))
    if len(told) == 0 => () else => fold(told, told[0], (lowest, index) => min(lowest, index))
}

fn shares_enough(shared: Int, first_length: Int, second_length: Int) -> Bool =
    shared >= LEAST_SHARED_WORDS && to_float(shared) >= LEAST_SHARED_PART * to_float(min(first_length, second_length))

/// A link with what does not change the page taken off (scheme, `www.`,
/// tracking parameters, a fragment, a final slash), so the same article
/// reached from two places compares equal.
share fn canonical_url(url: String) -> String = {
    let without_fragment = first(str.split(url, "#")) ?? ""
    let without_scheme = unwrap(re.replace("^(?i)https?://(www\\.)?", without_fragment, ""))
    let path = first(str.split(without_scheme, "?")) ?? ""
    let query = str.join(skip(str.split(without_scheme, "?"), 1), "?")
    let kept = filter(str.split(query, "&"), (parameter) => parameter != "" && !unwrap(re.is_match(TRACKING_PARAMETER, parameter)))
    let trimmed_path = if str.ends_with(path, "/") => str.substring(path, 0, str.length(path) - 1) else => path
    let joined = if len(kept) == 0 => trimmed_path else => trimmed_path + "?" + str.join(kept, "&")
    str.to_lower(joined)
}

/// The ids of the items whose link another item of `items` already has,
/// keeping the first of each (pass the items in the order to keep them).
share fn duplicate_ids(items: [Item]) -> [String] = {
    let mut seen = #{}
    let mut duplicates = []
    for item in items {
        if item.url != "" => {
            let key = canonical_url(item.url)
            if seen[key] == () => { seen = map_set(seen, key, true) } else => { duplicates = duplicates + [item.id] }
        }
    }
    duplicates
}

fn singular(word: String) -> String = if str.length(word) > 3 && str.ends_with(word, "s") && !str.ends_with(word, "ss") => str.substring(word, 0, str.length(word) - 1) else => word
