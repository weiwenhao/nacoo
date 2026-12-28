# nacoo

A launcher for macOS, written twice to the same pixels: in nax with [cpui-x](nax), and in Rust with [cpui](rs). The interface and
behavior are those of [Tinycast](https://github.com/abue-ammar/tinycast) by Abue Ammar; its sources were the model, and its words
and measures are used here; the logo is nacoo's own. See [docs/design.md](docs/design.md) for what is there and how the two versions share it.

[docs/bench.md](docs/bench.md) compares the two and Tinycast in start, memory, processor time and size.

## Build

It needs macOS 14 on Apple silicon and Apple's command line tools. The looks are those of macOS 26.

Rust:

```sh
cd rs && cargo build --release
sh ../tools/mac/stamp.sh target/release/nacoo
sh ../tools/app/bundle.sh target/release/nacoo rs        # target/release/rs/nacoo.app
```

nax, with [nax](https://github.com/naxlang/nax) and [cpui-x](https://github.com/weiwenhao/cpui-x) in `../cpui-x` beside this folder:

```sh
sh native/build.sh
cd nax && npkg sync && nax build --ldflags "-s -no_exported_symbols $(printf -- '-framework %s ' AppKit QuartzCore CoreText ImageIO \
  UniformTypeIdentifiers Carbon CoreAudio ApplicationServices ServiceManagement IOKit Quartz QuickLookThumbnailing) -lcompression" -o ../build_nacoo main.x
sh ../tools/mac/stamp.sh ../build_nacoo
sh ../tools/app/bundle.sh ../build_nacoo nax             # nax/nacoo.app beside it
```

`python3 tools/theme.py <folder of Tinycast's sources>` holds colors, icons and measures against the model.

Licensed under the GNU Affero General Public License v3.0, like Tinycast. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
