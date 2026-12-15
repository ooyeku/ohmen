//! fetch/feeds: feeds over the network. Each is asked with its ETag and
//! Last-Modified, so a feed that has not changed answers 304 and costs
//! nothing; the feeds due are fetched side by side; each answer, good or
//! bad, is written to the store with when the feed may run again.

use core.feed { parse_feed }
use core.store { StoredFeed, save_feed, save_items }
use core.schedule { slot_after_success, slot_after_failure }
use core.html { html_to_document }
use core.xml { elements_named }
use fetch.net { body_of }

let NOT_MODIFIED = 304

/// Fetch one feed at `now`, its pace `every` seconds: answer `{ feed,
/// items, outcome }`, `feed` with its validators, failures and next run
/// brought up to date, `outcome` `"new"`, `"unchanged"` or the error.
share fn fetch_feed(get, feed: StoredFeed, every: Int, now: Int) = {
    let mut headers = #{}
    if feed.etag != "" => { headers = map_set(headers, "if-none-match", feed.etag) }
    if feed.last_modified != "" => { headers = map_set(headers, "if-modified-since", feed.last_modified) }
    let slot = { every: every, failures: feed.failures, next_at: feed.next_at }
    let answer = get(feed.url, headers)
    let parsed = match answer {
        Err(why) => Err(why),
        Ok(response) if response.status == NOT_MODIFIED => Ok(()),
        Ok(response) => match body_of(response) {
            Err(why) => Err(why),
            Ok(body) => parse_feed(body, feed.url),
        },
    }
    match parsed {
        Err(why) => {
            let failed = slot_after_failure(slot, feed.url, now)
            { feed: { ...feed, failures: failed.failures, next_at: failed.next_at, error: show(why), fetched_at: now }, items: [], outcome: show(why) }
        },
        Ok(contents) => {
            let done = slot_after_success(slot, feed.url, now)
            let response = unwrap(answer)
            let validators = { etag: header_text(response.headers, "etag") ?? feed.etag, last_modified: header_text(response.headers, "last-modified") ?? feed.last_modified }
            let title = if feed.title != "" || contents == () => feed.title else => contents.title
            let items = if contents == () => [] else => map(contents.items, (item) => {
                ...item,
                kind: feed.kind,
                source: if title == "" => feed.url else => title,
                folder: feed.folder,
                seen_at: now,
                time: if item.time == 0 => now else => item.time,
            })
            {
                feed: { ...feed, ...validators, title: title, failures: 0, next_at: done.next_at, error: "", fetched_at: now },
                items: items,
                outcome: if contents == () => "unchanged" else => "new",
            }
        },
    }
}

/// Fetch every feed of `feeds` side by side and keep what came back in
/// `store` (when given): answer `{ feeds, items, failures }`, `failures`
/// a list of `(url, why)`.
share fn refresh_feeds(store, get, feeds: [StoredFeed], every: Int, now: Int) = {
    let answers = par_map(feeds, (feed) => fetch_feed(get, feed, every, now))
    let items = flatten(map(answers, (answer) => answer.items))
    if store != () => {
        for answer in answers { save_feed(store, answer.feed)? }
        save_items(store, items)?
    }
    let failures = answers
        |> filter((answer) => answer.outcome != "new" && answer.outcome != "unchanged")
        |> map((answer) => (answer.feed.url, answer.outcome))
    Ok({ feeds: map(answers, (answer) => answer.feed), items: items, failures: failures })
}

/// Fetch an article's page and read it as a Document: the page's
/// `<article>` (the longest, when there are several), else its `<main>`,
/// else all of it.
share fn fetch_article(get, url: String) = {
    let page = body_of(get(url, #{})?)?
    Ok({ url: url, document: html_to_document(article_part(page)) })
}

fn article_part(page) = {
    let articles = elements_named(page, "article")
    if len(articles) > 0 => return (col.max_by(articles, (article) => str.length(article.inner))).inner
    let main_parts = elements_named(page, "main")
    if len(main_parts) > 0 => main_parts[0].inner else => page
}

fn header_text(headers, name) = {
    let value = (headers ?? #{})[name]
    if value == () => () else if typeof(value) == "List" => show(first(value) ?? "") else => show(value)
}
