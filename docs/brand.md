# ohmen's mark

The name joins ohm, the unit of resistance, and omen, a sign of what is coming. The mark is the ohm sign drawn in the same rounded box lines as the panels' frames, so it belongs to the screen it sits on.

```
╭───╮
│   │   ╭─╮ │   ╭┬╮ ╭─╮ ┌─╮
╰╮ ╭╯   │ │ ├─╮ │││ ├─┘ │ │
╶╯ ╰╴   ╰─╯ ╵ ╵ ╵╵╵ ╰─╴ ╵ ╵
```

The logo is four rows: the sign, then the name set in three rows beside its lower part. It is 28 columns wide, so it fits the smallest window ohmen draws in (40 by 12). It is built only from box-drawing characters that every terminal font I tried has (Menlo, SF Mono, JetBrains Mono, the Linux console's), and it needs no colour to read.

On one line, in the top bar, the mark is `Ω ohmen`.

## Colour

The sign takes the accent colour and the name the heading colour, both bold. Those are theme tokens, so the mark follows the theme:

- Ink (dark terminals): the accent blue on near-black, the name in the light heading grey.
- Paper (light terminals): the darker accent blue, the name in the near-black heading colour.
- `theme = "terminal"` (16 colours): the sign in the terminal's own blue, the name in its default foreground.

Nothing else on the screen uses the accent at that weight, so the mark is the one bold blue thing in the top left.

## Themes

Every theme sets the same tokens, and the view names only tokens. A palette (tui/theme.ol, or a file in ~/.config/ohmen/themes) sets each one:

| token | colours |
|---|---|
| `bg` | the page; a palette paints it whatever the terminal's is |
| `heading` | the strongest text: titles, the selected row, the mark's name |
| `fg` | body text |
| `quiet` | the rows of a panel that doesn't have the focus; the second line of a System graph |
| `code` | code in the reader |
| `muted` | the faintest text: ages, domains, hints, the empty states |
| `accent` | the one colour that marks a choice: the mark's sign, the focused panel, the cursor `›`; `focus` is the same colour |
| `ok` | a price up; blue |
| `danger` | a price down or a failure; orange |
| `warn` | a to-do past its day, an alert met, a fetch that failed |
| `border` | the frames of the panels that don't have the focus |
| `selection` | the selected row's background |
| `hover` | the background of the row under the pointer |

The rules every palette keeps, checked by tests/tui_test.ol:

- Every text token, on `bg`, on `selection` and on `hover`, is at least 4.5:1 (WCAG AA for body text), at 24-bit colour and as Heddle maps it to 256 and to 16 colours.
- Up is blue and down is orange, never green and red, so the two stay apart for the colour-blind; the sign (`+`, `−`) is always beside them too.
- One accent. Nothing else uses a saturated hue except up, down and late.
- At 16 colours a token keeps its hue through `sixteen`, where the nearest of the terminal's entries would lose it or its contrast; the accent of a light palette takes its nearest entry, since cyan and green are too light on a light page in most terminals' sets.

The palettes are ohmen's own: each started from what its page should feel like (water at night, linen, chalk) and was tuned to the rules above.

## Where it appears

- The top bar: `Ω ohmen` at the left.
- The opening: the logo drawn left to right on a start with nothing cached, under 600 ms.
- `ohmen help` and `ohmen --version`: the logo above the text, plain, so it survives a pipe.
- The README.

## The opening

The first time ohmen starts, with nothing cached, it draws the logo a few columns at a time over eight frames of 40 ms, holds it for three more, then shows the dashboard: 11 frames, 440 ms planned and about 520 ms measured. The fetches start under the animation. Any key or click ends it at once and does nothing else (a `q` pressed during it doesn't quit). Once it ends, no timer is left behind.

It doesn't play:

- once something is cached: the dashboard is the first frame
- when ohmen isn't in a terminal
- with `HEDDLE_REDUCED_MOTION=1` in the environment (less motion, for any Heddle program)
- with `animation = false` under `[ui]` in config.toml

Terminals don't report a reduced-motion setting, so those two switches are how to turn it off.

The code is in `core/brand.ol` (the lines) and `tui/view.ol` (`draw_splash`).
