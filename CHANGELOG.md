# Changelog

## 0.2.0 - 2026-12-18

### Markets

- A symbol has a page with seven tabs: Chart, Financials, Earnings, Peers, Risk, Notes and Filings.
- The chart compares up to three symbols, draws trend, momentum, volatility and MACD, measures between two points, and says how much of a move was the market's, the sector's and the share's own (`w`).
- The Markets panel has Overview, Table and Filings beside the list, and a tab for each screen you save.
- Alerts look back over the time ohmen was closed, from the price bars, and say when each one was met.

### Views

- Today (`0`): a brief, an agenda by week, month or day, and the weather in several places.
- Topics (`7`): the words, phrases and industries you follow. Mentions in an article's text count as well as those in titles. Saved is its second tab.
- `g v` chooses which views show and in what order. `/` and `ctrl+p` still find a hidden one and mark it.
- A setup in five steps on the first run. `g o` or `ohmen setup` opens it again.

### Keys and help

- `?` opens on the keys of the view you are in, with a tab for each of the others. Long tabs are split into pages that fit in 80 by 24.
- After `g`, a panel lists the keys that can follow.
- The bottom line has the same order everywhere: move, open, the view's own keys, the way out, `? keys`.
- `ctrl+p` has every command, by name.

### Offline and starting

- The dashboard shows from the cache in about 0.29 s, where it took 0.74 s (a cache of 4,000 items, at 120 by 40).
- Offline, the bottom line says so and how old the data is, and a panel says when its own was fetched. The reader says why a page did not load, and `r` tries again.

### Accessibility

- With `HEDDLE_A11Y=1` a screen reader hears the selected row, the new lines of a page and each notice.
- Paper on a terminal with 16 colours no longer uses green or yellow text.
- Every dialog fits in 40 by 12, and its list follows the selection.
- In a pipe `ohmen` prints the brief.

### Changed

- Dates are written `15 Dec` or `15 Dec 2026`, and large counts `1.2K`. Ages past a year are in years.
- The page of saved things is called Saved everywhere.

## 0.1.0 - 2026-12-15

The dashboard: Hacker News, headlines, feeds, quotes, to-dos and the system on one screen, with a reader, search, themes and the `brief`, `add`, `import` and `export` commands.
