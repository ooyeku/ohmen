//! feed: RSS 2.0 (and RSS 1.0/RDF), Atom and JSON Feed, read into Items.
//! The format is told from the text itself, not from the server's
//! content type, which is often wrong. Two publishers are read with more
//! care: arXiv's lists keep each category's own new papers, and a GitHub
//! project's releases carry the project's name. Pure: no I/O.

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

/// The folders arXiv's lists and projects' releases are followed in.
share let RESEARCH_FOLDER = "Research"
share let RELEASES_FOLDER = "Releases"

/// The folders with a tab of their own only: a day's papers would bury
/// everything else under All.
share let SET_APART_FOLDERS = [RESEARCH_FOLDER]

let ARXIV_LISTS = "https://rss.arxiv.org/rss/"
/// arXiv's search, which asks for a pause between requests.
share let ARXIV_SEARCH = "https://export.arxiv.org/api/query?"
let MOST_PAPERS_FOUND = 50
// A paper's abstract comes after its number and how it was announced.
let ABSTRACT_MARK = "Abstract:"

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
    let entries = take(filter(elements_named(text, "item"), (entry) => is_first_announced(entry.inner)), MOST_ENTRIES_A_FEED)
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
        author: without_tex(first_present([child_text(inner, "dc:creator"), child_text(inner, "author")])),
        summary: abstract_of(content),
    })
}

// arXiv lists a paper again in every category it touches and at every
// revision; only its first appearance, in its own category, is kept.
fn is_first_announced(inner: String) -> Bool = contains(["", "new"], child_text(inner, "arxiv:announce_type"))

fn abstract_of(content: String) -> String = {
    let mark_at = if str.starts_with(content, "arXiv:") => str.index_of(content, ABSTRACT_MARK) else => ()
    if mark_at == () => content else => str.trim(str.substring(content, mark_at + str.length(ABSTRACT_MARK), str.length(content)))
}

// arXiv writes an accented letter as TeX does (`Nor\'en`). The letter's
// accent is written after it, which is how a terminal joins the two.
fn without_tex(author: String) -> String =
    if !str.contains(author, "\\") => author
    else => fold(map_keys(TEX_ACCENTS), author, (text, mark) => str.replace(unwrap(re.replace("\\\\" + mark + "\\{?([A-Za-z])\\}?", text, "${1}" + TEX_ACCENTS[mark])), "{}", ""))

let TEX_ACCENTS = #{ "'": "\u{301}", "`": "\u{300}", "\"": "\u{308}", "\\^": "\u{302}", "~": "\u{303}", "c ?": "\u{327}", "v ?": "\u{30c}" }

/// What is followed for `words`: a feed's address and the folder after
/// it, a GitHub project (`open-lang/olang`) for its releases, or `arxiv`
/// and a category (`cs.HC`) or words to look for in new papers.
share fn feed_asked_for(words: [String]) -> { url: String, folder: String } = {
    let name = first(words) ?? ""
    let rest = str.join(skip(words, 1), " ")
    if str.to_lower(name) == "arxiv" && rest != "" => { url: arxiv_url(rest), folder: RESEARCH_FOLDER }
    else if unwrap(re.is_match("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", name)) => { url: `https://github.com/${name}/releases.atom`, folder: if rest == "" => RELEASES_FOLDER else => rest }
    else => { url: name, folder: rest }
}

fn arxiv_url(topic: String) -> String =
    if unwrap(re.is_match("^[a-z-]+(\\.[A-Za-z-]+)?$", topic)) && str.contains(topic, ".") => ARXIV_LISTS + topic
    else => ARXIV_SEARCH + http.encode_query({ search_query: `all:"${topic}"`, sortBy: "submittedDate", sortOrder: "descending", max_results: MOST_PAPERS_FOUND })

fn parse_atom(text: String, feed_url: String) -> ParsedFeed = {
    let head = head_before(text, "<entry")
    let entries = take(elements_named(text, "entry"), MOST_ENTRIES_A_FEED)
    {
        title: atom_title(child_text(head, "title"), feed_url),
        site_url: atom_link(head),
        items: map(entries, (entry) => with_project_named(atom_entry_item(entry.inner, feed_url), feed_url)),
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

// A GitHub project's releases or tags: the project's name, or "".
fn released_project(feed_url: String) -> String = match re.captures("^https://github\\.com/[^/]+/([^/]+)/(releases|tags)\\.atom$", feed_url) {
    Ok(parts) if parts != () => parts[1],
    _ => "",
}

// A release is titled by its version alone, so the project goes before
// it, unless the title says it already. A branch's name in brackets says
// nothing to a reader.
fn with_project_named(item: Item, feed_url: String) -> Item = {
    let project = released_project(feed_url)
    if project == "" => return item
    let title = unwrap(re.replace("^\\[[^\\]]*\\] ", item.title, ""))
    { ...item, title: if str.contains(str.to_lower(title), str.to_lower(project)) => title else => project + " " + title }
}

// The name a feed goes by: a project's for its releases, the words looked
// for in a search of arXiv's.
fn atom_title(title: String, feed_url: String) -> String = {
    let project = released_project(feed_url)
    if project != "" => return project
    match re.captures("search_query=all:\"([^\"]+)\"", title) {
        Ok(parts) if parts != () => "arXiv: " + parts[1],
        _ => title,
    }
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
