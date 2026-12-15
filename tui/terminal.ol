//! terminal: the terminal ohmen runs in, Heddle's own with one repair.
//! Heddle's renderer starts the screen afresh only when its width
//! changes. When only the height changes, a terminal moves its rows to
//! keep the cursor on screen, so the frame Heddle draws the next one
//! against no longer matches the screen: rows from before stay, shifted
//! (docs/heddle-gaps.md). ohmen follows every resize that changes the
//! height with the signal Heddle repaints the whole screen on, the one a
//! process gets when it is brought back from the background. It does the
//! same when the terminal window takes the focus back, since some
//! terminals redraw what they hold then.

use heddle { default_backend }

/// The input events to pass on for `event`, given the rows the terminal
/// had: a resize that changes the height, and the window taking the
/// focus back, are followed by a repaint.
share fn events_to_pass(rows_before: Int | (), event: Map) -> [Map] =
    if event.type == "resize" && rows_before != () && event.rows != rows_before => [event, REPAINT]
    else if event.type == "focus" && event.focused == true => [event, REPAINT]
    else => [event]

/// The signal after which Heddle draws every cell again.
share let REPAINT = { type: "signal", name: "cont" }

/// The terminal to run in: Heddle's, its input passed through
/// `events_to_pass`.
share fn ohmen_terminal(inner: Map = default_backend()) -> Map = {
    if inner.name != "tty" => return inner
    { ...inner, listen: (inbox) => {
        let relay = chan.new()
        (inner.listen)(relay)
        let rows = (inner.size)()[1]
        let _forwarding = spawn forward_input(relay, inbox, rows)
    } }
}

fn forward_input(relay: Any, inbox: Any, first_rows: Int) -> () = {
    let mut rows = first_rows
    let mut open = true
    while open {
        match chan.recv(relay) {
            Ok(item) => {
                let event = item.event
                if item.src == "input" && event != () => {
                    for passed in events_to_pass(rows, event) { let _sent = chan.send(inbox, { ...item, event: passed }) }
                    if event.type == "resize" => { rows = event.rows }
                } else => { let _sent = chan.send(inbox, item) }
            },
            Err(why) => { open = false },
        }
    }
}
