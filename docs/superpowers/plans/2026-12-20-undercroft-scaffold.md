# Undercroft Scaffold Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A public `anstrom/undercroft` repo with a working core (app inventory, orphan finder, disk-hog rules, safe trashing), a CLI, a stub SwiftUI app, docs and CI.

**Architecture:** One Swift package. `UndercroftCore` holds all logic and takes every filesystem root as a parameter so tests run against temp directories. `undercroft` (CLI) and `UndercroftApp` (SwiftUI) are thin shells over it.

**Tech Stack:** Swift 6.4 toolchain, Swift 6 language mode, macOS 14+, Swift Testing (`import Testing`), no third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-20-undercroft-design.md`

## Global Constraints
- Platform: `.macOS(.v14)`; `swift-tools-version: 6.0`.
- Zero third-party dependencies.
- Removal = `FileManager.trashItem` only. Never `removeItem`.
- Never act on any path with a component starting `com.apple.`.
- CLI is dry-run unless `--apply` is passed.
- License MIT, copyright "2026 The Undercroft contributors".

## Review Focus
1. Group Containers named `TEAMID.com.vendor.app` — must resolve to `com.vendor.app`, not be flagged orphaned for the team prefix. (Task 3 test)
2. Vendor-shared folders (`com.google.Keystone` with Chrome installed) — must be `uncertain`, not `orphaned`. (Task 3 test)
3. Trash target is `~/Library/Caches` itself or `~` — must be refused. (Task 5 test)
4. Rule glob matches nothing / path missing — returns empty, no throw. (Task 4 test)
5. Symlinks inside sized folders — size must not follow them. (Task 3 `DiskUsage` test)

---

### Task 1: Package skeleton, docs, CI
**Files:** `Package.swift`, `.gitignore`, `LICENSE`, `README.md`, `CONTRIBUTING.md`, `.github/workflows/ci.yml`, `.github/ISSUE_TEMPLATE/{bug_report.md,new_rule.md}`, `Sources/UndercroftCore/Undercroft.swift`, `Tests/UndercroftCoreTests/SmokeTests.swift`
- [ ] Targets: library `UndercroftCore` (resources `.copy("Rules")`), executable `undercroft` (path `Sources/undercroft`), executable `UndercroftApp`, test `UndercroftCoreTests`.
- [ ] Test `versionIsSet`: `#expect(!Undercroft.version.isEmpty)`; `Undercroft.version = "0.1.0"`.
- [ ] CI: `macos-latest`, `swift build`, `swift test`.
- [ ] `swift test` passes → commit.

### Task 2: AppInventory
**Files:** `Sources/UndercroftCore/AppInventory.swift`, `Tests/UndercroftCoreTests/AppInventoryTests.swift`
**Produces:** `struct InstalledApp: Hashable, Sendable { bundleID: String; name: String; url: URL }`; `enum AppInventory { static let defaultDirectories: [URL]; static func scan(directories: [URL]) -> [InstalledApp] }`
- [ ] Test `findsAppsWithBundleID`: temp dir with `Foo.app/Contents/Info.plist` (`CFBundleIdentifier = com.example.foo`) and a non-app folder → exactly one app, `bundleID == "com.example.foo"`, `name == "Foo"`.
- [ ] Test `missingDirectoryIsEmpty`.
- [ ] Implement: shallow scan + one level of subfolders (e.g. `/Applications/Utilities`); missing/unreadable dirs yield nothing.

### Task 3: OrphanFinder + DiskUsage
**Files:** `Sources/UndercroftCore/{Ownership.swift,OrphanFinder.swift,DiskUsage.swift}`, tests alongside.
**Produces:**
- `enum Ownership: Equatable, Sendable { case owned(String), orphaned, uncertain(vendor: String) }`
- `struct LibraryItem: Sendable { url: URL; candidateID: String; ownership: Ownership; size: Int64 }`
- `struct OrphanFinder { init(libraryRoot: URL, installedIDs: Set<String>); static let scannedFolders: [String]; func scan() -> [LibraryItem]; static func candidateID(fromName: String) -> String? }`
- `enum DiskUsage { static func size(of: URL) -> Int64 }` (allocated size, does not follow symlinks)
- [ ] `scannedFolders` = Application Support, Caches, Containers, Group Containers, Preferences, Saved Application State, HTTPStorages, WebKit, LaunchAgents, Logs.
- [ ] Tests for `candidateID`: `com.foo.Bar.plist`→`com.foo.Bar`; `com.foo.Bar.savedState`→`com.foo.Bar`; `ABCDE12345.com.foo.Bar`→`com.foo.Bar`; `Google`→nil; `com.apple.Safari`→nil (skipped).
- [ ] Test `classifies`: installed `{com.google.Chrome}`, library has `Caches/com.google.Chrome`, `Caches/com.google.Keystone`, `Caches/com.gone.App` → owned, uncertain(vendor: "com.google"), orphaned. Bundle-ID match is case-insensitive.
- [ ] Test `sizeIgnoresSymlinks`: folder with 1 file + symlink to a big file elsewhere → size counts only the real file.

### Task 4: Rules
**Files:** `Sources/UndercroftCore/{Rule.swift,RuleEvaluator.swift}`, `Sources/UndercroftCore/Rules/*.json` (xcode, docker, npm, homebrew, slack, chrome), tests.
**Produces:** `struct Rule: Codable, Sendable { id, name, summary: String; paths: [String]; safeToClear: Bool; note: String? }`; `enum RuleSet { static func load(from: URL) throws -> [Rule]; static func bundled() throws -> [Rule] }`; `struct RuleEvaluator { init(home: URL); func matches(_: Rule) -> [URL] }`
- [ ] Paths start with `~/`; `*` allowed in the last component only.
- [ ] Test `loadsBundledRules`: ≥6 rules, ids unique, every path starts with `~/`.
- [ ] Test `expandsGlob`: home with `Library/Caches/a.tmp`, `b.tmp`, `c.txt`; rule `~/Library/Caches/*.tmp` → 2 URLs.
- [ ] Test `missingPathIsEmpty`.

### Task 5: Trasher
**Files:** `Sources/UndercroftCore/Trasher.swift`, tests.
**Produces:** `enum TrashError: Error, Equatable { case outsideHome(URL), protected(URL) }`; `struct Trasher { init(home: URL); func validate(_: URL) throws; func trash(_: [URL], dryRun: Bool) throws -> [URL] }` (returns resulting Trash URLs, or the inputs when dry-run).
- [ ] Refuse: not strictly inside home; equal to home; equal to `~/Library` or any `~/Library/<scannedFolder>`; any `com.apple.` component.
- [ ] `func trashApp(_: InstalledApp, dryRun: Bool) throws -> URL` — the one exception to the home rule: allowed only for a `.app` directly in `/Applications` or `~/Applications` (or one subfolder deep); `/System/Applications` and `com.apple.*` bundle IDs throw `.protected`.
- [ ] Tests: each refusal; dry-run leaves file in place; validation runs on all URLs before any is trashed.

### Task 6: CLI
**Files:** `Sources/undercroft/main.swift`
- [ ] Commands: `orphans`, `hogs`, `uninstall <bundle-id>`, `--apply`, `--help`. Output: size (ByteCountFormatter), ownership, path. Default dry-run prints "Dry run — pass --apply to move to Trash."
- [ ] Verify: `swift run undercroft --help`, `swift run undercroft hogs` prints rows without error.

### Task 7: App stub + publish
**Files:** `Sources/UndercroftApp/UndercroftApp.swift`
- [ ] SwiftUI `@main` app: window with a List of orphan scan results (name, size, ownership) and a Scan button; no delete action yet.
- [ ] `swift build` passes.
- [ ] `gh repo create anstrom/undercroft --public --source . --push --description "..."`; set topics; confirm CI green.
