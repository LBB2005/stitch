#!/bin/zsh
# Builds a copy of Stitch to give to other people: Release, signed with your Developer ID, notarized by Apple
# and stapled, so it opens on any Mac without a Gatekeeper warning. The result is build/release/Stitch.dmg
# (Stitch.app, an Applications shortcut, LICENSE and THIRD_PARTY_NOTICES.md), itself signed, notarized and
# stapled. The download page links to releases/latest/download/Stitch.dmg, so keep that file name.
#
# Once, store your notarization password in the Keychain (notarytool asks for an app-specific password from
# appleid.apple.com; type it yourself):
#   xcrun notarytool store-credentials stitch-notary --apple-id <your Apple ID> --team-id <TEAMID>
#
# Usage: scripts/release.sh "Developer ID Application: Your Name (TEAMID)"
#        scripts/release.sh - --no-notarize     (ad-hoc, not notarized: to check the build and the DMG)
# STITCH_NOTARY_PROFILE names another stored profile (default stitch-notary).
set -euo pipefail
cd "${0:A:h}/.."
identity=${1:?'usage: scripts/release.sh "Developer ID Application: Your Name (TEAMID)" [--no-notarize]'}
notarize=1
[[ "${2:-}" == "--no-notarize" ]] && notarize=0
if (( notarize )) && [[ "$identity" != "Developer ID Application:"* ]]; then
  echo "Notarizing needs a Developer ID Application certificate (or pass --no-notarize)." >&2
  exit 1
fi
profile=${STITCH_NOTARY_PROFILE:-stitch-notary}

scripts/build-mupdf.sh
xcodegen generate >/dev/null
# A secure timestamp is required for notarization; ad-hoc signatures can't carry one.
sign=(CODE_SIGN_IDENTITY="$identity")
[[ "$identity" != "-" ]] && sign+=(OTHER_CODE_SIGN_FLAGS=--timestamp)
xcodebuild -scheme Stitch -configuration Release -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData build "${sign[@]}" | grep -E "error:|BUILD (SUCCEEDED|FAILED)"

app=build/DerivedData/Build/Products/Release/Stitch.app
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
codesign --verify --strict --deep "$app"
# Read codesign's output first: with pipefail, grep -q closing the pipe early would count as a failure.
sig=$(codesign -dvv "$app" 2>&1 || true)
ents=$(codesign -d --entitlements - "$app" 2>/dev/null || true)
if [[ "$sig" != *runtime* || "$ents" == *get-task-allow* ]]; then
  echo "error: $app is not hardened (runtime off or get-task-allow present)" >&2
  exit 1
fi

out=build/release
rm -rf "$out"
mkdir -p "$out"
if (( notarize )); then
  echo "Sending to Apple for notarization (a few minutes)…"
  ditto -c -k --keepParent "$app" "$out/notarize.zip"
  xcrun notarytool submit "$out/notarize.zip" --keychain-profile "$profile" --wait
  rm "$out/notarize.zip"
  xcrun stapler staple "$app"
  spctl --assess --type execute -vv "$app"
fi

stage="$out/Stitch"
mkdir -p "$stage"
ditto "$app" "$stage/Stitch.app"
ln -s /Applications "$stage/Applications"
cp LICENSE THIRD_PARTY_NOTICES.md "$stage/"
dmg="$out/Stitch.dmg"
hdiutil create -quiet -volname "Stitch $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg"
rm -rf "$stage"
if [[ "$identity" != "-" ]]; then
  codesign --sign "$identity" --timestamp "$dmg"
fi
if (( notarize )); then
  echo "Sending the disk image to Apple for notarization…"
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature -vv "$dmg"
fi
echo "Ready: $dmg (Stitch $version)$( (( notarize )) || echo ', not notarized')"
