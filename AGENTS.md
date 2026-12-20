# Undercroft — Agent Rules

Ground rules for AI coding agents (Claude Code, Codex, …) and humans working on this repo.
`CLAUDE.md` imports this file; edit only `AGENTS.md`.

## What this project is

Undercroft makes the data macOS apps hide under `~/Library` visible. v0.1 shows app data and its likely
owner, data with no app found in the scanned locations, and caches of known disk hogs. Later versions
will let ordinary users reclaim that space safely: uninstall apps with their leftovers, clean up data
with no app found, and clear disk-hog caches. The design lives in `docs/superpowers/specs/`.

## Safety rules — non-negotiable

This tool will delete user data. Every change is judged against these first.

**Current stage: scan-only.** v0.1 reads and reports; no code path moves, deletes or modifies user
files. Removal arrives with the "v0.2 — Safe removal" milestone, whose issues define the safeguards it
must pass first. Do not add a removal path outside that milestone.

- **Trash only.** Removal goes through `FileManager.trashItem`. Never call `removeItem`, `rm`, `unlink`,
  or shell out to delete anything.
- **Preview first.** Nothing is removed without the user seeing the exact paths and sizes first. The CLI
  is a dry run unless `--apply` is passed; the app always asks for confirmation.
- **Never touch Apple's data.** Any path component matching `com.apple.`, `group.com.apple.` or
  `<TEAMID>.com.apple.` (case-insensitive) is skipped before sizing and refused for removal, as is
  anything under `/System`.
- **All removal goes through `Trasher`.** It owns the guard list (outside home, `~` itself, `~/Library`
  and its top-level folders). Never bypass it, and never widen it without a test for the new case.
- **When unsure, say so.** Matching that is not certain (shared vendor prefixes, generic folder names)
  is shown as *uncertain* and never selected by default.
- **Tests never touch the real home folder.** Every filesystem root (home, `~/Library`, app directories)
  is a parameter; tests build fixtures in a temporary directory.

## Project state & planning

**GitHub is the source of truth for current state and upcoming work.**

```bash
git describe --tags --abbrev=0                                    # current released version
gh api repos/anstrom/undercroft/milestones \
  --jq '.[] | "\(.title) open=\(.open_issues) closed=\(.closed_issues)"'
gh issue list --state open --milestone "<title>"
```

- There is no roadmap file — milestones and issues are the plan.
- When starting a feature, read `gh issue view <NNN>` for its spec.

## Branch workflow

Always branch off `main`. Never commit directly to `main`.

```bash
git checkout main && git pull --rebase origin main
git checkout -b feat/my-feature
```

Start worktrees and parallel sessions from a current `main`:

```bash
git fetch origin main:main
git worktree add -b fix/my-fix ../wt-my-fix main
```

Never use `git reset --hard`, `git clean` or `git branch -D` in a session brief, script or worktree
setup.

## Commits

```
<type>(<subsystem>): <description>
```

- **Scope** = subsystem: `core`, `inventory`, `orphans`, `rules`, `trash`, `cli`, `app`, `ci`, `docs`
  — never a plan, wave or ticket reference.
- **Imperative mood**: "add X", not "added X". `feat:` names the capability, not the act of adding it.
- **No adjectives or marketing language.**
- **One concern per commit.** A PR has as many commits as it has distinct concerns; do not squash them.
- Types: `feat` · `fix` · `docs` · `refactor` · `test` · `chore` · `ci` · `perf` · `rules`
  (`rules` = adding or changing a disk-hog rule only).

### Fixups and force-pushing

Correct a mistake in an earlier commit on the same branch with a fixup, never an "oops" commit:

```bash
git commit --fixup=<sha>
git rebase --autosquash origin/main
```

Never push bare `fixup!` commits. Force-push only with a pinned lease, never `-f`/`--force`, and never
force-push `main`:

```bash
git push --force-with-lease=my-branch:$(git rev-parse origin/my-branch) origin HEAD:my-branch
```

## Before every push

```bash
swift build
swift test
```

Run them against the **committed** state — `git status` should show no unstaged source or test changes.
CI (`.github/workflows/ci.yml`) runs the same on `macos-latest`; a red CI means this step was skipped.

Workflows pin every action to a full 40-character commit SHA with the tag in a comment
(`uses: actions/checkout@<sha> # v7.0.1`), use `permissions: contents: read` unless a job needs more,
and check out with `persist-credentials: false`. Renovate updates the pins.

## Pull requests

- Every PR body includes `Closes #NNN` or `Fixes #NNN`; use `Mentions #NNN` when related but not closed.
- Merge with `gh pr merge --rebase` — never squash unless asked.
- Update the PR title and body with `gh pr edit` after any significant change.
- Test plans list **manual verification only** (e.g. "scanned a real `~/Library` with Full Disk Access
  off"). Never list `swift test` or build steps as checkboxes — if it can be automated, write the test.

## Testing

Tests are not optional. Every change in behaviour ships with tests; "tests later" is not accepted.

- Framework: Swift Testing (`import Testing`, `@Test`, `#expect`).
- Build fixtures in a temporary directory (`FileManager.default.temporaryDirectory` + UUID) and remove
  them afterwards.
- Required coverage: the happy path, the primary error path (missing or unreadable folder), and every
  guard in `Trasher` the change touches.
- Tautological tests (asserting language invariants) do not count.

## Code review

Every implementation gets an independent review before it is reported done — `/review-pr` (or
`/code-review`) on the branch. A reviewer must not be the agent that wrote the code.

## Rules (disk-hog definitions)

- One JSON file per hog in `Sources/UndercroftCore/Rules/<id>.json`; format in that folder's README.
- A new rule needs a `source`: a non-empty URL to vendor documentation or a reproducible
  observation, stored in the rule and linked in the PR.
- Each target is `kind: cache` only when the app fully recreates the data (caches, build products).
  Anything holding user content (messages, projects, backups, VM disks) or not certainly a pure
  cache is `kind: reportOnly`, with the reason in `note`.

## Swift conventions

- Swift 6 language mode, strict concurrency; value types and `Sendable` by default.
- Zero third-party dependencies in `UndercroftCore` — a tool that deletes files keeps its supply chain
  minimal. Adding one needs an issue and agreement first.
- Errors are typed (`enum …Error: Error`) and surfaced to the user; never swallow a filesystem error
  silently — an unreadable folder (for example without Full Disk Access) is reported, not skipped.
- Use `URL` APIs, not string path concatenation.

## Project structure

```
Sources/
  UndercroftCore/   — all logic: AppInventory, LeftoverFinder, DiskUsage, Rule/RuleEvaluator
    Rules/          — bundled disk-hog rules (JSON)
  undercroft/       — CLI (thin shell over the core)
  UndercroftApp/    — SwiftUI app (thin shell over the core)
Tests/UndercroftCoreTests/
docs/superpowers/   — design specs and implementation plans
```
