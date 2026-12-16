# Heddle and olang gaps found building ohmen

Gaps ohmen ran into, and where each stands. ohmen runs on Heddle dae8310 (on the shelf) and olang 1.1.3. The olang fixes are on olang's `ohmen-gaps` branch, not yet released; ohmen's `next-olang` branch uses them.

## Heddle: open

**How a chord picks its binding is internal.** `heddle.lib.keys` (compile_keys, active_contexts, dispatch_chord) isn't exported, so tui/hints.ol follows the same rule itself to show the keys that work where you are: the focused node's contexts innermost first, the predicates that hold, then `global`. A test presses every hint in Heddle's driver, so the two can't drift apart unnoticed; an exported "what would this chord do here" would let the copy go.

**heddle.test has no drag.** tests/tui_test.ol sends the terminal's drag event through the engine's `run_runtime_turn` to test a gutter, the way the driver's own helpers send theirs.

**A dialog doesn't hold the keys.** The program's global bindings still fire while a `dialog` has the focus, so `/` over the themes gallery would open the search behind it. tui/app.ol drops a key's message that isn't the open dialog's own, and tui/hints.ol shows only the dialog's keys. A `modal: true` on a dialog, as the overlays have, would let that go.

**A frame is mostly measuring text.** Profiled for 45 s in the System view at 180 by 45, layout was about three quarters of drawing, most of it `measure_leaf` wrapping and measuring leaves whose width ohmen already fixed (`width` set, laid out to fit, `truncate: "end"`). A leaf with a fixed width and one line could skip the wrap. A frame costs about 11 ms; once a second in the System view that's most of what the view costs past the sampling.

## macOS

**Some numbers need root.** Without it a program can't read the CPU per core (host_processor_info has no command-line tool), the temperature, or a process's thread count (ps has no `nlwp` on macOS). The System view shows user, system and idle instead of the cores. The disks' reads and writes come apart from ioreg's counters, which iostat doesn't give.

## Yahoo

**The chart API has no market cap.** The symbol page leaves it out instead of asking a second endpoint for it.

## Heddle: fixed in dae8310

**The theme was fixed when the program started** (HED-39). `theme_of(model)` is read before each frame now. ohmen keeps the theme in the model: the gallery (`g c`, `:theme`) shows the whole screen in the theme selected as the selection moves, Esc puts the old one back, and a theme changed in config.toml is drawn without a restart.

**heddle.test didn't export `right_click` and `hover`** (HED-40). The tests use them.

## Heddle: fixed in 46246ef

**A message that left the model as it was still drew a frame** (HED-37). A frame is drawn now only when `update` changes the model. ohmen returns the model it was given when nothing changed: a clock tick changes it only when something falls due or the minute turns, a hover only when the pointer moves to another row. In the Reading layout, with the System view hidden, ohmen drew one frame in 30 s instead of one every tick, and tests/conventions_test.ol checks that nothing the view reaches reads the clock outside a task.

**No right-click and no hover** (HED-38). `on_right_click` opens ohmen's actions menu on a row, and `on_hover` lights the row under the pointer. The menu still opens with `.` too, since Heddle asks that a key reach whatever the mouse does.

## Heddle: fixed in 47baa19

**A theme couldn't choose the background or the colour depth.** A theme's `bg` is painted now, and a program can set `background` and `depth`. ohmen has `theme = "ink"` and `"paper"`, which pin a face on its own page.

**A border's title couldn't hold anything at its right, and a list's scroll bar sat inside the border.** `title_end` and `scrollbar: "border"` exist now. ohmen's frames are Heddle borders. Its hand-drawn frame (the top edge, the sides and the scroll edge in tui/frame.ol) is gone, and a key in a list costs about 2 ms less.

**The scroll bar couldn't be turned off.** `scrollbar: false`.

**`border_style` wasn't documented.** It is in the guide now.

**No mouse back and forward buttons.** They are the chords `back` and `forward`. ohmen binds them to its history.

**No reduced-motion signal.** `HEDDLE_REDUCED_MOTION=1` sends `heddle.motion`. It ends ohmen's opening mark, and replaced ohmen's own `OHMEN_NO_ANIMATION`.

**The renderer started afresh only when the width changed.** A height-only resize left rows behind, shifted up: the stale screen in Olang Studio's terminal. Heddle treats any change of size as a new screen now, and tui/terminal.ol's relay that forced a repaint is gone. tests/tui_test.ol still feeds ohmen's bytes to olang's terminal emulator through resizes and checks the screen against the frame.

**Measuring text was most of a frame.** ASCII is measured natively now.

**The size sweep didn't send `heddle.resize`.** It does now, so ohmen's test sweeps its states directly.

**Startup waited on three terminal probes.** They go out in one write, ended by a query every terminal answers.

**`view(model)` wasn't told the size.** `view_takes_size` gives it. ohmen still keeps the size from `heddle.resize`, because its key handlers use it too.

**Testing tasks wasn't written down.** docs/testing.md says how to stub a task with its own function and that the fuzzer answers tasks with any shape.

**The help overlay wasn't seen by the program.** `heddle.overlay` says when it opens and closes. Keys go to the help while it is open, so back from it is still Esc.

**`heddle.lib.vt` and the engine are public.** The engine's functions were renamed in the same release (`rt_turn` is `run_runtime_turn`, `rt_drain` is `drain_runtime_output`), and ohmen's tests and bench took the new names.

## Heddle: still open

**`list_view` always draws its selection.** An unfocused list shows the selection bar, in the selection colour without bold. ohmen shows no selection outside the focused panel, so only the focused panel is a `list_view`; the others draw their own rows (`list_body` in tui/view.ol). A prop that draws the selection only when the list's panel has the focus would let every panel be a `list_view`.

**`memo` caches nodes, not layout.** A memoized panel is still laid out and drawn every frame (the guide says so now). Caching a memo's laid-out ops by its inputs and rectangle would make a key in one list cost what that list costs.

**A program can't ask for a full repaint.** There is no effect for it. ohmen no longer needs one.

## olang: fixed on the ohmen-gaps branch

ohmen's `next-olang` branch uses each of these, and runs only on that olang.

- **`http.get` didn't decode gzip** (OL-733). ohmen asks for compressed bodies there.
- **`db.execute` refused a PRAGMA that answers rows** (OL-734). The WAL PRAGMA goes through `execute`.
- **`xs[i] ?? fallback` raised past the end** (OL-735). Two index guards are `??` now.
- **No type for a database handle** (OL-739). The store's functions take a `Connection`.
- **A misspelt type name was found only when the program ran** (OL-741). `olang check` names it.
- **Top-level values weren't hoisted** (OL-736). A comment about it in core/providers/quotes.ol is gone.
- **`olang check` missed arity errors on stdlib calls**, such as `str.pad_start(text, 5)`, and `len` of a map (OL-731).
- **Two modules with the same last name collided** (OL-732). `use fetch.hn as name` works now. ohmen keeps `fetch/hacker_news.ol`, which is the plainer name anyway.

## olang: still open

**Record shapes, list elements and tuple elements are not checked when the program runs.** A shape accepts any record, `-> [Int]` accepts `[1.5]`, and `[(String, Any)]` accepts `[(1, ())]`. Only top-level scalars and a Result's payload are enforced. 1.1.3's `olang check` didn't catch the two wrong shapes typing found in ohmen either (`Place.words`, `Model.command`); OL-738 on the branch catches a record where a scalar is promised.

**A function type's arity is not checked.** A two-parameter lambda passes where `(Int) -> Int` is declared.

**`spawn(() => f(x))` runs nothing.** Written as a call with a lambda it neither raises nor runs `f`; `spawn f(x)` does. `olang check` passes both.
