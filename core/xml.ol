//! xml: a small, tolerant reader for the XML feeds are written in (RSS,
//! Atom, OPML). It finds elements by name rather than building a tree:
//! feeds in the wild are often not well formed, and reading "every
//! <item>, then its <title>" survives a stray unclosed tag where a strict
//! parser gives up. CDATA, comments, character references and the HTML
//! entities feeds use are handled. Pure: no I/O.

/// An element as found: its name as written (with any prefix), its
/// attributes, and the text between its tags, raw (CDATA and entities
/// still in it; `element_text` reads it as text).
share type Element = { name: String, attributes: Map, inner: String }

// A tag, a comment, a CDATA section or a declaration: what text sits
// between. `(?s)` lets `.` cross lines.
let MARKUP_PATTERN = "(?s)<!\\[CDATA\\[.*?\\]\\]>|<!--.*?-->|<[^>]*>"
let CDATA_PATTERN = "(?s)<!\\[CDATA\\[(.*?)\\]\\]>"
let ATTRIBUTE_PATTERN = "([A-Za-z_][\\w:.-]*)\\s*=\\s*(\"[^\"]*\"|'[^']*')"
let ENTITY_PATTERN = "&(#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);"
let CDATA_OPEN = "<![CDATA["
let COMMENT_OPEN = "<!--"

// The named entities feeds use beyond XML's five: HTML's, as publishers
// paste them into titles.
let NAMED_ENTITIES = #{
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
    "nbsp": " ", "ndash": "–", "mdash": "—", "hellip": "…", "bull": "•", "middot": "·",
    "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»",
    "copy": "©", "reg": "®", "trade": "™", "deg": "°", "times": "×", "divide": "÷",
    "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "sect": "§", "para": "¶",
    "eacute": "é", "egrave": "è", "ecirc": "ê", "aacute": "á", "agrave": "à", "acirc": "â",
    "iacute": "í", "oacute": "ó", "uacute": "ú", "ntilde": "ñ", "ccedil": "ç", "uuml": "ü",
    "ouml": "ö", "auml": "ä", "szlig": "ß", "Eacute": "É", "Uuml": "Ü", "Ouml": "Ö", "Auml": "Ä",
    "zwj": "", "zwnj": "", "shy": "", "thinsp": " ", "ensp": " ", "emsp": " ",
    "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓", "minus": "−", "plusmn": "±",
}

/// The text with every character reference and known named entity
/// replaced by its character; an unknown name is left as written.
share fn decode_entities(text: String) -> String = {
    if str.index_of(text, "&") == () => return text
    let found = unwrap(re.find_all(ENTITY_PATTERN, text))
    let mut decoded = text
    for reference in col.unique(found) {
        let replacement = entity_character(reference)
        if replacement != () => { decoded = str.replace(decoded, reference, replacement) }
    }
    decoded
}

/// The pieces of `text`: a list of `(kind, text)`, kind `"text"` for the
/// characters between markup and `"tag"`, `"cdata"` or `"comment"` for
/// the markup itself, in document order.
share fn markup_pieces(text: String) -> [(String, String)] = {
    let marks = unwrap(re.find_all(MARKUP_PATTERN, text))
    let between = unwrap(re.split(MARKUP_PATTERN, text))
    let mut pieces = []
    for (index, mark) in enumerate(marks) {
        let before = between[index] ?? ""
        if before != "" => { pieces = pieces + [("text", before)] }
        pieces = pieces + [(markup_kind(mark), mark)]
    }
    let after = last(between) ?? ""
    if len(between) > len(marks) && after != "" => { pieces = pieces + [("text", after)] }
    pieces
}

/// Every element named `name` (prefix and case as written, `"item"`,
/// `"content:encoded"`) anywhere in `text`, in order. An element is read
/// to its first closing tag, so a feed's `<item>`s come out one each
/// even when the inside of one is broken.
share fn elements_named(text: String, name: String) -> [Element] = {
    let quoted = regex_quote(name)
    let pattern = `(?s)<${quoted}(\\s[^>]*)?(/>|>(.*?)</${quoted}\\s*>)`
    let found = unwrap(re.find_all(pattern, text))
    map(found, (whole) => element_from_match(name, whole, pattern))
}

/// The first element named `name` in `text`, or `()`.
share fn first_element(text: String, name: String) -> Element | () = first(elements_named(text, name))

/// The text of the first element named `name` in `text`, read as text
/// (CDATA opened, entities decoded, trimmed); `""` when there is none.
share fn child_text(text: String, name: String) -> String = match first_element(text, name) {
    () => "",
    element => element_text(element),
}

/// An element's content as text: CDATA sections opened, entities decoded,
/// trimmed. Markup inside is kept as written (a feed's HTML summary).
share fn element_text(element: Element) -> String = {
    let inner = element.inner
    if str.index_of(inner, CDATA_OPEN) == () => return str.trim(decode_entities(inner))
    let pieces = markup_pieces(inner)
    let parts = map(pieces, ((kind, piece)) => match kind {
        "cdata" => unwrap(re.captures(CDATA_PATTERN, piece))[1] ?? "",
        "comment" => "",
        _ => decode_entities(piece),
    })
    str.trim(str.join(parts, ""))
}

/// The attribute `name` of `element`, entities decoded; `""` when absent.
share fn attribute(element: Element, name: String) -> String = element.attributes[name] ?? ""

/// The attributes in a start tag's text (`<a href="x" rel='y'>`), as a
/// map of name to decoded value.
share fn attributes_of_tag(tag: String) -> Map = {
    let mut attributes = #{}
    for pair in unwrap(re.find_all(ATTRIBUTE_PATTERN, tag)) {
        let parts = unwrap(re.captures(ATTRIBUTE_PATTERN, pair))
        let quoted = parts[2]
        let value = str.substring(quoted, 1, str.length(quoted) - 1)
        attributes = map_set(attributes, parts[1], decode_entities(value))
    }
    attributes
}

/// The name of a start or end tag (`<a href=…>` is `a`, `</p>` is `p`),
/// lowercased; `""` for anything else.
share fn tag_name(tag: String) -> String = match re.captures("^</?\\s*([A-Za-z][\\w:.-]*)", tag) {
    Ok(()) => "",
    Ok(parts) => str.to_lower(parts[1]),
    Err(_) => "",
}

/// Is `tag` an end tag (`</p>`)?
share fn is_end_tag(tag: String) -> Bool = str.starts_with(tag, "</")

fn element_from_match(name: String, whole: String, pattern: String) -> Element = {
    let parts = unwrap(re.captures(pattern, whole))
    let start_tag_rest = parts[1] ?? ""
    { name: name, attributes: attributes_of_tag(start_tag_rest), inner: parts[3] ?? "" }
}

fn markup_kind(mark: String) -> String =
    if str.starts_with(mark, CDATA_OPEN) => "cdata"
    else if str.starts_with(mark, COMMENT_OPEN) => "comment"
    else => "tag"

fn entity_character(reference: String) -> String | () = {
    let body = str.substring(reference, 1, str.length(reference) - 1)
    if str.starts_with(body, "#x") || str.starts_with(body, "#X") => {
        let digits = str.substring(body, 2, str.length(body))
        character_of_code(parse_hex(digits))
    } else if str.starts_with(body, "#") => {
        character_of_code(unwrap_or(str.parse_int(str.substring(body, 1, str.length(body))), -1))
    } else => NAMED_ENTITIES[body]
}

fn character_of_code(code: Int) -> String =
    if code <= 0 || code > 1114111 || (code >= 55296 && code <= 57343) => str.from_char_code(REPLACEMENT_CHARACTER)
    else => str.from_char_code(code)

// The character that stands for a reference to no character.
let REPLACEMENT_CHARACTER = 65533
let HEX_DIGITS = "0123456789abcdef"

fn parse_hex(digits: String) -> Int = fold(str.chars(str.to_lower(digits)), 0, (value, digit) => value * 16 + (str.index_of(HEX_DIGITS, digit) ?? 0))

// Element names are letters, digits, `:`, `_`, `-` and `.`; only the dot
// means something to a pattern.
fn regex_quote(name: String) -> String = str.replace(name, ".", "\\.")
