# nacoo

A launcher for macOS, in nax with [cpui-x](https://github.com/weiwenhao/cpui-x). See [docs/design.md](docs/design.md) for what is
there. The same program in Rust with cpui, to the same pixels, is in [benchmark/cpui](benchmark/cpui), to compare the two:
[benchmark](benchmark) has the numbers.

## Build

It needs macOS 14 on Apple silicon and Apple's command line tools. The looks are those of macOS 26.

With [nax](https://github.com/naxlang/nax) and [cpui-x](https://github.com/weiwenhao/cpui-x) in `../cpui-x` beside this folder:

```sh
sh native/build.sh
cd nax && npkg sync && nax build --ldflags "-s -no_exported_symbols $(printf -- '-framework %s ' AppKit QuartzCore CoreText ImageIO \
  UniformTypeIdentifiers Carbon CoreAudio ApplicationServices ServiceManagement IOKit Quartz QuickLookThumbnailing) -lcompression" -o ../build_nacoo main.x
sh ../tools/mac/stamp.sh ../build_nacoo
sh ../tools/app/bundle.sh ../build_nacoo nax             # nax/nacoo.app beside it
```

The Rust version, for the benchmark:

```sh
cd benchmark/cpui && cargo build --release
sh ../../tools/mac/stamp.sh target/release/nacoo
sh ../../tools/app/bundle.sh target/release/nacoo rs     # target/release/rs/nacoo.app
```

macOS takes each build for another program unless a certificate signs it, and asks for Accessibility again; with
`NACOO_SIGN=<certificate>` before `bundle.sh` it holds. `security find-identity -v -p codesigning` lists yours.

`python3 tools/theme.py <folder of Tinycast's sources>` holds colors, icons and measures against the model.

Licensed under the Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
