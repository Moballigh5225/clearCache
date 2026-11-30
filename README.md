<div align="center">

<img src="assets/banner.svg" alt="CacheBar: see what fills your Mac, clean only what apps can recreate" width="100%">

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=for-the-badge&logo=apple&logoColor=white) ![Swift](https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white) ![SwiftUI](https://img.shields.io/badge/SwiftUI-0A84FF?style=for-the-badge&logo=swift&logoColor=white) ![No dependencies](https://img.shields.io/badge/Dependencies-0-8B5CF6?style=for-the-badge) [![MIT license](https://img.shields.io/badge/License-MIT-22C55E?style=for-the-badge)](LICENSE)

**A small macOS menu bar app that shows what is using your disk<br>and removes cache that apps recreate by themselves.**

[Install](#-install) &nbsp;·&nbsp; [Use](#-use) &nbsp;·&nbsp; [What it deletes](#-what-it-deletes) &nbsp;·&nbsp; [Safety](#-safety)

</div>

> [!WARNING]
> **Early version.** Cleaning deletes permanently, not to the Trash. It has been used for real cleaning on one Mac only. Keep a backup and start with one app.

## ✨ Features

| Feature | What it does |
|---|---|
| 🔍 **Whole disk scan** | Sorts everything it can read into clear categories |
| 🧠 **No fixed app list** | Finds most caches by folder structure, even for apps it has never heard of |
| ✅ **You choose** | Nothing is ticked by default, and you confirm before anything is deleted |
| 🚦 **In-use check** | Skips cache that a running app seems to be using |
| 🔒 **Private** | Makes no network requests |

## 🚀 Install

Needs macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Moballigh5225/clearCache.git
cd clearCache
./build.sh
mkdir -p ~/Applications
ditto build/CacheBar.app ~/Applications/CacheBar.app
open ~/Applications/CacheBar.app
```

> [!TIP]
> For complete totals, allow CacheBar in **System Settings > Privacy & Security > Full Disk Access**. After a rebuild you may need to remove it there and add it again.

## 🖱 Use

1. **Scan:** click the green drive icon in the menu bar and press **Scan**. If the icon is hidden, open CacheBar again from Spotlight.
2. **Tick:** choose the apps to clean. Apps in use cannot be ticked.
3. **Clean:** press **Clean**, check the total, then press **Delete**.

## 🧹 What it deletes

| | Category | Can delete? |
|---|---|---|
| 🟢 | Browser, Electron and macOS web, script and graphics caches | Yes |
| 🟢 | npm, Bun, Homebrew, pip and Go caches | Yes |
| 🟢 | Old editor extensions and downloaded installers | Yes |
| 🟠 | Rebuildable: `node_modules`, `.venv`, `.next`, conda packages | View only |
| 🔵 | Docker, projects, apps, app data, personal files, system | View only |

The exact rules are in [Scanner.swift](Scanner.swift).

## 🛡 Safety

- Every folder is checked again just before it is deleted.
- The in-use check is best effort, so quit the apps you are cleaning.
- If CacheBar cannot tell what is in use, it deletes nothing.
- Every deletion is logged in `~/Library/Logs/CacheBar.log`. Remove private paths before sharing it.

<details>
<summary><b>🗑 Uninstall</b></summary>

Quit CacheBar, then:

```bash
rm -rf ~/Applications/CacheBar.app ~/Library/Application\ Support/CacheBar
rm -f ~/Library/Logs/CacheBar.log
defaults delete local.cachebar
```

</details>

<div align="center">
<br>

Released under the [MIT License](LICENSE). If CacheBar helps you, leave a ⭐

</div>
