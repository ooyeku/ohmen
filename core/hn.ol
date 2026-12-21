//! hn: Hacker News as Items. Stories come from the Firebase API (one
//! list of ids per tab, then one item per id), searches from Algolia,
//! and a story's discussion is a tree of comments flattened for the
//! reader, with branches folded away. Pure: the fetching is sources/hacker_news.ol's.

use core.item { new_item, Item, domain_of, age_words }
use core.html { html_to_document, wrap_words }

/// A comment as the reader shows it: `depth` 0 under the story, `text`
/// its HTML, `replies` how many comments sit under it at any depth.
share type Comment = { id: Int, author: String, time: Int, text: String, depth: Int, replies: Int }

/// One line of a discussion laid out to a width: the comment it belongs
/// to (an index into the flattened thread), whether it is that comment's
/// header, and its text.
/// A line of a thread: `indent` is the cells before it, its depth's
/// indent and then the two of the gutter the current comment's `›` is in.
share type ThreadLine = { comment: Int, is_header: Bool, depth: Int, indent: Int, text: String }

/// The tabs of Hacker News, as `(name, title)` in the order they show.
share let HN_TABS = [("top", "Top"), ("best", "Best"), ("new", "New"), ("ask", "Ask"), ("show", "Show"), ("job", "Jobs")]

/// The Firebase API's root.
share let HN_API = "https://hacker-news.firebaseio.com/v0/"

/// Algolia's endpoint for an item with its whole thread, in one answer.
share let HN_THREAD_API = "https://hn.algolia.com/api/v1/items/"

/// Algolia's search endpoint for Hacker News.
share let HN_SEARCH_API = "https://hn.algolia.com/api/v1/search"

/// A story's discussion page on Hacker News.
share let HN_ITEM_PAGE = "https://news.ycombinator.com/item?id="

/// Points an hour since posting above which a story is rising fast.
share let RISING_POINTS_AN_HOUR = 60

let ITEM_ID_PREFIX = "hn:"
let SOURCE_NAME = "Hacker News"
let SECONDS_AN_HOUR = 3600
// The youngest a story can be and still be judged by its pace: a story
// a few minutes old with ten points is not yet rising.
let LEAST_AGE_FOR_PACE_SECONDS = 1200
let INDENT_STEP = 2
// A comment's gutter: the current one's `› ` before its header.
share let COMMENT_GUTTER = 2
// The fewest cells a deep reply's words keep: its indent stops growing
// there, and only a narrow window takes it lower (to a quarter).
let LEAST_COMMENT_TEXT = 40

/// The address of a tab's list of ids (`top` is `topstories.json`).
share fn list_url(tab: String) -> String = `${HN_API}${tab}stories.json`

/// The address of one item.
share fn item_url(id: Int) -> String = `${HN_API}item/${id}.json`

/// The address of story `id`'s whole thread on Algolia.
share fn thread_url(id: Int) -> String = `${HN_THREAD_API}${id}`

/// The id ohmen keeps a story under.
share fn story_item_id(id: Int) -> String = `${ITEM_ID_PREFIX}${id}`

/// The Hacker News id in an item id (`hn:8863` is 8863), or `()`.
share fn hn_id_of(item_id: String) -> Int | () = {
    if !str.starts_with(item_id, ITEM_ID_PREFIX) => return ()
    unwrap_or(str.parse_int(str.substring(item_id, str.length(ITEM_ID_PREFIX), str.length(item_id))), ())
}

/// The ids in a list's response (`[8863, 8864, …]`); `[]` for anything else.
share fn parse_story_ids(text: String) -> [Int] = match json.parse(text) {
    Ok(ids) if typeof(ids) == "List" => filter(ids, (id) => typeof(id) == "Int"),
    _ => [],
}

/// An item's response as an Item, or `()` when it is no story (deleted,
/// dead, a comment, or not an object).
share fn story_from_json(value: Any, seen_at: Int) -> Item | () = {
    if value == () || typeof(value) == "String" || value.id == () => return ()
    if value.deleted == true || value.dead == true => return ()
    let kind = show(value.type ?? "story")
    if kind != "story" && kind != "job" && kind != "poll" => return ()
    let id = value.id
    let discussion = HN_ITEM_PAGE + to_string(id)
    let url = show(value.url ?? discussion)
    new_item({
        id: story_item_id(id),
        kind: "hn",
        title: show(value.title ?? ""),
        url: url,
        source: if value.url == () => SOURCE_NAME else => domain_of(url),
        folder: kind,
        time: value.time ?? seen_at,
        score: value.score ?? 0,
        comments: value.descendants ?? 0,
        seen_at: seen_at,
        author: show(value.by ?? ""),
        summary: show(value.text ?? ""),
    })
}

/// The stories in an Algolia search's response, best match first.
share fn search_results(text: String, seen_at: Int) -> [Item] = match json.parse(text) {
    Ok(response) if response.hits != () => filter_map(response.hits, (hit) => algolia_hit_item(hit, seen_at)),
    _ => [],
}

/// The address of an Algolia search for `query` among stories.
share fn search_url(query: String) -> String =
    `${HN_SEARCH_API}?${http.encode_query({ query: query, tags: "story", hitsPerPage: 40 })}`

/// The discussion page of a story item.
share fn discussion_url(item: Item) -> String = match hn_id_of(item.id) {
    () => item.url,
    id => HN_ITEM_PAGE + to_string(id),
}

/// Points an hour since the story was posted; 0 while it is too young
/// to judge.
share fn points_an_hour(item: Item, now: Int) -> Int = {
    let age = now - item.time
    if age < LEAST_AGE_FOR_PACE_SECONDS => 0 else => item.score * SECONDS_AN_HOUR / age
}

/// Is the story gathering points fast enough to point out?
share fn is_rising(item: Item, now: Int) -> Bool = points_an_hour(item, now) >= RISING_POINTS_AN_HOUR

/// The comments under `root_id`, depth first in the order Hacker News
/// ranks them, from `by_id` (a map of id text to the item's response).
/// Deleted and dead comments with no replies are left out.
share fn flatten_thread(by_id: Map<String, Any>, root_id: Int) -> [Comment] = {
    let root = by_id[to_string(root_id)]
    if root == () => return []
    comments_under(by_id, root.kids ?? [], 0)
}

/// The comments of an Algolia thread (`tree`, the story with its replies
/// nested under `children`), flattened as `flatten_thread` does. Replies
/// to the story follow `ranked_ids`, Hacker News's own order, where it is
/// known; Algolia gives deeper replies oldest first.
share fn flatten_algolia_thread(tree: Any, ranked_ids: [Int] | ()) -> [Comment] = {
    if tree == () || tree.id == () => return []
    let by_id = algolia_items(tree, #{})
    let root = by_id[to_string(tree.id)]
    let ranked = if ranked_ids == () || len(ranked_ids) == 0 => root.kids else => ranked_ids + filter(root.kids, (id) => !contains(ranked_ids, id))
    flatten_thread(map_set(by_id, to_string(tree.id), { ...root, kids: ranked }), tree.id)
}

// Each node of an Algolia tree as Firebase answers an item: `by`, `time`,
// `text`, `kids`, and `deleted` for one with no author or text left.
fn algolia_items(node: Any, by_id: Map<String, Any>) -> Map<String, Any> = {
    let children = filter(node.children ?? [], (child) => child != () && child.id != ())
    let item = {
        by: node.author, time: node.created_at_i ?? 0, text: node.text,
        kids: map(children, (child) => child.id), deleted: node.author == () && node.text == (),
    }
    fold(children, map_set(by_id, to_string(node.id), item), (all, child) => algolia_items(child, all))
}

/// The thread with every comment under a folded one left out. `folded`
/// is a list of comment ids.
share fn visible_comments(thread: [Comment], folded: [Int]) -> [Comment] = {
    let mut shown = []
    let mut hidden_below = -1
    for comment in thread {
        let is_under_a_fold = hidden_below >= 0 && comment.depth > hidden_below
        if !is_under_a_fold => {
            hidden_below = if contains(folded, comment.id) => comment.depth else => -1
            shown = shown + [comment]
        }
    }
    shown
}

/// The comments laid out at `width`: a header line for each (author,
/// age, how many replies are folded) and its words wrapped under it,
/// indented by depth, a blank line between comments. Every line fits in
/// `width` with its indent.
share fn thread_lines(comments: [Comment], folded: [Int], width: Int, now: Int, new_after: Int | () = ()) -> [ThreadLine] = {
    let mut lines = []
    for (index, comment) in enumerate(comments) {
        let indent = comment_indent(comment.depth, width)
        let text_width = width - indent - COMMENT_GUTTER
        let is_new = is_new_comment(comment, new_after)
        let line = (text, is_header) => { comment: index, is_header: is_header, depth: comment.depth, indent: indent, text: text, style: if is_header && is_new => "new" else => "" }
        let is_folded = contains(folded, comment.id)
        let fold_note = if is_folded && comment.replies > 0 => ` · ${comment.replies} folded` else => ""
        let header = `${comment.author} · ${age_words(comment.time, now)}${fold_note}${if is_new => " · new" else => ""}`
        lines = lines + map(wrap_words(header, text_width), (part) => line(part, true))
        if !is_folded => {
            for paragraph in comment_paragraphs(comment.text) {
                lines = lines + map(wrap_words(paragraph, text_width), (part) => line(part, false))
            }
        }
        lines = lines + [line("", false)]
    }
    lines
}

/// Did `comment` come after the thread was last read, when its newest
/// comment then was `new_after`? Hacker News numbers every item in the
/// order it was posted, so a higher number is a later comment.
share fn is_new_comment(comment: Comment, new_after: Int | ()) -> Bool = new_after != () && comment.id > new_after

/// The cells a reply at `depth` is indented by in a thread `width`
/// wide: two a level, up to where its words would have fewer than
/// LEAST_COMMENT_TEXT cells (or a quarter of a narrow window).
share fn comment_indent(depth: Int, width: Int) -> Int = {
    let room = width - COMMENT_GUTTER
    min(depth * INDENT_STEP, max(0, max(room - LEAST_COMMENT_TEXT, room / 4)))
}

/// The index of the next comment at depth 0 after `index`, or `index`
/// when there is none.
share fn next_top_level(comments: [Comment], index: Int) -> Int = {
    for candidate in (index + 1)..len(comments) {
        if comments[candidate].depth == 0 => return candidate
    }
    index
}

/// The index of the top-level comment before `index`, or `index`.
share fn previous_top_level(comments: [Comment], index: Int) -> Int = {
    let mut candidate = index - 1
    while candidate >= 0 {
        if comments[candidate].depth == 0 => return candidate
        candidate = candidate - 1
    }
    index
}

/// The ids of every comment in a response map still to be fetched: the
/// kids of the items fetched so far that are not in `by_id` yet.
share fn missing_comment_ids(by_id: Map<String, Any>, ids: [Int]) -> [Int] = {
    let mut missing = []
    for id in ids {
        let comment = by_id[to_string(id)]
        if comment == () => { missing = missing + [id] }
    }
    missing
}

fn comments_under(by_id: Map<String, Any>, ids: [Int], depth: Int) -> [Comment] = {
    let mut comments = []
    for id in ids {
        let value = by_id[to_string(id)]
        if value != () => {
            let below = comments_under(by_id, value.kids ?? [], depth + 1)
            let gone = value.deleted == true || value.dead == true
            if !(gone && len(below) == 0) => {
                comments = comments + [{
                    id: id,
                    author: if gone => "[gone]" else => show(value.by ?? ""),
                    time: value.time ?? 0,
                    text: if gone => "" else => show(value.text ?? ""),
                    depth: depth,
                    replies: len(below),
                }] + below
            }
        }
    }
    comments
}

/// A comment's HTML, or a story's own text, as plain text with a blank
/// line between paragraphs. Hacker News cuts a long address short in a
/// link's words, so each link reads as the address it goes to.
share fn hn_text(html: String) -> String = {
    let with_addresses = unwrap(re.replace(LINK_TO_ADDRESS, html, "$1"))
    str.join(map(html_to_document(with_addresses).blocks, (block) => block.text), "\n\n")
}
let LINK_TO_ADDRESS = "<a\\s[^>]*href=\"([^\"]*)\"[^>]*>[^<]*</a>"

// A comment's HTML as paragraphs of text: Hacker News separates them
// with <p> and writes links as <a>, which read as their address.
fn comment_paragraphs(html: String) -> [String] = html_to_document(html).blocks
    |> map((block) => unwrap(re.replace(" \\[\\d+\\]", block.text, "")))

fn algolia_hit_item(hit: Any, seen_at: Int) -> Item | () = {
    let id = unwrap_or(str.parse_int(show(hit.objectID ?? "")), ())
    if id == () || hit.title == () => return ()
    let discussion = HN_ITEM_PAGE + to_string(id)
    let url = show(hit.url ?? discussion)
    new_item({
        id: story_item_id(id),
        kind: "hn",
        title: show(hit.title),
        url: url,
        source: if hit.url == () => SOURCE_NAME else => domain_of(url),
        folder: "search",
        time: hit.created_at_i ?? seen_at,
        score: hit.points ?? 0,
        comments: hit.num_comments ?? 0,
        seen_at: seen_at,
        author: show(hit.author ?? ""),
        summary: show(hit.story_text ?? ""),
    })
}

fn filter_map(values: [Any], convert: (Any) -> Any) -> [Any] = filter(map(values, convert), (value) => value != ())
