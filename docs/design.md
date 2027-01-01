# nacoo

A launcher for macOS: the interface and behavior of [Tinycast](https://github.com/weiwenhao/nacoo), written twice, to the
same pixels: `src/` in nax with cpui-x, `benchmark/cpui/` in Rust with cpui. Both use the same system layer (`native/`), words and emoji
(`data/`), files on disk and rules below, so that they can be compared.

## What it does

1. The launcher: apps, panes of System Settings, system actions, commands; favorites, suggestions, aliases, compact bar, menus.
2. Clipboard history. 3. Emoji and symbols. 4. File search. 5. System actions, with their dialogs and messages.
6. Global shortcuts for each entry. 7. Settings. 8. The calculator and its history. 9. The welcome guide.

Nothing else of Tinycast: no AI, widgets, notes, quicklinks, snippets, window management, calendar, dictation,
extensions, backup, iCloud, updates, hyper key, input source switching, text recognition in images. A row, menu item or pane
that only serves one of these is left out. Tinycast's name is written nacoo.

## Who does what

- `native/mac.h`: glyphs and symbols (CoreText), icons, glass, windows, pasteboard, shortcuts, files, running actions. No rules, no layout.
- The program, in each language: every rule, every layout, every shape; the engine (cpui-x, cpui) draws it.
- All text is a picture from `mac_text`, put by the engine; so both versions and Tinycast have the same glyphs.
- The launcher is an engine window that `mac_panel` turns into a panel. The bottom bar's circle and capsule and the menus are glass
  over the engine's picture (`mac_glass`); what is on them is drawn by the engine off screen and handed over with `mac_glass_pixels`
  only when it changed. Dialogs and messages are the same with `mac_float`.
- The caret is no part of a picture: `mac_caret` lays it over the field, and the window server blinks it as it does the system's own, fade and all. So an
  open launcher that nobody touches draws nothing.
- The settings are a second process of the same program, `--settings [pane]`; the two talk with `mac_tell`. It ends when the launcher does,
  however that came about.
- The welcome guide is one more such process, `--welcome`, so that the launcher never has to hold what only the first start needs.
- Hidden, the program draws nothing and sleeps.
- One launcher runs for each data folder: a second one has the first show itself and ends (`mac_helper`). Opened again, by the system or from its
  own list, the launcher comes, and so it does when the user starts the program, but not at login.

## Files

In `mac_folder(0)`: `~/Library/Application Support/nacoo`, or `$NACOO_HOME`. UTF-8, one record on a line, tabs between fields; in a
field `\\`, `\n`, `\t` stand for backslash, line end, tab. Lists inside a value have 0x1f between their parts.

- `settings`: `key=value`. A key that is not there has its default.

  | key | values | default |
  |---|---|---|
  | `language` | `system`, `en`, `zh-Hans` | system |
  | `menubar` | 1, 0 | 1 |
  | `pop` | seconds after which the launcher starts anew: 0, 5, 15, 30, 60, 90 (as `PopToRootTimeout`) | 0 |
  | `escape` | `back`, `close` | back |
  | `look` | 0 system, 1 light, 2 dark | 0 |
  | `motion`, `cursor.screen`, `draggable` | 1, 0 | 1, 1, 0 |
  | `place.<display>` | none | `x,y` of the panel's top left, right of the display's left edge and down from its top; `x,y,middle` when it stands in the middle. From MAC_MOVED, given to mac_panel_at at the start |
  | `compact` | 1, 0 | 1 |
  | `compact.keys` | entry keys, at most as many as Tinycast | the three search commands |
  | `suggestions` | 1, 0 | 1 |
  | `sensitivity` | 0 low, 1 medium, 2 high | 1 |
  | `show.apps`, `show.panes`, `show.actions`, `show.commands` | 1, 0 | 1 |
  | `scopes` | folders apps are looked for in | as Tinycast |
  | `hidden`, `favorites` | entry keys | none |
  | `alias.<entry key>` | text | none |
  | `hotkey.<entry key>`, `hotkey.launcher` | `code\|modifiers`, as in mac.h | none; launcher `49\|4` (⌥Space) |
  | `fallback.files` | 1, 0 | 1 |
  | `clipboard` | 1, 0 | 1 |
  | `clipboard.days` | 1, 7, 30, 90, 180, 365, -1 | as Tinycast |
  | `clipboard.action` | `paste`, `copy`, `plain` (paste without its formatting) | paste |
  | `clipboard.except` | bundle ids | as Tinycast |
  | `files`, `files.launcher`, `files.hidden` | 1, 0 | 0, 0, 0 |
  | `files.scopes`, `files.ignores` | paths, patterns | `~`; see below |
  | `emoji` | 1, 0 | 1 |
  | `emoji.columns` | as Tinycast | 8 |
  | `emoji.tone` | 0–5 | 0 |
  | `calculator.format` | `system`, `english`: how numbers are read and written | system |

  Entry keys: an app's or pane's bundle id (its path if it has none), `system-action:<id>`, `command:<id>` with the ids
  `calculator-history`, `clipboard-history`, `paste-sequentially`, `search-emoji`, `search-files`, `settings`, `about`, `quit`.
- `usage`: what was opened: key, when its score is down to 1, when it was opened last, the terms it was found by.
- `clips`: id, seconds, `T`/`F`/`I`, bundle id copied from, pinned (order, 0 not), text or paths or the picture's path. Newest last.
- `emoji`: glyph, uses, last use, pinned (order, 0 not).
- `sums`: what was calculated: seconds, expression, answer, the answer as it is copied, all as in English. Newest last, 200 at most.
- `index`: what `FileIndexHelper` writes, described in mac.h. Not there while file search is off.
- `lock`: empty; the launcher that runs holds a lock on it.
- `onboarded`: empty; the welcome guide was seen.
- `early`: what the launcher's first frame asked for; `drawn`: pictures that take the system long, up to 24 MB. Both can be deleted; see native/early.m
  and native/kept.m.

## Settings

Tinycast's window, sidebar, search over the settings, back and forward; only the pages and rows of what nacoo does, in its order. A group
without pages is not there.

| page | what stays of it |
|---|---|
| General (`general`) | Show Launcher; Language, Launch at login, Show in menu bar, Pop to Root Search, Escape Key Behavior, Welcome guide; Appearance, Show animations, Window mode, Follow the cursor across displays, Drag to move the launcher; Compact shortcuts (while compact); Number format; Show suggestions, Search sensitivity, Learned ranking |
| Permissions (`permissions`) | Accessibility, Full Disk Access |
| Applications (`applications`) | all |
| System Settings (`system-settings`) | all |
| System Actions (`system-actions`) | all |
| Commands (`commands`) | the switch and the list; no commands of the user's own |
| Fallbacks (`fallbacks`) | the entry for file search |
| Clipboard (`clipboard`) | all but the search for text in pictures |
| File Search (`file-search`) | all |
| Emoji & Symbols (`emoji`) | all |
| About (`about`) | the icon (`mac_icon` of the running bundle), name, version, line below; Links with one row: `:github`, "GitHub", `github.com/weiwenhao/nacoo`; the line at the bottom |

Not there: updates, icon style, interface size, switching the input source, the hyper key, links from
other apps. A switch writes `settings` and tells the other process at once (`mac_tell`), as Tinycast's do; there is no Save.

## Welcome guide

Tinycast's onboarding (`src/welcome.x`, `benchmark/cpui/src/welcome.rs`), without the page that imports from Raycast: the opening, then what the
program does, then the permission to paste (Accessibility), then the launcher's shortcut and Launch at login. The rocket and its colors are
Nacoo's. The opening, the window, the key caps and the grain are in `native/welcome.m` and `native/windows.m`.

- It comes at the start as long as there is no file `onboarded` in `mac_folder(0)`, and again from Settings > General > Welcome guide.
- Gone through or closed, it writes that file and tells `guided`, and the launcher comes. ⌘Q tells `end`: both processes end, and as nothing was
  written the guide comes again with the next start.
- While it waits for a shortcut, as while the settings record one, the launcher's own are off (`hold`, `let`): else pressing one would open it. They
  are on again when the process that asked ends, however that came about.
- What is taken: Spotlight's shortcut can be turned off there and back on (`mac_spotlight`, a private call of the window server, and the
  preference that holds at the next login). A shortcut of the system that is turned off counts as free. In Tinycast it does not, as macOS
  still refuses it to who wants it alone, and so Spotlight can never be replaced there.
- The page of the permission has no line that it is optional, as Tinycast's has: Skip says so. The Chinese words of the guide are not the catalog's
  (`better` in `tools/words.py`).
- Linux has no guide: nothing needs a permission there.

## Links

`nacoo://command/<id>`, `nacoo://system-action/<id>`, `nacoo://settings/<pane>`. Any web page can hold one, so one from outside (`MAC_OPEN`
with value 1) may open a screen, a pane or the settings, and asks before it does anything else ("Run “…” from a link?", Run Once). An
action that asks by itself still does so afterwards. A link that names nothing here says "Nacoo can’t open this link".

## Calculator

What Tinycast's `CalculatorEngine` answers, with the same words, digits and labels, written once in each language (`src/calc/`,
`benchmark/cpui/src/calc/`). Units, currencies, time zones, elements, ingredients and the days that go by the moon are in
`data/calculator.tsv`, which `tools/calculator.swift` writes out of Tinycast's package. It is read with the first query that may be a
calculation; until then the calculator costs nothing but its place in the file. The days that go by the moon are known from 1900 to 2199.

The engine is asked with every change of the query, and gives nothing, an answer or an error. An answer is a card above all rows, in the
launcher and on the page Calculator History: ↵ copies it, ⌘↵ puts it into the search field, ⇧⌘↵ copies the calculation with it. Each of them
also adds it to `sums`. An error can only be read. All of it is kept as in English, with a decimal point; what is typed is read, and what is
shown and copied is written, as the region has it (`mac_region`), or as in English if the settings say so.

Nacoo does not use the network, so there are no exchange rates: what needs one has no answer, and neither has an amount of money alone.
Sums in one currency have, and bitcoins become satoshis. This is the only thing in which it answers less than Tinycast.

The loops that every query goes through a hundred times, for a word in a list and for the next separator, are in asm (`src/calc/scan.x`) and
look at 16 bytes at once. The small functions that many places call are kept out of line (`#inline never`), or each place has a copy.

`tests/calculator/answers.tsv` has what Tinycast answers without rates to 820 queries at nine places and times, one for each kind of answer and more
where the region matters; `tools/calculator.swift` wrote it too. `make test` asks the nax version the same and shows what differs, and
`cargo test` the Rust version. It also tries the loops in asm against plain ones, on text that ends where the memory does.

## File search

As in Tinycast, a process of its own, `Contents/Helpers/FileIndexHelper`, reads the disk into one index file and ends, so that its memory
goes with it. It runs when there is no index yet, after "Rebuild Index", when the scopes or patterns change, and when more happened than is
worth taking one by one: over 4000 folders since the file was made while Nacoo did not run, over 50,000 new files, a scope that was moved,
or events the system lost. All else the launcher takes in itself (`mac_index` in native/files.m): the system tells which folders changed,
also those from before this start; they are read again, one level each, and compared. What is gone is marked in the mapped file, in pages
of our own, and what came is kept in memory in the form of the file (native/index.m). A search goes over both. While the launcher is
closed the folders are only noted, and read when it comes up; Tinycast reads them at once. On Linux nothing tells of changes: a process
asks the folders when the launcher comes up and writes the file again (src/mac/linux_walk.x).

When patterns change, what there was is searched until the new file is there; when the scopes change it is not. When no scope can be read
the build has failed and the file goes. `FileIndexHelper` says ten times a second how many entries it has seen. The settings ask for the
number each second, ten times a second while all is read (`count`), and the launcher answers `items:` or `seen:` with it, or `unindexed`.

The file is mapped; a search goes over all names whose mask has the query's letters. Every term must be in the name, folded.
Score: 1500 × likelihood − 4 × bytes of the name; whole name equal +4000; terms in the query's order +1500; the first term at the
name's start +2000, at the start of a word or hump +1000; a term that ends a word +500. Equal scores: the shorter path. 2–8 terms may
also be met by the names of the folders above; those come after. `/` parts terms like a space, a leading `~/` is dropped. A query that is
the path of something there, or a `file://` link to it, puts that first. 200 results; without a query the 20 newest with likelihood 2; in
the launcher 5, from 3 letters.
Ignored: `node_modules`, `.git`, `.build`, `build`, `dist`, `target`, `DerivedData`, `Pods`, `.next`, `.venv`, `*.photoslibrary`,
`~/.Trash`, `~/.cache`, `~/.npm`, `~/Library/{Application Support,Caches,Containers,Developer,Group Containers,Mail}`,
`/Library/Caches`, `/private/var/folders`, and `**/.claude/worktrees` and the like (`FileSearchIgnoreList`).

A package, such as an app, is a folder here; the filter for folders leaves it out. A file may be of two kinds: an SVG is a picture and a
document.

A name too long for its row is cut in its middle as SwiftUI does: what is before the ellipsis takes half of the width at most, what is after
it all that is left. After Chinese the system's ellipsis is PingFang's, which is wider; ours is made of dots and hair spaces
(`dots_after`).

## Words

`data/words.tsv`: the English text as it stands in Tinycast's sources is the key; `tools/words.py` takes the keys that stand as literals in `src/*.x`, `benchmark/cpui/src/*.rs` and `native/*.m` from Tinycast's two catalogs, that of the app and that of the calculator. English and Simplified Chinese.

What the system says follows the chosen language too: dates, sizes, kinds of files, the order of names. Each process reads `language` from the settings
before anything else and sets `AppleLanguages` for itself, as if it had been started with it (`mac_speak`). A process keeps the language it was started
with, so after a change `mac_language` has these asked for with a locale of their own; only the system's reasons for a failure wait for the next start.
Sizes are written as Swift's `byteCount` style writes them.
