#!/usr/bin/env bash
# Builds the macOS app (universal, Release), ad-hoc signs it and packages a DMG.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild build -project ASO.xcodeproj -scheme ASOMac -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath build/mac \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= 2>&1 | grep -E "error:|\*\* BUILD|ARCHIVE"
APP=build/mac/Build/Products/Release/ASO.app
test -d "$APP"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
lipo -info "$APP/Contents/MacOS/ASO"
mkdir -p dist dmg-root
rm -rf dmg-root/* dist/ASO.dmg
cp -R "$APP" dmg-root/
ln -s /Applications dmg-root/Applications
# hdiutil sometimes fails with "Resource temporarily unavailable" on hosted runners; retry.
for attempt in 1 2 3 4; do
  if hdiutil create -volname "ASO" -srcfolder dmg-root -ov -format UDZO dist/ASO.dmg && hdiutil verify dist/ASO.dmg; then
    break
  fi
  [ "$attempt" = 4 ] && { echo "hdiutil failed after $attempt attempts"; exit 1; }
  echo "hdiutil attempt $attempt failed; retrying"
  sleep $((attempt * 5))
done
ls -lh dist/ASO.dmg
