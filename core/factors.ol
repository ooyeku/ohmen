//! factors: what moves a share besides itself: its market's index and its
//! sector, how closely it follows each, and a move split between them.
//! Pure: no I/O.

use core.market_data { DailyHistory, index_at }

// Where a symbol trades, by its end, and the index that stands for that
// market; everything else goes by the S&P 500.
let INDEXES = #{
    ".DE": "^GDAXI", ".L": "^FTSE", ".PA": "^FCHI", ".AS": "^AEX", ".MI": "FTSEMIB.MI", ".MC": "^IBEX", ".SW": "^SSMI",
    ".T": "^N225", ".HK": "^HSI", ".TO": "^GSPTSE", ".AX": "^AXJO", ".KS": "^KS11", ".TW": "^TWII", ".NS": "^NSEI", ".SA": "^BVSP",
}
let HOME_INDEX = "^GSPC"

// The fund that holds each sector of the S&P 500, under Yahoo's names.
let SECTOR_FUNDS = #{
    "Technology": "XLK", "Financial Services": "XLF", "Healthcare": "XLV", "Consumer Cyclical": "XLY", "Consumer Defensive": "XLP",
    "Energy": "XLE", "Industrials": "XLI", "Basic Materials": "XLB", "Utilities": "XLU", "Real Estate": "XLRE", "Communication Services": "XLC",
}

/// The index of the market `symbol` trades in.
share fn index_for(symbol: String) -> String =
    INDEXES[first(filter(map_keys(INDEXES), (suffix) => str.ends_with(symbol, suffix))) ?? ""] ?? HOME_INDEX

/// The fund of a sector, for a symbol that trades in the US; `""` with
/// none.
share fn sector_fund(symbol: String, sector: String) -> String =
    if index_for(symbol) != HOME_INDEX => "" else => SECTOR_FUNDS[sector] ?? ""

/// A name people know for an index or a sector's fund, else the symbol.
share fn factor_name(symbol: String) -> String = FACTOR_NAMES[symbol] ?? symbol

let FACTOR_NAMES = #{
    "^GSPC": "S&P 500", "^GDAXI": "DAX", "^FTSE": "FTSE 100", "^FCHI": "CAC 40", "^AEX": "AEX", "FTSEMIB.MI": "FTSE MIB", "^IBEX": "IBEX 35",
    "^SSMI": "SMI", "^N225": "Nikkei 225", "^HSI": "Hang Seng", "^GSPTSE": "TSX", "^AXJO": "ASX 200", "^KS11": "KOSPI", "^TWII": "TAIEX",
    "^NSEI": "Nifty 50", "^BVSP": "Bovespa",
    "XLK": "technology", "XLF": "financials", "XLV": "health care", "XLY": "consumer discretionary", "XLP": "consumer staples", "XLE": "energy",
    "XLI": "industrials", "XLB": "materials", "XLU": "utilities", "XLRE": "real estate", "XLC": "communication services",
}

// ── how closely two move ────────────────────────────────────────────

/// How one share moves with another: `beta` is its usual move for each
/// 1% of the other, `correlation` how steadily (-1 to 1), over `days`.
share type Relation = { beta: Float, correlation: Float, days: Int }

/// The trading days in a year, about.
share let YEAR_OF_DAYS = 252
let LEAST_DAYS = 30
let HALF_A_DAY = 43200

/// The daily moves of `one` and of `other` over the last `days`, as
/// fractions, on the days both have a close.
share fn paired_moves(one: DailyHistory, other: DailyHistory, days: Int) -> [(Float, Float)] = {
    let count = len(one.bars.times)
    let pairs = map(max(0, count - days - 1)..count, (index) => {
        let moment = one.bars.times[index]
        let there = index_at(other.bars.times, moment + HALF_A_DAY)
        if there < 0 || moment - other.bars.times[there] > HALF_A_DAY => () else => (one.bars.points[index], other.bars.points[there])
    }) |> filter((pair) => pair != ())
    map(1..len(pairs), (place) => (change_between(pairs[place - 1][0], pairs[place][0]), change_between(pairs[place - 1][1], pairs[place][1])))
}

/// The move from one price to another, as a fraction.
share fn change_between(from: Float, to: Float) -> Float = if from == 0.0 => 0.0 else => to / from - 1.0

/// How `one` moves with `other` over the last `days`, or `()` when they
/// share too few.
share fn relation_of(one: DailyHistory, other: DailyHistory, days: Int = YEAR_OF_DAYS) -> Relation | () = relation_of_moves(paired_moves(one, other, days))

/// The same, from moves already paired.
share fn relation_of_moves(moves: [(Float, Float)]) -> Relation | () = {
    let count = len(moves)
    if count < LEAST_DAYS => return ()
    let mean_own = sum(map(moves, (pair) => pair[0])) / to_float(count)
    let mean_other = sum(map(moves, (pair) => pair[1])) / to_float(count)
    let (together, own, other) = fold(moves, (0.0, 0.0, 0.0), (sums, pair) => {
        let (a, b) = (pair[0] - mean_own, pair[1] - mean_other)
        (sums[0] + a * b, sums[1] + a * a, sums[2] + b * b)
    })
    if own == 0.0 || other == 0.0 => () else => { beta: together / other, correlation: together / math.sqrt(own * other), days: count }
}

// ── a move in parts ─────────────────────────────────────────────────

/// A share's move in parts, all in percent: what its usual move with the
/// market gives, what its sector did beyond the market, and the rest,
/// which is its own. `sector` is `()` when there is none to go by.
share type MoveParts = { moved: Float, market: Float, sector: Float | (), own: Float, market_moved: Float, sector_moved: Float | (), beta: Float }

/// `moved` in parts, given what the market and the sector did.
share fn parts_of_move(moved: Float, market_moved: Float, sector_moved: Float | (), beta: Float) -> MoveParts = {
    let market = beta * market_moved
    let sector = if sector_moved == () => () else => sector_moved - market_moved
    { moved: moved, market: market, sector: sector, own: moved - market - (sector ?? 0.0), market_moved: market_moved, sector_moved: sector_moved, beta: beta }
}

/// What a history's price did between two moments, in percent: from the
/// last close by `from` to the last by `to`, or to `live` when given.
/// `()` when it does not reach back that far.
share fn move_between(history: DailyHistory, from: Int, to: Int, live: Float | ()) -> Float | () = {
    let (start, end) = (index_at(history.bars.times, from), index_at(history.bars.times, to))
    if start < 0 => return ()
    change_between(history.bars.points[start], live ?? history.bars.points[end]) * 100.0
}
