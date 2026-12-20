# Contributing to Undercroft

Thanks for helping. Undercroft v0.1 only reads and reports; removal is planned for v0.2. Because
it will remove files on people's Macs, we keep a high bar for safety from the start.

## Build and test

Requires macOS 14+ and Swift 6.

```sh
swift build
swift test
```

Tests use [Swift Testing](https://github.com/swiftlang/swift-testing) (`import Testing`). Please add a test for any behavior change. No third-party dependencies, please.

## Adding a disk-hog rule

Rules are JSON files, one per disk hog, in `Sources/UndercroftCore/Rules/`. You do not need to write Swift.

1. Read the format in [Sources/UndercroftCore/Rules/README.md](Sources/UndercroftCore/Rules/README.md).
2. Add `<id>.json` with `schemaVersion` (`1`), `id` (equal to the file name), `name`, `summary`,
   `targets`, `source` and optionally `quitApps`. Each target has a `path`, a `kind` (`cache` or
   `reportOnly`) and optionally a `note`.
3. Set `source` to an `https` link to vendor documentation or a reproducible observation that
   backs the paths.
4. Run `swift test`.
5. In your PR, link the source and give the typical size.

You can also open a "New disk-hog rule" issue if you would rather not write the JSON yourself.

## Safety bar for PRs

Now (v0.1, scan-only):

- No code path moves, deletes or changes user files.
- Never list or size Apple's data: names containing `com.apple.` at a dot boundary (such as
  `com.apple.…`, `group.com.apple.…`, `<TEAMID>.com.apple.…`) or Shortcuts' `is.workflow.…`, and
  anything under `/System`.
- Report what could not be read; never skip it silently.
- Rules: a target is `cache` only if the app recreates the data on its own. When unsure, use
  `reportOnly` and explain in `note`.
- Prefer narrow paths over whole application folders.
- No third-party dependencies.

For removal (the v0.2 — Safe removal milestone):

- Removal is `FileManager.trashItem` only. Never `removeItem`.
- The CLI stays a dry run unless `--apply` is passed; the app always asks for confirmation.

## License

By contributing you agree that your contributions are licensed under the MIT License.
