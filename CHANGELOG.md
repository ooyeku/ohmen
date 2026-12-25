# Changelog

## 0.4.0 - 2026-12-25

- News, feeds and quotes download compressed when the server can send them that way.
- Running ohmen from source needs olang 1.2.2. After a pull, install olang 1.2.2 and run `otc install`. Homebrew and the archives carry their own olang and need nothing.

## 0.3.3 - 2026-12-24

- Running ohmen from source needs olang 1.2.0. After a pull, install olang 1.2.0 and run `otc install`. Homebrew and the archives carry their own olang and need nothing.

## 0.3.2 - 2026-12-23

- Homebrew installs ohmen: `brew install ooyeku/olang/ohmen`.
- There is an archive for Linux on x86-64, as a preview.
- On Linux, the System view shows the whole name of a process with a `/` in it, such as `ksoftirqd/0`. It showed only `0`.
- ohmen runs from source on the released olang 1.1.3 again. The versions of orm, codec, fetch and mcp in olang.lock stopped it at the start with "Failed to parse module". After a pull, run `otc install`.
- `ohmen mcp` no longer loads the dashboard's screens. Each agent that is connected keeps one running, and one now starts at about 30 MB of memory where it took about 245 MB.
- `ohmen setup` opens again when you have a city or clocks picked already. It stopped with "ohmen refused to start". `g o` was not affected.

## 0.3.1 - 2026-12-21

- Feeds no longer stops with "database is locked" when two ohmen windows, or a window and an agent, write at the same time. Each write waits its turn, and one that is refused is tried again.
- A refresh of the feeds is kept whole or not at all. One that failed halfway could mark a feed as up to date without its new entries, and after a restart they stayed missing until the feed changed again.
- If the store stays in use by another ohmen, the status bar says so in plain words.

## 0.3.0 - 2026-12-21

### AI agents

- `ohmen mcp connect <agent>` lets an AI agent use ohmen: Claude Code, Claude Desktop, Codex, Cursor, Gemini CLI, VS Code and Windsurf are set up for you, and `ohmen mcp config` has the entry for any other. The agent can read the brief, search, go through the news by section, read a story, a price, a to-do or a note, and see what you saved. It can add, change, finish and reopen to-dos, start a note and add to one. It can't delete, replace a note's text or change your settings.
- `[mcp]` in config.toml says what agents may see (`share`) and whether they may write (`access`). A change there applies at once. Your meetings are left out until you add `"meetings"` to `share`.
- The status bar has `○ Claude Code connected` while an agent is connected and `● Claude Code searched` as it works, and says what an agent added or changed. `ohmen mcp status` lists who is connected and the last calls.
- `ohmen mcp serve` listens on this machine for an agent that needs a URL, and asks it for a token.
- To-dos added by an agent or by `ohmen add` show in an open ohmen within half a minute.

### Settings and requests

- When several settings are wrong, ohmen names them all at once. The settings are read with [codec](https://github.com/open-lang/codec).
- A request that fails for a passing reason is tried once more before ohmen says so. Requests go through [fetch](https://github.com/open-lang/fetch).

### The Notebook

- Notes with a title and Markdown text, each a `.md` file in `~/.local/share/ohmen/notes` (`notes_dir` changes the folder). They are saved as you type.
- `ctrl+n` writes one over any view or dialog, and `Esc` goes back to where you were. `N` opens the Notebook and `D` the day's note.
- A note can be about a story, a symbol or a topic (`ctrl+l`), and `ctrl+o` opens it.
- The notes on symbols and topics are in the Notebook now. They move there at the first start, and the old copies stay in `ohmen.db`.
- `/` finds notes by their text, and the brief has those pinned or edited this week.

### Notes on what you read

- `n` on any story, post or headline writes a note about it, as it did on a symbol or a topic. `ctrl+n` in the reader writes one about the page.
- A story you write a note about is saved. Its row has `✎`, and the reader lists its notes under the title.
- `:read <address>` opens any web page in the reader, and `:note <address>` opens it with a note about it.
- Saved has every note about something under Notes, and its Markdown export puts each item's notes under it.

### Today

- Calendars: add a calendar's private iCal address under `[[calendars]]` in config.toml and its meetings are on the Agenda and the Brief, repeating ones included. `Enter` on a meeting joins its video call.
- The Brief has the topics rising today: 5 mentions or more, and three times their usual day.

### To-dos

- A to-do can repeat: `water the plants every fri`, `pay rent every month on 1`, `review every 2 weeks`. Done, the next one comes on its next day.

### Hacker News

- A thread you read again marks the comments posted since, and `J` and `K` go between them. Its row shows how many came, as `+12`.

### Notices

- Desktop notices for an alert, the end of a timer, a meeting about to start and the day's to-dos, while ohmen is not in front. `notify = false` under `[ui]` turns them off.

### Changed

- The store reads and writes `ohmen.db` through [orm](https://github.com/open-lang/orm). The tables are the same, so your data stays as it is. Building from source needs `otc install` once, to fetch it.
- The process table on the System view is a Heddle `list_view`, so moving the selection draws only the rows it left and came to.
- The views have a new order: `0` Today, `1` Notebook, `2` To-dos, `3` Markets, `4` Hacker News, `5` Headlines, `6` Feeds, `7` Topics, `8` System. If your settings have a `views` line, it stays as it is, and `g v` adds the Notebook to it.
- The dashboard has the Notebook, to-dos, the watchlist and a two-line System panel down the left, and the rest is for reading.
- `ctrl+n` and `ctrl+p` no longer move through the answers of the search and the pickers; the arrows do.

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

- The dashboard shows from the cache in about 0.3 s, where it took 0.74 s (a cache of 4,000 items, at 120 by 40).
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
