#!/bin/bash
# nax.sh <file.x> [out]: builds the system layer and one program of nax/ into build_<out>, and shows only what is wrong
f=$1; o=${2:-$(basename "$f" .x)}; fw=; for k in AppKit QuartzCore CoreText ImageIO UniformTypeIdentifiers Carbon CoreAudio ApplicationServices ServiceManagement IOKit Quartz QuickLookThumbnailing; do fw="$fw -framework $k"; done; fw="$fw -lcompression"
"$(dirname "$0")/run.sh" build "sh native/build.sh && cd nax && \$NAX_ROOT/build/nax build --ldflags '-s -no_exported_symbols$fw' -o ../build_$o $f > /tmp/nacoo_build_$o.log 2>&1; r=\$?
grep -vE '^\$' /tmp/nacoo_build_$o.log | grep -E 'error|\.x:|undefined|Undefined|ld:|_nk' | head -30; [ \$r = 0 ] && sh ../tools/mac/stamp.sh ../build_$o && ls -la ../build_$o | awk '{print \"built\",\$5,\$9}' || { tail -5 /tmp/nacoo_build_$o.log; exit \$r; }"
