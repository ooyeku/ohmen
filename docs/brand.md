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

## Where it appears

- The top bar: `Ω ohmen` at the left.
- The opening: the logo drawn left to right as ohmen starts, under 600 ms.
- `ohmen help` and `ohmen --version`: the logo above the text, plain, so it survives a pipe.
- The README.

## The opening

As ohmen starts it draws the logo a few columns at a time over eight frames of 40 ms, holds it for three more, then shows the dashboard: 11 frames, 440 ms planned and about 520 ms measured. The cache is already read before the first frame and the fetches start under the animation, so it delays nothing. Any key or click ends it at once and does nothing else (a `q` pressed during it doesn't quit). Once it ends, no timer is left behind.

It doesn't play:

- when ohmen isn't in a terminal
- with `HEDDLE_REDUCED_MOTION=1` in the environment (less motion, for any Heddle program)
- with `animation = false` under `[ui]` in config.toml

Terminals don't report a reduced-motion setting, so those two switches are how to turn it off.

The code is in `core/brand.ol` (the lines) and `tui/view.ol` (`draw_splash`).
