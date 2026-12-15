# Heddle and olang gaps found building ohmen

Written against olang 1.1.3 and Heddle 0.2.0 (the shelf copy). Nothing here was changed in Heddle or olang. ohmen works around each one, and the workaround is named.

## Heddle

**A theme can't choose the background or the colour depth.** The `bg` token isn't painted, and there's no way to ask for truecolor or 16 colours. So ohmen can't pin Ink (dark) or Paper (light) against the terminal's own background. Workaround: the settings offer `auto` (Ink or Paper, chosen by the background Heddle detects) and `terminal` (every token pinned to one of the 16 ANSI colours).

**`table_view` always draws a header row.** A dashboard panel wants aligned columns with no header. Workaround: panels are `list_view`s, and each row lays out its own columns with `pad_left`, `truncate` and `text_width`.

**`view(model)` isn't told the size.** A program that plans its layout from the width (three columns from 160, two from 100, one under that) has to keep the size from `heddle.resize` in its model.

**The size sweep doesn't send `heddle.resize`.** `sweep` paints one state at each size without telling the program, so a layout planned for 120×40 is judged at 40×12 and reports clipping that a real resize would never show. Workaround in `tests/tui_test.ol`: resize the driver state to each size with `resize(state, w, h)`, then `sweep_report` that state at that one size.

**An unsized child is measured, and measuring a list samples its rows.** `distribute` measures every child that has no size along its parent's direction. Measuring a `list_view` builds up to 100 rows to find their width (`lf_sample_width`). ohmen's row of columns had no `width`, and that cost about 7 ms a frame at 180×45. Workaround: `width: "fill"` on the row. The guide could say this.

**`memo` caches nodes, not layout.** A list's rows come from its `row` function during layout, so a memoized panel still builds, measures and draws its visible rows every frame. That work is most of a frame. ohmen doesn't use `memo`. It works out rows in `update`, keyed on what they depend on, and the row text per frame is all that's left.

**Measuring text is most of a frame.** At 180×45, `text_width`, `cell_width`, `is_plain_ascii` and `sanitize`'s `tx_needs_escape` take about 55% of a keypress's frame. They run per span in the VM, mostly on plain ASCII. A keypress is 5.8 ms median and 8.3 ms p99 there. An ASCII fast path, or caching widths by string, would take most of that away.

**Startup waits on three terminal probes, 100 ms each.** These are the synchronized-output query, the background colour and the kitty keyboard query. A terminal that answers none of them adds 300 ms before the first frame. When all three were answered, ohmen's first frame came about 89 ms after launch. When only the background was answered, it took 290 ms.

**Testing tasks.** The driver needs every `task` stubbed by tag. The stub `(effect) => effect["fn"]()` runs the task's own function, so the fetchers run against a fixture `get`, but this isn't written down anywhere. The fuzzer answers tasks with any shape of value. So every `*.fetched` arm checks the answer's fields before using it (`fetched_value(message, fields)` in `tui/app.ol`).

**A border's title can't hold anything at its right, and a list's scroll bar sits inside the border.** A framed panel wants its title at the left of the top edge and its count or state at the right (`╭─ Feeds ──── 213 unread ─╮`). `box`'s `title` takes one string, drawn bold in the border's own colour. A scrolling `list_view` inside a bordered box draws its bar one column in from the border, so the right edge reads `┃ │`. Workaround: `tui/frame.ol` draws its own frame (the top edge as spans, the sides as one-column texts, the list's bar standing in for the right side). That costs about 1.3 ms a frame at 180×45 over a `box` border.

**The scroll bar can't be turned off.** `list_view` always draws one when the rows outrun the height.

**`border_style` isn't documented.** It takes a theme token for the border's colour, which is what a focused-panel frame needs.

**No mouse back and forward buttons.** Mouse events carry `left`, `middle`, `right`, `up` and `down` only, so the buttons on the side of a mouse can't drive history. Keyboard back and forward work.

**The help overlay isn't seen by the program.** `?` opens Heddle's own help with no message to the program, so it can't be a place in ohmen's history (back from it is Esc, which Heddle handles).

**No reduced-motion signal.** Nothing in Heddle says whether the person asked for less motion, so the opening animation has its own switches (`OHMEN_NO_ANIMATION=1`, `[ui] animation = false`).

**The renderer starts afresh only when the width changes.** `diff` in `lib/render_cells.ol` clears and repaints when `old.w != new.w`, but not when only the height changes. A terminal that loses rows moves its contents up to keep the cursor on screen, so the next frame is drawn as differences against rows that have moved. Old rows stay on screen, one or more rows too high. That is the stale, shifted screen seen in Olang Studio's terminal after its pane changed height. The fix in Heddle is one line: treat any change of size as a new screen. Workaround: `tui/terminal.ol` wraps the terminal backend and follows each resize that changes the height, and the window taking the focus back, with the `cont` signal, after which the runtime drops its grid and repaints every cell. `tests/tui_test.ol` checks the emulated screen against the frame through such resizes.

**A program can't ask for a full repaint.** There is no effect for it. The only ways to drop the runtime's grid are the `cont` signal and handing the terminal to `$EDITOR`.

**The layout is not cached.** `memo` saves building a subtree's view, but layout and drawing run over the whole tree every frame. At 180×45 that is about 6 ms of the 8 ms a key costs, and measuring text is most of it (`text_width` walks every non-ASCII span a glyph at a time, three times a node). Caching a memo's laid-out ops by its inputs and rectangle would make a key in one list cost what that list costs.

**Internals.** `heddle.vt` (the headless terminal) isn't public, so a captured byte stream can't be turned back into a screen outside Heddle's own tests. `lib.engine` is public, but only as `heddle.lib.engine`, while the error message suggests `heddle.engine`.

## olang

**`olang check` misses arity errors on stdlib calls.** It passed `str.pad_start(text, 5)` and `str.pad_end(text, 9)`, which then fail at run time with "missing argument 3". It also passed `len(a_map)`, which is a run-time type error.

**Two modules with the same last name collide.** `use fetch.hn` and `use core.hn` in one program clash. Workaround: `fetch/hacker_news.ol`.

**`http.get` doesn't decode gzip.** Sending `accept-encoding: gzip` returns the compressed bytes as the body. Workaround: send no `accept-encoding`.

**`db.execute` refuses a PRAGMA that answers rows.** `PRAGMA journal_mode = WAL` errors through `execute`. Workaround: `db.query`.

**`xs[i] ?? fallback` still raises when `i` is out of bounds.** `??` covers `()` only. Workaround: check `len` first, or use `first`/`last`/`skip`.

**`spawn(() => f(x))` runs nothing.** Written as a call with a lambda it neither raises nor runs `f`; `spawn f(x)` does. `olang check` passes both.

**Record shapes, list elements and tuple elements are not checked when the program runs.** A parameter or return typed with a shape accepts any record, with fields missing or of the wrong type; `-> [Int]` accepts `[1.5]`; `[(String, Any)]` accepts `[(1, ())]`. Only scalars at the top (`Int` against `Float` is refused) and a Result's payload are enforced. `olang check` did not report the two wrong shapes typing found in ohmen either (`Place.words` typed `String` but always a list, `Model.command` typed `String` but a Heddle input state). So a shape in ohmen documents the record and lets the checker read its fields, and the tests are what proves it right.

**A function type's arity is not checked.** A two-parameter lambda passes where `(Int) -> Int` is declared.

**No type for a database handle.** `typeof(db.open(...))` answers `"Connection"`, but `connection: Connection` fails when the function is first called ("unknown type 'Connection'"), and `olang check` passes it. The store's functions take `connection: Any`.

**An unknown type name is found only when it is checked.** `olang check` passes a type name that is neither declared nor imported; the program fails when that annotation is first checked.

**Top-level values aren't hoisted.** A `let` that refers to functions defined below it fails, although functions are hoisted. Workaround: `YAHOO_PROVIDER` sits at the bottom of `core/providers/quotes.ol`.
