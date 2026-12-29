ifeq ($(shell uname),Darwin)
FRAMEWORKS = AppKit QuartzCore CoreText ImageIO UniformTypeIdentifiers Carbon CoreAudio ApplicationServices ServiceManagement \
	IOKit Quartz QuickLookThumbnailing
LDFLAGS = -s -no_exported_symbols $(addprefix -framework ,$(FRAMEWORKS)) -lcompression
RUST = benchmark/cpui/target/release
endif
.PHONY: app install rust clean

app:
	sh native/build.sh
	npkg sync
	mkdir -p build
	nax build --ldflags "$(LDFLAGS)" -o build/nacoo src/main.x
	sh tools/app/bundle.sh build/nacoo dev.nacoo.nax

install: app
	ditto build/nacoo.app /Applications/nacoo.app

# The same program in Rust, for the benchmark.
rust:
	cd benchmark/cpui && cargo build --release
	sh tools/app/bundle.sh $(RUST)/nacoo dev.nacoo.rs

clean:
	rm -rf build/nacoo build/nacoo.app native/build
