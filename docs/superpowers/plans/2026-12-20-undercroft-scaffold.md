# Undercroft Scaffold Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A public `anstrom/undercroft` repo with a **scan-only** first version: app inventory, leftover finder, disk-hog rules, a report-only CLI, a read-only SwiftUI app, docs and CI. Removal is deferred to the "Safe removal" milestone (see design review).

**Architecture:** One Swift package. `UndercroftCore` holds all logic and takes every filesystem root as a parameter so tests run against temp directories. `undercroft` (CLI) and `UndercroftApp` (SwiftUI) are thin shells over it.

**Tech Stack:** Swift 6.4 toolchain, Swift 6 language mode, macOS 14+, Swift Testing (`import Testing`), no third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-20-undercroft-design.md`

## Global Constraints
- Platform: `.macOS(.v14)`; `swift-tools-version: 6.0`.
- Zero third-party dependencies.
- **Scan-only release: no code path moves, deletes or modifies user files.** No `trashItem`, `removeItem`, `--apply`, or uninstall command in this plan.
- Apple data is skipped before sizing: any path component that, compared case-insensitively, starts with `com.apple.` or `group.com.apple.`, or is `<TEAMID>.com.apple.…`.
- Unreadable locations are reported as `ScanIssue`s, never silently skipped; totals from incomplete scans are lower bounds.
- Wording: "estimated size"; "no app found in scanned locations" (never "orphaned").
- License MIT, copyright "2026 The Undercroft contributors".

## Review Focus
1. Group Containers `TEAMID.com.vendor.app` / `group.com.vendor.app` — always `shared`, never `noAppFound`. (Task 3 test)
2. `group.com.apple.notes`, `COM.APPLE.Safari.plist`, `ABCDE12345.com.apple.x` — skipped as Apple data. (Task 3 test)
3. Unreadable app root or Library folder — appears in `issues`, scan still returns other results. (Tasks 2, 3 tests)
4. A symlink as the item itself or inside it — never followed for sizing or enumeration. (Task 3 test)
5. Rule path matching nothing — empty, no throw; malformed rule (bad version, path not starting `~/`, `*` outside last component) — load error. (Task 4 tests)

---

### Task 1: Package skeleton, docs, CI — DONE (f26e449)

### Task 2: ScanIssue + AppInventory
**Files:** `Sources/UndercroftCore/{ScanIssue.swift,AppInventory.swift}`, `Tests/UndercroftCoreTests/AppInventoryTests.swift`
**Produces:**
- `struct ScanIssue: Sendable, Equatable { url: URL; operation: String; message: String }` (operation e.g. `"list"`, `"read-info-plist"`, `"size"`)
- `struct InstalledApp: Hashable, Sendable { bundleID: String; name: String; url: URL }`
- `struct InventoryResult: Sendable { apps: [InstalledApp]; issues: [ScanIssue]; func contains(bundleID: String) -> Bool /* case-insensitive */ }`
- `enum AppInventory { static let defaultDirectories: [URL]; static func scan(directories: [URL]) -> InventoryResult }`
- [ ] Test `findsAppsWithBundleID`: `Foo.app/Contents/Info.plist` (`CFBundleIdentifier = com.example.foo`) + non-app folder → one app, `name == "Foo"`.
- [ ] Test `keepsDuplicateCopies`: two `.app`s with the same ID in different dirs → two `InstalledApp`s.
- [ ] Test `findsOneLevelDeep`: `Utilities/Bar.app` found; `a/b/Baz.app` not.
- [ ] Test `missingDirectoryIsNotAnIssue`: nonexistent dir → no apps, no issues.
- [ ] Test `unreadableDirectoryIsAnIssue`: dir with permissions `000` → one issue for that URL (restore perms in cleanup).
- [ ] Test `containsIsCaseInsensitive`.
- [ ] `defaultDirectories` = `/Applications`, `~/Applications`, `/System/Applications`.

### Task 3: LeftoverFinder + AppleData + DiskUsage
**Files:** `Sources/UndercroftCore/{AppleData.swift,Ownership.swift,LeftoverFinder.swift,DiskUsage.swift}`, tests alongside.
**Consumes:** `InventoryResult`, `ScanIssue` (Task 2).
**Produces:**
- `enum AppleData { static func isProtected(_ component: String) -> Bool }`
- `enum Ownership: Equatable, Sendable { case matched(bundleID: String), relatedVendor(String), noAppFound, shared, launchItem }`
- `struct SizeEstimate: Sendable, Equatable { bytes: Int64; complete: Bool }`
- `enum DiskUsage { static func estimate(_ url: URL) -> (SizeEstimate, [ScanIssue]) }` — allocated size; never follows symlinks; a symlink item counts as 0.
- `struct LibraryItem: Sendable { url: URL; folder: String; candidateID: String; ownership: Ownership; size: SizeEstimate }`
- `struct LeftoverReport: Sendable { items: [LibraryItem]; issues: [ScanIssue]; inventoryComplete: Bool }`
- `struct LeftoverFinder { init(libraryRoot: URL, inventory: InventoryResult); static let scannedFolders: [String]; static func candidateID(fromName: String, folder: String) -> String?; func scan() -> LeftoverReport }`
- [ ] `scannedFolders` = Application Support, Caches, Containers, Group Containers, Preferences, Saved Application State, HTTPStorages, WebKit, LaunchAgents, Logs.
- [ ] `candidateID` tests: `com.foo.Bar.plist`→`com.foo.Bar`; `com.foo.Bar.savedState`→`com.foo.Bar`; `Google`→nil; `com.apple.Safari`→nil; `COM.APPLE.Safari.plist`→nil; in Group Containers `ABCDE12345.com.foo.Bar`→`com.foo.Bar`, `group.com.foo.Bar`→`com.foo.Bar`, `group.com.apple.notes`→nil, `ABCDE12345.com.apple.x`→nil.
- [ ] Ownership rules (test `classifies`): installed `{com.google.Chrome}`; Caches `com.google.Chrome`→matched, `com.google.Keystone`→relatedVendor("com.google"), `com.gone.App`→noAppFound; any Group Containers item→shared; any LaunchAgents item→launchItem. `relatedVendor` only when the vendor prefix is not a generic two-label namespace (`io.github`, `com.github`, `uk.co`, `org.sourceforge` → treat as noAppFound).
- [ ] Test `inventoryIssuesMarkIncomplete`: inventory with an issue → `inventoryComplete == false`.
- [ ] Test `unreadableLibraryFolderIsAnIssue` (perms 000).
- [ ] Test `symlinksNotFollowed`: item that is a symlink to a big dir → size 0; symlink inside a dir not counted.
- [ ] Test `unreadableSubfolderMakesSizeIncomplete`.

### Task 4: Rules (report-only)
**Files:** `Sources/UndercroftCore/{Rule.swift,RuleEvaluator.swift}`, `Sources/UndercroftCore/Rules/*.json`, update `Rules/README.md`, tests.
**Produces:**
- `struct Rule: Codable, Sendable { schemaVersion: Int; id: String; name: String; summary: String; targets: [RuleTarget]; quitApps: [String]?; source: String }`
- `struct RuleTarget: Codable, Sendable { path: String; kind: Kind; note: String? ; enum Kind: String, Codable { case cache, reportOnly } }`
- `enum RuleError: Error, Equatable { case unsupportedVersion(String), invalidPath(String, String), duplicateID(String) }`
- `enum RuleSet { static let currentVersion = 1; static func load(from: URL) throws -> [Rule]; static func bundled() throws -> [Rule] }`
- `struct RuleMatch: Sendable { ruleID: String; target: RuleTarget; url: URL; size: SizeEstimate }`
- `struct RuleEvaluator { init(home: URL); func matches(_: Rule) -> ([RuleMatch], [ScanIssue]) }` — never returns Apple-protected paths.
- [ ] Path validation: starts `~/`, no `..`, `*` only in last component, at least 3 components below `~` (rejects `~/*`, `~/Documents`).
- [ ] Bundled rules (each with `source` URL): `xcode` (DerivedData=cache; Archives, iOS DeviceSupport, CoreSimulator=reportOnly), `docker` (Docker Desktop data=reportOnly), `npm` (`~/.npm/_cacache`=cache), `homebrew` (`~/Library/Caches/Homebrew`=cache), `slack` (Slack cache dirs=cache, verify variants), `chrome` (`~/Library/Caches/Google/Chrome`=cache).
- [ ] Tests: `loadsBundledRules` (6, unique ids, all valid), `rejectsBroadPath` (`~/*`, `~/Documents`), `rejectsUnknownVersion`, `expandsGlob` (`~/Library/Caches/x/*.tmp` → 2 of 3), `missingPathIsEmpty`.

### Task 5: CLI (report-only)
**Files:** `Sources/undercroft/main.swift`, `README.md` (usage section).
- [ ] Commands: `leftovers`, `hogs`, `--help`, `--version`. Unknown command/flag → usage to stderr, exit 2.
- [ ] `leftovers`: table of estimated size, ownership label, path; sorted by size; footer with total (prefix `≥` when incomplete), searched app roots, and every `ScanIssue` with a hint to grant Full Disk Access to the terminal app.
- [ ] `hogs`: per rule, each match with kind (`cache` / `report only`) and estimated size.
- [ ] Keep parsing/formatting in a testable function in the core or a small `CLIReport` type with a test for the `≥` and label wording.
- [ ] Verify: `swift run undercroft --help`, `swift run undercroft hogs`, `swift run undercroft leftovers` run without crashing.

### Task 6: Read-only SwiftUI app
**Files:** `Sources/UndercroftApp/UndercroftApp.swift` (+ `ContentView.swift`)
- [ ] Window: Scan button; scan runs off the main actor; list grouped by ownership with name, estimated size, path; banner when issues exist ("Some folders couldn't be read — results are incomplete") with a details disclosure. No delete/trash action.
- [ ] `swift build` passes; launch with `swift run UndercroftApp` and scan without hanging.

### Task 7: Publish
- [ ] Final whole-branch review clean; `swift build && swift test` on committed state.
- [ ] `gh repo create anstrom/undercroft --public --source . --push`, description, topics.
- [ ] Milestone "v0.2 — Safe removal" with one issue per must-change item in the design review; enable branch protection on `main`; confirm CI green.
