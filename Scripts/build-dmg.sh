#!/bin/bash
# Build a Developer ID signed My Launcher installer. Pass NOTARY_PROFILE to notarize and staple it.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.3.app/Contents/Developer}"
IDENTITY="${LAUNCHER_SIGNING_IDENTITY:-Developer ID Application: T2 Digital Solutions LLC (8HN43DU2A9)}"
DERIVED="${LAUNCHER_DERIVED_DATA:-build/DirectRelease}"
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$DERIVED" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM=8HN43DU2A9 \
    OTHER_CODE_SIGN_FLAGS=--timestamp ${1:+MARKETING_VERSION="$1"} build
APP="$DERIVED/Build/Products/Release/My Launcher.app"
./Scripts/verify-signature.sh "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="${LAUNCHER_DMG_PATH:-build/My Launcher-${VERSION}-arm64.dmg}"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/launcher-package.XXXXXX")"
ditto "$APP" "$STAGE/My Launcher.app"
ln -s /Applications "$STAGE/Applications"
diskutil image create from "$STAGE" --format UDZO --volumeName "My Launcher" "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
codesign --verify --strict "$DMG"
if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    spctl --assess --type open --context context:primary-signature "$DMG"
fi
shasum -a 256 "$DMG" > "$DMG.sha256"
echo "✓ $DMG"
