"""Which mutation entries touch what this branch changed (`--changed` in both mutation
scripts). An entry is picked when the lines its pattern covers overlap a line changed
since the branch left main (committed, staged, unstaged or untracked), when its pattern
is not found exactly once, when its file is gone, or when the entry itself is new or
edited in the list: those are never skipped silently.
A check you weakened or rewrote: name its entries with --only (AGENTS.md).

Run by itself (.github/workflows/broken-copies.yml) it names this branch's entries and
splits them into parts, one job each: `parts=[{"script": ..., "part": "1/2"}, ...]`."""
from __future__ import annotations   # the Mac's own Python is 3.9

import ast
import json
import pathlib
import re
import subprocess
import sys


def _git(repo: pathlib.Path, *args: str) -> str:
    result = subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit(f"FAIL: git {' '.join(args)}: {result.stderr.strip()}")
    return result.stdout


def changed_lines(repo: pathlib.Path) -> dict[str, set[int] | None]:
    """New-side line numbers changed since the merge base with main, per file (None: the
    whole file, as for an untracked one)."""
    base = _git(repo, "merge-base", "main", "HEAD").strip()
    # Fixed prefixes, so diff.noprefix or diff.mnemonicPrefix in someone's config cannot
    # hide the paths; no external diff tool.
    diff = _git(repo, "diff", "-U0", "--no-ext-diff", "--no-color", "--src-prefix=a/", "--dst-prefix=b/", base)
    lines: dict[str, set[int] | None] = {}
    path, header = None, False
    for line in diff.splitlines():
        if line.startswith("diff --git "):
            path, header = None, True          # a file's header: until its first hunk
        elif header and line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None   # /dev/null: deleted
        elif line.startswith("@@"):
            header = False
            m = re.match(r"@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", line)
            if path and m:
                start, count = int(m.group(1)), int(m.group(2) or "1")
                found = lines.setdefault(path, set())
                if found is not None:
                    found.update(range(start, start + max(count, 1)))
    for path in _git(repo, "ls-files", "--others", "--exclude-standard").splitlines():
        lines[path] = None                     # untracked: every line is new
    return lines


def touches(repo: pathlib.Path, path: str, old: str, changed: dict[str, set[int] | None]) -> bool:
    """True if the entry must run: its pattern's lines overlap a changed line, its file is
    gone, or its pattern is not found exactly once (then the run reports it)."""
    file = repo / path
    if not file.exists():
        return True
    text = file.read_text()
    if text.count(old) != 1:
        return True
    if path not in changed:
        return False
    if changed[path] is None:
        return True
    first = text.count("\n", 0, text.find(old)) + 1
    last = first + old.count("\n")
    return any(n in changed[path] for n in range(first, last + 1))


def edited(script: pathlib.Path, changed: dict[str, set[int] | None]) -> set[str]:
    """Names of the entries whose own lines in the list changed: a new entry must run once,
    also when the code it breaks is old."""
    lines = changed.get(f"scripts/{script.name}", set())
    names = set()
    for node in ast.walk(ast.parse(script.read_text())):
        if isinstance(node, ast.Tuple) and len(node.elts) == 5 and isinstance(node.elts[0], ast.Constant):
            if lines is None or any(n in lines for n in range(node.lineno, (node.end_lineno or node.lineno) + 1)):
                names.add(node.elts[0].value)
    return names


def picked(repo: pathlib.Path, script: str, entries: list) -> list:
    """What --changed runs."""
    lines = changed_lines(repo)
    own = edited(pathlib.Path(script).resolve(), lines)
    return [m for m in entries if m[0] in own or touches(repo, m[1], m[2], lines)]


def part(entries: list, which: str) -> list:
    """`2/3`: the second of three parts. Every entry is in exactly one; an empty part is an
    error, not a success."""
    m = re.fullmatch(r"(\d+)/(\d+)", which)
    if not m or not 1 <= int(m.group(1)) <= int(m.group(2)):
        raise SystemExit(f"FAIL: --part needs something like 1/3, not {which!r}")
    chosen = entries[int(m.group(1)) - 1::int(m.group(2))]
    if not chosen:
        raise SystemExit(f"FAIL: nothing in part {which} of {len(entries)} entries")
    return chosen


if __name__ == "__main__":
    here, parts = pathlib.Path(__file__).resolve().parent, []
    # Entries a job: the app takes 11 minutes to build on GitHub, then about a minute or
    # two an entry; the package much less.
    for kind, script, size in (("package", "mutation-check.py", 20), ("app", "mutation-check-app.py", 10)):
        listed = subprocess.run([sys.executable, "-I", str(here / script), ".", "--changed", "--list"],
                                capture_output=True, text=True)
        if listed.returncode != 0:
            sys.exit(listed.stdout + listed.stderr)
        names = [line.strip() for line in listed.stdout.splitlines() if line.startswith("  ")]
        print(f"{kind}: {len(names)} entries", *names, sep="\n  ", file=sys.stderr)
        count = -(-len(names) // size)
        parts += [{"kind": kind, "script": script, "part": f"{i}/{count}"} for i in range(1, count + 1)]
    print("parts=" + json.dumps(parts))
