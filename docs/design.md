# nacoo

A launcher for macOS: the interface and behavior of [Tinycast](https://github.com/weiwenhao/nacoo), written twice, to the
same pixels: `src/` in nax with cpui-x, `benchmark/cpui/` in Rust with cpui. Both use the same system layer (`native/`), words and emoji
(`data/`), files on disk and rules below, so that they can be compared.

## What it does

1. The launcher: apps, panes of System Settings, system actions, commands; favorites, suggestions, aliases, compact bar, menus.
2. Clipboard history. 3. Emoji and symbols. 4. File search. 5. System actions, with their dialogs and messages.
6. Global shortcuts for each entry. 7. Settings.

Nothing else of Tinycast: no calculator, AI, widgets, notes, quicklinks, snippets, window management, calendar, dictation,
extensions, backup, iCloud, updates, onboarding, hyper key, input source switching, text recognition in images. A row, menu item or pane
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
- The settings are a second process of the same program, `--settings [pane]`; the two talk with `mac_tell`.
- Hidden, the program draws nothing and sleeps.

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

  Entry keys: an app's or pane's bundle id (its path if it has none), `system-action:<id>`, `command:<id>` with the ids
  `clipboard-history`, `paste-sequentially`, `search-emoji`, `search-files`, `settings`, `about`, `quit`.
- `usage`: what was opened: key, when its score is down to 1, when it was opened last, the terms it was found by.
- `clips`: id, seconds, `T`/`F`/`I`, bundle id copied from, pinned (order, 0 not), text or paths or the picture's path. Newest last.
- `emoji`: glyph, uses, last use, pinned (order, 0 not).
- `index`: what `mac_walk` writes, described in mac.h. Not there while file search is off.
- `early`: what the launcher's first frame asked for; `drawn`: pictures that take the system long, up to 24 MB. Both can be deleted; see native/early.m
  and native/kept.m.

## Settings

Tinycast's window, sidebar, search over the settings, back and forward; only the pages and rows of what nacoo does, in its order. A group
without pages is not there.

| page | what stays of it |
|---|---|
| General (`general`) | Show Launcher; Language, Launch at login, Show in menu bar, Pop to Root Search, Escape Key Behavior; Appearance, Show animations, Window mode, Follow the cursor across displays, Drag to move the launcher; Compact shortcuts (while compact); Show suggestions, Search sensitivity, Learned ranking |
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

Not there: updates, the welcome guide, icon style, interface size, switching the input source, the hyper key, number format, links from
other apps. A switch writes `settings` and tells the other process at once (`mac_tell`), as Tinycast's do; there is no Save.

## Links

`nacoo://command/<id>`, `nacoo://system-action/<id>`, `nacoo://settings/<pane>`. Any web page can hold one, so one from outside (`MAC_OPEN`
with value 1) may open a screen, a pane or the settings, and asks before it does anything else ("Run “…” from a link?", Run Once). An
action that asks by itself still does so afterwards. A link that names nothing here says "nacoo can’t open this link".

## File search

One index file, mapped; a search goes over all names whose mask has the query's letters. Every term must be in the name, folded.
Score: 1500 × likelihood − 4 × bytes of the name; whole name equal +4000; terms in the query's order +1500; the first term at the
name's start +2000, at the start of a word or hump +1000; a term that ends a word +500. Equal scores: the shorter path. 2–8 terms may
also be met by the names of the folders above; those come after. `/` parts terms like a space, a leading `~/` is dropped. A query that is
the path of something there puts that first. 200 results; without a query the 20 newest with likelihood 2; in the launcher 5, from 3 letters.
Ignored: `node_modules`, `.git`, `.build`, `build`, `dist`, `target`, `DerivedData`, `Pods`, `.next`, `.venv`, `*.photoslibrary`,
`~/.Trash`, `~/.cache`, `~/.npm`, `~/Library/{Application Support,Caches,Containers,Developer,Group Containers,Mail}`,
`/Library/Caches`, `/private/var/folders`, and `**/.claude/worktrees` and the like (`FileSearchIgnoreList`). After changes on disk (`mac_watch`, `MAC_CHANGED`) `mac_walk` is
called when the launcher comes up; it reads only the folders that changed.

## Words

`data/words.tsv`: the English text as it stands in Tinycast's sources is the key; `tools/words.py` takes the keys that stand as literals in `src/*.x`, `benchmark/cpui/src/*.rs` and `native/*.m` from Tinycast's catalog. English and Simplified Chinese.
