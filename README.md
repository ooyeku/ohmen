# ohmen

```
╭───╮
│   │   ╭─╮ │   ╭┬╮ ╭─╮ ┌─╮
╰╮ ╭╯   │ │ ├─╮ │││ ├─┘ │ │
╶╯ ╰╴   ╰─╯ ╵ ╵ ╵╵╵ ╰─╴ ╵ ╵
```

A terminal dashboard I keep open all day: Hacker News, my feeds, the day's headlines, a market watchlist and my to-dos on one screen, with a reader for articles and comment threads.

![A demo: the day's brief, a note on a Hacker News story, its comments, the S&P 500's chart, and an AI agent adding a to-do](docs/demo.gif)

It draws from a local cache, so the last data shows in about 0.3 seconds, with or without a network. It needs no account. It's written in [olang](https://github.com/open-lang/olang) on the Heddle TUI framework, which is copied into `vendor/heddle`, keeps its data through [orm](https://github.com/open-lang/orm), and uses [codec](https://github.com/open-lang/codec), [fetch](https://github.com/open-lang/fetch) and [mcp](https://github.com/open-lang/mcp) for its settings, its requests and AI agents.

## Install

**Homebrew**, on a Mac with Apple silicon or on Linux (x86-64, a preview):

```bash
brew install ooyeku/olang/ohmen
```

**The archive** (macOS on Apple silicon) needs nothing installed. The `ohmen` inside carries the olang runtime and all of its code:

```bash
tar -xzf ohmen-0.3.2-macos-arm64.tar.gz
mkdir -p ~/.local/bin
mv ohmen-0.3.2-macos-arm64/ohmen ~/.local/bin/
ohmen
```

`~/.local/bin` has to be on your PATH (`export PATH="$HOME/.local/bin:$PATH"` in `~/.zshrc`). If the archive came through a web browser, macOS marks it as downloaded and won't open the program, because it isn't signed with a developer certificate. Clear the mark once:

```bash
xattr -d com.apple.quarantine ~/.local/bin/ohmen
```

**The archive for Linux** (x86-64) is a preview, as olang is on Linux. It is `ohmen-<version>-linux-x64.tar.gz` on the [releases page](https://github.com/ooyeku/ohmen/releases), and needs glibc 2.28 or newer (Ubuntu 20.04, Debian 10, Fedora 29). In the folder it was downloaded to:

```bash
tar -xzf ohmen-*-linux-x64.tar.gz
mkdir -p ~/.local/bin
mv ohmen-*-linux-x64/ohmen ~/.local/bin/
ohmen
```

**The source** needs olang 1.1.3 or newer (`olang --version`). Copy or clone the repository, then in its folder:

```bash
otc install      # fetches orm, codec, fetch and mcp, once
olang main.ol
```

`tools/dist.sh` makes the archive for the machine it runs on, in `dist/`. It checks the archive by unpacking it in a temporary folder and running it there with olang off PATH. Run it on each platform you want an archive for. GitHub runs it on macOS and Linux for every pull request, and keeps the archives with the run for a week.

## First run

```bash
ohmen            # or: olang main.ol
```

The first start opens a setup of five short steps: your city, your interests, your stocks, which views show, and the theme. Any step can be passed over, and `Esc` leaves with the defaults. `g o` opens it again.

ohmen writes its settings to `~/.config/ohmen/config.toml`, with a comment on each, and keeps its data in `~/.local/share/ohmen/`.

## The views

The line under the clock has every view and its number.

| key | view |
|---|---|
| `0` | Today: the brief, an agenda with your calendars, and the weather |
| `1` | Notebook: your notes, each a Markdown file |
| `2` | To-dos, each with a timer and notes, and ones that repeat |
| `3` | Markets: a watchlist, and a page for each symbol |
| `4` | Hacker News, with its comments and articles in the reader |
| `5` | Headlines, a story once however many publishers carry it |
| `6` | Feeds: blogs, papers from arXiv, releases on GitHub |
| `7` | Topics: words and industries you follow, and what you saved |
| `8` | System: CPU, memory, network, disks and processes |

![Today: the brief, with to-dos, market moves, headlines and Hacker News](docs/screens/today-120x36.png)

`ctrl+n` writes a note over whatever is on screen: a title, `Enter`, the text. It is saved as you type, and `Esc` goes back to where you were. `N` opens the Notebook from anywhere. `n` on a story, a symbol or a topic writes a note about it, and `:note <address>` writes one about any web page.

![The Notebook: the notes by when they were last edited, and the one selected beside them](docs/screens/notebook-120x36.png)

A symbol's page has its chart, financials, earnings, peers, risk, your notes and its filings:

![A symbol's page in Markets: the chart with the figures beside it](docs/screens/symbol-120x36.png)

A topic's page has its mentions a day over two weeks, then what is new by source, with the stories that name it only in their text:

![A topic's page: mentions by day, new stories by source, and the symbols named with it](docs/screens/topic-120x36.png)

## Keys

| key | does |
|---|---|
| `j` `k` `Enter` `Esc` | move, open, go back |
| `ctrl+n` | a new note, from anywhere |
| `N` `D` | the Notebook, the day's note |
| `0` to `8` | go to a view |
| `/` | search everything |
| `ctrl+p` | every command, by name |
| `?` | the keys of the view you are in |
| `s` `t` `o` | save, make a to-do of it, open in the browser |
| `a` | add a symbol, a to-do, a feed or a topic |
| `.` | the actions for the selected row (so does a right-click) |
| `g v` | choose your views |
| `g c` | themes |
| `q` | quit |

The bottom line always has the keys that work where you are, and the mouse works everywhere.

From a shell, `ohmen brief` prints the last day from the cache, `ohmen add "renew passport fri !2 #admin"` adds a to-do, and `ohmen help` lists the rest.

## AI agents

An agent that speaks the [Model Context Protocol](https://modelcontextprotocol.io) can read the brief, search what ohmen has, and work with your to-dos and notes:

```bash
ohmen mcp connect codex     # or claude, claude-desktop, cursor, gemini, vscode, windsurf
ohmen mcp config            # the entry to paste, for any other agent
```

It runs on your machine, opens no port, and deletes nothing. `[mcp]` in the settings says what agents may see and whether they may write. The guide has [the rest](docs/guide.md#ai-agents), with agents that need a URL.

## More

- [docs/guide.md](docs/guide.md): every view, key and setting, what each source needs, its limits and what is kept
- [docs/brand.md](docs/brand.md): the mark, the colours and how to write a theme
- [CHANGELOG.md](CHANGELOG.md)

## The code

```text
core/       pure: items, feeds (RSS, Atom, JSON Feed, OPML), Hacker News,
            quotes, weather, headlines, to-dos, notes, times, settings,
            the schedule, search ranking; store.ol and note_files.ol
            are the modules that touch the disk, tables.ol the
            store's tables
sources/    the fetchers, each given a get(url, headers) to call
tui/        the Heddle program: model, view, keys, theme, app
agents/     ohmen mcp: what an AI agent may see and do, and how one is set up
cli/        reading the cache before the first frame; brief, add, import, export
tests/      core and fetchers against fixtures; the TUI driven headless
vendor/     Heddle, copied in at one commit (vendor/README.md)
tools/      verify.sh; turn_bench.ol, what a key costs;
            live_screens.ol, the real screen from a terminal;
            record_demo.ol, the demo above, from demo_steps.txt;
            dist.sh, the archive; release_notes.sh, a version's part
            of the changelog; homebrew_formula.sh, its Homebrew
            formula; vendor_heddle.sh, a new Heddle;
            self_contained.sh, that only orm, codec, fetch and mcp come
            from outside the repo
```

`tools/verify.sh` runs `tools/self_contained.sh` (every module a run loads is inside the repo or in orm, codec, fetch or mcp, at the commits in `olang.lock`), `olang check .`, `olang test` and `tools/turn_bench.ol`, which fails when a key costs more than twice its baseline in `tools/turn_bench_baseline.json`. The tests never touch the network. The fetchers get a `get` that answers from `tests/fixtures/`. The TUI tests drive the program headless with Heddle's test driver, sweep it across terminal sizes and run Heddle's key-table fuzzer over it. One test feeds the bytes ohmen writes to olang's terminal emulator and checks the screen matches the frame after every action, through resizes. `tools/live_screens.ol` runs ohmen in a real pseudo-terminal and saves what the terminal shows (`docs/screens/live`).

On GitHub, every pull request and every push to `main` runs the same checks on macOS and Linux, except the bench, whose baseline is one Mac's.

To release, set the version in `VERSION`, `olang.toml` and `core/version.ol`, give it a heading in `CHANGELOG.md`, merge that, and push a tag such as `v0.3.2`. GitHub runs the checks and drafts a release with both archives and their checksums. Nobody else sees the draft until you publish it. Then `tools/homebrew_formula.sh` writes the formula for the [tap](https://github.com/ooyeku/homebrew-olang).

## License

MIT, for ohmen and for its copy of Heddle.
