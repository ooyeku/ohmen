//! feed: RSS 2.0 (and RSS 1.0/RDF), Atom and JSON Feed, read into Items.
//! The format is told from the text itself, not from the server's
//! content type, which is often wrong. Pure: no I/O.

use core.item { new_item, Item }
use core.xml { elements_named, first_element, child_text, element_text, attribute }
use core.times { parse_feed_time }
use core.html { html_to_plain_text }

/// A feed as read: its own title and home page, and its entries as
/// Items (kind `"feed"`, unread; the caller sets the source and folder).
share type ParsedFeed = { title: String, site_url: String, items: [Item] }

/// The most entries kept from one fetch of a feed.
share let MOST_ENTRIES_A_FEED = 100

let ITEM_ID_PREFIX = "feed:"

/// `text`, the body of `feed_url`, read as whichever of RSS, Atom or JSON
/// Feed it is. `Err` names why when it is none of them.
share fn parse_feed(text: String, feed_url: String) -> Result<ParsedFeed, String> = {
    let trimmed = str.trim_start(text)
    if str.starts_with(trimmed, "{") => parse_json_feed(trimmed, feed_url)
    else if has_start_tag(trimmed, "feed") => Ok(parse_atom(trimmed, feed_url))
    else if has_start_tag(trimmed, "rss") || has_start_tag(trimmed, "rdf:RDF") || has_start_tag(trimmed, "channel") =>
        Ok(parse_rss(trimmed, feed_url))
    else => Err("not a feed: no <rss>, <feed> or JSON Feed in the response")
}

/// The id ohmen keeps an entry under: the feed's address and the entry's
/// own id (its guid, or else its link), so two feeds never share one.
share fn entry_id(feed_url: String, own_id: String) -> String = `${ITEM_ID_PREFIX}${feed_url}#${own_id}`

fn parse_rss(text: String, feed_url: String) -> ParsedFeed = {
    let channel = head_before(text, "<item")
    let entries = take(elements_named(text, "item"), MOST_ENTRIES_A_FEED)
    {
        title: child_text(channel, "title"),
        site_url: child_text(channel, "link"),
        items: map(entries, (entry) => rss_entry_item(entry.inner, feed_url)),
    }
}

fn rss_entry_item(inner: String, feed_url: String) -> Item = {
    let link = child_text(inner, "link")
    let guid = child_text(inner, "guid")
    let published = first_present([child_text(inner, "pubDate"), child_text(inner, "dc:date"), child_text(inner, "updated")])
    let content = first_present([child_text(inner, "content:encoded"), child_text(inner, "description")])
    new_item({
        id: entry_id(feed_url, first_present([guid, link, child_text(inner, "title")])),
        kind: "feed",
        title: clean_title(child_text(inner, "title")),
        url: if link != "" => link else => (if str.starts_with(guid, "http") => guid else => ""),
        time: parse_feed_time(published) ?? 0,
        author: first_present([child_text(inner, "dc:creator"), child_text(inner, "author")]),
        summary: content,
    })
}

fn parse_atom(text: String, feed_url: String) -> ParsedFeed = {
    let head = head_before(text, "<entry")
    let entries = take(elements_named(text, "entry"), MOST_ENTRIES_A_FEED)
    {
        title: child_text(head, "title"),
        site_url: atom_link(head),
        items: map(entries, (entry) => atom_entry_item(entry.inner, feed_url)),
    }
}

fn atom_entry_item(inner: String, feed_url: String) -> Item = {
    let link = atom_link(inner)
    let published = first_present([child_text(inner, "published"), child_text(inner, "updated")])
    let author = match first_element(inner, "author") {
        () => "",
        element => child_text(element.inner, "name"),
    }
    new_item({
        id: entry_id(feed_url, first_present([child_text(inner, "id"), link])),
        kind: "feed",
        title: clean_title(child_text(inner, "title")),
        url: link,
        time: parse_feed_time(published) ?? 0,
        author: author,
        summary: first_present([child_text(inner, "content"), child_text(inner, "summary")]),
    })
}

// An Atom element's page: its `<link rel="alternate">`, or a link with no
// rel, or failing those the first link.
fn atom_link(text: String) -> String = {
    let links = elements_named(text, "link")
    let alternate = find(links, (link) => attribute(link, "rel") == "alternate")
        ?? find(links, (link) => attribute(link, "rel") == "")
        ?? first(links)
    if alternate == () => "" else => attribute(alternate, "href")
}

fn parse_json_feed(text: String, feed_url: String) -> Result<ParsedFeed, String> = {
    let document = json.parse(text)?
    if typeof(document.items) != "List" => return Err("not a JSON Feed: no items")
    let entries = take(document.items, MOST_ENTRIES_A_FEED)
    Ok({
        title: show(document.title ?? ""),
        site_url: show(document.home_page_url ?? ""),
        items: map(entries, (entry) => json_entry_item(entry, feed_url)),
    })
}

fn json_entry_item(entry: Any, feed_url: String) -> Item = {
    let url = show(entry.url ?? entry.external_url ?? "")
    let author_record = entry.author ?? first(entry.authors ?? [])
    let author = if author_record == () => "" else => show(author_record.name ?? "")
    new_item({
        id: entry_id(feed_url, show(entry.id ?? url)),
        kind: "feed",
        title: clean_title(show(entry.title ?? first_line(show(entry.content_text ?? "")))),
        url: url,
        time: parse_feed_time(show(entry.date_published ?? entry.date_modified ?? "")) ?? 0,
        author: author,
        summary: show(entry.content_html ?? entry.content_text ?? entry.summary ?? ""),
    })
}

// A title as a list shows it: one line, any markup a publisher left in it
// gone.
// Does `text` open an element named `name`? Only the start tag is looked
// for: a feed cut short has no end tag.
fn has_start_tag(text: String, name: String) -> Bool = unwrap(re.is_match(`<${name}[\\s>]`, text))

fn clean_title(title: String) -> String = if str.index_of(title, "<") == () => collapse(title) else => html_to_plain_text(title)

fn collapse(text: String) -> String = str.trim(unwrap(re.replace("\\s+", text, " ")))

fn first_line(text: String) -> String = first(str.lines(text)) ?? ""

fn first_present(values: [String]) -> String = find(values, (value) => value != "") ?? ""

fn head_before(text: String, marker: String) -> String = match str.index_of(text, marker) {
    () => text,
    at => str.substring(text, 0, at),
}
