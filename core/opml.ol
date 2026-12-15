//! opml: the list of feeds other readers import and export. An outline
//! with an `xmlUrl` is a feed; the outline around it, when it has none,
//! is its folder (one level, as most readers keep them). Pure: no I/O.

use core.xml { markup_pieces, attributes_of_tag, tag_name, is_end_tag }

/// A feed the reader follows: its address, the title it is shown under,
/// and the folder it sits in (`""` for none).
share type FeedSubscription = { url: String, title: String, folder: String }

/// The feeds in an OPML document, in order, each address once.
share fn parse_opml(text: String) -> [FeedSubscription] = {
    let mut feeds = []
    let mut folders = []
    let mut seen = #{}
    for (kind, piece) in markup_pieces(text) {
        if kind == "tag" && tag_name(piece) == "outline" => {
            if is_end_tag(piece) => { folders = take(folders, max(0, len(folders) - 1)) }
            else => {
                let attributes = attributes_of_tag(piece)
                let url = str.trim(attributes.xmlUrl ?? attributes.xmlurl ?? "")
                let title = attributes.title ?? attributes.text ?? url
                let self_closing = str.ends_with(piece, "/>")
                if url != "" && seen[url] == () => {
                    feeds = feeds + [{ url: url, title: title, folder: last(folders) ?? "" }]
                    seen = map_set(seen, url, true)
                }
                if !self_closing => { folders = folders + [if url == "" => title else => last(folders) ?? ""] }
            }
        }
    }
    feeds
}

/// `feeds` as an OPML document, grouped by folder.
share fn feeds_to_opml(feeds: [FeedSubscription], title: String = "ohmen feeds") -> String = {
    let folders = col.unique(map(feeds, (feed) => feed.folder))
    let mut lines = [
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
        "<opml version=\"2.0\">",
        `  <head><title>${escape(title)}</title></head>`,
        "  <body>",
    ]
    for folder in folders {
        let members = filter(feeds, (feed) => feed.folder == folder)
        let indent = if folder == "" => "    " else => "      "
        if folder != "" => { lines = lines + [`    <outline text="${escape(folder)}" title="${escape(folder)}">`] }
        for feed in members {
            lines = lines + [`${indent}<outline type="rss" text="${escape(feed.title)}" title="${escape(feed.title)}" xmlUrl="${escape(feed.url)}"/>`]
        }
        if folder != "" => { lines = lines + ["    </outline>"] }
    }
    str.join(lines + ["  </body>", "</opml>"], "\n") + "\n"
}

fn escape(text: String) -> String = text
    |> str.replace("&", "&amp;")
    |> str.replace("\"", "&quot;")
    |> str.replace("<", "&lt;")
    |> str.replace(">", "&gt;")
