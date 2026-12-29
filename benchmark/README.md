# Three versions compared

2026-12-30, a Mac mini M4 with macOS 26.5.2 and Simplified Chinese as its language. One round. Those of Swift go up and down by a
quarter and more from round to round. Less is better in every row, and the least is bold.

- **nax**: `src/`, cpui-x 8df8dca, nax b3135fa0.
- **rust**: `benchmark/cpui`, the same program on the same system layer, cpui 0.4.3, release build.
- **swift**: Tinycast, release build. What it has and nacoo has not is switched off, but still in the program, so its size, memory
  and start are not only those of the language or the toolkit.

| | nax | rust | swift |
|---|---:|---:|---:|
| start: until the launcher is on the screen (ms) | **119** | 122 | 360 |
| start: CPU, with 20,000 files read and 1,000 clips (ms) | **193** | 223 | 793 |
| memory: launcher open (MB) | 17.4 | **17.3** | 56.3 |
| idle: CPU of 10 s with the launcher open (ms) | 10.5 | **10.2** | 15.6 |
| from the shortcut to the screen (ms) | 35.4 | **30.4** | 71.5 |
| CPU to open and close it 20 times (ms) | **656** | 753 | 2217 |
| from a key to its letter on the screen (ms) | **12.2** | 16.5 | 53.5 |
| CPU of 44 keys in the search field (ms) | **265** | 300 | 1140 |
| from a key to the next row on the screen (ms) | **11.4** | 17.8 | 48.1 |
| CPU of 100 rows down (ms) | **308** | 441 | 1576 |
| settings: until the window is on the screen (ms) | **182** | 272 | 696 |
| settings: memory of their process (MB) | **24.8** | 35.2 | 77.6 |
| memory: hidden, all screens used once (MB) | 21.5 | **20.8** | 105 |
| memory: hidden, all screens used 4 times and 20 screenshots copied (MB) | 15.3 | **15.0** | 96.2 |
| memory: most (MB) | **44.8** | 49.4 | 120 |
| CPU of all screens once (ms) | **951** | 1067 | 3886 |
| idle: CPU of 10 s hidden (ms) | **4.5** | 5.2 | 6.2 |
| size: the program file (MB) | **3.6** | 4.8 | 20.7 |

- What a program costs is measured after it went through the apps and the emoji twice and was started again: nacoo keeps the pictures it
  drew on disk (native/kept.m).
- "All screens" are the launcher, the clipboard, the emoji and the files: a word is typed and deleted in each, and then it goes down 40
  rows. The screenshots are pictures of a 4K screen that another program copies. Neither the memory nor the CPU of any of the three
  grows with use: ten and twenty times gave the same.
- The memory of nax and Rust is with the space-saving mode of macOS's allocator, which nacoo's Info.plist turns on: without it both keep
  15 to 20 MB more after use that nothing needs any more.
- Times until something is on the screen come from pictures of the screen, so a step of the display, 16.7 ms, is in them: smaller
  differences say little. The start is the median of ten, in an order that changes; it and the shortcut are level for nax and Rust.
- The idle rows are few milliseconds and go up and down with what else the Mac does.
- An open launcher costs the system's window server 1 s of CPU in 10 s with nax and Rust and 4 s with Swift. With the first two that is
  the caret fading in and out, as the system's own does.
- `benchmark/bench.py 1 swift=<Tinycast> nax=<nacoo> rust=<nacoo>` runs it again, which takes nine minutes for the three; any of them
  may be left out, and `only=` with idle, launcher, settings or long takes only that.
