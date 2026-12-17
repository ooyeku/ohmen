//! html: an article's HTML as text a terminal can show. Scripts, styles
//! and navigation go; paragraphs, headings, quotes, list items and code
//! stay as blocks; each link becomes a number after its words (`[3]`)
//! with the address listed at the end, so the reader can open it by
//! number. Lines wrap at a measure (72 columns by default). Pure: no I/O.

use core.xml { markup_pieces, decode_entities, attributes_of_tag, tag_name, is_end_tag }

/// A block of an article: `kind` is `"paragraph"`, `"heading"`,
/// `"quote"`, `"item"` (a list's) or `"code"`; `text` its words, links
/// already numbered.
share type Block = { kind: String, text: String }

/// An article as blocks of text and the addresses its numbered links
/// point at (`links[0]` is `[1]`).
share type Document = { blocks: [Block], links: [String] }

/// One line of an article laid out to a width: its text and the style it
/// is drawn in (`"fg"`, `"heading"`, `"muted"`, `"code"`).
share type DocumentLine = { text: String, style: String }

/// The column an article wraps at when the window is wider.
share let READING_MEASURE = 72

// Elements whose content is never shown.
let SKIPPED_ELEMENTS = ["script", "style", "head", "nav", "footer", "form", "noscript", "svg", "iframe", "button", "select", "template", "aside"]
// Elements that end the block before them and start a new one.
let BLOCK_ELEMENTS = ["p", "div", "section", "article", "main", "header", "br", "hr", "table", "tr", "ul", "ol", "dl", "dt", "dd", "figure", "figcaption", "body", "html"]
let HEADING_ELEMENTS = ["h1", "h2", "h3", "h4", "h5", "h6"]
let LIST_ITEM_MARK = "• "
let QUOTE_MARK = "│ "
let CODE_INDENT = "    "
// Where a code line too long for the column goes on: in the indent, so
// the code itself keeps its own indentation.
let CODE_CONTINUED = "  ↳ "
// A tab in code reaches the next multiple of this many cells.
let TAB_STOP = 4

/// `html` read into blocks and numbered links.
share fn html_to_document(html: String) -> Document = {
    let mut blocks = []
    let mut links = []
    let mut words = ""
    let mut kind = "paragraph"
    let mut skipping = ""
    let mut quote_depth = 0
    let mut in_code = false
    let mut link_target = ""
    for (piece_kind, piece) in markup_pieces(html) {
        if piece_kind == "text" || piece_kind == "cdata" => {
            if skipping == "" => {
                let raw = if piece_kind == "cdata" => str.substring(piece, 9, str.length(piece) - 3) else => decode_entities(piece)
                words = words + (if in_code => raw else => collapse_spaces(raw))
            }
        } else if piece_kind == "tag" => {
            let name = tag_name(piece)
            let closing = is_end_tag(piece)
            if skipping != "" => {
                if closing && name == skipping => { skipping = "" }
            } else if contains(SKIPPED_ELEMENTS, name) && !closing && !str.ends_with(piece, "/>") => {
                skipping = name
            } else if name == "a" => {
                if !closing => { link_target = attributes_of_tag(piece).href ?? "" }
                else if link_target != "" && is_followable_link(link_target) => {
                    links = links + [link_target]
                    words = words + ` [${len(links)}]`
                    link_target = ""
                } else => { link_target = "" }
            } else if name == "img" => {
                let alt = attributes_of_tag(piece).alt ?? ""
                if alt != "" => { words = words + `[image: ${alt}]` }
            } else if contains(HEADING_ELEMENTS, name) || name == "li" || name == "blockquote" || name == "pre" || contains(BLOCK_ELEMENTS, name) => {
                blocks = blocks_with_words(blocks, kind, words, quote_depth)
                words = ""
                if name == "blockquote" => { quote_depth = max(0, quote_depth + (if closing => -1 else => 1)) }
                if name == "pre" => { in_code = !closing }
                kind = if closing => (if quote_depth > 0 => "quote" else => "paragraph")
                    else if contains(HEADING_ELEMENTS, name) => "heading"
                    else if name == "li" => "item"
                    else if name == "pre" => "code"
                    else if quote_depth > 0 => "quote"
                    else => "paragraph"
            }
        }
    }
    { blocks: blocks_with_words(blocks, kind, words, quote_depth), links: links }
}

/// HTML as one line of plain text: tags dropped, entities decoded,
/// spaces collapsed. For a summary under a title.
share fn html_to_plain_text(html: String) -> String = {
    let document = html_to_document(html)
    str.trim(str.join(map(document.blocks, (block) => block.text), " "))
        |> without_link_numbers
}

/// `document` laid out at `width` columns: blocks wrapped, a blank line
/// between them, then the numbered links.
share fn document_lines(document: Document, width: Int) -> [DocumentLine] = {
    let measure = max(1, width)
    let mut lines = []
    let mut previous_kind = ""
    for block in document.blocks {
        let follows_an_item = block.kind == "item" && previous_kind == "item"
        if len(lines) > 0 && !follows_an_item => { lines = lines + [{ text: "", style: "fg" }] }
        lines = lines + block_lines(block, measure)
        previous_kind = block.kind
    }
    if len(document.links) > 0 => {
        lines = lines + [{ text: "", style: "fg" }, { text: "Links", style: "heading" }]
        for (index, link) in enumerate(document.links) {
            let number = `[${index + 1}] `
            let under_number = str.repeat(" ", str.width(number))
            let parts = wrap_words(link, measure - str.width(number), true)
            lines = lines + map(enumerate(parts), ((part_index, part)) => { text: (if part_index == 0 => number else => under_number) + part, style: "muted" })
        }
    }
    lines
}

/// `text` broken into lines of at most `width` cells, at spaces where it
/// can and inside a word longer than the line. With `hard`, a long
/// address is cut anywhere.
share fn wrap_words(text: String, width: Int, hard: Bool = false) -> [String] = {
    let limit = max(1, width)
    if str.width(text) <= limit => return [text]
    if hard => return cut_to_width(text, limit)
    let mut lines = []
    let mut line = ""
    for word in str.words(text) {
        let candidate = if line == "" => word else => line + " " + word
        if str.width(candidate) <= limit => { line = candidate }
        else if str.width(word) > limit => {
            if line != "" => { lines = lines + [line] }
            let pieces = cut_to_width(word, limit)
            lines = lines + take(pieces, len(pieces) - 1)
            line = last(pieces) ?? ""
        } else => {
            lines = lines + [line]
            line = word
        }
    }
    if line != "" => { lines = lines + [line] }
    lines
}

fn block_lines(block: Block, measure: Int) -> [DocumentLine] = match block.kind {
    "heading" => map(wrap_words(block.text, measure), (line) => { text: line, style: "heading" }),
    "item" => indented_lines(block.text, measure, LIST_ITEM_MARK, "  ", "fg"),
    "quote" => indented_lines(block.text, measure, QUOTE_MARK, QUOTE_MARK, "muted"),
    "code" => fold(str.lines(block.text), [], (lines, line) => lines + code_lines(line, measure)),
    _ => map(wrap_words(block.text, measure), (line) => { text: line, style: "fg" }),
}

// A line of code at `measure`: its tabs expanded, then cut where it
// runs past the column, each part after the first marked in the indent.
fn code_lines(line: String, measure: Int) -> [DocumentLine] = {
    let parts = cut_to_width(expand_tabs(line), max(1, measure - str.width(CODE_INDENT)))
    map(enumerate(parts), ((index, part)) => { text: (if index == 0 => CODE_INDENT else => CODE_CONTINUED) + part, style: "code" })
}

/// `line` with each tab turned into the spaces that reach the next tab stop.
share fn expand_tabs(line: String) -> String = {
    if !str.contains(line, "\t") => return line
    let mut expanded = ""
    for character in str.graphemes(line) {
        expanded = if character == "\t" => expanded + str.repeat(" ", TAB_STOP - str.width(expanded) % TAB_STOP) else => expanded + character
    }
    expanded
}

fn indented_lines(text: String, measure: Int, first_mark: String, rest_mark: String, style: String) -> [DocumentLine] = {
    let wrapped = wrap_words(text, measure - str.width(first_mark))
    map(enumerate(wrapped), ((index, line)) => { text: (if index == 0 => first_mark else => rest_mark) + line, style: style })
}

fn blocks_with_words(blocks: [Block], kind: String, words: String, quote_depth: Int) -> [Block] = {
    let cleaned = if kind == "code" => str.trim_end(words) else => str.trim(words)
    if cleaned == "" => blocks
    else => blocks + [{ kind: if kind == "paragraph" && quote_depth > 0 => "quote" else => kind, text: cleaned }]
}

fn collapse_spaces(text: String) -> String = unwrap(re.replace("\\s+", text, " "))

fn without_link_numbers(text: String) -> String = unwrap(re.replace(" \\[\\d+\\]", text, ""))

fn is_followable_link(target: String) -> Bool = str.starts_with(target, "http://") || str.starts_with(target, "https://")

fn cut_to_width(text: String, limit: Int) -> [String] = {
    let mut pieces = []
    let mut piece = ""
    for character in str.graphemes(text) {
        if str.width(piece + character) > limit => {
            pieces = pieces + [piece]
            piece = character
        } else => { piece = piece + character }
    }
    pieces + [piece]
}
