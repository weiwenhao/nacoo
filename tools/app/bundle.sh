#!/bin/sh
# bundle.sh <program> <nax|rs>: makes <program>'s nacoo.app beside it, in a folder of that name. The two have different identifiers:
# macOS gives permissions, hotkeys and the login item to an identifier.
# NACOO_SIGN is the name or hash of a certificate to sign it with (`security find-identity -v -p codesigning`). Without one macOS
# takes every build for another program, and what the last one was allowed, such as Accessibility, does not hold for the next.
# nacoo.icns comes from `actool nacoo.icon --compile <dir> --app-icon nacoo --platform macosx
# --minimum-deployment-target 14.0 --output-partial-info-plist <file>`.
set -e
at=$(cd "$(dirname "$0")" && pwd)
app=$(dirname "$1")/$2/nacoo.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$1" "$app/Contents/MacOS/nacoo"
cp "$at/nacoo.icns" "$at/../../LICENSE" "$at/../../NOTICE" "$app/Contents/Resources/"
sed "s/dev.nacoo.NAME/dev.nacoo.$2/" "$at/Info.plist" > "$app/Contents/Info.plist"
sh "$at/../mac/stamp.sh" "$app/Contents/MacOS/nacoo"
codesign -f -s "${NACOO_SIGN:--}" "$app" 2>/dev/null
echo "$app"
