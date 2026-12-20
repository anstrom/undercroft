# Undercroft

Undercroft shows the data Mac apps keep in `~/Library`, which Finder hides. Version 0.1 only
shows; it does not remove anything.

## Why

Many Mac apps keep large amounts of data under `~/Library`. Drag an app to the Trash and that
data stays behind. Undercroft shows what is down there and which app it likely belongs to.

## What v0.1 does

- **Shows app data** in `~/Library` (Application Support, Caches, Containers, Group Containers,
  Preferences and more), with its likely owner: an installed app, the same vendor as an installed
  app, a shared container, or a login/background item.
- **Shows data with no app found** in the scanned locations, and leads with its total.
- **Shows known disk hogs**: caches and data of Xcode, Docker, npm, Homebrew, Slack and Chrome,
  defined as community-editable JSON rules, each marked as a cache or report only.
- **Estimates sizes**, marked `≥` when part of an item could not be read.
- **Lists what it could not read**, such as folders that need Full Disk Access, instead of
  skipping them silently.
- **App and CLI**: a SwiftUI app and a scriptable `undercroft` command-line tool.

## What v0.1 does not see

- **Plain-named folders.** Only names that look like bundle identifiers (`com.vendor.App`) are
  listed. Folders such as `~/Library/Application Support/Slack`, `Google` or `Code` are not listed
  and not in any total, although they are often the largest.
- **Apple's data.** Anything named for Apple (`com.apple.…`, `group.com.apple.…`, Shortcuts'
  `is.workflow.…` and similar) is never listed. Apple-named subfolders inside an app's folder are
  left out of its size.
- **Exact sizes.** Hard links and APFS clones are counted once per file, so shared data can be
  counted more than once. All sizes are estimates.
- **Apps elsewhere.** Apps are looked for in `/Applications`, `~/Applications` and
  `/System/Applications`, one folder level deep. An app installed anywhere else is not found, so its
  data can show as "no app found" although the app is installed.

macOS may ask whether the app or your terminal may "access data from other apps" while
Undercroft scans `~/Library/Containers` and `~/Library/Group Containers`. Undercroft only reads;
declining can leave some of that data out of the results.

## Planned (v0.2 — Safe removal)

- **Uninstall with leftovers**: remove an app together with its `~/Library` data.
- **Clean up data with no app found.**
- **Clear known disk-hog caches.**

Removal will follow these principles:

- **Preview first.** Undercroft shows the exact paths and estimated sizes before anything is removed.
- **Trash only.** Removal moves items to the Trash; nothing is deleted permanently.
- **Never Apple's data.** Apple's own data is never listed, sized or removed.
- **Uncertain items are flagged.** Data that only shares a vendor prefix with an installed app is
  marked as uncertain and never selected by default.

## Build and run

Requires macOS 14 or later and Swift 6. There are no third-party dependencies.

```sh
swift build
swift test
swift run UndercroftApp
```

### CLI usage

```sh
swift run undercroft leftovers
swift run undercroft hogs
swift run undercroft --help
swift run undercroft --version
```

`leftovers` starts with the estimated size of data with no app found, then the total of all app
data scanned, then each item's size, likely owner and path. `hogs` reports disk usage for known
apps and tools and marks which locations are caches. Running `undercroft` without arguments shows
help.

If the scan reports that access was refused, grant Full Disk Access to your terminal app in
System Settings › Privacy & Security to scan everything.

## Contributing

Contributions are welcome, especially new disk-hog rules, which need no Swift. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
