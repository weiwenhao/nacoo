# Three versions compared

2026-12-28, a Mac mini M4 with macOS 26.5.2 and Simplified Chinese as its language. Two rounds, the programs taking turns, and
their mean; the two differ little. Less is better in every row.

- **nax**: `nax/`, cpui-x e6a1479, compiler of nax PR #437 at b3832c49.
- **rust**: `benchmark/cpui`, the same program on the same system layer, cpui 0.4.3, release build.
- **swift**: Tinycast, release build. What it has and nacoo has not is switched off, but still in the program, so its size, memory
  and start are not only those of the language or the toolkit.

| | nax | rust | swift |
|---|---:|---:|---:|
| start, the first with new data: until the launcher is on the screen (ms) | 140 | 132 | 356 |
| launcher: CPU of 100 rows down, the first time (ms) | 562 | 659 | 1109 |
| emoji: CPU of 100 rows down, the first time (ms) | 993 | 1011 | 1371 |
| start: until the launcher is on the screen (ms) | 143 | 147 | 381 |
| start: CPU, with 20,000 files read and 1,000 clips (ms) | 203 | 208 | 538 |
| memory: launcher open (MB) | 18.9 | 18.2 | 54.1 |
| idle: CPU of 10 s with the launcher open (ms) | 10.0 | 14.5 | 8.9 |
| idle: the window server meanwhile (ms) | 1000 | 994 | 3975 |
| launcher: from the shortcut to the screen (ms) | 27.1 | 35.5 | 70.6 |
| launcher: CPU of 20 times open and close (ms) | 685 | 729 | 2440 |
| launcher: a letter, until it is on the screen (ms) | 16.9 | 18.6 | 42.6 |
| launcher: CPU of 44 keys (ms) | 289 | 319 | 1103 |
| launcher: a row down, until it is on the screen (ms) | 11.7 | 15.0 | 48.7 |
| launcher: CPU of 100 rows down (ms) | 299 | 418 | 1553 |
| launcher: CPU of 10 times ⌘K and back (ms) | 119 | 163 | 799 |
| clipboard, 1,000 entries: a letter, until it is on the screen (ms) | 9.6 | 15.6 | 29.7 |
| clipboard, 1,000 entries: CPU of 36 keys (ms) | 96.2 | 132 | 919 |
| clipboard, 1,000 entries: a row down, until it is on the screen (ms) | 16.3 | 17.4 | 55.4 |
| clipboard, 1,000 entries: CPU of 100 rows down (ms) | 330 | 522 | 1651 |
| memory: clipboard history open (MB) | 28.9 | 30.9 | 97.9 |
| emoji: a letter, until it is on the screen (ms) | 17.7 | 22.0 | 53.2 |
| emoji: CPU of 28 keys (ms) | 237 | 341 | 849 |
| emoji: a row down, until it is on the screen (ms) | 16.4 | 23.3 | 64.6 |
| emoji: CPU of 100 rows down (ms) | 682 | 836 | 2004 |
| files, 20,000: a letter, until it is on the screen (ms) | 14.6 | 20.8 | 39.6 |
| files, 20,000: CPU of 40 keys (ms) | 179 | 295 | 1024 |
| files, 20,000: a row down, until it is on the screen (ms) | 17.9 | 24.7 | 49.2 |
| files, 20,000: CPU of 100 rows down (ms) | 390 | 693 | 2101 |
| settings: until the window is on the screen (ms) | 201 | 220 | 645 |
| settings: CPU to open them (ms) | 197 | 218 | 733 |
| settings: CPU to go through 11 pages (ms) | 340 | 330 | 1484 |
| settings: memory of their process (MB) | 30.5 | 40.4 | 129 |
| memory: hidden, after all of it (MB) | 21.5 | 21.5 | 109 |
| memory: most, of the program itself (MB) | 43.6 | 40.0 | 185 |
| idle: CPU of 10 s hidden (ms) | 3.9 | 4.1 | 6.0 |
| the window server while keys were pressed (ms) | 11455 | 12555 | 15665 |
| long use: memory hidden, before it (MB) | 19.1 | 18.2 | 56.2 |
| long use: memory hidden, after 1 times all screens (MB) | 23.1 | 20.0 | 81.9 |
| long use: memory hidden, after 20 times all screens (MB) | 23.1 | 19.8 | 73.2 |
| long use: CPU of all screens once, the 2nd to 4th time (ms) | 869 | 1108 | 2899 |
| long use: CPU of all screens once, the last 3 of 20 times (ms) | 895 | 1095 | 2853 |
| long use: CPU to keep 20 screenshots of 3840 × 2160 (ms) | 99.9 | 96.4 | 120 |
| long use: memory hidden, after 20 screenshots (MB) | 17.6 | 14.3 | 73.5 |
| long use: CPU to look through the 20 screenshots (ms) | 1109 | 1165 | 1861 |
| long use: memory with the 20 screenshots looked through (MB) | 23.1 | 25.9 | 91.2 |
| long use: memory hidden, after all of it (MB) | 16.0 | 14.6 | 76.5 |
| long use: memory, most (MB) | 50.6 | 51.0 | 99.2 |
| long use: CPU of 10 s hidden, after all of it (ms) | 3.8 | 7.4 | 6.0 |
| size: the program file (MB) | 3.9 | 4.8 | 20.7 |

- "Long use" goes through the launcher, the clipboard, the emoji and the files twenty times in one program, types in each and goes down
  40 rows; then another program copies twenty pictures of a 4K screen, which are looked through. Neither the memory nor the CPU of any
  of the three grows with it.
- The memory of nax and Rust is with the space-saving mode of macOS's allocator, which nacoo's Info.plist turns on: without it both keep
  15 to 20 MB more after use that nothing needs any more.
- The rows of the first time are those of a program that was just installed. All others are measured after it went through the apps and
  the emoji twice and was started again: nacoo keeps the pictures it drew on disk (native/kept.m).
- Times until something is on the screen come from pictures of the screen, so a step of the display, 16.7 ms, is in them: smaller
  differences say little.
- The start and the shortcut are level for nax and Rust: seven more starts of each in turns gave 138 and 146 ms, single ones from 116 to
  155, and 34 and 32 ms from the shortcut to the screen.
- The rows of the window server are its work for the whole screen, whatever else is there. An idle launcher that costs it 1 s in
  10 is its caret fading in and out, as the system's own does.
- The idle rows are few milliseconds in 10 s and go up and down: 8 to 15 ms for nax and 9 to 19 for Rust with the launcher open.
- `benchmark/bench.py 1 swift=<Tinycast> nax=<nacoo> rust=<nacoo>` runs it again; any of the three may be left out, and `only=long` or
  another scene takes only that.
