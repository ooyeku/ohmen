//! Conventions the code keeps that `olang check` does not ask for. Each
//! finding names the file, the line and the function.
//!
//! Every function in core/, fetch/, tui/ and cli/ is typed: each of its
//! parameters has a type and it says what it returns.

let TYPED_FOLDERS = ["core", "fetch", "tui", "cli"]
let FUNCTION_START = "^\\s*(share\\s+)?fn\\s+([a-z_][a-z0-9_]*)\\s*(<[^>]*>)?\\s*\\("

fn source_files(folder: String) -> [String] =
    filter(unwrap(fs.walk(folder)), (path) => str.ends_with(path, ".ol"))

// The text from just after an opening bracket to its closing one, and
// what follows it. Brackets inside strings are rare in a signature and
// do not occur in these folders.
fn inside_brackets(text: String, start: Int) -> (String, String) = {
    let characters = str.chars(text)
    let mut depth = 1
    let mut index = start
    while index < len(characters) && depth > 0 {
        let character = characters[index]
        if character == "(" || character == "[" || character == "{" => { depth = depth + 1 }
        if character == ")" || character == "]" || character == "}" => { depth = depth - 1 }
        index = index + 1
    }
    (str.join(take(skip(characters, start), index - start - 1), ""), str.join(skip(characters, index), ""))
}

// The parameters of a signature, split at the commas between them.
fn parameters_of(inside: String) -> [String] = {
    let mut parameters = []
    let mut current = ""
    let mut depth = 0
    for character in str.chars(inside) {
        if character == "(" || character == "[" || character == "{" || character == "<" => { depth = depth + 1 }
        if character == ")" || character == "]" || character == "}" || character == ">" => { depth = depth - 1 }
        if character == "," && depth == 0 => {
            parameters = parameters + [current]
            current = ""
        } else => { current = current + character }
    }
    filter(parameters + [current], (parameter) => str.trim(parameter) != "")
}

// A parameter is typed when a `:` comes before any default.
fn is_typed_parameter(parameter: String) -> Bool = {
    let before_default = first(str.split(parameter, "=")) ?? parameter
    str.contains(before_default, ":")
}

// What is untyped about each function of `path`: (line, name, what).
fn untyped_functions(path: String) -> [(Int, String, String)] = {
    let text = unwrap(fs.read_file(path))
    let lines = str.split(text, "\n")
    let mut findings = []
    for (index, line) in enumerate(lines) {
        let found = unwrap(re.captures(FUNCTION_START, line))
        if found != () => {
            let name = found[2]
            let rest_of_file = str.join(skip(lines, index), "\n")
            let opening = str.length(found[0])
            let (inside, after) = inside_brackets(rest_of_file, opening)
            let untyped = filter(parameters_of(inside), (parameter) => !is_typed_parameter(parameter))
            if len(untyped) > 0 => {
                findings = findings + [(index + 1, name, "untyped parameters: " + str.join(map(untyped, str.trim), ", "))]
            }
            if !str.starts_with(str.trim_start(after), "->") => {
                findings = findings + [(index + 1, name, "no return type")]
            }
        }
    }
    findings
}

test "every function in core/, fetch/, tui/ and cli/ types its parameters and its return" {
    let findings = flatten(map(flatten(map(TYPED_FOLDERS, source_files)), (path) =>
        map(untyped_functions(path), ((line, name, what)) => `${path}:${line} ${name}: ${what}`)))
    assert(len(findings) == 0, to_string(len(findings)) + " findings of untyped functions:\n" + str.join(take(findings, 40), "\n"))
}
