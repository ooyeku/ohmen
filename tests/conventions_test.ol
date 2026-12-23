//! Conventions the code keeps that `olang check` does not ask for. Each
//! finding names the file, the line and the function.
//!
//! Every function in core/, sources/, tui/, cli/ and agents/ is typed: each of its
//! parameters has a type and it says what it returns.
//!
//! The view reads only the model and the size. Heddle draws a frame only
//! when `update` changes the model, so a view that read the clock would
//! show an age or a time that stops moving. Every module the view
//! reaches reads the clock only inside a task.

use core.version { VERSION }

let TYPED_FOLDERS = ["core", "sources", "tui", "cli", "agents"]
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
    // the > of a function type's arrow closes nothing
    for character in str.chars(str.replace(inside, "->", "")) {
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

test "every function in core/, sources/, tui/, cli/ and agents/ types its parameters and its return" {
    let findings = flatten(map(flatten(map(TYPED_FOLDERS, source_files)), (path) =>
        map(untyped_functions(path), ((line, name, what)) => `${path}:${line} ${name}: ${what}`)))
    assert(len(findings) == 0, to_string(len(findings)) + " findings of untyped functions:\n" + str.join(take(findings, 40), "\n"))
}

// The modules `path` uses from this project, as paths.
fn project_uses(path: String) -> [String] = {
    let found = unwrap(re.find_all("(?m)^use (tui|core|sources|cli|agents)\\.[a-z_.]+", unwrap(fs.read_file(path))))
    map(found, (line) => str.replace(str.replace(line, "use ", ""), ".", "/") + ".ol")
}

// Every module reachable from `start` by its uses, `start` included.
fn reachable_modules(start: String) -> [String] = {
    let mut seen = []
    let mut waiting = [start]
    while len(waiting) > 0 {
        let path = first(waiting)
        waiting = drop(waiting, 1)
        if contains(seen, path) || !fs.exists(path) => continue
        seen = seen + [path]
        waiting = waiting + project_uses(path)
    }
    seen
}

// An agent keeps `ohmen mcp` running as long as it is open itself, and
// the dashboard's screens take over 200 MB.
test "ohmen mcp and the commands do not load the dashboard's screens" {
    for start in ["main.ol", "agents/command.ol"] {
        let loaded = reachable_modules(start)
        assert(contains(loaded, "cli/boot.ol"), `${start} no longer reaches cli/boot.ol`)
        assert(!contains(loaded, "tui/app.ol") && !contains(loaded, "tui/view.ol"), `${start} loads the dashboard's screens`)
    }
}

let CLOCK_READS = "time\\.(now|now_ms|monotonic|today)\\("

test "the view reads the clock nowhere but in a task: what it shows comes from the model" {
    let findings = flatten(map(reachable_modules("tui/view.ol"), (path) =>
        flatten(map(enumerate(str.lines(unwrap(fs.read_file(path)))), ((index, line)) =>
            if unwrap(re.is_match(CLOCK_READS, line)) && !str.contains(line, "task(") => [`${path}:${index + 1} ${str.trim(line)}`] else => []))))
    assert(len(findings) == 0, "the view's modules read the clock:\n" + str.join(findings, "\n"))
    assert(contains(reachable_modules("tui/view.ol"), "tui/system_page.ol"))
}

test "VERSION, olang.toml, the changelog and the program say the same version" {
    assert_eq(str.trim(unwrap(fs.read_file("VERSION"))), VERSION)
    assert(str.contains(unwrap(fs.read_file("olang.toml")), `version = "${VERSION}"`))
    assert(str.contains(unwrap(fs.read_file("CHANGELOG.md")), "## " + VERSION))
}
