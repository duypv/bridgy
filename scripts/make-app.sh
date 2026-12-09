#!/bin/bash
# Builds build/Bridgy.app from the Swift package.
# With BRIDGY_SIGN_IDENTITY set (a Developer ID Application identity: name or SHA-1),
# signs for distribution: hardened runtime, secure timestamp, entitlements.
# Without it, signs ad-hoc for this Mac only.
# BRIDGY_VERSION (e.g. 0.2.0) and BRIDGY_BUILD (an increasing integer) set the version.
set -euo pipefail
cd "$(dirname "$0")/.."

# Universal: runs natively on Apple silicon and Intel Macs.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}" --product Bridgy
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"
APP="build/Bridgy.app"
VERSION="${BRIDGY_VERSION:-0.1.0}"
BUILD="${BRIDGY_BUILD:-1}"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "bad version: $VERSION" >&2; exit 1; }
[[ "$BUILD" =~ ^[0-9]+$ ]] || { echo "bad build number: $BUILD" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/Bridgy" "$APP/Contents/MacOS/Bridgy"
# Remove debug symbols: they carry absolute build paths (home folder, user name).
strip -S "$APP/Contents/MacOS/Bridgy"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>vn.hanphuc.bridgy</string>
    <key>CFBundleName</key><string>Bridgy</string>
    <key>CFBundleExecutable</key><string>Bridgy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
if [ -n "${BRIDGY_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp \
        --entitlements scripts/Bridgy.entitlements \
        --sign "$BRIDGY_SIGN_IDENTITY" "$APP"
else
    codesign -s - --force "$APP"
fi
codesign --verify --strict "$APP"
[ "$(lipo -archs "$APP/Contents/MacOS/Bridgy")" = "x86_64 arm64" ] || { echo "not universal" >&2; exit 1; }
echo "$APP"
