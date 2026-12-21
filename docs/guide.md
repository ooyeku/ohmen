# The ohmen guide

Every view, key and setting, where the data comes from and what is kept. The [README](../README.md) has the install and the first steps.

- [The screen](#the-screen)
- [Keys](#keys)
- [The Notebook](#the-notebook)
- [Search](#search)
- [System](#system)
- [Commands](#commands)
- [The command line outside the dashboard](#the-command-line-outside-the-dashboard)
- [AI agents](#ai-agents)
- [Themes](#themes)
- [Settings](#settings)
- [Where the data comes from](#where-the-data-comes-from)
- [What is kept](#what-is-kept)
- [Screen readers, pipes and small windows](#screen-readers-pipes-and-small-windows)

## The screen

The width decides the layout:

- 160 columns or more: three columns.
- 100 to 159: two columns.
- Under 100: one panel at a time.

The line under the clock has every view and its key: `0 Today`, `1 Notebook`, `2 To-dos`, `3 Markets`, `4 Hacker News`, `5 Headlines`, `6 Feeds`, `7 Topics` and `8 System`, until you choose others (below). On the dashboard the numbers run down the columns, with what is yours on the left and what there is to read beside it. The one you are in is lit, and a click on a name goes there. The names shorten as the window narrows.

Feeds has a tab for each folder. Two come filled in: `Research` has the day's new papers from arXiv (AI, language and human-computer interaction), the abstract opening in the reader, and `Releases` has the new versions of a few projects on GitHub. Papers only show on their own tab, since a day brings a couple of hundred, and they are dropped after a week unless saved. `:feed add arxiv cs.LG` follows another category, `:feed add arxiv agent memory` follows new papers with those words, `:feed add ziglang/zig` follows a project's releases, and `:feed remove` stops following the feed of the selected entry.

`g v` (or `:views`) chooses your views. Each has a box: `space` or a click on the box shows or hides it, and `J`, `K` or a drag move it. The first is `0`, the next `1`, and the line under the clock shows the result as you go. `Enter` keeps it and `Esc` leaves things as they were. The panels, the help's tabs, the tour and the layouts follow. A hidden view is still found with `/`, marked `hidden`, and opens with the window to itself. One view always stays.

A column too short for all its panels shows the focused one first, and the rest stay a digit away.

A link is shown once. A feed entry whose link is on the Hacker News list only appears there, beside its discussion. A story several publishers carry is one headline, ranked by how many carry it, and it appears in one group only.

`0` opens Today, the day on one page with three tabs.

- Brief has the rest of today's meetings, the to-dos due, the alerts that went off since yesterday and the ones whose price is within 3%, your list's biggest moves, the week's reports, dividends and economic figures, what your companies filed, your pinned notes and those of the last week, the topics rising today, the top headlines, the best of Hacker News, the new posts of the feeds you starred (`f` in Feeds) and the stories with your watched words. A section with nothing in it is left out. `Enter` opens what a line is about (on a meeting, its video call) and `t` makes a to-do of it. A topic is rising when it has at least 5 mentions today and at least three times its average day of the two weeks before.
- Agenda has everything with a date by week, month or day (`v`): your calendars' meetings, to-dos, earnings reports and ex-dividend days, SEC filings and economic figures. Report and dividend days to come are estimated from the past ones. `←` and `→` go to the week or month before and after, `0` to this one, and `0` again to the Brief.
- Weather has the next 24 hours and seven days for the place in the settings, one for each clock in another zone, and any you add with `a` or `:weather Berlin`. A click on the weather in the top bar opens it.

With `layout = "today"` in the settings ohmen opens on it.

`7` opens Topics: the words, phrases and industries you follow, each with its mentions a day over two weeks and how many are new since you last opened it. `a` adds one: `rust`, `customer experience`, or an industry as `Chips: gpu, chip maker; NVDA AMD`, which is a name, its words and its companies. Mentions are found in titles and in the text of articles the cache holds; a story that names the topic only in its text is listed under "named in the article".

A topic's page has what is new by source, what came before, the symbols on your list named with it, and your notes (`n`). An industry's page also has a board of its companies: price and move, the days to the next report, the last filing and the newest headline, with the group's average move beside the S&P 500 over a day, a month and a year. Its news puts the stories most sources carry first. ohmen starts with one industry, CX / CRM: SAP, CRM, NOW, ORCL, MSFT, HUBS and FRSH (Zendesk is no longer listed). `e` changes it and `d` drops it.

Saved, the second tab, has everything you saved: what is to read, with how long each article takes, what you finished, and your notes on symbols. `v` picks one part, or the highlights, or what you opened by source and by topic with the feeds you never open. `ctrl+f` filters by title, source and `#tag`; `e` sets tags. An article read to its end counts as finished, and `m` changes that by hand. The text of what you saved is kept for good.

In the reader `v` picks a paragraph: `j` and `k` go to others, `Enter` highlights it and `n` highlights it with a note. Highlighting saves the article. `E` on a topic or on Saved writes it as Markdown in `exports`.

There are four layouts, and `L` cycles through them:

- `overview`: everything.
- `reading`: Hacker News and feeds.
- `markets`: the watchlist and a chart of the selected symbol.
- `focus`: the Notebook, to-dos and headlines.

A click works where a key would: on a panel's row it selects it and a second click opens it, on a panel's tab (a Hacker News list, a feed folder) it picks it, on a symbol page's range it picks the range, and on its chart it puts the cursor there. A click on a key at the bottom right does what that key does. The wheel scrolls the panel under the pointer, and the row under the pointer is lit.

A right-click on a row selects it and opens its actions: for a story, read, open in the browser, save, make a to-do, copy the link, mark read and dismiss; for a symbol, its page, star, pin the chart and remove; for a to-do, done, edit and dismiss; for a process, its detail and stop. Each action shows its key. `.` opens the same menu from the keyboard.

The gap between two columns drags to resize them. The sizes are kept for each layout, as shares of the width, so they hold when the window changes. `>` and `<` widen and narrow the focused column, and `=` or a double click on the gap puts the columns back.

Each panel sits in a frame with its title in the top edge and its counts at the right. The focused panel has a heavy frame in the accent colour, its title in reverse, its selection bar and a `›` beside the selected row; the other panels are drawn in a quieter colour and show no selection. When a list is longer than its panel, the focused panel's right edge carries an accent thumb showing where you are. The top bar has the mark, the date, up to three clocks, the weather, and a trail of where you are (`Overview › Hacker News`, `Hacker News › <story> › Comments`).

The bottom line has how long ago things refreshed, which sources are failing and the unread counts on the left. On the right are the keys that work where you are: moving, `Enter`, the view's own keys, the way out, then `? keys`, which lists every key of the view. They come from the key table, so they change with the place: a panel, a symbol's page, the reader, the add-symbol box, the help. As the window narrows the least used drop off first.

The first time ohmen opens with a store it shows a short tour of seven cards: the panels, the Notebook, going in and back, Today and Topics, a symbol's page, System, and this line. `→` moves on, `←` goes back a card, `Esc` closes it. `g t` or `:tour` shows it again.

The colours are Ink on a dark terminal and Paper on a light one. There's one accent colour, for focus and unread. Green and red only appear on a signed number, and amber only on something late. A quote that is out of date is marked stale and never shown as live.

## Keys

In a panel:

| key | does |
|---|---|
| `j` `k` | next, previous |
| `g g` `G` | first, last |
| `ctrl+d` `ctrl+u` | page down, up |
| `Enter` | read it |
| `o` | open in the browser |
| `s` | save, or unsave |
| `x` | dismiss (a to-do: done) |
| `t` | make a to-do of it |
| `y` | copy the link |
| `m` | mark read or unread |
| `space` | a to-do done or not |
| `e` | edit the to-do |
| `f` | in Feeds, star the post's feed: its new posts come to Today |
| `F` | work on the to-do: a timer and its notes (below) |
| `[` `]` | the panel's tabs: HN tab, feed folder |

`?` opens on the view you are in and shows only its keys. The other views are tabs above them: the views have the numbers the line under the clock gives them, `r` is the reader, `s` a symbol's page, `c` its chart, `e` the keys that work everywhere and `i` the dialogs. `←` and `→`, `Tab` and `Shift+Tab` or a click go to another one, and `Esc` or `?` closes it. In a small window a long tab is split into pages, and `space` shows the next.

Everywhere:

| key | does |
|---|---|
| `ctrl+n` | a new note over whatever is on screen |
| `N` | the Notebook |
| `D` | the day's note, made if there is none |
| `0` to `8` | go to a view, as the line under the clock numbers them |
| `g v` | choose your views |
| `g o` | set up ohmen again |
| `g d` | Today: the brief, the agenda, the weather |
| `g w` | Topics: the words and industries you follow |
| `g l` | Saved |
| `W` | the topic the selected story or symbol belongs to |
| `Tab` `Shift+Tab` | the next or previous panel |
| `/` | search everything (below) |
| `ctrl+f` | filter the panel |
| `:` | the command line |
| `a` | add what the panel holds: a symbol in Markets, a to-do in To-dos, a feed in Feeds |
| `r` | refresh everything |
| `u` | undo (state changes, to-dos, the watchlist) |
| `z` | zoom the panel, or back |
| `L` | the next layout |
| `>` `<` | widen or narrow the focused column |
| `=` | put the columns back |
| `.` | the actions for the selected row (a right-click does the same) |
| `?` | the keys of the view you are in (below) |
| `ctrl+p` | every command by name; hidden views are marked |
| `Esc` `h` `Backspace` `alt+Left` | go back (on the dashboard `Esc` does nothing: it never quits) |
| `l` `alt+Right` | go forward |
| the mouse's back and forward buttons | go back, forward |
| `g r` | recent places, to jump back to one |
| `g s` | the System view |
| `g t` | the tour again |
| `g c` | themes: pick how ohmen looks |
| `q` | quit |

After `g`, wait a moment and a panel at the foot of the screen lists every key that can follow and what it does where you are. `Esc` ends the wait. Type the two keys quickly and the panel never shows.

Back and forward work like a browser's. Every place you open is kept: the dashboard in each layout, a zoomed panel, a story's comments or its article, a symbol's chart, search results. Going back puts the place on screen as you left it, with the same row selected and the reader scrolled to the same comment.

In Markets:

| key | does |
|---|---|
| `a` `+` | add a symbol: type a company or a ticker, pick from Yahoo's suggestions with the arrows, Enter adds it |
| `d` `-` | remove the symbol (`u` brings it back) |
| `f` | star the symbol: stars sit at the top of the panel |
| `J` `K` | move a symbol down or up in your order |
| `[` `]` | the panel's tabs: List, Overview, Table (and a tab for each screen you saved), Filings |
| `s` | sort: by the day's move, by name, or your order; on the table, by its next column |
| `S` | on the table, the other way round |
| `c` | choose the table's columns |
| `v` | save a screen |
| `Enter` | the symbol's page, or the filing |
| `p` | open the Markets layout on this symbol's chart |
| `←` `→` | the range of that chart |

The list has starred symbols under Favourites and the rest under Watchlist. Each row has the ticker, the name, the last price, the change and the change in percent, and, as the window widens, the day's range as a bar with the price on it, the day's line, and the volume. The panel's title says whether the markets are open, each exchange once when they differ.

Overview has the indices, the 10-year yield, the dollar, the euro, oil and gold, the eleven sectors of the S&P 500 ordered by the day's move with a bar each, the five shares up most and down most as Yahoo lists them, and the economic figures due. Those come from FRED, which needs a free key: put it in config.toml as `fred_key`. Enter opens any symbol's page, on your list or not, and `f` puts it on your list.

Table is your list in columns. `c` opens `:columns last percent week month ytd pe off_high trend` to change; the others are `change`, `year`, `volume`, `cap`, `ev`, `growth`, `margin`, `yield` and `report`, the days to the next report. A click on a heading sorts by it. A screen is a name and conditions on those columns, and gets a tab: `:screen cheap pe < 20 and month > 0`, `:screen large cap > 200B`. `:screen remove cheap` drops it. A symbol whose figure isn't known passes no condition on it.

Filings is what the companies on your list filed with the SEC in the last 30 days, each in a plain line. The SEC gives the documents themselves only to readers that say who they are, so Enter opens one in the browser until you put your name and email in config.toml as `sec_contact`. With it filings open in the reader, and a symbol's page adds up what insiders bought and sold on the market in the last 90 days. ohmen sends it to www.sec.gov and nowhere else.

A symbol's page has the price and the day's move, the range tabs, a large chart and, beside it or under it, the open, the previous close, the day's and the year's range, the volume and the headlines and stories that name the symbol or its company. With no news it shows the next dividend, estimated from the dates of the last ones. A share that reports in another currency, like SAP, also has its listing at home and the exchange rate.

The chart is green or red by the move over the range, with the volume as bars under it. On 1D it runs from the open to the close, so the empty part is the trading still to come; the hours before and after are drawn dimmer. Dotted lines are labelled: the last close on 1D, the year's high and low on longer ranges. `D` and `S` on the axis are dividends and splits, and the cursor says what they were. The volume is compared with what usually trades by the same time of day, from the last month's half hours, and with the average day of the last 30.

On the page:

| key | does |
|---|---|
| `←` `→` `h` `[` `]` | the previous or next range: 1D 5D 1M 6M YTD 1Y 5Y MAX |
| `↑` `↓` `j` | the previous or next symbol in the list |
| `,` `.` `Shift+←` `Shift+→` | move the cursor: it shows that point's date, price and move |
| the mouse wheel over the chart | move the cursor |
| `1` to `7` | the page's tabs: Chart, Financials, Earnings, Peers, Risk, Notes, Filings. A click on one works too |
| `q` | on Financials, the reports by quarter or by year |
| `s` `p` | on Peers, sort by the next column, or pick the companies |
| `a` | set an alert, at the price under the cursor when it is up; `:unwatch SAP` ends a symbol's alerts. One met while ohmen was closed is found at the next start, with the time it was met |
| `E` | write the range's prices, or on Financials the reports, as a CSV file in `exports` in ohmen's data folder |
| `n` | write a note about the symbol, for the day under the chart's cursor or for today |
| `,` `.` `Enter` `x` | on Notes, select a note, open it in the Notebook, delete it (`u` brings it back) |
| `,` `.` `Enter` `t` | on Filings, select a filing, open it, make a to-do of it |
| `Ctrl+D` `Ctrl+U` `Space` `b` | a page down or up on a tab longer than the window |
| `c` | compare: the chart becomes percentages from the start of the range, a line for each symbol. The picker suggests the market's index, the sector's fund, the peers Yahoo lists and your watchlist, and searches as you type; Enter adds one or takes it off, three at most |
| `i` | the next study: trend (50 and 200-day averages, or the day's volume-weighted price on 1D), momentum (RSI 14), volatility (Bollinger bands and the average true range), MACD, then none |
| `w` | why it moved: the part its market gives (beta times the index), what its sector did beyond that, and the rest, which is its own, with the dividends, splits and headlines of that time. It answers for the day under the cursor, a measure, or the whole range |
| `m` | measure from the cursor to where it goes next: the change, the days and, from 30 days, what it comes to a year; `m` again ends it |
| `k` | the price as a line, candles or bars |
| `l` | a logarithmic scale, or the plain one |
| `e` | hide or show the dividends and splits |
| `f` | star the symbol |
| `d` | remove it |
| `o` | open it on Yahoo Finance |
| `Esc` | back to the list |

The row over the chart reads out the studies, or what each compared symbol did, at the cursor. A `×` on the axis is where the 50-day average crosses the 200-day.

For a company the page also has its market cap, the P/E and earnings a share of the last twelve months, the dividend yield, the beta to its market's index, and about when the next report is due. Reports are marked `E` on the axis. Financials has the income, cash flow and balance lines with the change on a year, the margins, and where the P/E, price to sales, price to book and EV/EBITDA stand in their own range of the last few years. Earnings has each quarter's earnings a share beside the year before, the day it was reported and what the share did the next day.

Peers sets the company beside up to eight others on market cap, P/E, EV/EBITDA, revenue growth, operating margin and the return over a month, the year so far and a year, with each one's place in every column and the median. Yahoo names the first ones, and the ones you pick are kept for each symbol.

Risk has how far the share has been below its highest close and how long the worst fall took to recover, the volatility of the last 30 and 90 days in its range of the last year, the beta and correlation to its market and sector, the correlations between it and your list, how many days moved how much, and the return of every month.

A note has its day and the price then, shows what the price did since, and is marked `N` on the chart.

The statements are Yahoo's and the earnings a share are what the company filed with the SEC; for one that files abroad they are worked out from net income and shares. Report dates to come are estimated from last year's. Analysts' estimates, ratings, price targets and the forward P/E are left out: Yahoo gives them only to a signed-in browser.

ohmen remembers the tab, the range, the way the chart is drawn, the study and the comparisons for each symbol. What it fetches for the page is kept in the store, so opening the same symbol again asks Yahoo for nothing until it is old: 15 minutes for a chart, 3 hours for the ten years of daily prices.

A symbol you add shows at once, marked loading, and its quote is fetched straight away. One Yahoo doesn't know is named on the status bar, never dropped quietly. The watchlist and the stars are written into config.toml under `[markets]` as `watchlist` and `favourites`, and editing those lists by hand applies while ohmen runs.

In the reader:

| key | does |
|---|---|
| `j` `k` | next or previous comment, or a line |
| `space` `b` | page down, up |
| `n` `p` | next or previous top-level thread |
| `J` `K` | next or previous comment that came since you last read the thread |
| `Enter` | fold or unfold the comment |
| `c` | switch between the comments and the article |
| `1` to `9` | open a numbered link |
| `o` `y` `s` `t` | as in a panel |
| `ctrl+n` | a note about the story or page |
| `v` | pick a paragraph to highlight |
| `[` `]` | back, forward |

A Hacker News link inside an article or a comment opens in the reader, and back returns to where you followed it. The reader's frame shows how far down you are.

A thread you read again marks the comments posted since with `new` after the author, and its row in Hacker News shows how many came (`+12`) in place of the count. ohmen keeps the newest comment of the last 400 threads you read.

## The Notebook

`ctrl+n` starts a note from any view, the reader, a symbol's page or a dialog. Type a title, press `Enter` and type the text. `Esc` puts you back where you were, with the same row selected. `N` opens the Notebook, with the notes on the left, the last one edited first, and the selected one on the right. On the dashboard its panel has the list with the selected note's text under it.

There is no key to save. A note is written a moment after you stop typing, and when you close it, go elsewhere or quit. If the file can't be written the note's frame says `not saved` and ohmen tries again.

In the list:

| key | does |
|---|---|
| `Enter` | write in the note |
| `a` | a new note |
| `e` | change the title |
| `p` | pin it to the top, or unpin it |
| `d` | delete it (`u` brings it back) |
| `o` | open what it is about, or its first link |
| `y` | copy its text |
| `ctrl+f` | filter the notes by title and text |

In a note:

| key | does |
|---|---|
| `Tab` | from the title to the text, or back |
| `ctrl+z` `ctrl+y` | undo, redo |
| `alt+←` `alt+→` `ctrl+w` | a word back or on, delete the word before |
| `Shift` with the arrows, or a drag | select; `ctrl+c` copies it |
| `ctrl+l` | link the note to the story, symbol or topic you came from, or unlink it |
| `ctrl+o` | open what it is about, or the web address on the line |
| `Esc` | close it |

Text is Markdown: headings, quotes, lists and `- [ ]` boxes are lit as you type, and `Enter` in a list starts its next item. `D` opens the day's note, titled with the date, and makes it the first time.

`n` on any story, post, headline, symbol or topic starts a note already linked to it, and `ctrl+n` in the reader does the same for the page you're reading. Writing a note about a story saves the story. A story with a note has `✎` on its row, and the reader lists its notes under the title. `:read <address>` opens any web page in the reader, and `:note <address>` opens it with a note about it. Saved (`7` then `]`) has every linked note under Notes, and its Markdown export puts each item's notes under it. Those notes are in the Notebook with the rest, and a symbol's are marked on its chart.

Each note is a `.md` file named after its title, in `~/.local/share/ohmen/notes` or the folder `notes_dir` names. Edit them with any program: ohmen reads a change as it happens. When a file and the note open in ohmen have both changed, both are kept. A deleted note's file goes to `.deleted` in the same folder.

## Search

`/` opens a search over everything ohmen keeps: notes with their text, Hacker News stories, feed items, headlines, to-dos and symbols, with the topics you follow and the views themselves: `brief`, `weather`, `saved` and `library` all go to their page. The answers come as you type, grouped by kind with views, topics and saved things first, the matching part of each title in the accent, and where it's from and how old at the right. A typo still finds: `complier` finds "compiler". A query can start with `hn:`, `feed:`, `todo:`, `note:` or `$` (a symbol) to look in one place.

| key | does |
|---|---|
| `↑` `↓` | move through the answers |
| `Enter` | open it: a story in the reader, a to-do or a symbol in its panel |
| `Tab` | filter the panel by the words instead |
| `Esc` | close |

With nothing typed it lists the last eight searches, and `Enter` on one searches it again. A click on an answer opens it.

The store keeps an SQLite FTS5 index of trigrams beside its tables, filled by triggers as stories, to-dos and quotes are written, so nothing is indexed twice. The index finds the candidates that share any three letters with the query, and core/search.ol ranks them: a word that starts with the query, one that holds it, or one a typo away (two for a word of seven letters or more). Answering takes 3 to 7 ms in a task, so typing never waits on it.

## System

The System panel on the overview has five lines: the CPU and memory as bars, the network's download and upload, the disks and the battery, and the busiest process. `8` focuses it, and `Enter` or `z` opens the System view (`z` again comes back).

The System view has four tiles across the top, CPU, Memory, Network and Disk, each with its number now and a graph of the last minute that fills from the right. The network's graph has downloads above the middle and uploads below, on one scale, and the disks' has reads above and writes below. The frame's top edge has the uptime, the load and the battery. Under the tiles are the CPU split into user, system and idle (on Linux a bar for each core instead) with the busiest processes, and the memory split into apps, wired, compressed, cached and swap. The rest is the process table: pid, name, user, CPU (with a bar on a wide window), memory, state and when it started, and on Linux its threads. As the window gets shorter the graphs shrink first, then the CPU and memory detail goes, then the graphs, so the table always has rows. A number turns amber or red only past a limit: the CPU past 75% and 90%, memory past 85% and 95%, a process past 50% and 90% of a core.

| key | does |
|---|---|
| `j` `k` `g g` `G` `ctrl+d` `ctrl+u` | move through the processes |
| `c` `m` `p` `n` | sort by CPU, memory, pid or name (a click on a heading does the same) |
| `/` `ctrl+f` | filter by name, user or pid |
| `t` | the processes as a tree under their parents |
| `Enter` | a process's command line, folder, listening ports and children |
| `x` `Delete` | stop the process: it asks first and sends TERM; `x` again on one that is still running offers KILL |
| `Esc` | close the dialog, clear the filter, then back |

The machine is read every second while the view or its panel is on screen, with the process list every third second in the view and every fifth for the panel, and the disks every other second. While neither shows, a lighter reading every ten seconds, without the processes, keeps the graphs' minute, so they are full when the view opens. On macOS that means `iostat`, `vm_stat`, `sysctl`, `netstat -ibn`, `ioreg` and `ps`; on Linux the files under `/proc`. The sort you pick is kept.

A few things macOS doesn't tell a program run without root: the CPU per core (the view shows user, system and idle instead), the temperature, and a process's threads.

## Commands

After `:`:

| command | does |
|---|---|
| `hn <query>` | search Hacker News (Algolia); `hn` alone goes back to the tab |
| `add symbol NVDA` | add a symbol to the watchlist (`add symbol` alone opens the search box) |
| `add todo <to-do>` | add a to-do (`add <to-do>` works too) |
| `add feed <url> [folder]` | follow a feed |
| `watch rust` | mark stories and entries with that word or phrase, and follow it in Topics |
| `topic Chips: gpu; NVDA AMD` / `topic remove Chips` | follow or drop an industry |
| `note [title]` | a new note; `note <address>`, a note about that web page |
| `read <address>` | any web page in the reader |
| `notes` | the Notebook |
| `saved` | what you saved |
| `tag later ai` | the tags of the saved item selected |
| `watch NVDA move 5%` | alert when a quote moves 5%, or `above 300`, `below 180` |
| `unwatch <word or symbol>` | stop watching |
| `quote add AAPL` / `quote remove AAPL` | the watchlist |
| `columns last percent pe` | the watchlist table's columns |
| `screen cheap pe < 20 and month > 0` / `screen remove cheap` | a saved screen of the table |
| `feed add <url> [folder]` / `feed remove <url>` | follow or drop a feed |
| `layout reading` | switch layout |
| `views` | choose your views |
| `setup` | set up ohmen again |
| `weather Berlin` / `weather remove Berlin` | a place on Today's weather |
| `refresh` | refresh everything |
| `open 3` | open link 3 in the reader |

A to-do takes its date from the end of what you typed:

- `today`, `tomorrow` or a weekday
- `next friday`, `next week` or `in 3 days`
- `2027-01-04`
- `someday`

`!1` to `!3` sets the priority and `#word` adds a tag. Each to-do goes into one of three groups: Today, Upcoming or Someday.

A to-do repeats when it ends in `every` and when: `every day`, `every 3 days`, `every weekday`, `every fri`, `every mon thu`, `every 2 weeks`, `every month`, `every month on 1`, `every year`, or `daily`, `weekly`, `monthly` and `yearly`. With no date it is due on its first day from today. Done, it stays done and the next one is made, due on the next day of the repeat after the one it was due; one that was late by more than that is due on the next day from today. `↻` marks it, and `u` takes both back.

`F` on a to-do hides the panels and gives it a timer, 25 minutes unless `focus_minutes` says otherwise, with the to-do's notes under it. `Space` stops the time or goes on, `+` and `-` change it by five minutes, `n` writes a note, `Enter` changes the selected one and `x` deletes it. `d` marks the to-do done. `Esc` goes back to the panels while the time runs on; the status line says how much is left and when it is up.

## The command line outside the dashboard

| command | does |
|---|---|
| `ohmen brief` | the last day: top stories, a headline a group, new entries, quotes, what's due |
| `ohmen brief --json` | the same as JSON |
| `ohmen --json` | the cached dashboard as JSON |
| `ohmen add "<to-do>"` | add a to-do |
| `ohmen mcp` | let an AI agent use ohmen: see [AI agents](#ai-agents) |
| `ohmen import <file.opml>` | follow the feeds in an OPML file |
| `ohmen export` | the feeds you follow, as OPML |

## AI agents

`ohmen mcp` lets an AI agent use ohmen through the Model Context Protocol (MCP), which most agents speak. Everything it answers comes from what ohmen last fetched and from your to-dos and notes, on this machine.

### Setting one up

| command | does |
|---|---|
| `ohmen mcp connect` | lists the agents ohmen can set up |
| `ohmen mcp connect <agent>` | sets one up: `claude`, `claude-desktop`, `codex`, `cursor`, `gemini`, `vscode`, `windsurf` |
| `ohmen mcp connect zed` | shows what to paste, and where; so do `opencode` and `joule` |
| `ohmen mcp connect <agent> --show` | says what it would do, and changes nothing |
| `ohmen mcp status` | who is connected, and the last things they did |
| `ohmen mcp config` | the entry to paste for any other agent |

For an agent with a settings file, ohmen adds its own entry and keeps the rest. The file as it was is beside it, ending in `.before-ohmen`. A file ohmen can't add to without losing something, such as JSON with comments, is left alone, and ohmen shows what to paste.

To take ohmen away from an agent, remove the `ohmen` entry from that agent's MCP settings.

### What an agent can do

| tool | does |
|---|---|
| `brief` | the last day, as `ohmen brief` has it |
| `search` | stories, headlines, feed entries, to-dos, notes and symbols, by words |
| `list_news` | one section: Hacker News, World, Tech, Business, Science, all your feeds or one folder of them |
| `read_item` | a story with the article or comments ohmen kept of it, and where the article's links go |
| `list_saved` | what you saved, with its tags and highlights |
| `read_quote` | the price of one symbol, with the day's change and range |
| `list_todos` | the to-dos open, due today, late or done |
| `list_meetings` | your calendars' meetings, up to 45 days ahead, once you share them |
| `list_notes`, `read_note` | the notebook |
| `add_todo` | a to-do as you would type it: `renew passport fri !high #admin` |
| `finish_todo` | marks one done; one that repeats comes back on its next day |
| `reopen_todo` | opens one that was done |
| `change_todo` | gives an open one other words, another day or another priority |
| `write_note` | starts a note |
| `add_to_note` | adds text at the end of a note |

Agents that attach resources to a chat have the brief, the open to-dos and each note there too.

There is no tool that deletes, replaces a note's text, changes your settings or feeds, or makes ohmen go to the network.

### Seeing it work

The status bar at the bottom of ohmen shows the agents:

| status bar | means |
|---|---|
| `○ Claude Code connected` | the agent has ohmen running and can use it |
| `● Claude Code searched` | it used a tool just now |
| `Claude Code added a to-do: call Ada` | it changed something |

`ohmen mcp status` says the same in a shell, with what agents are allowed and the last 15 calls. The calls are kept in `~/.local/share/ohmen/agents/calls.jsonl`: the agent, the tool, the time, and the title of the to-do or note a change was to. What an agent searched for or read is not in it.

An agent is named by the program that started ohmen. One that ohmen can't tell is `An agent`.

### What you allow

```toml
[mcp]
access = "write"     # or "read", or "off"
share = ["news", "todos", "notes", "markets"]
port = 7341          # for ohmen mcp serve
```

Your meetings are left out until you add `"meetings"` to `share`. An agent then sees their titles, times, places and the links to join them. `news` covers what you saved too, and your notes on a highlight are left out unless you share `notes`.

This holds for every agent and is read at each request, so a change applies to agents that are already running. An agent already connected may go on listing a tool you took away, and is refused when it uses it. While config.toml has a mistake in it, agents get nothing.

To give one agent less than the rest, add `--read-only` or `--share news,todos` when you connect it. These can only take away from what the settings allow.

What an agent reads goes to whichever model that agent uses. Leave `notes` or `todos` out of `share` if you don't want them there. Articles, comments and headlines are written by strangers, and one could hold text meant to steer an agent. ohmen marks them as such and takes out characters that don't show, but an agent can still be fooled, so keep its own approval prompts on for tools that write. ohmen lets through 30 changes a minute.

### An agent that needs a URL

`ohmen mcp serve` listens at `http://localhost:7341/mcp` until you stop it with `ctrl+c`. It takes connections from this machine only and wants a bearer token, which `ohmen mcp token` prints and `ohmen mcp token --new` replaces. Restart `ohmen mcp serve` after replacing it. The token is in `~/.config/ohmen/mcp-token`, readable by you alone.

In Joule Work: Extensions, + New, Add Connector, then the URL, and the token as a bearer token under Advanced Settings. I haven't tried it in Joule. It can only work if Joule connects from your computer and not from SAP's servers.

## Themes

`g c` or `:theme` opens the themes. As you move down the list the whole screen takes on the theme selected, with a small dashboard beside the list in its colours. Enter keeps it and writes `theme = "…"` into config.toml; Esc puts back the one you had. `:theme moss` sets one straight away.

Auto follows the terminal: Ink on a dark one, Paper on a light one. Ink and Paper pin one of them on its own page, and Terminal uses the terminal's own 16 colours. The rest are palettes, each with its own page:

| theme | looks like |
|---|---|
| Harbour | night water: a blue-green page, sea-green accent |
| Ember | warm charcoal with an amber accent |
| Moss | dark green-grey with a lime accent |
| Graphite | neutral grey with a rose accent |
| Lantern | near-black brown with a gold accent |
| Stark | black and white with a yellow accent, the most contrast |
| Linen | warm off-white with a wine accent |
| Chalk | cool white with a teal accent |
| Sand | beige paper with a forest accent |
| Fog | pale grey with a raspberry accent |

Your own go in `~/.config/ohmen/themes/NAME.toml`, one a file, and appear in the list as NAME. A file sets `side` ("dark" or "light"), optionally `title` and `words`, and every colour as "#rrggbb": `bg`, `fg`, `quiet`, `muted`, `accent`, `ok`, `warn`, `danger`, `border`, `selection`, `hover`, `heading`, `code`. [brand.md](brand.md) says what each one colours. A `[sixteen]` table can pin a token to one of the terminal's 16 entries (0 to 15) for terminals with fewer colours. A file that is wrong is named in the status bar when ohmen starts.

## Settings

The first time ohmen runs it opens its setup, five short steps over the dashboard:

1. City: type it and pick it. The first sets the weather and the first clock, and two more can be added as clocks.
2. Interests: Tech, Markets, World news, Science, CX / CRM and Open source. Each brings its feeds and a topic, and `space` ticks it. None is ticked to start with, so passing over this step follows nothing.
3. Stocks: type a name or a ticker and pick it. `backspace` on the empty line removes the one selected.
4. Views: the list `g v` opens.
5. Look: whether ohmen opens on the dashboard or on Today, and the theme, shown as you move.

`Enter` or `Tab` goes to the next step, `Shift+Tab` back, and a click on a step's name or `F1` to `F5` goes straight to it. Any step can be passed over. `Esc` asks whether to keep what you chose so far. `g o`, `:setup` or `ohmen setup` opens it again on the settings you have, and then it asks before it writes.

It writes `~/.config/ohmen/config.toml`, with a comment on each setting. Passing over every step writes the defaults. Set up again, only the settings that changed are rewritten and your own comments stay. Changes to the file apply while ohmen runs. When a setting is wrong, the status bar names it and ohmen keeps the settings it had (the defaults, at start).

```toml
theme = "auto"          # "ink" or "paper" to pin one; "terminal": its own 16 colours; or a palette, see Themes
layout = "overview"     # or "reading", "markets", "focus", "today"
views = ["today", "notebook", "todos", "markets", "hn", "headlines", "feeds", "topics", "system"]  # in order, the first is 0; leave one out to hide it
notes_dir = ""          # where the notes are; empty: the notes folder beside ohmen.db
open_command = ""       # empty: open on macOS, xdg-open elsewhere

[hn]
tabs = ["top", "best", "new", "ask", "show"]
stories = 30
refresh_minutes = 2

[feeds]
refresh_minutes = 30

[headlines]
enabled = true
stories_a_group = 5
refresh_minutes = 20

[markets]
watchlist = ["^GSPC", "^IXIC", "^DJI", "AAPL", "MSFT", "NVDA", "BTC-USD"]
favourites = []         # starred symbols, kept in step with f in Markets
columns = ["last", "percent", "week", "month", "ytd", "pe", "off_high", "trend"]
refresh_seconds = 30
stale_seconds = 180
sec_contact = ""        # your name and email, to read filings in ohmen
fred_key = ""           # a free FRED key, for the economic figures due

[todos]
focus_minutes = 25      # what F gives a to-do

[weather]
place = ""
latitude = 0.0          # leave at 0 for no weather in the top bar
longitude = 0.0
units = "celsius"
refresh_minutes = 30

[[clocks]]
label = "Local"
zone = "local"          # or an IANA name, up to three clocks

[[calendars]]           # one for each calendar; none to start with
name = "Work"
url = "https://calendar.google.com/calendar/ical/.../basic.ics"

[watch]
keywords = []

[ui]
animation = true        # the mark drawn on a start with nothing cached
prefetch = true         # fetch the article or comments of what you rest on
notify = true           # desktop notices while ohmen is not in front

[mcp]                    # AI agents: see above
access = "write"         # "read", "off"
share = ["news", "todos", "notes", "markets"]
port = 7341
```

`HEDDLE_REDUCED_MOTION=1` in the environment skips the mark too, as does any program built on Heddle.

A calendar's `url` is its private iCal address: in Google Calendar, the calendar's settings, "Secret address in iCal format"; in Outlook, Settings, Calendar, Shared calendars, Publish a calendar; in iCloud, share the calendar as public. `webcal://` works too. ohmen fetches each one every half hour and lays out its meetings from yesterday to 45 days ahead, repeating ones included, in your zone. They are kept for the next start. A meeting's call link is the first Zoom, Meet, Teams, Webex, Whereby or Jitsi address in it, else its first web address.

With `notify` on, a desktop notice says when an alert goes off, a timer ends, a meeting starts in five minutes, and (once a day, from nine) how many to-dos are due. It uses Notification Center on macOS and `notify-send` elsewhere, and it stays quiet while ohmen is the window in front, if your terminal says when that is.

With `prefetch` on, a story or entry that stays selected for a moment has its article or comments fetched in the background, and so do the first few unread ones after a refresh, so the reader opens at once.

## Where the data comes from

ohmen asks each source directly. There is no account and no server of its own, and only FRED takes a key.

| source | what it gives | needs | asked |
|---|---|---|---|
| Hacker News (Firebase, Algolia for search and threads) | the lists, stories, comments | nothing | every 2 minutes |
| Publishers' RSS (BBC, NPR, The Guardian, Al Jazeera, Ars Technica, The Verge, TechCrunch, CNBC, ScienceDaily) | Headlines | nothing | every 20 minutes |
| Your feeds (RSS, Atom, JSON Feed), arXiv and GitHub releases | Feeds | nothing | every 30 minutes |
| Your calendars (iCal addresses) | meetings on Today | `[[calendars]]` | every 30 minutes |
| Yahoo Finance | quotes, charts, statements, peers, the day's movers | nothing | quotes every 30 seconds while a market is open, once an hour while it is closed |
| SEC EDGAR | filings, earnings a share, insiders' trades | nothing for the lists; `sec_contact` to read a document in ohmen | when a symbol's page or Filings needs it |
| FRED | the days economic figures are due, and the last ones | `fred_key` | every 12 hours |
| Open-Meteo | weather, and finding a town | a place | every 30 minutes |

`refresh_minutes` and `refresh_seconds` in the settings change the first four and the weather.

`fred_key` is free: make an account at fred.stlouisfed.org, ask for an API key there, and put it in config.toml under `[markets]`. `sec_contact` is your name and email, which the SEC asks of programs that read its documents. ohmen sends it to www.sec.gov and nowhere else.

A source that fails is tried again after twice its usual wait, then four times, up to six hours. One that could not be reached at all is tried after 30 seconds, then a minute, up to a quarter of an hour. The bottom line names the sources that are failing. With no network it says `Offline, data from 14:05`, and a panel with older data says when that was fetched.

### Limits

- Yahoo's data is unofficial and may be late or missing for some exchanges. A quote older than `stale_seconds` is marked stale.
- Analysts' estimates, ratings, price targets and the forward P/E are left out, because Yahoo gives them only to a signed-in browser.
- Half-hour prices go back about a month, so an alert met longer ago than that has the day and no time.
- Filings and earnings a share from the SEC cover companies that file in the United States. For the others, earnings are worked out from net income and shares.
- Some sites refuse programs or need JavaScript. The reader says so, and `o` opens the page in the browser.
- Nothing here is investment advice.

## What is kept

Everything fetched is written to one SQLite file, `~/.local/share/ohmen/ohmen.db`, and the first frame is drawn from it. Your notes are files of their own, in `~/.local/share/ohmen/notes`.

| what | kept for |
|---|---|
| stories, headlines and feed entries | 30 days |
| papers from arXiv | 7 days |
| articles and discussions you opened or ohmen fetched ahead | 14 days |
| a symbol's charts and figures | 60 days after they were last fetched |
| what you saved, with its text | for good |
| to-dos, notes, topics, alerts | until you remove them |

A symbol's page asks again only for what is old: a chart after 15 minutes (4 for the day's), daily prices after 3 hours, filings after 2 hours, earnings after 12, statements after a day, and the company's profile and peers after a week.

`XDG_CONFIG_HOME` and `XDG_DATA_HOME` move the settings and the data. `OHMEN_HOME` puts both in one folder, which is a way to keep a second profile. Deleting `ohmen.db` clears the cache along with your to-dos and saved stories. The notes stay, as they are files, but which are pinned and what each is about goes with it.

## Screen readers, pipes and small windows

`HEDDLE_A11Y=1 ohmen` (or `ohmen --heddle-a11y`) writes lines for a screen reader in place of the drawn screen. It says the view you go to, the selected row as you move, what is new on a page and each notice. The keys are the same.

In a pipe, or in a terminal that can't move its cursor, `ohmen` prints the brief. `HEDDLE_REDUCED_MOTION=1` turns animation off. The smallest window is 40 by 12.
