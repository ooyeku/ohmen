//! Headlines: one story from many outlets, ranked by how many carry it;
//! links compared without their tracking; duplicates across sources.
use core.headlines { telling_words, is_same_story, top_stories, headlines_by_group, canonical_url, duplicate_ids }
use core.item { new_item }

let NOW = 1797355673
let SECONDS_AN_HOUR = 3600

fn headline(id, title, source, hours_ago = 1) = new_item({ id: id, kind: "headline", title: title, source: source, url: "https://" + source + "/" + id, time: NOW - hours_ago * SECONDS_AN_HOUR })

test "a headline's telling words leave out the common ones" {
    assert_eq(telling_words("The Fed raises rates, again"), ["fed", "raise", "rate", "again"])
}

test "two wordings of one story are the same story; different stories are not" {
    let first_words = telling_words("Fed raises interest rates by half a point")
    assert(is_same_story(first_words, telling_words("US Federal Reserve: Fed raises interest rates half point")))
    assert(!is_same_story(first_words, telling_words("Storm closes schools across the northeast")))
}

test "stories carried by more sources rank first; old ones are left out" {
    let items = [
        headline("a1", "Fed raises interest rates by half a point", "bbc.co.uk"),
        headline("a2", "Fed raises interest rates half point in surprise move", "npr.org"),
        headline("a3", "Fed raises interest rates again, half point", "theguardian.com"),
        headline("b1", "Storm closes schools across the northeast", "npr.org", 0),
        headline("c1", "Ancient bridge found under river", "bbc.co.uk", 50),
    ]
    let stories = top_stories(items, NOW)
    assert_eq(len(stories), 2)
    assert_eq(len(stories[0].sources), 3)
    assert_eq(stories[1].lead.id, "b1")
    assert_eq(len(top_stories(items, NOW, 1)), 1)
}

test "a story an earlier group shows is not shown again in a later one" {
    let items = [
        { ...headline("w1", "Brazil Indigenous chief and Guardian of the Amazon dies", "bbc.co.uk"), folder: "World" },
        { ...headline("s1", "Guardian of the Amazon chief Raoni dies aged 94", "theguardian.com"), folder: "Science" },
        { ...headline("s2", "Ancient bridge found under river", "bbc.co.uk"), folder: "Science" },
    ]
    let grouped = headlines_by_group(items, NOW)
    assert_eq(map(grouped, (entry) => (entry.group, map(entry.stories, (story) => story.lead.id))), [("World", ["w1"]), ("Science", ["s2"])])
}

test "links compare without scheme, www, tracking or a final slash" {
    assert_eq(canonical_url("https://www.Example.com/post/?utm_source=hn&id=3#top"), canonical_url("http://example.com/post?id=3"))
    assert_eq(canonical_url("https://a.example/x/"), "a.example/x")
}

test "the second item with a link already seen is a duplicate" {
    let items = [new_item({ id: "hn:1", url: "https://a.example/x" }), new_item({ id: "feed:f#1", url: "http://www.a.example/x/?utm_medium=rss" }), new_item({ id: "feed:f#2", url: "https://b.example" })]
    assert_eq(duplicate_ids(items), ["feed:f#1"])
}
