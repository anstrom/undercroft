# Contributing to Undercroft

Thanks for helping. Undercroft deletes (well, trashes) files on people's Macs, so we keep a high bar for safety.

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
2. Add `<id>.json` with `id`, `name`, `summary`, `paths`, `safeToClear` and optionally `note`.
3. Run `swift test`.
4. In your PR, say where the paths come from (official docs, or what you observed) and the typical size.

You can also open a "New disk-hog rule" issue if you would rather not write the JSON yourself.

## Safety bar for PRs

- Removal is `FileManager.trashItem` only. Never `removeItem`.
- Never act on a path with a component starting with `com.apple.`.
- The CLI stays dry-run unless `--apply` is passed.
- Rules: `safeToClear` is `true` only if the data is regenerated automatically. When unsure, use `false` and explain in `note`.
- Prefer narrow paths over whole application folders.
- No third-party dependencies.

## License

By contributing you agree that your contributions are licensed under the MIT License.
