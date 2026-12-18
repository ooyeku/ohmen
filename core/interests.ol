//! interests: what the setup offers to follow. Each has the feeds, the
//! headline sources and the topic it brings, so ticking one fills
//! several views at once. Pure.

use core.config { DEFAULT_FEEDS, RESEARCH_AND_RELEASES }
use core.headlines { DEFAULT_HEADLINE_SOURCES }
use core.topics { Topic, FIRST_INDUSTRIES, topic_named }

/// A feed an interest brings: where it is, what it is called, its folder
/// and its kind ("feed" or "headline").
share type OfferedFeed = { url: String, title: String, folder: String, kind: String }

/// Something to follow: its name, what it brings in a few words, its
/// feeds and its topic.
share type Interest = { name: String, words: String, feeds: [OfferedFeed], topic: Topic }

/// An interest in the setup's list: ticked or not, and whether it was
/// when the list opened.
share type InterestChoice = { name: String, is_on: Bool, was_on: Bool }

/// What the ticks come to: the feeds to follow and to stop following,
/// and the industries there are afterwards.
share type InterestChanges = { added: [OfferedFeed], dropped: [String], industries: [Topic] }

fn feeds_in(feeds: [Map], folders: [String]) -> [OfferedFeed] = map(filter(feeds, (feed) => contains(folders, feed.folder)), (feed) => { ...feed, kind: "feed" })
fn headlines_in(group: String) -> [OfferedFeed] = map(filter(DEFAULT_HEADLINE_SOURCES, (feed) => feed.folder == group), (feed) => { ...feed, kind: "headline" })
fn posts(folder: String, sources: [(String, String)]) -> [OfferedFeed] = map(sources, ((title, url)) => { url: url, title: title, folder: folder, kind: "feed" })

/// What the setup offers, in order.
share let INTERESTS: [Interest] = [
    {
        name: "Tech", words: "engineering blogs, tech headlines, AI",
        feeds: feeds_in(DEFAULT_FEEDS, ["Blogs", "Engineering"]) + headlines_in("Tech"),
        topic: { name: "AI", words: ["ai", "llm", "openai", "anthropic", "machine learning"], symbols: ["NVDA", "MSFT", "GOOGL", "AMD"] },
    },
    {
        name: "Markets", words: "business headlines, the Fed, the economy",
        feeds: posts("Markets", [("MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_topstories"), ("Calculated Risk", "https://calculatedriskblog.com/feeds/posts/default"), ("Federal Reserve", "https://www.federalreserve.gov/feeds/press_all.xml")]) + headlines_in("Business"),
        topic: { name: "Rates", words: ["fed", "federal reserve", "interest rates", "interest rate", "inflation", "rate cut", "rate hike"], symbols: [] },
    },
    {
        name: "World news", words: "world headlines, UN News, Rest of World",
        feeds: posts("World", [("Rest of World", "https://restofworld.org/feed/latest"), ("UN News", "https://news.un.org/feed/subscribe/en/news/all/rss.xml")]) + headlines_in("World"),
        topic: { name: "Elections", words: ["election", "elections", "referendum", "ballot"], symbols: [] },
    },
    {
        name: "Science", words: "science headlines, Quanta, arXiv papers",
        feeds: posts("Science", [("Quanta Magazine", "https://www.quantamagazine.org/feed/")]) + feeds_in(RESEARCH_AND_RELEASES, ["Research"]) + headlines_in("Science"),
        topic: { name: "Space", words: ["nasa", "spacex", "asteroid", "telescope", "astronomers"], symbols: [] },
    },
    {
        name: "CX / CRM", words: "customer experience news and companies",
        feeds: posts("CX / CRM", [("CX Today", "https://www.cxtoday.com/feed/"), ("CX Dive", "https://www.customerexperiencedive.com/feeds/news/"), ("Salesforce Ben", "https://www.salesforceben.com/feed/"), ("HubSpot Developers", "https://developers.hubspot.com/blog/rss.xml")]),
        topic: FIRST_INDUSTRIES[0],
    },
    {
        name: "Open source", words: "language blogs, new releases",
        feeds: posts("Open source", [("Google Open Source", "https://opensource.googleblog.com/feeds/posts/default"), ("Open Source Initiative", "https://opensource.org/feed")]) + feeds_in(DEFAULT_FEEDS, ["Languages"]) + feeds_in(RESEARCH_AND_RELEASES, ["Releases"]),
        topic: { name: "Open source", words: ["open source", "open-source", "linux", "rust"], symbols: [] },
    },
]

/// How many of an interest's feeds are followed.
share fn followed_count(interest: Interest, followed: [String]) -> Int = len(filter(interest.feeds, (feed) => contains(followed, feed.url)))

/// The setup's list: everything ticked on a first run, later what is
/// followed whole, the feeds and the topic.
share fn interest_choices(followed: [String], industries: [Topic], is_first: Bool) -> [InterestChoice] = map(INTERESTS, (interest) => {
    let is_on = is_first || followed_count(interest, followed) == len(interest.feeds) && topic_named(industries, interest.topic.name) != ()
    { name: interest.name, is_on: is_on, was_on: is_on }
})

/// What the ticks change. On a first run nothing has been chosen yet, so
/// an interest left out takes its starting feeds with it; later only one
/// that was ticked does, and a feed a ticked interest has too stays.
share fn interest_changes(choices: [InterestChoice], followed: [String], industries: [Topic], is_first: Bool) -> InterestChanges = {
    let chosen = (wanted) => filter(INTERESTS, (interest) => {
        let choice = first(filter(choices, (each) => each.name == interest.name))
        choice != () && choice.is_on == wanted && (is_first || choice.was_on != wanted)
    })
    let (taken, left) = (chosen(true), chosen(false))
    let names_on = map(filter(choices, (choice) => choice.is_on), (choice) => choice.name)
    let kept_urls = flatten(map(filter(INTERESTS, (interest) => contains(names_on, interest.name)), (interest) => map(interest.feeds, (feed) => feed.url)))
    let added = filter(flatten(map(taken, (interest) => interest.feeds)), (feed) => !contains(followed, feed.url))
    let dropped = filter(flatten(map(left, (interest) => map(interest.feeds, (feed) => feed.url))), (url) => contains(followed, url) && !contains(kept_urls, url))
    let left_topics = map(left, (interest) => interest.topic.name)
    let stay = filter(industries, (topic) => !contains(left_topics, topic.name))
    let new_topics = filter(map(taken, (interest) => interest.topic), (topic) => topic_named(stay, topic.name) == ())
    { added: added, dropped: dropped, industries: stay + new_topics }
}
