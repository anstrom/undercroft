# Disk-hog rules

Each file in this folder describes one known disk hog: an app or tool whose caches or data take
up lots of space. One file per rule, named `<id>.json`. Rules are read-only descriptions;
Undercroft uses them to find and measure locations, never to change them.

## Format

```json
{
  "schemaVersion": 1,
  "id": "npm",
  "name": "npm cache",
  "summary": "Package tarballs and metadata cached by npm.",
  "targets": [
    { "path": "~/.npm/_cacache", "kind": "cache", "note": "Optional context." }
  ],
  "quitApps": ["com.example.App"],
  "source": "https://docs.npmjs.com/cli/v10/commands/npm-cache"
}
```

| Field           | Type   | Required | Description |
|-----------------|--------|----------|-------------|
| `schemaVersion` | int    | yes      | Must be `1`. Files with another version are rejected. |
| `id`            | string | yes      | Unique. Must equal the file name without `.json`. |
| `name`          | string | yes      | Human-readable name shown in the UI and CLI. |
| `summary`       | string | yes      | One sentence on what this data is. |
| `targets`       | array  | yes      | Locations to measure; see below. |
| `quitApps`      | array of string | no | Bundle identifiers of apps to quit before touching the data. |
| `source`        | string | yes      | Absolute `https` URL (with a host) of vendor documentation or a reproducible observation that backs the locations. |

Each target has:

| Field  | Type   | Required | Description |
|--------|--------|----------|-------------|
| `path` | string | yes      | Location starting with `~/`. |
| `kind` | string | yes      | `cache`: the app recreates the data on its own (caches, build products). `reportOnly`: shown for information only because it may hold something the user cares about (messages, projects, backups, VM disks, build logs and test results). |
| `note` | string | no       | Extra context, such as what is rebuilt after clearing, or why a target is `reportOnly`. |

## Path rules

A rule that breaks these fails to load:

- Starts with `~/`; printable ASCII only; no empty, `.` or `..` components.
- `*` is the only wildcard, and it is allowed only in the last component (for example
  `~/Library/Caches/x/*.tmp`). Hidden entries match only when the pattern starts with `.`.
- `?`, `[`, `]` and `\` are rejected: the matcher would treat them as pattern syntax.
- At least three components below `~`, so `~/*`, `~/Documents` and `~/Library/Caches` are
  rejected. The exception is a hidden tool folder with two components and no `*`, such as
  `~/.npm/_cacache`.
- No component naming Apple data: one containing `com.apple.` at a dot boundary (such as
  `com.apple.…`, `group.com.apple.…`, `<TEAMID>.com.apple.…`) or Shortcuts' `is.workflow.…`.
- Symbolic links are never followed, neither the location itself nor a folder on the way to it.
- Paths are checked again when a rule is evaluated; an invalid one is reported, not scanned.

## Rules of the road

- Prefer narrow paths over whole application folders.
- If you are not sure a path is a pure cache, make it `reportOnly` and explain in `note`.
- Cite the source in the PR that adds or changes a rule.
