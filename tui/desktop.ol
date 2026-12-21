//! desktop: a notice from the system (Notification Center on macOS,
//! notify-send elsewhere) for what should reach you when ohmen is not
//! the window in front: an alert, the end of a timer, the day's to-dos,
//! a meeting about to start. `ui.notify = false` in config.toml turns
//! them off.

use heddle { cmd }
use tui.model { Model }

/// The effect that shows a desktop notice, or none: notices are off, or
/// ohmen is in front, where its own notice says it.
share fn desktop_notice(model: Model, title: String, body: String) -> [Map] = {
    if !(model.config.ui.notify ?? true) || model.in_front == true => return []
    let argv = if os.os_type() == "macos" => ["osascript", "-e", `display notification ${apple_text(body)} with title ${apple_text(title)}`]
        else => ["notify-send", "--app-name=ohmen", title, body]
    [cmd("notified", argv, { timeout_ms: 5000, key: "notified:" + title + ":" + body })]
}

// Text in AppleScript's quotes.
fn apple_text(text: String) -> String = "\"" + str.replace(str.replace(text, "\\", "\\\\"), "\"", "\\\"") + "\""
