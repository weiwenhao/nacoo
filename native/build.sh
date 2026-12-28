#!/bin/sh
# Compiles the system layer to build/libmac.a. The Rust version compiles the same files in its build script.
set -e
cd "$(dirname "$0")"
mkdir -p build
for f in *.m; do
    o=build/${f%.m}.o
    [ $o -nt $f ] && [ $o -nt mac.h ] && [ $o -nt mac_in.h ] && [ -z "$(find ../data -type f -newer $o | head -1)" ] && continue
    clang -c -O2 -fobjc-arc -mmacosx-version-min=14.0 -Wall -Wno-unguarded-availability-new -o $o $f
done
rm -f build/libmac.a
ar rcs build/libmac.a $(for f in *.m; do echo build/${f%.m}.o; done)
