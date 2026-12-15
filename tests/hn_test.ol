//! Hacker News: lists, stories, searches, pace, and a discussion
//! flattened, folded and laid out. Fixtures are recorded responses.
use core.hn { parse_story_ids, story_from_json, search_results, flatten_thread, visible_comments, thread_lines, next_top_level, previous_top_level, points_an_hour, is_rising, hn_id_of, story_item_id, list_url, search_url, discussion_url }

let FIXTURES = "tests/fixtures/"
let NOW = 1797355673

fn fixture(name) = unwrap(fs.read_file(FIXTURES + name))

// A story (1) with two top-level comments: 2 has a reply 3 (which has a
// reply 4), 5 is alone; 6 is deleted with no replies and is left out.
let THREAD = #{
    "1": { id: 1, kids: [2, 5, 6] },
    "2": { id: 2, by: "ada", time: NOW - 3600, text: "First <i>point</i>.<p>Second paragraph.", kids: [3] },
    "3": { id: 3, by: "bo", time: NOW - 1800, text: "A reply", kids: [4] },
    "4": { id: 4, by: "cy", time: NOW - 60, text: "Deeper" },
    "5": { id: 5, by: "dee", time: NOW - 7200, text: "Another thread" },
    "6": { id: 6, deleted: true },
}

test "a list's ids, and nothing from a response that is no list" {
    assert_eq(take(parse_story_ids(fixture("hn_topstories.json")), 1) |> len, 1)
    assert_eq(parse_story_ids("{\"error\": 1}"), [])
    assert_eq(list_url("top"), "https://hacker-news.firebaseio.com/v0/topstories.json")
}

test "a story's response becomes an Item with its counts and domain" {
    let story = story_from_json(unwrap(json.parse(fixture("hn_item_story.json"))), NOW)
    assert_eq(story.id, "hn:8863")
    assert_eq(story.title, "My YC app: Dropbox - Throw away your USB drive")
    assert_eq(story.source, "getdropbox.com")
    assert_eq(story.score, 104)
    assert_eq(story.comments, 71)
    assert_eq(story.author, "dhouston")
    assert_eq(hn_id_of(story.id), 8863)
    assert_eq(discussion_url(story), "https://news.ycombinator.com/item?id=8863")
}

test "an Ask HN has no url: it links to its discussion" {
    let ask = story_from_json({ id: 9, type: "story", title: "Ask HN: x?", text: "<p>body</p>", time: NOW, score: 3 }, NOW)
    assert_eq(ask.url, "https://news.ycombinator.com/item?id=9")
    assert_eq(ask.source, "Hacker News")
}

test "deleted, dead and comment items are no stories" {
    assert_eq(story_from_json({ id: 1, deleted: true }, NOW), ())
    assert_eq(story_from_json({ id: 1, type: "comment", text: "x" }, NOW), ())
    assert_eq(story_from_json((), NOW), ())
}

test "an Algolia search's hits become stories" {
    let results = search_results(fixture("hn_algolia_search.json"), NOW)
    assert(len(results) > 0)
    assert_eq(results[0].folder, "search")
    assert(results[0].score > 0)
    assert(str.contains(search_url("rust async"), "query=rust%20async"))
}

test "pace: points an hour, and not judged while young" {
    let story = story_from_json({ id: 1, title: "t", score: 300, time: NOW - 7200 }, NOW)
    assert_eq(points_an_hour(story, NOW), 150)
    assert(is_rising(story, NOW))
    let young = { ...story, time: NOW - 300 }
    assert_eq(points_an_hour(young, NOW), 0)
}

test "a discussion flattens depth first; a gone comment with no replies is left out" {
    let thread = flatten_thread(THREAD, 1)
    assert_eq(map(thread, (comment) => (comment.id, comment.depth)), [(2, 0), (3, 1), (4, 2), (5, 0)])
    assert_eq(thread[0].replies, 2)
}

test "folding hides a comment's replies; n and p walk the top level" {
    let thread = flatten_thread(THREAD, 1)
    assert_eq(map(visible_comments(thread, [3]), (comment) => comment.id), [2, 3, 5])
    assert_eq(map(visible_comments(thread, [2]), (comment) => comment.id), [2, 5])
    assert_eq(next_top_level(thread, 0), 3)
    assert_eq(next_top_level(thread, 3), 3)
    assert_eq(previous_top_level(thread, 3), 0)
}

test "a thread lays out headers and wrapped paragraphs; a fold says how many it hides" {
    let thread = flatten_thread(THREAD, 1)
    let lines = thread_lines(visible_comments(thread, [2]), [2], 40, NOW)
    let texts = map(lines, (line) => line.text)
    assert_eq(texts[0], "ada · 1h · 2 folded")
    assert(!contains(texts, "First point."))
    let open = thread_lines(thread, [], 40, NOW)
    assert_eq(map(take(open, 4), (line) => line.text), ["ada · 1h", "First point.", "Second paragraph.", ""])
    assert(open[0].is_header)
}
