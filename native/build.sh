#!/bin/sh
# Compiles the system layer to build/libmac.a, and build/FileIndexHelper, the process that reads the disk for file search. The Rust version
# compiles the system layer in its build script. build.sh helper: only that process, which tools/app/bundle.sh puts in the app.
set -e
cd "$(dirname "$0")"
mkdir -p build
FLAGS="-O2 -fobjc-arc -mmacosx-version-min=14.0 -Wall -Wno-unguarded-availability-new"
at=build/FileIndexHelper
new=
for f in helper/main.m index.m fold.m index.h mac.h mac_in.h; do [ $at -nt $f ] || new=1; done
[ -z "$new" ] || clang $FLAGS -Wl,-dead_strip -Wl,-x -framework Foundation -framework CoreServices -framework UniformTypeIdentifiers \
    -o $at helper/main.m index.m fold.m
[ "$1" != helper ] || exit 0
for f in *.m; do
    o=build/${f%.m}.o
    [ $o -nt $f ] && [ $o -nt mac.h ] && [ $o -nt mac_in.h ] && [ $o -nt index.h ] && [ -z "$(find ../data -type f -newer $o | head -1)" ] && continue
    clang -c $FLAGS -o $o $f
done
rm -f build/libmac.a
ar rcs build/libmac.a $(for f in *.m; do echo build/${f%.m}.o; done)
