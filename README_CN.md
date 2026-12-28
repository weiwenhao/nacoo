<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">nacoo</h1>
<p align="center">只有 4 MB 的 macOS 启动器。快，不联网，开源。</p>
<p align="center"><a href="README.md">English</a> · 简体中文</p>

<p align="center"><img src="docs/images/launcher.jpg" width="870" alt="主界面"></p>

按 <kbd>⌥</kbd> <kbd>空格</kbd> 直接打字：应用、文件、剪贴板历史、表情、系统设置，都在一个窗口里找。

- **快**：按下快捷键 31 毫秒就出现在屏幕上。
- **小**：程序 4 MB，打开时占 19 MB 内存。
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

- **应用和系统设置**：打开任意应用或设置页，常用的会排到前面。
- **32 个系统操作**：睡眠、锁屏、音量、深色模式、清空废纸篓等。
- **全局快捷键和别名**：任何应用、操作、命令都可以设。

## 性能

在 Mac mini M4 上和 [Tinycast](https://github.com/abue-ammar/tinycast)（用 Swift 写的原生启动器）对比：

| | nacoo | Tinycast |
|---|---:|---:|
| 按快捷键到出现 | **31 毫秒** | 69 毫秒 |
| 启动到出现 | **143 毫秒** | 412 毫秒 |
| 打开时的内存 | **19 MB** | 54 MB |
| 往下翻 100 行用的 CPU 时间 | **0.32 秒** | 1.55 秒 |
| 程序大小 | **3.9 MB** | 20.7 MB |

Tinycast 的功能比 nacoo 多。测试时多出的功能都关掉了，但仍算在它的程序大小里。[完整数据](benchmark)

## 安装

需要 Apple 芯片的 Mac、macOS 14 或更新版本、Xcode 命令行工具，以及用 `master` 分支编译的 [nax](https://github.com/naxlang/nax)
（`weekly.2026.52` 及更早的发布版太旧，编不了）。

```sh
git clone https://github.com/weiwenhao/cpui-x
git clone https://github.com/weiwenhao/nacoo
cd nacoo
make install
```

编译只要几秒，`nacoo.app` 会装进“应用程序”。想让 nacoo 直接粘贴到其他应用，请在“系统设置 → 隐私与安全性 → 辅助功能”里打开它。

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

nacoo 用 [nax](https://github.com/naxlang/nax) 编写，界面由 [cpui-x](https://github.com/weiwenhao/cpui-x) 绘制。

```
src/         应用
native/      macOS 系统层，Objective-C
data/        表情和翻译
benchmark/   性能对比，含同一个应用的 Rust 版
```

`make` 生成 `build/nacoo.app`。实现细节见[设计说明](docs/design.md)。

## 许可证

[Apache License 2.0](LICENSE)
