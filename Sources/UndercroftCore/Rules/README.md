# Disk-hog rules

Each file in this folder describes one known disk hog (an app or tool whose
caches or data take up lots of space). One file per disk hog, named `<id>.json`.

## Format

```json
{
  "id": "npm",
  "name": "npm cache",
  "summary": "Downloaded package tarballs and metadata cached by npm.",
  "paths": ["~/.npm/_cacache"],
  "safeToClear": true,
  "note": "Optional. Anything the user should know before clearing."
}
```

| Field         | Type            | Required | Description |
|---------------|-----------------|----------|-------------|
| `id`          | string          | yes      | Unique, lowercase, kebab-case. Must match the file name (`<id>.json`). |
| `name`        | string          | yes      | Human-readable name shown in the UI and CLI. |
| `summary`     | string          | yes      | One sentence on what this data is. |
| `paths`       | array of string | yes      | Locations to measure and clear. Each must start with `~/`. `*` is allowed only in the last path component (for example `~/Library/Caches/Google/Chrome/*`). |
| `safeToClear` | bool            | yes      | `true` only if the data is regenerated automatically and clearing it loses nothing the user cares about. |
| `note`        | string          | no       | Extra context, such as what gets rebuilt or slowed down after clearing. |

## Rules of the road

- Never list a path with a component starting with `com.apple.`; Undercroft
  refuses to act on those.
- Prefer narrow paths over whole application folders.
- If you are not sure it is safe, set `safeToClear` to `false` and explain in `note`.
- Removal always moves items to the Trash; nothing is permanently deleted.
