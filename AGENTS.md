# Working on Clew (for agents and humans)

Read [SPEC.md](SPEC.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and, for
anything AI-related, [docs/AGENT.md](docs/AGENT.md) before changing code.

## How work is done

- **One pull request per usable step.** Each step must leave the app usable on its
  own. Never push directly to `main` (GitHub refuses it).
- **Builder and reviewer are different models.** One builds; a second one is briefed
  to *falsify* named claims, not to "review generally". Refuting a review comment
  is a fine outcome when the code supports it.
- **The user uses it the same day** a step lands. "Done" means used, not "tests
  pass" (SPEC: 5 of 7 days).

## Rules that are not negotiable

1. **Every new test must fail against a deliberately broken implementation**, and
   pass against the real one. Say in the PR how you confirmed this. A test that
   passes either way gets deleted.
2. **Green CI is not evidence of correctness.** Read the diff, and ask what each test
   would do if the code were wrong.
3. **Never change documented behaviour to make a test pass.** If the spec and the
   code disagree, stop and report; do not pick a side silently.
4. **Layering is enforced by SwiftPM targets.** Never add a dependency to
   `ClewDomain` (Foundation only) or `ClewCore` (lint checks it).
5. **Domain code never reads the clock or the time zone directly.** Inject them (lint checks Domain and Core).
6. **Facts are never updated in substance or deleted.** Corrections are voids;
   the mutable fields and their merge rules are listed in ARCHITECTURE §4.2 / §8.
7. **The agent never changes user data.** Swift validates every agent output
   (AGENT §5).
8. **No tracking; all UI text in the String Catalog; every control has an
   accessibility label.**

## Practical

- Run long checks in the foreground and report results; do not leave polling
  loops running in the background.
- Read every commit SHA from real command output; never guess one.
- Before a commit, compare `git diff --stat` with the files you meant to change (a
  multi-file edit can fail halfway and leave a partial change).
- Before a PR: `python3 -I scripts/lint.py .` (also in CI).
- For app changes, after a Debug build: `scripts/run-app-checks.sh --changed` runs only
  the checks that cover what the branch changed (`--list` names them). The map is
  `scripts/app_checks_map.py`; files that the model or the menu list share, and files
  the map doesn't name, run every check. Not all checks each time (user); CI runs them all.
- Mutations run on GitHub, not on the user's Mac (user, 2026-12-26): the "Broken copies"
  jobs run the entries of `scripts/mutation-check.py` and `scripts/mutation-check-app.py`
  that are new or edited, or whose code line the pull request changes (or no longer
  matches), and are red unless every one is killed. They aren't required to merge, so
  read them first. `--changed --list` names the entries without running anything. Add entries for new rules first. For a check you weakened or
  rewrote, its entries must run too, though their line didn't change: ask the user first
  (`--only` runs them here).
- Run only the relevant tests locally (`swift test --filter`, `run-app-checks.sh
  --only`); CI runs everything (user).
- Run the app's checks only through `scripts/run-app-checks.sh` (`--changed`, or `--only
  CLEW_NOTES_TEST` for one), never the Debug binary by hand: it refuses an app older than the sources,
  which is what a failed build leaves behind.
- Keep replies short enough to read without scrolling (long terminal output scrolls
  away); go longer only when asked.
