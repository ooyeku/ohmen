//! chart: what a price chart needs around its line: a scale with round
//! ticks, and the times along the bottom in words that suit the range.
//! Pure.

use core.times { clock_words, local_fields }

let MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
let WEEKDAY_NAMES = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
let NICE_STEPS = [1.0, 2.0, 2.5, 5.0, 10.0]
let BILLION = 1000000000.0

/// Round ticks covering `low` to `high`, about `count` of them: steps of
/// 1, 2, 2.5 or 5 times a power of ten. Ascending; the first is at or
/// under `low` and the last at or over `high`.
share fn nice_ticks(low: Float, high: Float, count: Int = 4) -> [Float] = {
    let spread = if high - low <= 0.0 => math.max(math.abs(high) * 0.01, 0.01) else => high - low
    let rough_step = spread / to_float(max(1, count - 1))
    let magnitude = math.pow(10.0, math.floor(math.log10(rough_step)))
    let step = magnitude * (first(filter(NICE_STEPS, (nice) => nice * magnitude >= rough_step)) ?? 10.0)
    let bottom = math.floor(low / step) * step
    let top = math.ceil(high / step) * step
    let tick_count = to_int(math.round((top - bottom) / step)) + 1
    // Rounded to a billionth, so 0.1 + 0.2 reads as 0.3.
    map(0..max(2, tick_count), (index) => math.round((bottom + step * to_float(index)) * BILLION) / BILLION)
}

/// A tick's label: as many decimals as the step between ticks needs.
share fn tick_words(value: Float, step: Float) -> String = {
    let decimals = if step >= 1.0 => 0 else if step >= 0.1 => 1 else if step >= 0.01 => 2 else => 4
    str.thousands(value, decimals)
}

/// A moment on a chart's time axis, in words that suit `range`: a clock
/// for a day, a weekday for five days, a date for months, a month and
/// year for longer.
share fn time_label(moment: Int, range: String, offset: Int) -> String = {
    let fields = local_fields(moment, offset)
    match range {
        "1d" => clock_words(moment, offset),
        "5d" => WEEKDAY_NAMES[fields.weekday] + " " + to_string(fields.day),
        "1mo" => MONTH_NAMES[fields.month - 1] + " " + to_string(fields.day),
        "6mo" => MONTH_NAMES[fields.month - 1] + " " + to_string(fields.day),
        "ytd" => MONTH_NAMES[fields.month - 1] + " " + to_string(fields.day),
        _ => MONTH_NAMES[fields.month - 1] + " '" + str.substring(to_string(fields.year), 2, 4),
    }
}

/// A moment on the chart under the cursor, in full: the weekday, the
/// date and the clock for the ranges a day or five days long, the date
/// and year for the others.
share fn moment_words(moment: Int, range: String, offset: Int) -> String = {
    let fields = local_fields(moment, offset)
    let date = to_string(fields.day) + " " + MONTH_NAMES[fields.month - 1]
    if range == "1d" || range == "5d" => WEEKDAY_NAMES[fields.weekday] + " " + date + "  " + clock_words(moment, offset)
    else => date + " " + to_string(fields.year)
}
