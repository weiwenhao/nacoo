# Three versions compared

2026-12-30, a Mac mini M4 with macOS 26.5.2 and Simplified Chinese as its language. One round, and for the memory of the first two the
median of four. Those of Tinycast go up and down by a quarter and more from round to round. Less is better in every row, and the least is
bold.

- **Nacoo**: `src/`, CPUI-X 8271829, nax b3135fa0.
- **Rust+CPUI**: `benchmark/cpui`, the same program on the same system layer, CPUI 0.4.3, release build.
- **Tinycast**: written in Swift, release build. What it has and Nacoo has not is switched off, but still in the program, so its size, memory
  and start are not only those of the language or the toolkit.

| | Nacoo | Rust+CPUI | Tinycast |
|---|---:|---:|---:|
| start: until the launcher is on the screen (ms) | **121** | 125 | 359 |
| memory: launcher open (MB) | **11.8** | 16.8 | 57.1 |
| idle: CPU of 10 s with the launcher open (ms) | **9.3** | 9.9 | 14.2 |
| from the shortcut to the screen (ms) | **33.5** | 35.6 | 71.6 |
| CPU to open and close it 20 times (ms) | **553** | 661 | 2078 |
| from a key to its letter on the screen (ms) | **8.1** | 13.6 | 44.7 |
| CPU of 44 keys in the search field (ms) | **269** | 319 | 947 |
| from a key to the next row on the screen (ms) | **16.1** | 17.7 | 40.3 |
| CPU of 100 rows down (ms) | **322** | 424 | 1122 |
| settings: until the window is on the screen (ms) | **175** | 219 | 686 |
| settings: memory of their process (MB) | **18.0** | 35.9 | 78.0 |
| memory: hidden, all screens used once (MB) | **14.9** | 19.9 | 81.9 |
| memory: hidden, all screens used 4 times and 20 screenshots copied (MB) | **14.0** | 14.3 | 88.6 |
| memory: peak (MB) | **42.9** | 47.2 | 112 |
| size: the program file (MB) | **3.7** | 4.9 | 20.7 |
| build: release, from nothing (s) | **1.1** | 50.1 | 205.6 |

- What a program costs is measured after it went through the apps and the emoji twice and was started again: Nacoo keeps the pictures it
  drew (native/kept.m) and the list of apps it found on disk.
- "All screens" are the launcher, the clipboard, the emoji and the files: a word is typed and deleted in each, and then it goes down 40
  rows. The screenshots are pictures of a 4K screen that another program copies. The memory of none of the three grows with use:
  ten and twenty times gave the same.
- An empty window with the same three pieces of the system's glass takes 12.6 MB.
- The peak comes while the screenshots are decoded: macOS takes 18 MB to make the large picture of one, and 5 MB for a small one.
- The memory of the first two is with the space-saving mode of macOS's allocator, which Nacoo's Info.plist turns on: without it both keep
  15 to 20 MB more after use that nothing needs any more.
- Times until something is on the screen come from pictures of the screen, so a step of the display, 16.7 ms, is in them: smaller
  differences say little. The start is the median of ten, in an order that changes.
- The idle row is few milliseconds and goes up and down with what else the Mac does.
- An open launcher costs the system's window server 1 s of CPU in 10 s with the first two and 4 s with Tinycast. With the first two that is
  the caret fading in and out, as the system's own does.
- The build row is a clean release build on an Apple M4: `nax build` (median of three; `native/build.sh` compiles the Objective-C layer separately), `cargo build --release --offline` (packages already fetched), and `xcodebuild -configuration Release`.
- `benchmark/bench.py 1 swift=<Tinycast> nax=<Nacoo> rust=<Rust+CPUI>` runs it again, which takes nine minutes for the three; any of them
  may be left out, and `only=` with idle, launcher, settings or long takes only that.
