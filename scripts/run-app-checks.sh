#!/bin/bash
# Runs the app's debug checks (in-memory data, no network, no real preferences):
# CLEW_AI_CHECK, CLEW_NOTES_TEST, CLEW_STEPS_TEST, CLEW_NEWTASK_TEST, CLEW_EVENT_TEST, CLEW_MAKEUP_TEST,
# CLEW_ARTICLES_TEST, CLEW_DAYS_TEST, CLEW_TRASH_TEST, CLEW_KEYS_TEST, CLEW_LABELS_TEST, CLEW_OTHERDAYS_TEST,
# CLEW_DARUMA_TEST, CLEW_DARUMA_MOMENT_TEST, CLEW_FEELING_TEST, CLEW_BOARD_TEST, CLEW_DATA_TEST,
# CLEW_NOTIFY_TEST, CLEW_HEIGHT_TEST.
# Each must exit 0 within its time. They used to run only on the developer's Mac
# (2026-11-22 review of past errors); the timeline's new-task and event checks since
# 2026-12-01 (one had failed unseen since a change it did not know about).
#   scripts/run-app-checks.sh [--only CLEW_NOTES_TEST | --changed [--list] | --part 1/2 [--list]] [path/to/Clew]
# Use it for single checks too, never the binary by hand: it refuses an app older than
# the sources (a failed build leaves the last one in place; 2026-11-24 an older app ran
# a check it lacked as the real Clew).
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -I - "$@" <<'PY'
import os
import pathlib
import subprocess
import argparse
import sys

CHECKS = [("CLEW_AI_CHECK", 60), ("CLEW_NOTES_TEST", 60), ("CLEW_STEPS_TEST", 150),
          ("CLEW_NEWTASK_TEST", 150), ("CLEW_EVENT_TEST", 120), ("CLEW_MAKEUP_TEST", 60),
          ("CLEW_ARTICLES_TEST", 30), ("CLEW_DAYS_TEST", 60), ("CLEW_TRASH_TEST", 30), ("CLEW_KEYS_TEST", 40), ("CLEW_LABELS_TEST", 40), ("CLEW_OTHERDAYS_TEST", 120), ("CLEW_DARUMA_TEST", 30), ("CLEW_DARUMA_MOMENT_TEST", 60), ("CLEW_FEELING_TEST", 60), ("CLEW_BOARD_TEST", 450), ("CLEW_DATA_TEST", 60), ("CLEW_NOTIFY_TEST", 20), ("CLEW_HEIGHT_TEST", 120)]
# Real clicks and drags in a window: another window taking the front or a slow runner
# can trip them, so a failure runs once more (a real bug fails twice).
POINTER = {"CLEW_STEPS_TEST", "CLEW_NEWTASK_TEST", "CLEW_EVENT_TEST", "CLEW_MAKEUP_TEST", "CLEW_DAYS_TEST", "CLEW_TRASH_TEST", "CLEW_KEYS_TEST", "CLEW_OTHERDAYS_TEST", "CLEW_FEELING_TEST", "CLEW_BOARD_TEST", "CLEW_DATA_TEST", "CLEW_HEIGHT_TEST"}
# Seconds each took on GitHub (2026-12-27), only to divide them evenly for --part.
TOOK = {"CLEW_BOARD_TEST": 274, "CLEW_HEIGHT_TEST": 45, "CLEW_STEPS_TEST": 72, "CLEW_OTHERDAYS_TEST": 69, "CLEW_NEWTASK_TEST": 42, "CLEW_NOTES_TEST": 36,
        "CLEW_DARUMA_MOMENT_TEST": 35, "CLEW_FEELING_TEST": 33, "CLEW_MAKEUP_TEST": 32, "CLEW_EVENT_TEST": 26, "CLEW_TRASH_TEST": 22}


def part_of(checks: list, part: int, of: int) -> list:
    """One machine's share: the longest first, each to the machine with the least so far."""
    shares: list[list] = [[] for _ in range(of)]
    for check in sorted(checks, key=lambda c: -TOOK.get(c[0], 10)):
        min(shares, key=lambda s: sum(TOOK.get(c[0], 10) for c in s)).append(check)
    if sorted(c for s in shares for c in s) != sorted(set(checks)):   # or one is listed twice
        sys.exit("FAIL: the parts together aren't every check once")
    return [c for c in checks if c in shares[part - 1]]


sys.path.insert(0, "scripts")
from app_checks_map import ALL, covering

parser = argparse.ArgumentParser(prog="run-app-checks.sh")
parser.add_argument("--only", choices=[c[0] for c in CHECKS], help="run just this check")
parser.add_argument("--changed", action="store_true", help="only the checks covering what this branch changed")
parser.add_argument("--part", metavar="1/2", help="one machine's share of every check (CI)")
parser.add_argument("--list", action="store_true", help="with --changed or --part: name them, run nothing")
parser.add_argument("binary", nargs="?", default="DerivedData/Build/Products/Debug/Clew.app/Contents/MacOS/Clew")
opts = parser.parse_args()
if sum(map(bool, (opts.changed, opts.only, opts.part))) > 1:
    sys.exit("FAIL: only one of --changed, --only and --part")
if opts.changed:
    from mutation_changed import _git
    # Every path the branch touched since it left main: added, changed, deleted or
    # renamed (both names), committed or not, and untracked files (Gemini review: a
    # deleted file must count too).
    base = _git(pathlib.Path("."), "merge-base", "main", "HEAD").strip()
    paths = set(_git(pathlib.Path("."), "diff", "--name-only", "--no-renames", base).split())
    paths |= set(_git(pathlib.Path("."), "ls-files", "--others", "--exclude-standard").split())
    wanted: set[str] = set()
    for path in sorted(paths):
        checks = covering(path)
        if checks is None:
            print(f"--changed: {path} is not in the map (scripts/app_checks_map.py): every check runs")
            checks = ALL
        wanted |= checks
    CHECKS = [c for c in CHECKS if c[0] in wanted]
    print("--changed:", ", ".join(c[0] for c in CHECKS) or "no app check covers this branch's changes", flush=True)
    if opts.list or not CHECKS:
        sys.exit(0)
elif opts.part:
    try:
        part, of = map(int, opts.part.split("/"))
    except ValueError:
        part, of = 0, 0
    if not 1 <= part <= of <= len(CHECKS):
        sys.exit(f"FAIL: --part {opts.part}: expected 1/2 or 2/2, say")
    CHECKS = part_of(CHECKS, part, of)
    print(f"--part {opts.part}:", ", ".join(c[0] for c in CHECKS), flush=True)
    if opts.list:
        sys.exit(0)
elif opts.list:
    sys.exit("FAIL: --list goes with --changed or --part")
binary = opts.binary
if not os.path.exists(binary):
    sys.exit(f"FAIL: no app at {binary}: build it first")
# What the app is built from (project.yml): App, the packages, and the one check file.
sources = [p for d in ("App", "Sources") for p in pathlib.Path(d).rglob("*.swift")]
sources.append(pathlib.Path("Tests/ClewAppChecks/ShortcutSmokeTest.swift"))
newer = [p for p in sources if p.exists() and p.stat().st_mtime > os.path.getmtime(binary)]
if newer:
    sys.exit(f"FAIL: the app is older than {newer[0]} (and {len(newer) - 1} more): build it first (did the build fail?)")
# A Release binary ignores the DEBUG-only switches and would start normally.
with open(binary, "rb") as f:
    if b"CLEW_NOTES_TEST" not in f.read():
        sys.exit("FAIL: refusing to launch a binary without the Debug checks")

if opts.only:
    CHECKS = [c for c in CHECKS if c[0] == opts.only]
# Only the one switch: an inherited CLEW_* variable must not turn this into another run.
base = {k: v for k, v in os.environ.items() if not k.startswith("CLEW_")}


def run(check: str, seconds: int) -> tuple[bool, str]:
    try:
        result = subprocess.run([binary], env={**base, check: "1"}, timeout=seconds, capture_output=True, text=True)
    except subprocess.TimeoutExpired as e:
        def text(x):
            return x.decode(errors="replace") if isinstance(x, bytes) else (x or "")
        out = text(e.stdout).splitlines()[-40:] + text(e.stderr).splitlines()[-20:]
        return False, "\n".join(out) + f"\nFAIL: {check} exceeded {seconds} seconds"
    lines = result.stdout.splitlines()
    passes = sum(l.startswith("PASS") for l in lines)
    ok = result.returncode == 0 and passes > 0
    shown = [l for l in lines if not l.startswith("PASS")]
    report = "\n".join(shown) if ok else "\n".join(shown[-40:] + result.stderr.splitlines()[-20:])
    return ok, f"{report}\n{passes} passed, exit {result.returncode}"


failed = []
for check, seconds in CHECKS:
    print(f"== {check}", flush=True)
    ok, report = run(check, seconds)
    # Both reports show when it runs again (POINTER above).
    if not ok and check in POINTER:
        print(report + "\n(failed once: running it again)", flush=True)
        ok, report = run(check, seconds)
    print(report, flush=True)
    if not ok:
        failed.append(check)
sys.exit(f"FAIL: {', '.join(failed)}" if failed else 0)
PY
