# CacheBar

A small macOS menu bar app that shows what is using your disk and removes cache that apps recreate by themselves.

Built with Swift and SwiftUI. No dependencies, no network access.

> **Early version.** Cleaning deletes permanently, not to the Trash. It has been used for real cleaning on one Mac only. Keep a backup and start with one app.

## Install

Needs macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Moballigh5225/clearCache.git
cd clearCache
./build.sh
mkdir -p ~/Applications
ditto build/CacheBar.app ~/Applications/CacheBar.app
open ~/Applications/CacheBar.app
```

For complete totals, allow CacheBar in System Settings > Privacy & Security > Full Disk Access. After a rebuild you may need to remove it there and add it again.

## Use

1. Click the drive icon in the menu bar and press **Scan**. If the icon is hidden, open CacheBar again from Spotlight.
2. Tick the apps to clean. Nothing is ticked by default, and apps in use cannot be ticked.
3. Press **Clean**, check the total, then press **Delete**.

## What it can delete

Only items under **No issue to remove**:

- Browser, Electron and macOS web, script and graphics caches
- npm, Bun, Homebrew, pip and Go caches
- Old editor extensions and downloaded installers

Everything else, such as projects, Docker, app data and personal files, is view only. The exact rules are in [Scanner.swift](Scanner.swift).

## Safety

- Every folder is checked again just before it is deleted.
- Cache that looks in use is skipped. This is best effort, so quit the apps you are cleaning.
- If CacheBar cannot tell what is in use, it deletes nothing.
- Every deletion is logged in `~/Library/Logs/CacheBar.log`. Remove private paths before sharing it.

## Uninstall

Quit CacheBar, then:

```bash
rm -rf ~/Applications/CacheBar.app ~/Library/Application\ Support/CacheBar
rm -f ~/Library/Logs/CacheBar.log
defaults delete local.cachebar
```

## License

[MIT](LICENSE)
