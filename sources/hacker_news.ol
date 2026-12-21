//! sources/hacker_news: Hacker News over the network. A tab's list and its stories
//! are fetched together (the stories side by side) and written to the
//! store; a discussion comes whole from Algolia beside the story from
//! Hacker News (a level at a time from Hacker News when Algolia fails);
//! a search goes to Algolia and is not kept.

use core.item { Item }
use core.hn { Comment, list_url, item_url, thread_url, parse_story_ids, story_from_json, flatten_thread, flatten_algolia_thread, search_url, search_results }
use core.store { save_items, save_list }
use sources.net { Response, body_of }

/// The most comments of one discussion fetched.
share let MOST_COMMENTS = 500

/// A tab's list fetched: the story ids in rank order and the stories.
share type HackerNewsTab = { tab: String, ids: [Int], stories: [Item] }

/// A story's discussion: the story as Hacker News answers it (JSON) and
/// its comments in reading order.
share type Discussion = { story_id: Int, story: Any, comments: [Comment] }

/// The stories a search found.
share type HackerNewsSearch = { query: String, stories: [Item] }

/// Fetch tab `tab`'s first `count` stories at `now`, keep them and the
/// list in `store` (when given), and answer `{ tab, ids, stories }`.
share fn fetch_hn_tab(store: Any, get: (String, Map) -> Result<Response, String>, tab: String, count: Int, now: Int) -> Result<HackerNewsTab, String> = {
    let list = get(list_url(tab), #{})?
    let ids = take(parse_story_ids(body_of(list)?), count)
    if len(ids) == 0 => return Err(`the ${tab} list came back empty`)
    let responses = par_map(ids, (id) => get(item_url(id), #{}))
    let stories = filter(map(responses, (response) => story_from_response(response, now)), (story) => story != ())
    // the list came and no story did: keep what was there
    if len(stories) == 0 => return Err(match first(responses) { Err(why) => show(why), _ => "no story came back" })
    if store != () => {
        save_items(store, stories)?
        save_list(store, tab, ids, now)?
    }
    Ok({ tab: tab, ids: ids, stories: stories })
}

/// Fetch a story's discussion: the story from Hacker News (for the order
/// it ranks the replies in) and the whole thread from Algolia, side by
/// side, in one request each. Answer `{ story_id, story, comments }`.
share fn fetch_discussion(get: (String, Map) -> Result<Response, String>, story_id: Int) -> Result<Discussion, String> = {
    let (story_response, thread_response) = match par_map([item_url(story_id), thread_url(story_id)], (url) => get(url, #{})) { [first_answer, second_answer] => (first_answer, second_answer) }
    let story = match story_response { Ok(answer) if answer.status == 200 => unwrap_or(json.parse(answer.body), ()), _ => () }
    let tree = match thread_response { Ok(answer) if answer.status == 200 => unwrap_or(json.parse(answer.body), ()), _ => () }
    if story == () || tree == () || tree.id == () => return fetch_discussion_by_levels(get, story_id)
    Ok({ story_id: story_id, story: story, comments: take(flatten_algolia_thread(tree, story.kids ?? []), MOST_COMMENTS) })
}

/// Fetch a story's discussion from Hacker News alone, a level of replies
/// at a time (each level side by side), up to MOST_COMMENTS.
share fn fetch_discussion_by_levels(get: (String, Map) -> Result<Response, String>, story_id: Int) -> Result<Discussion, String> = {
    let mut by_id = #{}
    let mut level = [story_id]
    let mut fetched = 0
    while len(level) > 0 && fetched < MOST_COMMENTS {
        let batch = take(level, MOST_COMMENTS - fetched)
        let responses = par_map(batch, (id) => get(item_url(id), #{}))
        let mut next_level = []
        for (index, response) in enumerate(responses) {
            match response {
                Ok(answer) if answer.status == 200 => match json.parse(answer.body) {
                    Ok(value) if value != () => {
                        by_id = map_set(by_id, to_string(batch[index]), value)
                        next_level = next_level + (value.kids ?? [])
                    },
                    _ => (),
                },
                _ => (),
            }
        }
        if fetched == 0 && by_id[to_string(story_id)] == () => return Err(match first(responses) {
            Err(why) => show(why),
            Ok(answer) if answer.status != 200 => `HTTP ${answer.status}`,
            _ => "Hacker News has no such story",
        })
        fetched = fetched + len(batch)
        level = next_level
    }
    Ok({ story_id: story_id, story: by_id[to_string(story_id)], comments: flatten_thread(by_id, story_id) })
}

/// Search Hacker News's stories for `query`; answer `{ query, stories }`.
share fn fetch_hn_search(get: (String, Map) -> Result<Response, String>, query: String, now: Int) -> Result<HackerNewsSearch, String> = {
    let response = get(search_url(query), #{})?
    Ok({ query: query, stories: search_results(body_of(response)?, now) })
}

fn story_from_response(response: Result<Response, String>, now: Int) -> Item | () = match response {
    Ok(answer) if answer.status == 200 => match json.parse(answer.body) {
        Ok(value) => story_from_json(value, now),
        Err(_) => (),
    },
    _ => (),
}
