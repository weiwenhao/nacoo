<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">Nacoo</h1>
<p align="center">只有 4 MB 的 macOS 启动器。快，不联网，开源。</p>
<p align="center">
<a href="https://github.com/weiwenhao/nacoo/releases/latest"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/release/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=60A5FA"><img alt="Latest release" src="https://shieldcn.dev/github/release/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=2563EB"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="https://github.com/weiwenhao/nacoo/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/downloads/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;label=DOWNLOADS&amp;logo=lu:CloudDownload&amp;valueColor=A78BFA"><img alt="Total downloads" src="https://shieldcn.dev/github/downloads/weiwenhao/nacoo.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;label=DOWNLOADS&amp;logo=lu:CloudDownload&amp;valueColor=7C3AED"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="#安装"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/MACOS-14%2B.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;logo=apple"><img alt="macOS 14 or later" src="https://shieldcn.dev/badge/MACOS-14%2B.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;logo=apple"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/LICENSE-Apache--2.0.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;logo=lu:Scale"><img alt="License: Apache-2.0" src="https://shieldcn.dev/badge/LICENSE-Apache--2.0.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;logo=lu:Scale"></picture></a>&nbsp;&nbsp;&nbsp;
<a href="README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/English.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=dark&amp;logo=lu:Languages"><img alt="English" src="https://shieldcn.dev/badge/English.svg?variant=ghost&amp;font=geist-mono&amp;padX=0&amp;mode=light&amp;logo=lu:Languages"></picture></a>
</p>

<p align="center"><img src="docs/images/launcher.jpg" width="870" alt="主界面"></p>

按 <kbd>⌥</kbd> <kbd>空格</kbd> 直接打字：应用、文件、剪贴板历史、表情、系统设置，都在一个窗口里找。

- **快**：按下快捷键 33 毫秒就出现在屏幕上。
- **小**：程序 4 MB，打开时占 12 MB 内存。
- **不联网**：没有账号，不收集数据，内容只存在你的 Mac 上。
- **像系统自带的**：液态玻璃外观，支持深色和浅色、中文和英文。

## 功能

<table>
<tr>
<td width="36%"><b>剪贴板历史</b><br>文字、图片、文件、颜色都会记下来。可以搜索、置顶，回车直接粘贴回刚才的应用。</td>
<td><img src="docs/images/clipboard.jpg" alt="剪贴板历史"></td>
</tr>
<tr>
<td width="36%"><b>文件搜索</b><br>边打字边按文件名查找，右侧直接预览。默认关闭，在设置里打开。</td>
<td><img src="docs/images/files.jpg" alt="文件搜索"></td>
</tr>
<tr>
<td width="36%"><b>表情和符号</b><br>两千多个，按名字或关键词搜索。</td>
<td><img src="docs/images/emoji.jpg" alt="表情"></td>
</tr>
</table>

还有：

- **计算器**：算式、百分比、单位、日期、时区，边打字边出结果，拷贝过的结果会记进历史。
- **应用和系统设置**：打开任意应用或设置页，常用的会排到前面。
- **32 个系统操作**：睡眠、锁屏、音量、深色模式、清空废纸篓等。
- **全局快捷键和别名**：任何应用、操作、命令都可以设。

## 性能

在 Mac mini M4 上对比：Rust+CPUI 是用 Rust 和 [CPUI](https://github.com/DEEIX-AI/cpui) 写的同一个应用，[Tinycast](https://github.com/abue-ammar/tinycast)
是用 Swift 写的原生启动器。

| | Nacoo | Rust+CPUI | Tinycast |
|---|---:|---:|---:|
| 按快捷键到出现 | **33 毫秒** | **33 毫秒** | 71 毫秒 |
| 启动到出现 | **117 毫秒** | 118 毫秒 | 401 毫秒 |
| 打开时的内存 | **12 MB** | 17 MB | 57 MB |
| 往下翻 100 行用的 CPU 时间 | **0.30 秒** | 0.44 秒 | 1.15 秒 |
| 程序大小 | **4.2 MB** | 5.4 MB | 20.7 MB |

Tinycast 的功能比 Nacoo 多。测试时多出的功能都关掉了，但仍算在它的程序大小里。[完整数据](benchmark)

## 安装

需要 Apple 芯片的 Mac 和 macOS 14 或更新版本。从 [Releases](https://github.com/weiwenhao/nacoo/releases/latest) 下载 `.dmg`，打开后把 Nacoo
拖进“应用程序”。

Nacoo 会用到两项权限，都在“系统设置 → 隐私与安全性”里，不给也能用：

- **辅助功能**：直接粘贴到其他应用。
- **完全磁盘访问权限**：搜索文件。

### 自己编译

需要 Xcode 命令行工具和 [nax](https://github.com/naxlang/nax) `weekly.2027.01` 或更新版本。

```sh
git clone https://github.com/weiwenhao/cpui-x
git clone https://github.com/weiwenhao/nacoo
cd nacoo
make install
```

编译只要几秒，`Nacoo.app` 会装进“应用程序”。

### Linux

需要 x86-64 的 Wayland 桌面和同样的 `nax`。用上面的命令会装进当前用户的 `~/.local`，不需要 root；`make uninstall` 卸载。

- **Hyprland、sway 等**：给 `nacoo --toggle` 绑一个键，例如 Hyprland 里写
  `bind = SUPER, SPACE, exec, ~/.local/bin/nacoo --toggle`。任何应用和操作的命令都可以在设置里复制。
- **KDE Plasma 和 GNOME**：启动一次 Nacoo 并允许它的快捷键，主界面是 <kbd>Super</kbd> <kbd>空格</kbd>。

Mac 上的 <kbd>⌘</kbd> 在 Linux 上是 <kbd>Ctrl</kbd>。GNOME 不让程序看到别的程序复制了什么，所以那里没有剪贴板历史。在 GNOME 和 Plasma
上回车只复制，要自己粘贴。

## 快捷键

| | |
|---|---|
| <kbd>⌥</kbd> <kbd>空格</kbd> | 显示或隐藏 |
| <kbd>↩</kbd> | 打开或粘贴选中的一项 |
| <kbd>⌘</kbd> <kbd>K</kbd> | 选中项的更多操作 |
| <kbd>⇥</kbd> | 在主界面和剪贴板历史之间切换 |
| <kbd>⌘</kbd> <kbd>1</kbd>…<kbd>9</kbd> | 打开收藏的第几项 |
| <kbd>⌘</kbd> <kbd>,</kbd> | 设置 |
| <kbd>esc</kbd> | 返回或关闭 |

## 开发

Nacoo 用 [nax](https://github.com/naxlang/nax) 编写，界面由 [CPUI-X](https://github.com/weiwenhao/cpui-x) 绘制。

```
src/         应用
src/mac/     系统层，Linux 的部分用 nax 写
native/      macOS 的部分，Objective-C
data/        表情和翻译
benchmark/   性能对比，含用 Rust 和 CPUI 写的同一个应用
```

`make` 生成 `build/Nacoo.app`，在 Linux 上是 `build/nacoo`；`make test` 跑测试。实现细节见[设计说明](docs/design.md)。

## 许可证

[Apache License 2.0](LICENSE)
