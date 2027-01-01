<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">Nacoo</h1>
<p align="center">The 4 MB launcher for macOS. Fast, private, open source.</p>
<p align="center">
<a href="https://github.com/weiwenhao/nacoo/releases/latest"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/release/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=60A5FA"><img alt="Latest release" src="https://shieldcn.dev/github/release/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=2563EB"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="https://github.com/weiwenhao/nacoo/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/downloads/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;label=DOWNLOADS&amp;logo=lu:CloudDownload&amp;valueColor=A78BFA"><img alt="Total downloads" src="https://shieldcn.dev/github/downloads/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;label=DOWNLOADS&amp;logo=lu:CloudDownload&amp;valueColor=7C3AED"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="#install"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/MACOS-14%2B.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;logo=apple"><img alt="macOS 14 or later" src="https://shieldcn.dev/badge/MACOS-14%2B.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;logo=apple"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/LICENSE-Apache--2.0.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;logo=lu:Scale"><img alt="License: Apache-2.0" src="https://shieldcn.dev/badge/LICENSE-Apache--2.0.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;logo=lu:Scale"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="README_CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/badge-zh-dark.svg"><img alt="中文" src="docs/images/badge-zh-light.svg"></picture></a>
</p>

<p align="center"><img src="docs/images/launcher.jpg" width="870" alt="The launcher with favorite apps"></p>

Press <kbd>⌥</kbd> <kbd>Space</kbd> and start typing: apps, files, clipboard history, emoji and system settings, all in one place.

- **Fast.** On screen 33 ms after you press the shortcut.
- **Small.** 4 MB on disk, 12 MB of memory while open.
- **Private.** No account, no telemetry, no network connections. Your data stays on your Mac.
- **At home on macOS.** Liquid Glass, light and dark mode, English and Simplified Chinese.

## Features

<table>
<tr>
<td width="36%"><b>Clipboard history</b><br>Text, images, files and colors. Search, pin, and paste straight into the app you came from.</td>
<td><img src="docs/images/clipboard.jpg" alt="Clipboard history"></td>
</tr>
<tr>
<td width="36%"><b>File search</b><br>Finds files by name as you type and previews them. Off until you turn it on in Settings.</td>
<td><img src="docs/images/files.jpg" alt="File search"></td>
</tr>
<tr>
<td width="36%"><b>Emoji and symbols</b><br>Over 2,000, searchable by name or keyword.</td>
<td><img src="docs/images/emoji.jpg" alt="Emoji picker"></td>
</tr>
</table>

And also:

- **Calculator**: sums, percentages, units, dates and time zones, answered as you type. Answers you copy are kept in a history.
- **Apps and System Settings**: open any app or settings pane. Results you pick often move up.
- **32 system actions**: sleep, lock, volume, dark mode, empty Trash and more.
- **Global shortcuts and aliases** for any app, action or command.

## Performance

On a Mac mini M4, compared with the same app written in Rust with [CPUI](https://github.com/DEEIX-AI/cpui) and with
[Tinycast](https://github.com/abue-ammar/tinycast), a native launcher written in Swift:

| | Nacoo | Rust+CPUI | Tinycast |
|---|---:|---:|---:|
| Shortcut to screen | **33 ms** | **33 ms** | 71 ms |
| Launch to screen | **117 ms** | 118 ms | 401 ms |
| Memory while open | **12 MB** | 17 MB | 57 MB |
| CPU time to scroll 100 rows | **0.30 s** | 0.44 s | 1.15 s |
| Executable size | **4.2 MB** | 5.4 MB | 20.7 MB |

Tinycast has more features than Nacoo. They were turned off for the test, but still count towards its size. See the [full benchmark](benchmark).

## Install

You need a Mac with Apple silicon and macOS 14 or later. Download the `.dmg` from
[Releases](https://github.com/weiwenhao/nacoo/releases/latest), open it and drag Nacoo into Applications.

Nacoo asks for two permissions, both in System Settings → Privacy & Security, and works without them:

- **Accessibility**, to paste into other apps.
- **Full Disk Access**, for file search.

### Build it yourself

You need the Xcode command line tools and [nax](https://github.com/naxlang/nax) `weekly.2027.01` or later.

```sh
git clone https://github.com/weiwenhao/cpui-x
git clone https://github.com/weiwenhao/nacoo
cd nacoo
make install
```

Building takes a few seconds and puts `Nacoo.app` in `/Applications`.

### Linux

You need a Wayland desktop on x86-64 and the same `nax`. The commands above put Nacoo in `~/.local` for your user, without root;
`make uninstall` takes it away again.

- **Hyprland, sway and similar**: bind a key to `nacoo --toggle`, in Hyprland for example
  `bind = SUPER, SPACE, exec, ~/.local/bin/nacoo --toggle`. The settings copy such a command for any app or action.
- **KDE Plasma and GNOME**: start Nacoo once and allow its shortcuts, <kbd>Super</kbd> <kbd>Space</kbd> for the launcher.

<kbd>Ctrl</kbd> does what <kbd>⌘</kbd> does on the Mac. GNOME doesn't let programs see what others copy, so there is no clipboard history
there. On GNOME and Plasma an entry is copied for you to paste.

## Keyboard shortcuts

| | |
|---|---|
| <kbd>⌥</kbd> <kbd>Space</kbd> | Show or hide Nacoo |
| <kbd>↩</kbd> | Open or paste the selected item |
| <kbd>⌘</kbd> <kbd>K</kbd> | More actions for the selected item |
| <kbd>⇥</kbd> | Switch between the launcher and clipboard history |
| <kbd>⌘</kbd> <kbd>1</kbd>…<kbd>9</kbd> | Open a favorite |
| <kbd>⌘</kbd> <kbd>,</kbd> | Settings |
| <kbd>esc</kbd> | Go back or close |

## Development

Nacoo is written in [nax](https://github.com/naxlang/nax) and draws its interface with [CPUI-X](https://github.com/weiwenhao/cpui-x).

```
src/         the app
src/mac/     the system layer; for Linux, in nax
native/      the macOS part of it, in Objective-C
data/        emoji and translations
benchmark/   benchmark, with the same app written in Rust with CPUI
```

`make` builds `build/Nacoo.app`, or `build/nacoo` on Linux, and `make test` runs the tests. The [design notes](docs/design.md) describe how it works.

## License

[Apache License 2.0](LICENSE)
