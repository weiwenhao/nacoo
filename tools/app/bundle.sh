#!/bin/sh
# bundle.sh <program> <identifier>: makes Nacoo.app beside the program.
# macOS keeps permissions, shortcuts and the login item by identifier and signature. Set NACOO_SIGN to a certificate from
# `security find-identity -v -p codesigning` to keep them from one build to the next.
# nacoo.icns is made with `actool nacoo.icon --compile <dir> --app-icon nacoo --platform macosx
# --minimum-deployment-target 14.0 --output-partial-info-plist <file>`.
set -e
at=$(cd "$(dirname "$0")" && pwd)
app=$(dirname "$1")/Nacoo.app
# A folder that is there would keep the case of its old name.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$1" "$app/Contents/MacOS/nacoo"
sh "$at/../../native/build.sh" helper
cp "$at/../../native/build/FileIndexHelper" "$app/Contents/Helpers/"
cp "$at/nacoo.icns" "$at/../../LICENSE" "$at/../../NOTICE" "$app/Contents/Resources/"
sed "s/IDENTIFIER/$2/" "$at/Info.plist" > "$app/Contents/Info.plist"
sh "$at/stamp.sh" "$app/Contents/MacOS/nacoo"
codesign -f -s "${NACOO_SIGN:--}" -i "$2.FileIndexHelper" "$app/Contents/Helpers/FileIndexHelper" 2>/dev/null
codesign -f -s "${NACOO_SIGN:--}" "$app" 2>/dev/null
echo "$app"
