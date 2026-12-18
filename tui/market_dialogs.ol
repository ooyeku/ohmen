//! market_dialogs: what opens over a symbol's page: the picker of what to
//! compare it with, and why it moved.

use heddle { dialog, column, row, text, rich, input, pad_left, pad_right, text_width }
use core.factors { factor_name }
use core.providers.quotes { signed_percent_words }
use tui.chart_drawing { direction_style }
use tui.frame { Span, spans_with_right, truncate_spans }
use tui.market_chart { event_words }
use tui.market_compare { picker_choices, picked_symbols }
use tui.market_explain { Explanation, explanation, explained_words, signed_tenths }
use tui.market_page { news_about }
use tui.market_state { data_of }
use tui.model { Model, chart_quote }

let PICKER_WIDTH = 72
let PICKER_LINES = 12
let EXPLAIN_WIDTH = 72
let PART_NAME_WIDTH = 10
let PART_WIDTH = 8
let MOST_HEADLINES = 5

/// The dialog open over the page, if one is.
share fn draw_market_dialogs(model: Model, width: Int, height: Int) -> [Map] =
    if model.mode != "detail" => []
    else if model.market.picker != () => [draw_picker(model, min(PICKER_WIDTH, width - 4), height)]
    else if model.market.is_explaining => [draw_explanation(model, min(EXPLAIN_WIDTH, width - 4))]
    else => []

// ── the picker ──────────────────────────────────────────────────────

fn draw_picker(model: Model, width: Int, height: Int) -> Map = {
    let picker = model.market.picker
    let title = if picker.purpose == "peers" => "Peers of " + model.detail_symbol else => "Compare " + model.detail_symbol + " with"
    let picked = picked_symbols(model)
    let choices = picker_choices(model)
    let room = max(3, min(PICKER_LINES, height - 10))
    let start = max(0, min(picker.at - room / 2, len(choices) - room))
    let line_width = width - 4
    let field = input("picker", picker.input, { on_edit: "picker.edit", label: title, context: "picker" })
    let lines = if len(choices) == 0 => [text("picker:none", "Type a company, a fund or a symbol.", { style: "muted" })]
        else => map(start..min(len(choices), start + room), (index) => {
            let choice = choices[index]
            let is_at = index == picker.at
            let is_picked = contains(picked, choice.symbol)
            let left = [(if is_at => "› " else => "  ", { fg: "focus", bold: true }), (if is_picked => "✓ " else => "  ", "accent"), (pad_right(choice.symbol, 10), { fg: if is_at => "focus" else => "fg", bold: true }), (choice.name, if is_at => "focus" else => "fg")]
            rich(spans_with_right(left, [(if is_picked => "" else => choice.why, "muted")], line_width), { key: "picker:line:" + to_string(index), on_click: "picker.choose:" + to_string(index), truncate: "end", width: line_width })
        })
    dialog(title, column([row([field], { key: "picker:field", height: 1 }), text("picker:gap", "")] + lines, { key: "picker:body" }), [], { key: "picker:box", width: width, modal: true })
}

// ── why it moved ────────────────────────────────────────────────────

fn draw_explanation(model: Model, width: Int) -> Map = {
    let symbol = model.detail_symbol
    let found = explanation(model)
    let body = if found == () => [text("explain:waiting", waiting_words(model, symbol), { style: "muted", wrap: true })] else => explained(model, symbol, found, width - 4)
    dialog("Why " + symbol + " moved", column(body, { key: "explain:body" }), [("Close", "dialog.close")], { key: "explain", width: width, modal: true })
}

fn waiting_words(model: Model, symbol: String) -> String = {
    let problem = model.market.errors["history " + symbol]
    if problem != () => `No daily prices for ${symbol}: ${problem}`
    else if data_of(model.market, "history", symbol) == () => "Fetching the daily prices…"
    else => "The daily prices don't go back that far."
}

fn explained(model: Model, symbol: String, found: Explanation, width: Int) -> [Map] = {
    let headlines = headlines_in(model, symbol, found)
    let happened = map(found.events, (event) => [(event_words(event), "fg")]) + map(headlines, (item) => [(item.title, "fg")])
    let nothing = "ohmen has no dividend, split or headline from then."
    [text("explain:words", explained_words(symbol, found), { wrap: true }), text("explain:gap", "")]
        + part_lines(model, found, width) + [text("explain:gap:2", ""), rich([("What happened", { fg: "heading", bold: true })], { key: "explain:happened" })]
        + (if len(happened) == 0 => [text("explain:nothing", nothing, { style: "muted", wrap: true })] else => map(enumerate(happened), ((index, spans)) => rich(truncate_spans(spans, width), { key: "explain:happened:" + to_string(index) })))
}

fn part_lines(model: Model, found: Explanation, width: Int) -> [Map] = {
    let parts = found.parts
    if parts == () => {
        let problem = model.market.errors["history " + found.index]
        let words = if found.index == model.detail_symbol => "It is the market the others are measured against."
            else if problem != () => `No prices for the ${factor_name(found.index)}: ${problem}`
            else => `Fetching the ${factor_name(found.index)}${if found.fund == "" => "" else => " and its sector"}…`
        return [text("explain:parts", words, { style: "muted", wrap: true })]
    }
    let market_words = `${factor_name(found.index)} ${signed_tenths(parts.market_moved)}, times a beta of ${str.fixed(parts.beta, 2)}`
    let sector = if parts.sector == () => [] else => [("Sector", parts.sector, `${factor_name(found.fund)} (${found.fund}) ${signed_tenths(parts.sector_moved)}, beyond the market`)]
    let lines = [("Market", parts.market, market_words)] + sector + [("Its own", parts.own, "the rest")]
    map(enumerate(lines), ((index, (name, part, words))) =>
        rich(truncate_spans([(pad_right(name, PART_NAME_WIDTH), "muted"), (pad_left(signed_tenths(part), PART_WIDTH) + "   ", direction_style(part)), (words, "muted")], width), { key: "explain:part:" + to_string(index) }))
        + [text("explain:beta", `Beta and a correlation of ${str.fixed(found.relation.correlation, 2)} are from the last ${found.relation.days} trading days.`, { style: "muted", wrap: true })]
}

fn headlines_in(model: Model, symbol: String, found: Explanation) -> [Any] = {
    let quote = chart_quote(model, symbol, "1d")
    if quote == () => return []
    take(filter(news_about(model, symbol, quote), (item) => item.time > found.stretch.from && item.time <= found.stretch.to), MOST_HEADLINES)
}
