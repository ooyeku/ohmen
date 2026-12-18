//! studies: what a run of prices says about its trend, its momentum and
//! how widely it swings: moving averages, the relative strength index,
//! Bollinger bands, the average true range, MACD and the volume-weighted
//! price. Each answers a value for every price, `()` where there are too
//! few before it. Pure: no I/O.

/// A value for each price, or `()` where a study has none yet.
share type Studied = [Float | ()]

/// The average of each `count` prices up to and with each one.
share fn moving_average(values: [Float], count: Int) -> Studied = {
    let mut total = 0.0
    let mut averages = []
    for (index, value) in enumerate(values) {
        total = total + value - (if index >= count => values[index - count] else => 0.0)
        averages = averages + [if index + 1 < count => () else => total / to_float(count)]
    }
    averages
}

/// The exponential average: each new price weighs 2 / (count + 1). It
/// starts from the plain average of the first `count`.
share fn exponential_average(values: [Float], count: Int) -> Studied = {
    let weight = 2.0 / to_float(count + 1)
    if len(values) < count => return map(values, (value) => ())
    let mut average = sum(take(values, count)) / to_float(count)
    let mut averages = map(1..count, (index) => ()) + [average]
    for value in skip(values, count) {
        average = average + (value - average) * weight
        averages = averages + [average]
    }
    averages
}

// Wilder's average: each new value weighs 1 / count.
fn wilder_average(values: [Float], count: Int) -> Studied = {
    if len(values) < count => return map(values, (value) => ())
    let mut average = sum(take(values, count)) / to_float(count)
    let mut averages = map(1..count, (index) => ()) + [average]
    for value in skip(values, count) {
        average = average + (value - average) / to_float(count)
        averages = averages + [average]
    }
    averages
}

/// The relative strength index over `count` steps: 0 to 100, the share of
/// the recent movement that was upward.
share fn relative_strength(values: [Float], count: Int) -> Studied = {
    let changes = map(1..len(values), (index) => values[index] - values[index - 1])
    let gains = wilder_average(map(changes, (change) => math.max(change, 0.0)), count)
    let losses = wilder_average(map(changes, (change) => math.max(0.0 - change, 0.0)), count)
    let strengths = map(0..len(changes), (index) => {
        let (gain, loss) = (gains[index], losses[index])
        if gain == () => () else if gain + loss == 0.0 => 50.0 else => 100.0 * gain / (gain + loss)
    })
    if len(values) == 0 => [] else => [()] + strengths
}

/// Bollinger's bands: the moving average, and `widths` standard
/// deviations below and above it.
share type Bands = { lower: Studied, middle: Studied, upper: Studied }

/// Bollinger's bands over `count` prices.
share fn bollinger_bands(values: [Float], count: Int, widths: Float) -> Bands = {
    let middle = moving_average(values, count)
    let mean_squares = moving_average(map(values, (value) => value * value), count)
    let reach = map(0..len(values), (index) => if middle[index] == () => () else => widths * math.sqrt(math.max(0.0, mean_squares[index] - middle[index] * middle[index])))
    {
        lower: map(0..len(values), (index) => if reach[index] == () => () else => middle[index] - reach[index]),
        middle: middle,
        upper: map(0..len(values), (index) => if reach[index] == () => () else => middle[index] + reach[index]),
    }
}

/// The average true range over `count` steps: how far the price usually
/// travels in one, gaps between steps counted.
share fn average_true_range(highs: [Float], lows: [Float], closes: [Float], count: Int) -> Studied = wilder_average(map(0..len(closes), (index) => {
    let before = if index == 0 => closes[0] else => closes[index - 1]
    let reach = highs[index] - lows[index]
    if index == 0 => reach else => math.max(reach, math.max(math.abs(highs[index] - before), math.abs(lows[index] - before)))
}), count)

/// MACD: a fast average less a slow one, that line's own average, and
/// how far apart the two are.
share type Convergence = { line: Studied, signal: Studied, apart: Studied }

let FAST = 12
let SLOW = 26
let SIGNAL = 9

/// MACD with the usual 12, 26 and 9.
share fn convergence(values: [Float]) -> Convergence = {
    let (fast, slow) = (exponential_average(values, FAST), exponential_average(values, SLOW))
    let line = map(0..len(values), (index) => if slow[index] == () => () else => fast[index] - slow[index])
    let known = filter(line, (value) => value != ())
    let signal = map(0..len(values) - len(known), (index) => ()) + exponential_average(known, SIGNAL)
    { line: line, signal: signal, apart: map(0..len(values), (index) => if signal[index] == () => () else => line[index] - signal[index]) }
}

/// The volume-weighted average price since the first step.
share fn volume_weighted_price(highs: [Float], lows: [Float], closes: [Float], volumes: [Int]) -> Studied = {
    let mut paid = 0.0
    let mut traded = 0.0
    let mut prices = []
    for (index, close) in enumerate(closes) {
        paid = paid + (highs[index] + lows[index] + close) / 3.0 * to_float(volumes[index])
        traded = traded + to_float(volumes[index])
        prices = prices + [if traded == 0.0 => () else => paid / traded]
    }
    prices
}

/// Where `one` crosses `other`: the index and whether it goes above.
share fn crossings(one: Studied, other: Studied) -> [(Int, Bool)] = {
    let known = filter(0..min(len(one), len(other)), (index) => one[index] != () && other[index] != () && one[index] != other[index])
    let sides = map(known, (index) => (index, one[index] > other[index]))
    map(filter(1..len(sides), (place) => sides[place][1] != sides[place - 1][1]), (place) => sides[place])
}
