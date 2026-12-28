#!/bin/sh
# build.sh: libnk.a for this Mac, which the nax version links; the Rust version compiles the same files in its build script.
set -e
cd "$(dirname "$0")"
mkdir -p build
for f in *.m; do
    o=build/${f%.m}.o
    [ $o -nt $f ] && [ $o -nt nk.h ] && [ $o -nt nk_in.h ] && [ -z "$(find ../data -type f -newer $o | head -1)" ] && continue
    clang -c -O2 -fobjc-arc -mmacosx-version-min=14.0 -Wall -Wno-unguarded-availability-new -o build/${f%.m}.o $f
done
rm -f build/libnk.a
ar rcs build/libnk.a $(for f in *.m; do echo build/${f%.m}.o; done)
# nax links only what is inside the package.
mkdir -p ../nax/lib
cp build/libnk.a ../nax/lib/
