//! screens: a saved screen: a name and the conditions a symbol must
//! meet, each a column of the watchlist's table against a number, as in
//! `cheap pe < 20 and month > 0`. Pure: no I/O.

/// One condition: a column's name, `"<"` or `">"`, and the number.
share type ScreenCondition = { column: String, is_below: Bool, value: Float }

/// A screen: what it is called, its conditions and how they were typed.
share type Screen = { name: String, conditions: [ScreenCondition], words: String }

let AMOUNTS = #{ "k": 1000.0, "m": 1000000.0, "b": 1000000000.0, "t": 1000000000000.0 }

/// How a screen is typed.
share let SCREEN_USAGE = ":screen cheap pe < 20 and month > 0"

/// A screen as typed after `:screen`, over the table's `columns`.
share fn parse_screen(typed: String, columns: [String]) -> Result<Screen, String> = {
    let words = str.words(typed)
    if len(words) < 4 => return Err("a screen is a name and its conditions: " + SCREEN_USAGE)
    let said = str.join(skip(words, 1), " ")
    let conditions = fold(str.split(said, " and "), Ok([]), (kept, part) => {
        let conditions = kept?
        Ok(conditions + [parse_condition(part, columns)?])
    })?
    Ok({ name: words[0], conditions: conditions, words: said })
}

fn parse_condition(typed: String, columns: [String]) -> Result<ScreenCondition, String> = {
    let parts = match re.captures("^\\s*([a-z0-9_]+)\\s*([<>])\\s*(-?[0-9.]+)\\s*([kmbt%]?)\\s*$", str.to_lower(typed)) {
        Ok(found) if found != () => found,
        _ => return Err(`${str.trim(typed)}: a condition is a column, < or >, and a number`),
    }
    let column = parts[1]
    if !contains(columns, column) => return Err(`${column} is no column: use one of ${str.join(columns, ", ")}`)
    let value = unwrap_or(str.parse_float(parts[3]), 0.0) * (AMOUNTS[parts[4] ?? ""] ?? 1.0)
    Ok({ column: column, is_below: parts[2] == "<", value: value })
}

/// Do a symbol's `values`, by column, meet every condition? A value not
/// known meets none.
share fn meets_screen(screen: Screen, values: Map) -> Bool = all(screen.conditions, (condition) => {
    let value = values[condition.column]
    if value == () => false else if condition.is_below => value < condition.value else => value > condition.value
})
