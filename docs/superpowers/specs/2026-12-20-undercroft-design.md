# Undercroft — Design

## Intent
Many macOS apps keep large amounts of data under `~/Library`, which Finder hides from ordinary users. When an app is dragged to the Trash, that data stays behind forever. Undercroft makes this hidden data visible and understandable, and lets people reclaim it safely.

## Goals
- Uninstall an app together with its `~/Library` footprint.
- Find **orphaned** data: `~/Library` items whose owning app is no longer installed.
- Show and clear caches of **known disk hogs** (Xcode, Docker, npm, Homebrew, Slack, Chrome…), defined as community-editable rules.
- Public, open-source repo that welcomes rule contributions.

## Non-goals (first commit)
- Code signing, notarization, Homebrew cask.
- System-wide (`/Library`) cleanup requiring admin rights.
- A polished UI — the app starts as a stub window listing scan results.

## Anti-goals
- Permanently deleting anything. Removal only ever moves items to the Trash.
- Touching Apple's own `com.apple.*` data.
- Acting without showing the user first (dry-run is the default in the CLI).

## Approaches considered
- **A. SwiftUI app + shared core + thin CLI** — chosen. Reaches normal users; the CLI makes the core testable and scriptable.
- **B. CLI only** — simplest, but doesn't reach the people who can't see `~/Library`.
- **C. Rules as data** — adopted alongside A so contributors can add disk hogs without writing Swift.

## Decided
- Name: **Undercroft**. Repo: `anstrom/undercroft`, public, MIT.
- Swift package: `UndercroftCore` (library), `undercroft` (CLI), `UndercroftApp` (SwiftUI executable, stub).
- Rules live in `Rules/*.json`, one file per disk hog.
- CI: GitHub Actions running `swift build` and `swift test` on macOS.

## Builder's calls (made by Claude, correctable)
- Rules are **JSON**, not YAML, so the core has zero third-party dependencies (Foundation decodes JSON natively). A tool that deletes files should have a minimal supply chain.
- Orphan detection: an item under the scanned `~/Library` subfolders whose name looks like a reverse-DNS bundle ID (`a.b[.c…]`) not matching any installed app's bundle ID. Items sharing a vendor prefix with an installed app (e.g. `com.google.Keystone` while `com.google.Chrome` is installed) are marked **uncertain**, not orphaned.
- Installed apps are discovered by reading `CFBundleIdentifier` from `Info.plist` in `/Applications`, `~/Applications`, and `/System/Applications`.
- Platform floor: macOS 14, Swift 6 language mode.

## Revision 2026-12-20 — scan-only first release
An independent design review found that safe removal needs much more than a path guard: narrowly authorised targets, symlink/identity checks before each move, case-insensitive Apple protection including `group.com.apple.*`, shared Group Containers and LaunchAgents kept report-only, typed scan errors, per-target rule safety, and unambiguous uninstall with partial-failure reporting.

Decision: **v0.1 is scan-only.** It shows apps' hidden data, data with no app found, and disk-hog caches, with estimated sizes and every unreadable location reported. No code path moves or deletes files. Removal (Trash-only, previewed, confirmed) is the "v0.2 — Safe removal" milestone, one GitHub issue per review item.

Wording changes: "orphaned" → "no app found in scanned locations"; sizes are "estimated". Rules gain `schemaVersion`, per-target `kind` (`cache` / `reportOnly`), `quitApps`, `source`.
