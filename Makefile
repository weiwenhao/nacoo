ifeq ($(shell uname),Darwin)
FRAMEWORKS = AppKit QuartzCore CoreText ImageIO UniformTypeIdentifiers Carbon CoreAudio ApplicationServices ServiceManagement \
	IOKit IOSurface Metal QuickLookThumbnailing
LDFLAGS = -s -no_exported_symbols $(addprefix -framework ,$(FRAMEWORKS)) -lcompression
RUST = benchmark/cpui/target/release
endif
.PHONY: app install release test rust clean

ifeq ($(shell uname),Darwin)
app:
	sh native/build.sh
	npkg sync
	mkdir -p build
	nax build --ldflags "$(LDFLAGS)" -o build/nacoo src/main.x
	sh tools/app/bundle.sh build/nacoo com.nacoo.app

install: app
	rm -rf /Applications/Nacoo.app
	ditto build/Nacoo.app /Applications/Nacoo.app

# A dmg for others, signed and notarized; tools/app/release.sh says what that needs.
release: app
	sh tools/app/release.sh build/Nacoo.app

# The calculator against Tinycast's own answers; no difference is what should be there. The Rust version has the same as a unit test.
test: app
	nax build --ldflags "$(LDFLAGS)" -o build/scan tests/calculator/scan.x
	build/scan
	nax build --ldflags "$(LDFLAGS)" -o build/ask tests/calculator/ask.x
	build/ask < tests/calculator/answers.tsv | diff tests/calculator/answers.tsv -
else
# The emoji, the words and the like are built into the program.
app:
	npkg sync
	mkdir -p build
	nax build -o build/data tools/data.x
	SYSTEM=linux build/data > src/mac/linux_data.x
	nax build --ldflags "-s" -o build/nacoo src/main.x

# For one user: in ~/.local.
install: app
	sh tools/app/install.sh build/nacoo

.PHONY: uninstall
uninstall:
	sh tools/app/install.sh

test:
	bash tests/linux/test.sh
endif

# For Windows, from any system; ARCH=amd64 for the other processor.
ARCH = arm64
.PHONY: windows
windows:
	npkg sync
	mkdir -p build
	nax build -o build/data tools/data.x
	SYSTEM=windows build/data > src/mac/windows_data.x
	nax build --target windows_$(ARCH) --ldflags "-s --subsystem windows" -o build/nacoo.exe src/main.x

# The same program in Rust, for the benchmark.
rust:
	cd benchmark/cpui && cargo build --release
	sh tools/app/bundle.sh $(RUST)/nacoo com.nacoo.rs

clean:
	rm -rf build/nacoo build/Nacoo.app native/build
