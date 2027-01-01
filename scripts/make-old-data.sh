#!/usr/bin/env bash
# Writes a data file as an old release wrote it, for OldDataTests (ARCHITECTURE §7): builds
# Tests/ClewStoreTests/OldData/Seed.swift.txt inside that release and saves what it made as
# SQL text, so a pull request shows every row. Once committed, a file never changes.
#   scripts/make-old-data.sh v1.20.0      # the last release of each data format
# OLD_DATA_BUILD: a folder to build in, kept between runs (GRDB then builds once).
set -euo pipefail
TAG="${1:?usage: make-old-data.sh <tag>}"
cd "$(git rev-parse --show-toplevel)"
ROOT="$PWD"
WORK="${OLD_DATA_BUILD:-$(mktemp -d)}"
mkdir -p "${WORK}"
rm -rf "${WORK}/Sources" "${WORK}/Tests" "${WORK}/Package.swift"
git archive "${TAG}" Package.swift Package.resolved Sources Tests | tar -x -C "${WORK}"

FORMAT="$(grep -ho 'registerMigration("v[0-9]*[^"]*"' "${WORK}"/Sources/ClewStore/*.swift | tail -1 | cut -d'"' -f2)"
NUMBER="$(sed -E 's/^v([0-9]+).*/\1/' <<< "${FORMAT}")"
OUT="${ROOT}/Tests/ClewStoreTests/OldData/${FORMAT}.sql"
[[ ! -e "${OUT}" ]] || { echo "${OUT} is there already: old data never changes" >&2; exit 1; }

mkdir -p "${WORK}/Sources/Seed"
cp "${ROOT}/Tests/ClewStoreTests/OldData/Seed.swift.txt" "${WORK}/Sources/Seed/Seed.swift"
python3 -I - "${WORK}/Package.swift" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read(); mark = "    targets: [\n"
assert s.count(mark) == 1, "Package.swift: no one place for the target"
open(p, "w").write(s.replace(mark, mark + '        .executableTarget(name: "Seed", dependencies: ["ClewCore", "ClewDomain", "ClewStore"]),\n'))
PY
FLAGS=()
for n in $(seq 1 "${NUMBER}"); do FLAGS+=(-Xswiftc "-DSCHEMA_${n}"); done
swift build --package-path "${WORK}" --product Seed "${FLAGS[@]}"
DATA="$(mktemp -d)"
trap 'rm -rf "${DATA}"' EXIT
"$(swift build --package-path "${WORK}" --product Seed "${FLAGS[@]}" --show-bin-path)/Seed" "${DATA}/clew.sqlite"
{ echo "-- ${FORMAT}, as Clew ${TAG} wrote it (scripts/make-old-data.sh). Never edit."; sqlite3 "${DATA}/clew.sqlite" .dump; } > "${OUT}"
echo "${OUT#"${ROOT}/"}: $(grep -c '^INSERT' "${OUT}") rows"
