#!/usr/bin/env bash
# Is this zip a Clew release? Signed by Clew's own certificate and unchanged since, with the
# app's own permissions and no others, for both kinds of Mac. Nothing is published before
# this passes.
#   scripts/release-verify.sh <zip> <version> [certificate SHA-1]
# Each check is one line ending in "# check: <name>": release-rehearsal.sh takes them out
# one at a time to show that each is what stops its bad sample.
set -euo pipefail

ZIP="${1:?usage: release-verify.sh <zip> <version> [certificate SHA-1]}"
VERSION="${2:?usage: release-verify.sh <zip> <version> [certificate SHA-1]}"
# Another certificate, even of the same name, and macOS keeps Clew from its own data.
LEAF="${3:-971de9ef037882a2ce7dc9ed982ae64ad6f50ce9}"
cd "$(git rev-parse --show-toplevel)"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
reject() { echo "not a Clew release: $1" >&2; exit 1; }

ditto -x -k "${ZIP}" "${WORK}/zip" || reject "the zip can't be read"
APP="${WORK}/zip/Clew.app"
REQUIREMENT="identifier \"io.github.zihao-qi.clew\" and certificate leaf = H\"${LEAF}\""
# codesign shows only the part for this machine's processor unless told which, and each part
# has a signature of its own. (`&&`: set -e is off inside a function called with `||`.)
ARCHS="$(lipo -archs "${APP}/Contents/MacOS/Clew")"
each_part() { local arch; for arch in ${ARCHS}; do "$1" "${arch}" || return 1; done; }
has_our_requirement() { [[ "$(codesign -d -a "$1" -r- "${APP}" 2>/dev/null)" == "designated => ${REQUIREMENT}" ]]; }
has_runtime() { [[ "$(codesign -d -a "$1" --verbose=2 "${APP}" 2>&1)" =~ flags=0x[0-9a-f]+\([a-z,-]*runtime ]]; }
has_our_entitlements() {
  codesign -d -a "$1" --entitlements - --xml "${APP}" 2>/dev/null > "${WORK}/entitlements.plist" &&
  python3 -I - "${WORK}/entitlements.plist" App/Clew/Clew.entitlements <<'PY'
import plistlib, sys
have, want = (plistlib.loads(open(p, "rb").read().rstrip(b"\0") or b"<plist><dict/></plist>") for p in sys.argv[1:])
for key in sorted(have.keys() | want.keys()):
    if have.get(key) != want.get(key): print(f"  {key}: {have.get(key)}, not {want.get(key)}", file=sys.stderr)
sys.exit(plistlib.dumps(have) != plistlib.dumps(want))   # as bytes: 1 is not true
PY
}
[[ "$(ls -A "${WORK}/zip")" == Clew.app ]] || reject "there is more in it than Clew.app"  # check: contents
[[ "${ARCHS}" == "x86_64 arm64" ]] || reject "not for both Intel and Apple silicon"  # check: architectures
codesign --verify --deep --strict -R="${REQUIREMENT}" "${APP}" || reject "not signed by Clew's certificate, or changed since"  # check: signature
each_part has_our_requirement || reject "the next version would not be taken for the same app"  # check: requirement
each_part has_our_entitlements || reject "its permissions are not App/Clew/Clew.entitlements"  # check: entitlements
each_part has_runtime || reject "no hardened runtime"  # check: runtime
[[ "$(plutil -extract CFBundleShortVersionString raw "${APP}/Contents/Info.plist")" == "${VERSION}" ]] || reject "its version is not ${VERSION}"  # check: version
echo "a Clew ${VERSION} release: $(shasum -a 256 "${ZIP}" | cut -d' ' -f1)"
