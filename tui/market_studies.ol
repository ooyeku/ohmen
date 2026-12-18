//! market_studies: the studies i goes through on a symbol's page, each a
//! preset: what it draws over the price, its pane under it, and what it
//! marks on the axis. Over a month or longer they come from the daily
//! prices, so a 200-day average is one whatever the range shows; over a
//! day or five from the steps on the chart.

use core.market_data { DailyHistory, index_at }
use core.providers.quotes { Quote, price_words }
use core.studies { Studied, moving_average, relative_strength, bollinger_bands, average_true_range, convergence, volume_weighted_price, crossings }
use tui.chart_drawing { ChartLine, ChartPane }

/// The studies, in the order i goes through them; `""` is none.
share let STUDIES = ["", "trend", "momentum", "volatility", "macd"]

/// What each study is called.
share let STUDY_NAMES = #{ "": "no study", "trend": "trend", "momentum": "momentum", "volatility": "volatility", "macd": "MACD" }

/// What a study adds to a chart; `turns` are the moments it marks on the
/// axis, with words for the cursor.
share type StudyDrawing = { overlays: [ChartLine], pane: ChartPane | (), turns: [Turn] }

/// A moment a study marks.
share type Turn = { time: Int, words: String }

let NOTHING = { overlays: [], pane: (), turns: [] }
let INTRADAY = ["1d", "5d"]
let STRENGTH_STEPS = 14
let BAND_STEPS = 20
let BAND_WIDTHS = 2.0

// The prices a study is worked out from: when, and the step of each of
// the chart's points in them.
type Source = { times: [Int], closes: [Float], highs: [Float], lows: [Float], volumes: [Int], steps: [Int] }

/// `study` for the chart of `shown`, with the daily prices when they are
/// there.
share fn study_drawing(study: String, shown: Quote, history: DailyHistory | ()) -> StudyDrawing = {
    let is_intraday = contains(INTRADAY, shown.range)
    if study == "" || (!is_intraday && history == ()) => return NOTHING
    let from_chart = { times: shown.times, closes: shown.points, highs: shown.highs, lows: shown.lows, volumes: shown.volumes, steps: map(0..len(shown.points), (index) => index) }
    let source = if is_intraday => from_chart else => daily_source(shown, history)
    match study {
        "trend" => if shown.range == "1d" => paid_so_far(source) else if history == () => NOTHING else => long_averages(daily_source(shown, history)),
        "momentum" => momentum(source),
        "volatility" => volatility(source),
        _ => macd(source),
    }
}

// The daily prices, each of the chart's points at the last day before
// the next point begins, so a week's point has its Friday.
fn daily_source(shown: Quote, history: DailyHistory) -> Source = {
    let bars = history.bars
    let count = len(shown.times)
    let steps = map(0..count, (index) => index_at(bars.times, if index + 1 < count && !contains(INTRADAY, shown.range) => shown.times[index + 1] - 1 else if contains(INTRADAY, shown.range) => shown.times[index] else => last(bars.times)))
    { times: bars.times, closes: bars.points, highs: bars.highs, lows: bars.lows, volumes: bars.volumes, steps: steps }
}

// A study's values at the chart's points.
fn at_points(values: Studied, source: Source) -> Studied = map(source.steps, (step) => if step < 0 => () else => values[step])

// The day's average price paid, by volume.
fn paid_so_far(source: Source) -> StudyDrawing =
    { ...NOTHING, overlays: [{ name: "VWAP", values: volume_weighted_price(source.highs, source.lows, source.closes, source.volumes), style: "warn" }] }

fn long_averages(source: Source) -> StudyDrawing = {
    let (short, long) = (moving_average(source.closes, 50), moving_average(source.closes, 200))
    {
        overlays: [{ name: "SMA 50", values: at_points(short, source), style: "warn" }, { name: "SMA 200", values: at_points(long, source), style: "accent" }],
        pane: (),
        turns: map(crossings(short, long), ((index, is_above)) => { time: source.times[index], words: `50-day average goes ${if is_above => "above" else => "below"} the 200-day` }),
    }
}

fn momentum(source: Source) -> StudyDrawing = {
    let strength = at_points(relative_strength(source.closes, STRENGTH_STEPS), source)
    { ...NOTHING, pane: { name: "RSI", low: 0.0, high: 100.0, lines: [{ name: "RSI 14", values: strength, style: "accent" }], guides: [30.0, 70.0], bars: [] } }
}

fn volatility(source: Source) -> StudyDrawing = {
    let bands = bollinger_bands(source.closes, BAND_STEPS, BAND_WIDTHS)
    let reach = at_points(average_true_range(source.highs, source.lows, source.closes, STRENGTH_STEPS), source)
    let known = filter(reach, (value) => value != ())
    let (least, most) = if len(known) == 0 => (0.0, 1.0) else => (min(known), max(known))
    let room = math.max((most - least) * 0.1, 0.0001)
    {
        overlays: [{ name: "upper band", values: at_points(bands.upper, source), style: "warn" }, { name: "average 20", values: at_points(bands.middle, source), style: "muted" }, { name: "lower band", values: at_points(bands.lower, source), style: "warn" }],
        pane: { name: "ATR", low: least - room, high: most + room, lines: [{ name: "ATR 14", values: reach, style: "accent" }], guides: [least, most], bars: [] },
        turns: [],
    }
}

fn macd(source: Source) -> StudyDrawing = {
    let found = convergence(source.closes)
    let (line, signal, apart) = (at_points(found.line, source), at_points(found.signal, source), at_points(found.apart, source))
    let known = map(filter(line + signal + apart, (value) => value != ()), math.abs)
    let reach = if len(known) == 0 => 1.0 else => math.max(max(known) * 1.05, 0.0001)
    { ...NOTHING, pane: { name: "MACD", low: 0.0 - reach, high: reach, lines: [{ name: "MACD", values: line, style: "accent" }, { name: "signal", values: signal, style: "warn" }], guides: [0.0], bars: apart } }
}
