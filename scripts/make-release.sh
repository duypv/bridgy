#!/bin/bash
# Builds, signs with Developer ID, notarizes and staples build/Bridgy-<version>.dmg.
#
# Notary credentials, either:
#   - an App Store Connect API key: BRIDGY_NOTARY_KEY (path to the .p8 file),
#     BRIDGY_NOTARY_KEY_ID and BRIDGY_NOTARY_ISSUER (used by the GitHub workflow), or
#   - a keychain profile (default name bridgy-notary), stored once with
#     xcrun notarytool store-credentials bridgy-notary --apple-id <Apple ID> --team-id <Team ID>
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

if [ -n "${BRIDGY_NOTARY_KEY:-}" ]; then
    # Pasted secrets often carry stray spaces or newlines.
    KEY_ID="$(printf '%s' "${BRIDGY_NOTARY_KEY_ID:-}" | tr -d '[:space:]')"
    ISSUER="$(printf '%s' "${BRIDGY_NOTARY_ISSUER:-}" | tr -d '[:space:]')"
    [[ "$KEY_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "BRIDGY_NOTARY_KEY_ID is not a 10-character key ID" >&2; exit 1; }
    AUTH=(--key "$BRIDGY_NOTARY_KEY" --key-id "$KEY_ID")
    # Team keys need the issuer ID; individual keys have none.
    if [ -n "$ISSUER" ]; then
        [[ "$ISSUER" =~ ^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$ ]] \
            || { echo "BRIDGY_NOTARY_ISSUER is not a UUID (Issuer ID looks like 69a6de70-...-...)" >&2; exit 1; }
        AUTH+=(--issuer "$ISSUER")
    fi
else
    AUTH=(--keychain-profile "$PROFILE")
fi
xcrun notarytool submit "$DMG" "${AUTH[@]}" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "$DMG"
