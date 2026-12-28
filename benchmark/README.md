# Three versions compared

2026-12-28, a Mac mini M4 with macOS 26.5.2 and Simplified Chinese as its language. Medians of three rounds, the programs taking
turns; less is better in every row.

- **nax**: `nax/`, cpui-x ee80938, compiler of nax PR #437 at b3832c49.
- **rust**: `benchmark/cpui`, the same program on the same system layer, cpui 0.4.3, release build.
- **swift**: Tinycast, release build. What it has and nacoo has not is switched off, but still in the program, so its size, memory
  and start are not only those of the language or the toolkit.

| | nax | rust | swift |
|---|---:|---:|---:|
| start, the first with new data: until the launcher is on the screen (ms) | 153 | 150 | 369 |
| launcher: CPU of 100 rows down, the first time (ms) | 558 | 633 | 1123 |
| emoji: CPU of 100 rows down, the first time (ms) | 1027 | 1013 | 1393 |
| start: until the launcher is on the screen (ms) | 142 | 134 | 392 |
| start: CPU, with 20,000 files read and 1,000 clips (ms) | 185 | 193 | 662 |
| memory: launcher open (MB) | 23.6 | 22.9 | 58.0 |
| idle: CPU of 10 s with the launcher open (ms) | 9.6 | 9.3 | 10.2 |
| idle: the window server meanwhile (ms) | 1000 | 1000 | 3788 |
| launcher: from the shortcut to the screen (ms) | 33.7 | 28.6 | 70.6 |
| launcher: CPU of 20 times open and close (ms) | 581 | 762 | 2062 |
| launcher: a letter, until it is on the screen (ms) | 16.8 | 18.6 | 35.7 |
| launcher: CPU of 44 keys (ms) | 288 | 275 | 989 |
| launcher: a row down, until it is on the screen (ms) | 13.0 | 14.9 | 42.8 |
| launcher: CPU of 100 rows down (ms) | 293 | 417 | 1124 |
| launcher: CPU of 10 times ⌘K and back (ms) | 107 | 150 | 827 |
| clipboard, 1,000 entries: a letter, until it is on the screen (ms) | 9.5 | 14.4 | 30.6 |
| clipboard, 1,000 entries: CPU of 36 keys (ms) | 96.5 | 131 | 853 |
| clipboard, 1,000 entries: a row down, until it is on the screen (ms) | 14.4 | 17.1 | 59.4 |
| clipboard, 1,000 entries: CPU of 100 rows down (ms) | 322 | 510 | 1326 |
| memory: clipboard history open (MB) | 42.8 | 51.3 | 81.7 |
| emoji: a letter, until it is on the screen (ms) | 18.2 | 22.8 | 45.8 |
| emoji: CPU of 28 keys (ms) | 260 | 344 | 629 |
| emoji: a row down, until it is on the screen (ms) | 16.5 | 20.8 | 58.3 |
| emoji: CPU of 100 rows down (ms) | 656 | 828 | 1433 |
| files, 20,000: a letter, until it is on the screen (ms) | 14.2 | 19.9 | 37.7 |
| files, 20,000: CPU of 40 keys (ms) | 182 | 292 | 865 |
| files, 20,000: a row down, until it is on the screen (ms) | 17.0 | 27.3 | 44.6 |
| files, 20,000: CPU of 100 rows down (ms) | 432 | 685 | 1447 |
| settings: until the window is on the screen (ms) | 177 | 224 | 613 |
| settings: CPU to open them (ms) | 180 | 194 | 729 |
| settings: CPU to go through 11 pages (ms) | 308 | 311 | 1489 |
| settings: memory of their process (MB) | 43.5 | 55.3 | 118 |
| memory: hidden, after all of it (MB) | 37.5 | 46.0 | 92.0 |
| memory: most, of the program itself (MB) | 59.0 | 63.6 | 168 |
| idle: CPU of 10 s hidden (ms) | 3.7 | 4.5 | 5.0 |
| the window server while keys were pressed (ms) | 12010 | 12280 | 15120 |
| size: the program file (MB) | 4.0 | 4.8 | 20.7 |

- The rows of the first time are those of a program that was just installed. All others are measured after it went through the apps and
  the emoji twice and was started again: nacoo keeps the pictures it drew on disk (native/kept.m).
- Times until something is on the screen come from pictures of the screen, so a step of the display, 16.7 ms, is in them: smaller
  differences say little.
- The start and the shortcut are level for nax and Rust: seven more starts of each in turns gave 138 and 146 ms, single ones from 116 to
  155, and 34 and 32 ms from the shortcut to the screen.
- The rows of the window server are its work for the whole screen, whatever else is there. An idle launcher that costs it 1 s in
  10 is its caret fading in and out, as the system's own does.
- The idle rows are few milliseconds in 10 s and go up and down: 8 to 15 ms for nax and 9 to 14 for Rust with the launcher open.
- `benchmark/bench.py 3 swift=<Tinycast> nax=<nacoo> rust=<nacoo>` runs it again; any of the three may be left out.
