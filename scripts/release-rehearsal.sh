#!/usr/bin/env bash
# What a pull request runs instead of a release: the real signing script with a throwaway
# key, then bad samples that release-verify.sh must reject. Each is shown twice: rejected,
# and let through once the check meant for it is taken out (AGENTS.md rule 1).
#   scripts/release-rehearsal.sh <version> <unsigned zip>
set -euo pipefail

VERSION="${1:?usage: release-rehearsal.sh <version> <unsigned zip>}"
UNSIGNED="$(cd "$(dirname "${2:?usage: release-rehearsal.sh <version> <unsigned zip>}")" && pwd)/$(basename "$2")"
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "release-rehearsal.sh runs on GitHub only" >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
FAILED=0
report() { if [[ "$2" == ok ]]; then echo "PASS $1"; else echo "FAIL $1"; FAILED=1; fi; }

# A key of the same name as Clew's, made now and gone with this machine.
cat > "${WORK}/openssl.cnf" <<'CNF'
[req]
distinguished_name = name
x509_extensions = codesign
prompt = no
[name]
CN = Clew Local Development
[codesign]
basicConstraints = critical,CA:true
keyUsage = critical,digitalSignature,keyCertSign
extendedKeyUsage = codeSigning
CNF
/usr/bin/openssl req -newkey rsa:2048 -nodes -x509 -days 2 -sha256 -config "${WORK}/openssl.cnf" \
  -keyout "${WORK}/key.pem" -out "${WORK}/cert.pem" 2>/dev/null
P12_PASSWORD="$(uuidgen)"
/usr/bin/openssl pkcs12 -export -name "Clew Local Development" -inkey "${WORK}/key.pem" -in "${WORK}/cert.pem" \
  -out "${WORK}/identity.p12" -passout "pass:${P12_PASSWORD}"
P12="$(base64 < "${WORK}/identity.p12" | tr -d '\n')"
export P12 P12_PASSWORD
LEAF="$(/usr/bin/openssl x509 -in "${WORK}/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' | tr 'A-F' 'a-f')"

GOOD="${WORK}/good.zip"
scripts/release-sign.sh "${UNSIGNED}" "${GOOD}"
if scripts/release-verify.sh "${GOOD}" "${VERSION}" "${LEAF}"; then report "a good release passes" ok; else report "a good release passes" no; fi

# rejects <what> <check> <script> <arguments...>
rejects() {
  local what="$1" check="$2" script="$3"
  shift 3
  if "${script}" "$@" >/dev/null 2>"${WORK}/why"; then report "rejected: ${what}" no; else report "rejected: ${what} ($(tail -1 "${WORK}/why"))" ok; fi
  sed "/# check: ${check}\$/d" "${script}" > "${WORK}/without.sh"
  if cmp -s "${script}" "${WORK}/without.sh"; then report "there is a check named ${check}" no; return; fi
  if bash "${WORK}/without.sh" "$@" >/dev/null 2>"${WORK}/why"; then report "  only by the ${check} check" ok
  else report "  only by the ${check} check ($(tail -1 "${WORK}/why"))" no; fi
}
VERIFY=scripts/release-verify.sh
# signed_with <zip> <sed expression>: signed by a release-sign.sh changed that way.
signed_with() {
  sed "$2" scripts/release-sign.sh > "${WORK}/sign.sh"
  cmp -s scripts/release-sign.sh "${WORK}/sign.sh" && { report "a changed signer for $(basename "$1")" no; exit 1; }
  bash "${WORK}/sign.sh" "${UNSIGNED}" "$1" >/dev/null
}

# Another certificate of the same name; then one that says it is Clew's own, which only the
# signature itself gives away.
if "${VERIFY}" "${GOOD}" "${VERSION}" >/dev/null 2>&1; then report "rejected: another certificate" no; else report "rejected: another certificate" ok; fi
OURS="$(sed -n 's/^LEAF="${3:-\([0-9a-f]\{40\}\)}"$/\1/p' "${VERIFY}")"
signed_with "${WORK}/forged.zip" "s|^sign --options runtime |sign --requirements '=designated => identifier \"io.github.zihao-qi.clew\" and certificate leaf = H\"${OURS}\"' --options runtime |"
rejects "another certificate that claims to be Clew's" signature "${VERIFY}" "${WORK}/forged.zip" "${VERSION}"

ditto -x -k "${GOOD}" "${WORK}/altered"
printf 'x' >> "${WORK}/altered/Clew.app/Contents/Resources/Assets.car"
ditto -c -k --keepParent "${WORK}/altered/Clew.app" "${WORK}/altered.zip"
rejects "a file changed after signing" signature "${VERIFY}" "${WORK}/altered.zip" "${VERSION}" "${LEAF}"

ditto -x -k "${GOOD}" "${WORK}/more"
echo hello > "${WORK}/more/Read me.txt"
ditto -c -k "${WORK}/more" "${WORK}/more.zip"
rejects "a second file beside the app" contents "${VERIFY}" "${WORK}/more.zip" "${VERSION}" "${LEAF}"

plutil -convert xml1 -o "${WORK}/no-sandbox.plist" App/Clew/Clew.entitlements
/usr/libexec/PlistBuddy -c 'Delete :com.apple.security.app-sandbox' "${WORK}/no-sandbox.plist"
signed_with "${WORK}/no-sandbox.zip" "s|App/Clew/Clew.entitlements\$|${WORK}/no-sandbox.plist|"
rejects "no sandbox" entitlements "${VERIFY}" "${WORK}/no-sandbox.zip" "${VERSION}" "${LEAF}"

plutil -convert xml1 -o "${WORK}/debug.plist" App/Clew/Clew.entitlements
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.get-task-allow bool true' "${WORK}/debug.plist"
signed_with "${WORK}/debug.zip" "s|App/Clew/Clew.entitlements\$|${WORK}/debug.plist|"
rejects "open to debuggers" entitlements "${VERIFY}" "${WORK}/debug.zip" "${VERSION}" "${LEAF}"

signed_with "${WORK}/no-runtime.zip" 's/ --options runtime / /'
rejects "no hardened runtime" runtime "${VERIFY}" "${WORK}/no-runtime.zip" "${VERSION}" "${LEAF}"

# Only the Intel part without it: a look at this machine's own part misses that.
ditto -x -k "${GOOD}" "${WORK}/mixed"
ditto -x -k "${WORK}/no-runtime.zip" "${WORK}/no-runtime"
MAIN=Clew.app/Contents/MacOS/Clew
lipo "${WORK}/mixed/${MAIN}" -thin arm64 -output "${WORK}/good-arm64"
lipo "${WORK}/no-runtime/${MAIN}" -thin x86_64 -output "${WORK}/bad-x86_64"
lipo -create "${WORK}/bad-x86_64" "${WORK}/good-arm64" -output "${WORK}/mixed-main"
cat "${WORK}/mixed-main" > "${WORK}/mixed/${MAIN}"
ditto -c -k --keepParent "${WORK}/mixed/Clew.app" "${WORK}/mixed.zip"
rejects "no hardened runtime on Intel" runtime "${VERIFY}" "${WORK}/mixed.zip" "${VERSION}" "${LEAF}"

signed_with "${WORK}/any.zip" "s|^sign --options runtime |sign --requirements '=designated => identifier \"io.github.zihao-qi.clew\"' --options runtime |"
rejects "anyone's app could pass for the next version" requirement "${VERIFY}" "${WORK}/any.zip" "${VERSION}" "${LEAF}"

ditto -x -k "${UNSIGNED}" "${WORK}/thin"
lipo "${WORK}/thin/Clew.app/Contents/MacOS/Clew" -thin arm64 -output "${WORK}/arm64"
cat "${WORK}/arm64" > "${WORK}/thin/Clew.app/Contents/MacOS/Clew"
ditto -c -k --keepParent "${WORK}/thin/Clew.app" "${WORK}/thin-unsigned.zip"
scripts/release-sign.sh "${WORK}/thin-unsigned.zip" "${WORK}/thin.zip" >/dev/null
rejects "for Apple silicon only" architectures "${VERIFY}" "${WORK}/thin.zip" "${VERSION}" "${LEAF}"

rejects "another version" version "${VERIFY}" "${GOOD}" 0.0.1 "${LEAF}"

# The tag. A pull request's own commit is not on main yet.
if scripts/release-tag.sh "v${VERSION}" origin/main; then report "a tag on main passes" ok; else report "a tag on main passes" no; fi
rejects "a tag on a commit that isn't on main" main scripts/release-tag.sh "v${VERSION}" HEAD
rejects "a tag that names no version" name scripts/release-tag.sh "v${VERSION}-test" origin/main

KEYCHAINS="$(security list-keychains -d user)"
if [[ "${KEYCHAINS}" == *signing.keychain-db* ]]; then report "the key's keychain is gone" no; else report "the key's keychain is gone" ok; fi
exit "${FAILED}"
