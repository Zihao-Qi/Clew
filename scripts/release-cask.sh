#!/usr/bin/env bash
# The Homebrew cask names a published release: its version and the SHA-256 of its zip, so
# brew refuses a zip that was swapped later. They change together, after the release.
#   scripts/release-cask.sh <version>        # writes both into Casks/clew.rb and prints them
#   scripts/release-cask.sh --check [cask]   # does the cask name what is published?
set -euo pipefail

usage="usage: release-cask.sh <version> | --check [cask]"
WHAT="${1:?${usage}}"
cd "$(git rev-parse --show-toplevel)"
CASK="${2:-Casks/clew.rb}"

published_sha() {
  local zip
  zip="$(mktemp)"
  curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "${zip}" \
    "https://github.com/Zihao-Qi/Clew/releases/download/v$1/Clew-$1.zip" || { rm -f "${zip}"; return 1; }
  shasum -a 256 "${zip}" | cut -d' ' -f1
  rm -f "${zip}"
}

if [[ "${WHAT}" == --check ]]; then
  VERSION="$(sed -n 's/^  version "\(.*\)"$/\1/p' "${CASK}")"
  SHA="$(sed -n 's/^  sha256 "\([0-9a-f]\{64\}\)"$/\1/p' "${CASK}")"
  [[ -n "${VERSION}" && -n "${SHA}" ]] || { echo "${CASK} doesn't name a version and a SHA-256" >&2; exit 1; }
  PUBLISHED="$(published_sha "${VERSION}")" || { echo "Clew ${VERSION} isn't published" >&2; exit 1; }
  [[ "${SHA}" == "${PUBLISHED}" ]] || { echo "${CASK} says ${SHA}; Clew ${VERSION} is ${PUBLISHED}" >&2; exit 1; }
  echo "the cask names Clew ${VERSION} as published"
  exit
fi

[[ "${WHAT}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $# == 1 ]] || { echo "${usage}" >&2; exit 1; }
SHA="$(published_sha "${WHAT}")" || { echo "Clew ${WHAT} isn't published" >&2; exit 1; }
sed -i.old -e "s/^  version .*/  version \"${WHAT}\"/" -e "s/^  sha256 .*/  sha256 \"${SHA}\"/" "${CASK}"
rm -f "${CASK}.old"
grep -E '^  (version|sha256) ' "${CASK}"
