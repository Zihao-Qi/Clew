#!/usr/bin/env bash
# Signs the app release-build.sh made with the "Clew Local Development" identity, the one
# install-local.sh uses too, so an update opens the same data (macOS ties the sandbox
# container to the signature). The key is in a keychain of its own for the length of this
# script. release-verify.sh checks the result.
#   P12=<base64> P12_PASSWORD=... scripts/release-sign.sh <unsigned zip> <signed zip>
set -euo pipefail

UNSIGNED="${1:?usage: release-sign.sh <unsigned zip> <signed zip>}"
SIGNED="${2:?usage: release-sign.sh <unsigned zip> <signed zip>}"
IDENTITY_NAME="Clew Local Development"
# It has macOS trust the certificate, for every user: never on someone's own Mac.
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "release-sign.sh runs on GitHub only" >&2; exit 1; }
[[ -n "${P12:-}" && -n "${P12_PASSWORD:-}" ]] || { echo "no signing key: are the release environment's secrets set?" >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"

WORK="$(mktemp -d)"
KEYCHAIN="${WORK}/signing.keychain-db"
cleanup() { security delete-keychain "${KEYCHAIN}" 2>/dev/null || true; rm -rf "${WORK}"; }
trap cleanup EXIT

KEYCHAIN_PASSWORD="$(uuidgen)"
security create-keychain -p "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}"
security set-keychain-settings -lut 600 "${KEYCHAIN}"
security unlock-keychain -p "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}"
printf '%s' "${P12}" | base64 --decode > "${WORK}/identity.p12"
security import "${WORK}/identity.p12" -k "${KEYCHAIN}" -P "${P12_PASSWORD}" -T /usr/bin/codesign
rm -f "${WORK}/identity.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}" >/dev/null
# codesign finds the identity only in a keychain on the search list, and signs with a
# self-signed certificate only once it is trusted. (delete-keychain takes it off the list.)
security list-keychains -d user -s "${KEYCHAIN}" $(security list-keychains -d user | tr -d '"')
security find-certificate -c "${IDENTITY_NAME}" -p "${KEYCHAIN}" > "${WORK}/identity.pem"
sudo security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain "${WORK}/identity.pem"

ditto -x -k "${UNSIGNED}" "${WORK}/app"
APP="${WORK}/app/Clew.app"
# Exactly the app's own permissions: Xcode adds get-task-allow, which lets other programs
# read Clew's memory (up to 1.19.0 it was in the releases). Rewritten without the comments,
# which the system's reader of entitlements doesn't take.
plutil -convert xml1 -o "${WORK}/entitlements.plist" App/Clew/Clew.entitlements
sign() { codesign --force --timestamp=none --keychain "${KEYCHAIN}" --sign "${IDENTITY_NAME}" "$@"; }
# From the inside out: the app's seal covers what is in it.
while IFS= read -r -d '' bundle; do sign "${bundle}"; done \
  < <(find "${APP}/Contents" -depth -name '*.bundle' -print0)
sign --options runtime --entitlements "${WORK}/entitlements.plist" "${APP}"

mkdir -p "$(dirname "${SIGNED}")"
rm -f "${SIGNED}"
ditto -c -k --keepParent "${APP}" "${SIGNED}"
