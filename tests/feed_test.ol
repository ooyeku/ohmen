//! Feeds: the XML reader, RSS, Atom and JSON Feed into Items, the dates
//! they write, and HTML read as text. Fixtures under tests/fixtures/.
use core.xml { decode_entities, elements_named, child_text, markup_pieces }
use core.feed { feed_asked_for, parse_feed, entry_id }
use core.times { parse_feed_time }
use core.html { html_to_document, document_lines, html_to_plain_text, wrap_words }

let FIXTURES = "tests/fixtures/"

fn fixture(name) = unwrap(fs.read_file(FIXTURES + name))

test "entities and character references decode; unknown names stay" {
    assert_eq(decode_entities("Tom &amp; Jerry&#8217;s &#x2014; &rsquo; &bogus;"), "Tom & Jerry’s — ’ &bogus;")
}

test "markup splits into text, tags, CDATA and comments in order" {
    let pieces = markup_pieces("a<b>c<![CDATA[<d>]]><!-- x -->e")
    assert_eq(map(pieces, (piece) => piece[0]), ["text", "tag", "text", "cdata", "comment", "text"])
}

test "an element is found by name and its text reads through CDATA" {
    let text = "<item><title><![CDATA[One <b>bold</b>]]></title></item><item><title>Two &amp; three</title></item>"
    let titles = map(elements_named(text, "item"), (element) => child_text(element.inner, "title"))
    assert_eq(titles, ["One <b>bold</b>", "Two & three"])
}

test "RSS 2.0: titles, links, guids, dates, authors and content" {
    let parsed = unwrap(parse_feed(fixture("rss.xml"), "https://lamplight.example/rss"))
    assert_eq(parsed.title, "Lamplight Notes")
    assert_eq(parsed.site_url, "https://lamplight.example/")
    assert_eq(len(parsed.items), 3)
    let first_item = parsed.items[0]
    assert_eq(first_item.title, "Caching & the first frame")
    assert_eq(first_item.id, entry_id("https://lamplight.example/rss", "lamplight-41"))
    assert_eq(first_item.time, parse_feed_time("2026-12-15T14:05:00Z"))
    assert_eq(first_item.author, "Ada Park")
    assert(str.contains(first_item.summary, "<a href=\"https://lamplight.example/fetch\">"))
    assert_eq(parsed.items[1].title, "Why ETags matter")
    assert_eq(parsed.items[2].url, "https://lamplight.example/no-link")
}

test "Atom: the alternate link, published before updated, the author's name" {
    let parsed = unwrap(parse_feed(fixture("atom.xml"), "https://harbor.example/feed.xml"))
    assert_eq(parsed.title, "Harbor Engineering")
    assert_eq(parsed.site_url, "https://harbor.example/")
    let shipped = parsed.items[0]
    assert_eq(shipped.url, "https://harbor.example/2026/12/15/shipping-2.0/")
    assert_eq(shipped.time, parse_feed_time("2026-12-15T10:00:00Z"))
    assert_eq(shipped.author, "The Harbor Team")
    assert_eq(html_to_plain_text(shipped.summary), "We shipped 2.0 today.")
    assert_eq(parsed.items[1].title, "Notes from the field")
    assert_eq(parsed.items[1].url, "https://harbor.example/notes/")
}

test "JSON Feed: the items, their HTML and their dates" {
    let parsed = unwrap(parse_feed(fixture("jsonfeed.json"), "https://www.jsonfeed.org/feed.json"))
    assert_eq(parsed.title, "JSON Feed")
    assert(len(parsed.items) >= 1)
    assert_eq(parsed.items[0].title, "JSON Feed version 1.1")
    assert(parsed.items[0].time > 0)
}

test "an arXiv list keeps its own new papers, each with its abstract alone" {
    let paper = (number, kind) => `<item><title>Paper ${number}</title><link>https://arxiv.org/abs/${number}</link><description>arXiv:${number}v1 Announce Type: ${kind} Abstract: What paper ${number} found.</description><arxiv:announce_type>${kind}</arxiv:announce_type></item>`
    let parsed = unwrap(parse_feed(`<rss><channel><title>cs.HC updates</title>${paper("1", "new")}${paper("2", "cross")}${paper("3", "replace")}</channel></rss>`, "https://rss.arxiv.org/rss/cs.HC"))
    assert_eq(map(parsed.items, (item) => (item.title, item.summary)), [("Paper 1", "What paper 1 found.")])
    let signed = unwrap(parse_feed("<rss><channel><item><title>A</title><link>https://arxiv.org/abs/9</link><dc:creator>G. Nor\\'en, J. M\\\"{u}ller</dc:creator></item></channel></rss>", "https://rss.arxiv.org/rss/cs.AI"))
    assert_eq(signed.items[0].author, "G. Nore\u{301}n, J. Mu\u{308}ller")
}

test "a project's release carries its name, unless the title has it" {
    let release = (title) => `<entry><id>${title}</id><title>${title}</title><updated>2026-12-13T20:18:37Z</updated></entry>`
    let parsed = unwrap(parse_feed(`<feed><title>Release notes from rust</title>${release("v1.2")}${release("[release-branch.1] Rust 1.3")}</feed>`, "https://github.com/rust-lang/rust/releases.atom"))
    assert_eq(parsed.title, "rust")
    assert_eq(map(parsed.items, (item) => item.title), ["rust v1.2", "Rust 1.3"])
}

test "a project, an arXiv category or words name what to follow" {
    assert_eq(feed_asked_for(["ziglang/zig"]), { url: "https://github.com/ziglang/zig/releases.atom", folder: "Releases" })
    assert_eq(feed_asked_for(["arxiv", "cs.LG"]), { url: "https://rss.arxiv.org/rss/cs.LG", folder: "Research" })
    let search = feed_asked_for(["arxiv", "agent", "memory"])
    assert(str.contains(search.url, "export.arxiv.org/api/query?") && search.folder == "Research")
    assert_eq(feed_asked_for(["https://a.example/rss", "My", "Blogs"]), { url: "https://a.example/rss", folder: "My Blogs" })
}

test "a broken feed still gives the entries it can" {
    let parsed = unwrap(parse_feed(fixture("broken.xml"), "https://broken.example/rss"))
    assert_eq(map(parsed.items, (item) => item.url), ["https://broken.example/1", "https://broken.example/2", "https://broken.example/3"])
}

test "text that is no feed is an error that says so" {
    assert(is_err(parse_feed("<html><body>hi</body></html>", "https://x.example/")))
    assert(is_err(parse_feed("{\"nope\": 1}", "https://x.example/")))
}

test "RFC 822 and RFC 3339 dates, with their zones" {
    let moment = parse_feed_time("2026-12-15T14:05:00Z")
    assert_eq(parse_feed_time("Tue, 15 Dec 2026 14:05:00 GMT"), moment)
    assert_eq(parse_feed_time("Tue, 15 Dec 2026 09:05:00 -0500"), moment)
    assert_eq(parse_feed_time("15 Dec 2026 09:05 EST"), moment)
    assert_eq(parse_feed_time("2026-12-15T16:05:00.5+02:00"), moment)
    assert_eq(parse_feed_time("not a date"), ())
}

test "an article reads as blocks with numbered links listed at the end" {
    let document = html_to_document("<script>x()</script><h2>Title</h2><p>See <a href=\"https://a.example\">this</a> and <a href=\"#top\">that</a>.</p><ul><li>one</li><li>two</li></ul>")
    assert_eq(map(document.blocks, (block) => block.kind), ["heading", "paragraph", "item", "item"])
    assert_eq(document.blocks[1].text, "See this [1] and that.")
    assert_eq(document.links, ["https://a.example"])
    let lines = map(document_lines(document, 40), (line) => line.text)
    assert_eq(lines, ["Title", "", "See this [1] and that.", "", "• one", "• two", "", "Links", "[1] https://a.example"])
}

test "words wrap at the measure and a long word is cut" {
    assert_eq(wrap_words("the quick brown fox", 9), ["the quick", "brown fox"])
    assert_eq(wrap_words("abcdefghij", 4), ["abcd", "efgh", "ij"])
}
