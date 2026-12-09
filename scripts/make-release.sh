#!/bin/bash
# Builds, signs with Developer ID, notarizes and staples build/Bridgy-<version>.dmg.
#
# One-time setup: store notary credentials in the keychain under the profile name below:
#   xcrun notarytool store-credentials bridgy-notary --apple-id <Apple ID> --team-id <Team ID>
# (asks for an app-specific password from appleid.apple.com)
#
# Usage: BRIDGY_SIGN_IDENTITY="<SHA-1 or name of Developer ID Application>" scripts/make-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

: "${BRIDGY_SIGN_IDENTITY:?set BRIDGY_SIGN_IDENTITY to your Developer ID Application identity}"
PROFILE="${BRIDGY_NOTARY_PROFILE:-bridgy-notary}"

scripts/make-app.sh
APP="build/Bridgy.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Bridgy-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Bridgy $VERSION" -srcfolder "$STAGE" -format UDZO -ov "$DMG" >/dev/null
codesign --force --timestamp --sign "$BRIDGY_SIGN_IDENTITY" "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "$DMG"
