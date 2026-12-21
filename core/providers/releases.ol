//! releases: when the main figures on the American economy come out and
//! what they last said, from FRED, the St. Louis Fed's data. It needs a
//! free key, which sources/net.ol adds. Pure: no I/O.

/// A release worth knowing the day of: FRED's name for it, ours, the
/// series that holds its figure and how that is asked for (`"lin"` as it
/// is, `"pc1"` the change on a year before, `"pch"` on the month before).
share type MainRelease = { title: String, label: String, series: String, units: String }

/// A release on a day, with what it last said (`""` when not known).
share type EconomicRelease = { date: String, label: String, reading: String }

/// The releases followed.
share let MAIN_RELEASES: [MainRelease] = [
    { title: "Consumer Price Index", label: "Consumer prices", series: "CPIAUCSL", units: "pc1" },
    { title: "Employment Situation", label: "Jobs and unemployment", series: "UNRATE", units: "lin" },
    { title: "Gross Domestic Product", label: "GDP", series: "A191RL1Q225SBEA", units: "lin" },
    { title: "Personal Income and Outlays", label: "PCE prices", series: "PCEPI", units: "pc1" },
    { title: "Producer Price Index", label: "Producer prices", series: "PPIFIS", units: "pc1" },
    { title: "Advance Monthly Sales for Retail and Food Services", label: "Retail sales", series: "RSAFS", units: "pch" },
    { title: "FOMC Press Release", label: "The Fed's rate decision", series: "DFEDTARU", units: "lin" },
]

let FRED_API = "https://api.stlouisfed.org/fred/"
let SECONDS_A_DAY = 86400
let DAYS_AHEAD = 45

let UNIT_WORDS = #{ "lin": "%", "pc1": "% on the year", "pch": "% on the month" }

/// The URL of the days releases are due, from `now` on.
share fn release_days_url(now: Int) -> String = {
    let day = (moment) => to_string(unwrap(dates.from_epoch_day(moment / SECONDS_A_DAY)))
    FRED_API + "releases/dates?" + http.encode_query({ file_type: "json", include_release_dates_with_no_data: "true", sort_order: "asc", limit: "1000", realtime_start: day(now), realtime_end: day(now + DAYS_AHEAD * SECONDS_A_DAY) })
}

/// The URL of a release's last figure.
share fn last_reading_url(release: MainRelease) -> String =
    FRED_API + "series/observations?" + http.encode_query({ file_type: "json", series_id: release.series, units: release.units, sort_order: "desc", limit: "1" })

/// The answer to `release_days_url`: the main releases' days, soonest
/// first, without their readings.
share fn parse_release_days(text: String) -> Result<[EconomicRelease], String> = {
    let document = json.parse(text)?
    let due = filter(map(document.release_dates ?? [], (entry) => {
        let release = first(filter(MAIN_RELEASES, (each) => each.title == show(entry.release_name)))
        if release == () => () else => { date: show(entry.date), label: release.label, reading: "" }
    }), (release) => release != ())
    Ok(col.sort_by(col.unique(due), (release) => release.date))
}

/// The answer to `last_reading_url` in words, `""` when there is none.
share fn parse_last_reading(text: String, release: MainRelease) -> String = {
    let document = unwrap_or(json.parse(text), #{})
    let latest = first(document.observations ?? [])
    let value = if latest == () => Err("none") else => str.parse_float(show(latest.value))
    match value {
        Ok(figure) => str.fixed(figure, 1) + UNIT_WORDS[release.units],
        Err(_) => "",
    }
}
