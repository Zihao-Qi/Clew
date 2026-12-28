#!/usr/bin/env bash
# A release is made from a commit on main, under a tag that names a version. This stops a
# slip, not an attacker: a tag's commit brings its own workflow. What stops those is that
# only the owner can push a v* tag and that signing waits for the owner's approval.
#   scripts/release-tag.sh <tag> <commit>
set -euo pipefail
TAG="${1:?usage: release-tag.sh <tag> <commit>}"
COMMIT="${2:?usage: release-tag.sh <tag> <commit>}"
[[ "${TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "${TAG} is not v<version>" >&2; exit 1; }  # check: name
git merge-base --is-ancestor "${COMMIT}" origin/main || { echo "${TAG}'s commit is not on main" >&2; exit 1; }  # check: main
