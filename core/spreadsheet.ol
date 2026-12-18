//! spreadsheet: what a symbol's page shows as comma-separated values,
//! for a spreadsheet: the prices of a range, or a company's reports.
//! Pure: no I/O.

use core.providers.fundamentals { Financials }
use core.providers.quotes { Quote }
use core.times { local_fields, day_number_to_date, local_day_number }

// Ranges whose points are days or longer; the others have a time too.
let DAILY_RANGES = ["6mo", "ytd", "1y", "5y", "max"]

// Yahoo's prices carry the noise of a short float past these.
let PRICE_DECIMALS = 4

/// A chart's prices, a line a point, in local time.
share fn prices_csv(quote: Quote, offset: Int) -> String = {
    let lines = map(enumerate(quote.times), ((index, moment)) =>
        str.join([moment_cell(quote, moment, offset)] + map([quote.opens, quote.highs, quote.lows, quote.points], (values) => str.fixed(values[index], PRICE_DECIMALS)) + [to_string(quote.volumes[index])], ","))
    as_text(["date,open,high,low,close,volume"] + lines)
}

fn moment_cell(quote: Quote, moment: Int, offset: Int) -> String = {
    let date = day_number_to_date(local_day_number(moment, offset))
    if contains(DAILY_RANGES, quote.range) => return date
    let fields = local_fields(moment, offset)
    `${date} ${str.pad_start(to_string(fields.hour), 2, "0")}:${str.pad_start(to_string(fields.minute), 2, "0")}`
}

/// What a company reported by quarter or by year, a line a number's
/// name and a column a period, in full.
share fn reports_csv(financials: Financials, is_yearly: Bool) -> String = {
    let reported = if is_yearly => financials.yearly else => financials.quarterly
    let names = filter(map_keys(reported), (name) => len(reported[name]) > 0)
    let periods = col.sort(col.unique(flatten(map(names, (name) => map(reported[name], (each) => each.date)))))
    let lines = map(names, (name) => {
        let by_date = fold(reported[name], #{}, (all, each) => map_set(all, each.date, each.value))
        str.join([name] + map(periods, (date) => if by_date[date] == () => "" else => to_string(by_date[date])), ",")
    })
    as_text([str.join([`in ${financials.currency}`] + periods, ",")] + lines)
}

fn as_text(lines: [String]) -> String = str.join(lines, "\n") + "\n"
