#!/bin/sh
# stamp.sh <program>: says that it was made with the system's current SDK, or AppKit gives its windows the shape they had before
v=$(sw_vers -productVersion | cut -d. -f1); [ "$v" -ge 26 ] || exit 0
vtool -set-build-version macos 14.0 26.0 -replace -output "$1.stamped" "$1" 2>/dev/null && mv "$1.stamped" "$1" && codesign -f -s - "$1" 2>/dev/null
