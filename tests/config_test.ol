//! Settings, the schedule and OPML: defaults, wrong values named, the
//! wait after a failure, and feed lists in and out.
use core.config { default_config, config_from_text, DEFAULT_CONFIG_TEXT, wants_weather, config_text_with_list }
use core.schedule { new_slot, slot_after_success, slot_after_failure, due_names, wait_after, jitter_of, LONGEST_WAIT_SECONDS }
use core.opml { parse_opml, feeds_to_opml }

test "the default file reads back as the defaults" {
    let config = default_config()
    assert_eq(config.theme, "auto")
    assert_eq(config.hn.stories, 30)
    assert_eq(config.clocks, [{ label: "Local", zone: "local" }])
    assert(!wants_weather(config))
}

test "a setting left out keeps its default; one given wins" {
    let config = unwrap(config_from_text("theme = \"terminal\"\n[markets]\nwatchlist = [\"tsla\"]\n[[clocks]]\nlabel = \"NYC\"\nzone = \"America/New_York\""))
    assert_eq(config.theme, "terminal")
    assert_eq(config.markets.watchlist, ["TSLA"])
    assert_eq(config.markets.refresh_seconds, 30)
    assert_eq(config.clocks, [{ label: "NYC", zone: "America/New_York" }])
}

test "a wrong value is named, not guessed at" {
    assert_eq(config_from_text("theme = \"Neon Glow\""), Err("theme is Neon Glow: use one of auto, ink, paper, terminal, or a palette's name"))
    assert_eq(config_from_text("[hn]\nstories = 0"), Err("hn.stories must be from 5 to 100"))
    assert_eq(config_from_text("layout = \"wide\""), Err("layout is wide: use one of overview, reading, markets, focus, today"))
    assert_eq(config_from_text("[[calendars]]\nname = \"Work\"\nurl = \"ftp://x\""), Err("calendars[0].url must be an https:// or webcal:// address"))
    assert_eq(config_from_text("hn = 3"), Err("hn must be a table"))
    assert(is_err(config_from_text("this is = = not toml")))
}

test "every wrong value is named, not only the first" {
    let text = "[hn]\nstories = 0\n[markets]\nwatchlist = \"AAPL\"\n[ui]\nnotify = \"no\""
    assert_eq(config_from_text(text), Err("3 settings are wrong: hn.stories must be from 5 to 100; markets.watchlist must be a list; ui.notify must be true or false"))
}

test "favourites are written into config.toml, the rest of it kept" {
    let starred = config_text_with_list(DEFAULT_CONFIG_TEXT, "markets", "favourites", ["NVDA", "AAPL"])
    assert_eq(unwrap(config_from_text(starred)).markets.favourites, ["NVDA", "AAPL"])
    assert(str.contains(starred, "# Pinned to the top of the panel"))
    assert_eq(len(str.split(starred, "\n")), len(str.split(DEFAULT_CONFIG_TEXT, "\n")))
    let without_key = "theme = \"auto\"\n\n[markets]\nwatchlist = [\"AAPL\"]\n\n[weather]\nplace = \"\"\n"
    let added = config_text_with_list(without_key, "markets", "favourites", ["AAPL"])
    assert_eq(unwrap(config_from_text(added)).markets.favourites, ["AAPL"])
    assert_eq(unwrap(config_from_text(added)).weather.place, "")
    let no_section = config_text_with_list("theme = \"auto\"\n", "markets", "favourites", ["BTC-USD"])
    assert_eq(unwrap(config_from_text(no_section)).markets.favourites, ["BTC-USD"])
    assert_eq(default_config().ui.animation, true)
}

test "a source waits its pace after a success, longer after each failure" {
    let slot = new_slot(120)
    let jitter = jitter_of("hn", 120)
    assert(jitter >= 0 && jitter < 12)
    assert_eq(slot_after_success(slot, "hn", 1000).next_at, 1000 + 120 + jitter)
    let failed_twice = slot_after_failure(slot_after_failure(slot, "hn", 0), "hn", 1000)
    assert_eq(failed_twice.failures, 2)
    assert_eq(failed_twice.next_at, 1000 + 480 + jitter)
    assert_eq(slot_after_success(failed_twice, "hn", 2000).failures, 0)
    let failing = { ...slot, every: 3600, failures: 9 }
    assert(wait_after(failing, "x") <= LONGEST_WAIT_SECONDS + 360)
}

test "the due slots at a moment" {
    let slots = #{ "hn": { every: 120, failures: 0, next_at: 100 }, "feeds": { every: 900, failures: 0, next_at: 500 } }
    assert_eq(due_names(slots, 200), ["hn"])
    assert_eq(due_names(slots, 500), ["hn", "feeds"])
}

test "OPML: feeds in folders read in, and written back the same" {
    let text = "<opml version=\"1.0\"><body><outline text=\"Tech\"><outline type=\"rss\" text=\"Ars\" xmlUrl=\"https://ars.example/rss\"/><outline text=\"Dup\" xmlUrl=\"https://ars.example/rss\"/></outline><outline text=\"Loose &amp; Free\" xmlUrl=\"https://loose.example/feed\"/></body></opml>"
    let feeds = parse_opml(text)
    assert_eq(feeds, [{ url: "https://ars.example/rss", title: "Ars", folder: "Tech" }, { url: "https://loose.example/feed", title: "Loose & Free", folder: "" }])
    assert_eq(parse_opml(feeds_to_opml(feeds)), feeds)
}

test "views are known names, once each, and one stays; a setting is replaced over all its lines" {
    use core.config { DEFAULT_VIEWS, config_text_with_views, config_text_with }
    assert_eq(default_config().views, DEFAULT_VIEWS)
    assert_eq(unwrap(config_from_text("views = [\"feeds\", \"hn\", \"feeds\"]")).views, ["feeds", "hn"])
    for wrong in ["views = []", "views = [\"mail\"]"] { assert(is_err(config_from_text(wrong)), wrong) }
    let written = "# mine\nviews = [\n  \"hn\",\n  \"feeds\",\n]\n\n# news\n[hn]\nstories = 9\n"
    assert_eq(config_text_with_views(written, ["today"]), "# mine\nviews = [\"today\"]\n\n# news\n[hn]\nstories = 9\n")
    assert_eq(config_text_with_views("theme = \"ink\"\n\n# news\n[hn]\nstories = 9\n", ["hn"]), "theme = \"ink\"\n\nviews = [\"hn\"]\n\n# news\n[hn]\nstories = 9\n")
    assert_eq(unwrap(config_from_text(config_text_with(DEFAULT_CONFIG_TEXT, "weather", "latitude", "42.5"))).weather.latitude, 42.5)
}
