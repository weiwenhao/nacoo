# Three versions compared

2026-12-28, a Mac mini M4 with macOS 26.5.2 and Simplified Chinese as its language. One round. Most rows of nax and Rust
were within a tenth of earlier rounds; those of Swift go up and down by a quarter and more. Less is better in every row.

- **nax**: `nax/`, cpui-x e6a1479, compiler of nax PR #437 at b3832c49.
- **rust**: `benchmark/cpui`, the same program on the same system layer, cpui 0.4.3, release build.
- **swift**: Tinycast, release build. What it has and nacoo has not is switched off, but still in the program, so its size, memory
  and start are not only those of the language or the toolkit.

| | nax | rust | swift |
|---|---:|---:|---:|
| start: until the launcher is on the screen (ms) | 143 | 160 | 412 |
| start: CPU, with 20,000 files read and 1,000 clips (ms) | 194 | 209 | 542 |
| memory: launcher open (MB) | 19.1 | 18.2 | 54.3 |
| idle: CPU of 10 s with the launcher open (ms) | 10.2 | 14.8 | 18.4 |
| from the shortcut to the screen (ms) | 31.5 | 30.5 | 69.1 |
| CPU to open and close it 20 times (ms) | 617 | 722 | 2371 |
| from a key to its letter on the screen (ms) | 15.7 | 17.9 | 34.2 |
| CPU of 44 keys in the search field (ms) | 280 | 303 | 1114 |
| from a key to the next row on the screen (ms) | 13.3 | 15.7 | 47.4 |
| CPU of 100 rows down (ms) | 320 | 422 | 1548 |
| settings: until the window is on the screen (ms) | 212 | 242 | 655 |
| settings: memory of their process (MB) | 26.8 | 36.4 | 78.1 |
| memory: hidden, all screens used once (MB) | 25.1 | 21.5 | 103 |
| memory: hidden, all screens used 10 times and 20 screenshots copied (MB) | 17.7 | 15.9 | 99.8 |
| memory: most (MB) | 52.8 | 50.3 | 121 |
| CPU of all screens once, the 2nd to 4th time (ms) | 889 | 1120 | 3635 |
| CPU of all screens once, the last 3 of 10 times (ms) | 868 | 1106 | 3588 |
| CPU to look through 20 copied screenshots (ms) | 1117 | 1162 | 1564 |
| idle: CPU of 10 s hidden (ms) | 3.8 | 4.1 | 9.6 |
| size: the program file (MB) | 3.9 | 4.8 | 20.7 |

- What a program costs is measured after it went through the apps and the emoji twice and was started again: nacoo keeps the pictures it
  drew on disk (native/kept.m).
- "All screens" are the launcher, the clipboard, the emoji and the files: a word is typed and deleted in each, and then it goes down 40
  rows. The screenshots are pictures of a 4K screen that another program copies. Neither the memory nor the CPU of any of the three
  grows with use; twenty times instead of ten gave the same.
- The memory of nax and Rust is with the space-saving mode of macOS's allocator, which nacoo's Info.plist turns on: without it both keep
  15 to 20 MB more after use that nothing needs any more.
- Times until something is on the screen come from pictures of the screen, so a step of the display, 16.7 ms, is in them: smaller
  differences say little. The start and the shortcut are level for nax and Rust.
- The idle rows are few milliseconds and go up and down with what else the Mac does, so they are the medians of four times: with the
  launcher open 10 to 17 for nax, 10 to 19 for Rust and 8 to 69 for Swift; hidden 4 to 11, 4 to 5 and 5 to 51.
- An open launcher costs the system's window server 1 s of CPU in 10 s with nax and Rust and 4 s with Swift. With the first two that is
  the caret fading in and out, as the system's own does.
- `benchmark/bench.py 1 swift=<Tinycast> nax=<nacoo> rust=<nacoo>` runs it again, which takes four minutes for each; any of the three may
  be left out, and `only=` with idle, launcher, settings or long takes only that.
