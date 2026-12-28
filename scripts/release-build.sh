#!/usr/bin/env bash
# Builds Clew for a release: a universal app, signed ad hoc (no key). The release workflow
# hands the zip to release-sign.sh, in a job of its own, so nothing that builds the app
# can reach the signing key (ARCHITECTURE §15).
#   scripts/release-build.sh <version> [output-dir]   # Clew-<version>-unsigned.zip
set -euo pipefail

VERSION="${1:?usage: release-build.sh <version> [output-dir]}"
OUT_DIR="${2:-dist}"
DERIVED_DATA="${CLEW_DERIVED_DATA_PATH:-$(mktemp -d)}"
cd "$(git rev-parse --show-toplevel)"

# The tag and the app must agree. The cask follows once the release is out (release-cask.sh).
grep -Eq "^ +MARKETING_VERSION: ${VERSION//./\\.}$" project.yml || { echo "project.yml MARKETING_VERSION is not ${VERSION}" >&2; exit 1; }

xcodegen generate
xcodebuild \
  -project Clew.xcodeproj \
  -scheme Clew \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "${DERIVED_DATA}" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- \
  build

mkdir -p "${OUT_DIR}"
ZIP="${OUT_DIR}/Clew-${VERSION}-unsigned.zip"
rm -f "${ZIP}"
ditto -c -k --keepParent "${DERIVED_DATA}/Build/Products/Release/Clew.app" "${ZIP}"
