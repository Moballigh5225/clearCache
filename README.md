# CacheBar

A small macOS menu bar app that scans the whole disk, shows where the space went, and removes cache that apps recreate by themselves.

Native SwiftUI, no dependencies, no network access, no background scanning.

> **Early version.** Cleaning deletes permanently, not to the Trash. It has been tested on temporary folders and used for real cleaning on one Mac only. Keep a backup and start with one app.

## What it shows

| Category | Can CacheBar delete it? |
|---|---|
| No issue to remove: web, script and graphics caches, package downloads, old editor extensions | Yes, after confirmation |
| Rebuildable: `node_modules`, `.venv`, `.next`, conda packages, offline site caches | No, view only |
| Docker and VMs, projects, applications, app data, developer tools, personal files, Trash, system | No, view only |

Caches are mostly recognised by folder structure, so apps CacheBar has never heard of are found too.

<details>
<summary>Everything in "No issue to remove"</summary>

Inside `~/Library/Application Support`, `~/Library/Caches` and `~/Library/Containers`:

- Chromium and Electron web, compiled script and graphics caches
- Firefox web cache (`cache2`)
- macOS URL cache (`fsCachedData`)
- Browser updater download caches
- Editor compiled script cache (`CachedData`) and downloaded extension installers (`CachedExtensionVSIXs`)

Elsewhere in the home folder:

- npm, Bun, Homebrew, pip and Go download or build caches. The Bun cache is included only when it has no `links` folder.
- Editor extensions marked obsolete and no longer registered by the editor

The exact rules are in `Classifier.match` in [Scanner.swift](Scanner.swift).

</details>

## Install

Needs macOS 14 or later and the Xcode Command Line Tools with Swift 5.9 or later (`xcode-select --install`). The full Xcode app is not needed.

```bash
git clone https://github.com/Moballigh5225/clearCache.git
cd clearCache
./build.sh
mkdir -p ~/Applications
ditto build/CacheBar.app ~/Applications/CacheBar.app
open ~/Applications/CacheBar.app
```

There is no prebuilt download. `build.sh` builds a universal app, signs it ad hoc and runs the self-test. It must end with `self-test passed`.

To update, quit CacheBar, run `git pull` and `./build.sh`, then repeat the last two commands above.

## Use

1. Click the drive icon in the menu bar and press **Scan**. Scanning never deletes anything, and the result is kept after you quit.
2. Under **No issue to remove**, every app not in use is **ticked by default**. Untick what you want to keep. Apps marked **in use** cannot be ticked: quit them first.
3. Press **Clean**. CacheBar checks again what is in use, so an app you have quit since the scan is now included. Check the list and the total before pressing **Delete**. **This cannot be undone.** Press **Keep** to go back.
4. To see what was deleted or skipped, choose **Show Clean Log** from the More menu.

Other categories are view only. Hover over a row to see its path, or click it to show it in Finder.

To scan from a terminal without deleting anything:

```bash
~/Applications/CacheBar.app/Contents/MacOS/CacheBar --scan
```

### Full Disk Access

For complete totals, allow CacheBar in System Settings > Privacy & Security > Full Disk Access. The app is signed ad hoc, so macOS may ask again after each rebuild.

## Safety

Before deleting each folder, CacheBar checks again that:

- it is inside your home folder and the path does not go through a link
- the rules still recognise it as safe cache
- no running app appears to be using it; if that cannot be determined, nothing is deleted
- the deletion can be written to `~/Library/Logs/CacheBar.log`

In-use detection is best effort. Quit the apps you are cleaning.

## Privacy

Nothing leaves your Mac. The last scan, which contains file paths, is saved in `~/Library/Application Support/CacheBar/last-scan.json`. Remove paths you consider private before sharing a scan or log in an issue.

## Troubleshooting

| Problem | Fix |
|---|---|
| No icon in the menu bar | The notch or a full menu bar may be hiding it. Open CacheBar again from Spotlight to get its window. |
| Totals too low, many items not readable | Allow Full Disk Access, then quit and reopen CacheBar. |
| Full Disk Access is on but has no effect after a rebuild | Remove CacheBar from that list with the minus button and add it again. |
| An app stays "in use" after closing its window | Quit it fully with Command Q. A background helper may also hold its files open. |
| Cache comes back after cleaning | Expected. Apps recreate it as you use them. |

## Limits

- APFS clones and snapshots can make the space gained smaller than shown.
- Folders macOS does not let the app read are counted under "macOS, swap, snapshots, unreadable".
- Intel builds compile but have not been run on an Intel Mac.

## Uninstall

Quit CacheBar, then:

```bash
rm -rf ~/Applications/CacheBar.app ~/Library/Application\ Support/CacheBar
rm -f ~/Library/Logs/CacheBar.log
defaults delete local.cachebar
```

## Contributing

Run `./build.sh` before sending a change. Please keep these rules:

- Put something in `noIssue` only if the owning app recreates it with no loss. When unsure, use `rebuildable`.
- Every new rule needs a test in `SelfTest.swift` for what it must match and one for what it must not.
- Never weaken the checks in `Cleaner.swift`, and never clean real caches in a test.

## License

[MIT](LICENSE)
