#!/bin/sh
# release.sh <Nacoo.app>: makes Nacoo-<version>-arm64.dmg beside the app, signed and notarized, so that it opens on any Mac.
# It needs, once:
# - a "Developer ID Application" certificate in the keychain;
# - the login of Apple's notary service, kept in the keychain as "nacoo". The key is made in App Store Connect, under Users and
#   Access -> Integrations; the role Developer is enough:
#   xcrun notarytool store-credentials nacoo --key <file.p8> --key-id <id> --issuer <id>
set -e
at=$(cd "$(dirname "$0")" && pwd)
app=$1
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg=$(dirname "$app")/Nacoo-$version-arm64.dmg
sign=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
[ -n "$sign" ] || { echo "no Developer ID Application certificate in the keychain" >&2; exit 1; }

id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
codesign -f -s "$sign" --options runtime --timestamp -i "$id.FileIndexHelper" "$app/Contents/Helpers/FileIndexHelper"
codesign -f -s "$sign" --options runtime --timestamp --entitlements "$at/release.entitlements" "$app"

disk=$(mktemp -d)
chmod 755 "$disk"
trap 'rm -rf "$disk"' EXIT
ditto "$app" "$disk/Nacoo.app"
ln -s /Applications "$disk/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname Nacoo -srcfolder "$disk" -format ULMO "$dmg"
codesign -s "$sign" --timestamp "$dmg"

xcrun notarytool submit "$dmg" --keychain-profile nacoo --wait
xcrun stapler staple -q "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
echo "$dmg"
