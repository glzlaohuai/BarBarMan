#!/bin/zsh
#
# Builds a Developer ID–signed, notarized BarBarMan.dmg.
#
#   scripts/release.sh                 # build + sign + DMG
#   NOTARY_PROFILE=BarBarMan scripts/release.sh   # …and notarize + staple
#
# One-time notarization setup (stores credentials in your keychain):
#   xcrun notarytool store-credentials BarBarMan --apple-id <you@example.com> --team-id HZ93M98ZY6
#
set -euo pipefail

ROOT=${0:A:h:h}
BUILD="$ROOT/build/release"
# ".noindex" keeps Spotlight — and therefore LaunchServices — from registering extra copies of
# the app. Otherwise macOS may relaunch the wrong copy (e.g. after granting Screen Recording).
ARCHIVE="$BUILD/BarBarMan.xcarchive"
EXPORT="$BUILD/export.noindex"
DERIVED="$BUILD/DerivedData.noindex"
TEAM_ID=${TEAM_ID:-HZ93M98ZY6}

rm -rf "$BUILD"
mkdir -p "$BUILD"

echo "▸ Archiving…"
xcodebuild -project "$ROOT/BarBarMan.xcodeproj" -scheme BarBarMan -configuration Release \
  -archivePath "$ARCHIVE" -destination "generic/platform=macOS" -derivedDataPath "$DERIVED" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$TEAM_ID" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" \
  archive > "$BUILD/archive.log" 2>&1 || { tail -30 "$BUILD/archive.log"; exit 1; }

[[ -d "$ARCHIVE" ]] || { echo "Archive failed"; exit 1; }

cat > "$BUILD/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict>
</plist>
EOF

echo "▸ Exporting…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
  -exportOptionsPlist "$BUILD/ExportOptions.plist" >/dev/null

APP="$EXPORT/BarBarMan.app"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "▸ Creating DMG…"
STAGE="$BUILD/dmg.noindex"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$BUILD/BarBarMan.dmg"
hdiutil create -volname "BarBarMan" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
codesign --sign "Developer ID Application" --timestamp "$DMG"
rm -rf "$STAGE"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "▸ Notarizing…"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi

echo "✓ $DMG"
