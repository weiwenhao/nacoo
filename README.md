<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">nacoo</h1>
<p align="center">The 4 MB launcher for macOS. Fast, private, open source.</p>
<p align="center">English · <a href="README_CN.md">简体中文</a></p>

<p align="center"><img src="docs/images/launcher.jpg" width="870" alt="The launcher with favorite apps"></p>

Press <kbd>⌥</kbd> <kbd>Space</kbd> and start typing: apps, files, clipboard history, emoji and system settings, all in one place.

- **Fast.** On screen 35 ms after you press the shortcut.
- **Small.** 4 MB on disk, 17 MB of memory while open.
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

- **Apps and System Settings**: open any app or settings pane. Results you pick often move up.
- **32 system actions**: sleep, lock, volume, dark mode, empty Trash and more.
- **Global shortcuts and aliases** for any app, action or command.

## Performance

Compared with [Tinycast](https://github.com/abue-ammar/tinycast), a native launcher written in Swift, on a Mac mini M4:

| | nacoo | Tinycast |
|---|---:|---:|
| Shortcut to screen | **35 ms** | 72 ms |
| Launch to screen | **119 ms** | 360 ms |
| Memory while open | **17 MB** | 56 MB |
| CPU time to scroll 100 rows | **0.31 s** | 1.58 s |
| Executable size | **3.6 MB** | 20.7 MB |

Tinycast has more features than nacoo. They were turned off for the test, but still count towards its size. See the [full benchmark](benchmark).

## Install

You need a Mac with Apple silicon, macOS 14 or later, the Xcode command line tools, and [nax](https://github.com/naxlang/nax) built from `master`
(releases up to `weekly.2026.52` are too old).

```sh
git clone https://github.com/weiwenhao/cpui-x
git clone https://github.com/weiwenhao/nacoo
cd nacoo
make install
```

Building takes a few seconds and puts `nacoo.app` in `/Applications`. To let nacoo paste into other apps, turn it on in
System Settings → Privacy & Security → Accessibility.

### Linux

You need a Wayland desktop on x86-64 and the same `nax`. The three steps above put nacoo in `~/.local` for your user, without root;
`make uninstall` takes it away again.

- **Hyprland, sway and similar**: bind a key to `nacoo --toggle`, in Hyprland for example
  `bind = SUPER, SPACE, exec, ~/.local/bin/nacoo --toggle`. The settings copy such a command for any app or action.
- **KDE Plasma and GNOME**: start nacoo once and allow its shortcuts, <kbd>Super</kbd> <kbd>Space</kbd> for the launcher.

<kbd>Ctrl</kbd> does what <kbd>⌘</kbd> does on the Mac. GNOME doesn't let programs see what others copy, so there is no clipboard history
there. On GNOME and Plasma an entry is copied for you to paste.

## Keyboard shortcuts

| | |
|---|---|
| <kbd>⌥</kbd> <kbd>Space</kbd> | Show or hide nacoo |
| <kbd>↩</kbd> | Open or paste the selected item |
| <kbd>⌘</kbd> <kbd>K</kbd> | More actions for the selected item |
| <kbd>⇥</kbd> | Switch between the launcher and clipboard history |
| <kbd>⌘</kbd> <kbd>1</kbd>…<kbd>9</kbd> | Open a favorite |
| <kbd>⌘</kbd> <kbd>,</kbd> | Settings |
| <kbd>esc</kbd> | Go back or close |

## Development

nacoo is written in [nax](https://github.com/naxlang/nax) and draws its interface with [cpui-x](https://github.com/weiwenhao/cpui-x).

```
src/         the app
src/mac/     the system layer; for Linux, in nax
native/      the macOS part of it, in Objective-C
data/        emoji and translations
benchmark/   benchmark, with the same app written in Rust
```

`make` builds `build/nacoo.app`, or `build/nacoo` on Linux, where `make test` runs the tests. The [design notes](docs/design.md) describe how it works.

## License

[Apache License 2.0](LICENSE)
