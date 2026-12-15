//! watchlist: the symbols followed, and the favourites pinned above them.

use core.store { save_meta }
use tui.model { with_rows }
use tui.common { with_undo, with_notice, store_effect }
use tui.fetching { quotes_effect }

share fn change_watchlist(boot, model, words) = {
    let action = str.to_lower(first(words) ?? "")
    let symbols = map(skip(words, 1), str.to_upper)
    if len(symbols) == 0 => return with_notice(model, ":quote add AAPL  or  :quote remove AAPL")
    let remembered = with_undo(model, { kind: "watchlist", before: model.watchlist })
    match action {
        "add" => {
            let (changed, effects) = set_watchlist(boot, remembered, col.unique(model.watchlist + symbols), `Added ${str.join(symbols, ", ")}`)
            (changed, effects + [quotes_effect(boot, changed, symbols)])
        },
        "remove" => set_watchlist(boot, remembered, filter(model.watchlist, (symbol) => !contains(symbols, symbol)), `Removed ${str.join(symbols, ", ")}`),
        _ => with_notice(model, ":quote add AAPL  or  :quote remove AAPL"),
    }
}

share fn set_watchlist(boot, model, watchlist, words) = {
    let changed = with_rows({ ...model, watchlist: watchlist })
    let (noticed, effects) = with_notice(changed, words)
    (noticed, effects + store_effect(boot, (store) => save_meta(store, "watchlist", watchlist)))
}
