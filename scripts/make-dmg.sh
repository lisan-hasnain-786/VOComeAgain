#!/bin/bash
# Run by the "Make DMG" scheme. Writes dist/VOComeAgain.dmg.
#
# For a DMG that opens with no warning, add these to Config/Local.xcconfig:
#   DMG_IDENTITY = Developer ID Application: Your Name (TEAMID)
#   NOTARY_PROFILE = name given to: xcrun notarytool store-credentials
# Without them the app is ad hoc signed and macOS blocks its first launch.
set -euo pipefail
NAME="VOComeAgain"
IDENTITY="${DMG_IDENTITY:--}"
# Work outside iCloud Drive, which adds attributes that break signatures.
WORK="$(mktemp -d /private/tmp/vocomeagain.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/dmg"
ditto --noextattr --norsrc "$BUILT_PRODUCTS_DIR/$NAME.app" "$WORK/dmg/$NAME.app"
STAMP=--timestamp=none
[ "$IDENTITY" = "-" ] || STAMP=--timestamp
codesign --force --options runtime $STAMP --entitlements "$SRCROOT/Config/VOComeAgain.entitlements" \
  --sign "$IDENTITY" "$WORK/dmg/$NAME.app"
codesign --verify --deep --strict "$WORK/dmg/$NAME.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -volname "$NAME" -srcfolder "$WORK/dmg" -ov -format UDZO "$WORK/$NAME.dmg"
if [ "$IDENTITY" != "-" ]; then
  codesign --sign "$IDENTITY" --timestamp "$WORK/$NAME.dmg"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$WORK/$NAME.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$WORK/$NAME.dmg"
    spctl --assess --type open --context context:primary-signature --verbose "$WORK/$NAME.dmg"
  fi
fi
mkdir -p "$SRCROOT/dist"
cp "$WORK/$NAME.dmg" "$SRCROOT/dist/$NAME.dmg"
