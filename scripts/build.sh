#!/bin/zsh
# Regenerates the project and builds the Debug app. Extra arguments go to xcodebuild, such as
# CODE_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" to sign with your own certificate.
set -o pipefail
cd "${0:A:h}/.."
scripts/build-mupdf.sh || exit 1
xcodegen generate >/dev/null || exit 1
xcodebuild -scheme Stitch -destination 'platform=macOS' -derivedDataPath build/DerivedData build "$@" 2>&1 \
  | grep -E "error:|warning: .*\.swift|BUILD (SUCCEEDED|FAILED)" | awk '!seen[$0]++'
