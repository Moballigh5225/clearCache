# Working on CacheBar

| File | Purpose |
|---|---|
| `Scanner.swift` | Disk walk, classification rules, saved result |
| `Cleaner.swift` | In-use checks and deletion |
| `App.swift` | Menu bar item, popover, window, command line flags |
| `SelfTest.swift` | Tests, run on a temporary folder |
| `build.sh` | Builds a universal app, signs it ad hoc, runs the tests |

## Commands

- `./build.sh` builds and tests. It must print `self-test passed`.
- `build/CacheBar.app/Contents/MacOS/CacheBar --scan` prints a real scan. Read only.
- `build/CacheBar.app/Contents/MacOS/CacheBar --snapshot <prefix>` saves pictures of the UI. It runs a real scan and replaces the saved result.

## Rules

1. Only put something in `noIssue` if the owning app recreates it with no loss. When unsure, use `rebuildable`.
2. Do not trust a folder name alone when its contents or position can be checked too.
3. Never weaken `Cleaner.refusal`, and never delete on the strength of the saved scan.
4. If usage cannot be read or the log cannot be written, delete nothing.
5. Every new rule needs a test for what it must match and one for what it must not.
6. Tests and agents must never clean real caches. Use temporary folders.
7. Do not add networking, analytics or background scanning without discussion.
8. No em-dashes or en-dashes in code, docs or commits.
