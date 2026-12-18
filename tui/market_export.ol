//! market_export: E on a symbol's page writes what it shows as a file a
//! spreadsheet opens: the reports from Financials, the range's prices
//! from any other tab. The files are in `exports` in ohmen's data folder.

use heddle { task }
use core.spreadsheet { prices_csv, reports_csv }
use core.store { data_folder }
use core.times { day_number_to_date, local_day_number }
use tui.common { with_notice, fetched_value }
use tui.market_state { data_of }
use tui.model { Boot, Model, Message, chart_quote }

/// E, or :export: the file written, off the screen's thread.
share fn export_page(boot: Boot, model: Model) -> (Model, [Map]) = {
    let symbol = model.detail_symbol
    if model.mode != "detail" || symbol == () => return with_notice(model, "Open a symbol first: its page is what gets exported")
    let (name, text) = exported(model, symbol)
    if text == "" => return with_notice(model, "Nothing to export yet")
    if boot.store == () => return with_notice(model, "No data folder to export to")
    let day = day_number_to_date(local_day_number(model.now, model.offsets.local ?? 0))
    (model, [task("page.exported", () => write_export(`${symbol}-${name}-${day}.csv`, text))])
}

// What the file is called and has in it; `""` with nothing to write.
fn exported(model: Model, symbol: String) -> (String, String) = {
    let view = model.market.view
    if view.tab == "financials" => {
        let financials = data_of(model.market, "financials", symbol)
        return (if view.is_yearly => "by-year" else => "by-quarter", if financials == () => "" else => reports_csv(financials, view.is_yearly))
    }
    let quote = chart_quote(model, symbol, model.quote_range)
    (model.quote_range, if quote == () => "" else => prices_csv(quote, model.offsets.local ?? 0))
}

/// A file written in `exports`: its name and folder.
share fn write_export(name: String, text: String) -> Result<String, String> = {
    let folder = fs.join(data_folder(), "exports")
    let path = fs.join(folder, name)
    match fs.create_dir_all(folder) {
        Err(why) => Err(show(why)),
        Ok(_) => match fs.write_file(path, text) {
            Err(why) => Err(show(why)),
            Ok(_) => Ok(`${name} in ${folder}`),
        },
    }
}

/// The file is there, or why not.
share fn on_exported(model: Model, message: Message) -> (Model, [Map]) = match fetched_value(message) {
    Err(why) => with_notice(model, "Could not write the file: " + why),
    Ok(place) => with_notice(model, "Wrote " + place),
}
