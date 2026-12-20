# Undercroft

Undercroft makes the hidden data in `~/Library` visible, so you can reclaim disk space safely.

## Why

Many Mac apps keep large amounts of data under `~/Library`, which Finder hides from ordinary users. Drag an app to the Trash and that data stays behind forever. Undercroft shows you what is down there and what it belongs to.

## Features

- **Uninstall with leftovers**: remove an app together with its `~/Library` footprint.
- **Find orphaned data**: spot `~/Library` items whose owning app is no longer installed.
- **Clear known disk hogs**: see and clear caches of Xcode, Docker, npm, Homebrew, Slack, Chrome and more, defined as community-editable JSON rules.
- **App and CLI**: a SwiftUI app for everyone, and a scriptable `undercroft` command-line tool.

## Safety principles

- **Preview first.** Nothing happens before you see it. The CLI is a dry run unless you pass `--apply`.
- **Trash only.** Removal moves items to the Trash. Undercroft never permanently deletes anything.
- **Never `com.apple.*`.** Apple's own data is never touched.
- **Uncertain items are flagged.** If Undercroft cannot be sure an item is orphaned (for example it shares a vendor prefix with an installed app), it is marked uncertain rather than orphaned.

## Status

Early development. Expect rough edges and missing features.

## Build and run

Requires macOS 14 or later and Swift 6. There are no third-party dependencies.

```sh
swift build
swift test
swift run undercroft --help
swift run UndercroftApp
```

## Contributing

Contributions are welcome, especially new disk-hog rules, which need no Swift. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
