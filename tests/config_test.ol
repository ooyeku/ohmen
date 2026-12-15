//! Settings, the schedule and OPML: defaults, wrong values named, the
//! wait after a failure, and feed lists in and out.
use core.config { default_config, config_from_text, DEFAULT_CONFIG_TEXT, wants_weather }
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
    let config = unwrap(config_from_text("theme = \"paper\"\n[markets]\nwatchlist = [\"tsla\"]\n[[clocks]]\nlabel = \"NYC\"\nzone = \"America/New_York\""))
    assert_eq(config.theme, "paper")
    assert_eq(config.markets.watchlist, ["TSLA"])
    assert_eq(config.markets.refresh_seconds, 30)
    assert_eq(config.clocks, [{ label: "NYC", zone: "America/New_York" }])
}

test "a wrong value is named, not guessed at" {
    assert_eq(config_from_text("theme = \"neon\""), Err("theme is neon: use one of auto, ink, paper, terminal"))
    assert_eq(config_from_text("[hn]\nstories = 0"), Err("hn.stories must be from 5 to 100"))
    assert(is_err(config_from_text("this is = = not toml")))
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
