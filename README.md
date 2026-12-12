<p align="center">
  <img src="docs/icon.png" width="128" alt="Sweep app icon">
</p>

<h1 align="center">Sweep</h1>

<p align="center">
  A native macOS app that shows what's filling up your disk and helps you clean it up safely.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-111?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift and SwiftUI">
  <img src="https://img.shields.io/badge/Apple%20Silicon-ready-8B5CF6" alt="Apple Silicon ready">
</p>

<p align="center">
  <img src="docs/screenshots/overview.jpg" alt="Sweep's storage overview: disk gauge, space breakdown and cleanup opportunities" width="900">
</p>

## Features

- **Storage overview** – used and free space, and which folders take the most room.
- **Cleanup sections** – developer caches (npm, Yarn, Go, Homebrew, Xcode…), browser caches, app caches, logs, Docker (images, build cache, volumes separately), chat app media, AI models (Ollama, Hugging Face, LM Studio), Downloads, large files and the Trash.
- **Space Map** – click through folders to see what's big.
- **Applications** – installed apps by size and when you last opened them.
- **Access & Status** (⌘,) – shows which permissions Sweep has and how to fix missing ones.

<table>
  <tr>
    <td><img src="docs/screenshots/developer-caches.jpg" alt="Developer Caches section with items ticked for cleaning"></td>
    <td><img src="docs/screenshots/space-map.jpg" alt="Space Map listing home folders by size"></td>
  </tr>
  <tr>
    <td align="center"><sub>Pick exactly what to clean</sub></td>
    <td align="center"><sub>Explore any folder by size</sub></td>
  </tr>
</table>

## Safe by design

- Scanning only measures sizes. Nothing is removed until you choose it and confirm.
- You pick **Move to Trash** (restorable) or **Delete Permanently** each time.
- Sweep never touches macOS: system folders, Apple's own caches and logs, built-in apps like Safari, anything in `~/Library` outside Caches/Logs/Developer, or credential folders like `~/.ssh`.
- Riskier items (Docker volumes, Xcode archives, simulators) start unticked.

## Requirements

- macOS 14 Sonoma or later
- To build from source: Apple's Command Line Tools (`xcode-select --install`). Xcode isn't needed.

## Installation

### Build from source (recommended)

```bash
git clone https://github.com/<your-username>/sweep.git
cd sweep
./build.sh
```

This creates `Sweep.app` in the folder. Move it to Applications and open it.

### Download a release

If a `Sweep.zip` is attached to a release, unzip it and move **Sweep** to Applications. The release build runs on Apple Silicon Macs only. It isn't notarized by Apple, so the first launch is blocked: open **System Settings → Privacy & Security** and click **Open Anyway**.

## Permissions

| Permission | What it's for | Needed? |
|---|---|---|
| **Full Disk Access** | Measuring and emptying the Trash, seeing other apps' data (Docker, chat apps), scanning without repeated prompts | Recommended |
| Desktop, Documents, Downloads | Finding large files there. macOS asks the first time (not needed with Full Disk Access) | Asked automatically |
| Finder control | A backup way to empty the Trash | Optional |
| Docker Desktop running | Showing and cleaning Docker data | Only if you use Docker |
| Ollama running | Listing and removing individual models | Only if you use Ollama |

Sweep asks for Full Disk Access on first launch. To grant it, open **System Settings → Privacy & Security → Full Disk Access**, click **+** and choose Sweep. **Sweep → Settings…** (⌘,) shows what's granted at any time:

<p align="center">
  <img src="docs/screenshots/settings.jpg" alt="Access and Status settings showing each permission's state" width="440">
</p>

> Sweep isn't signed with an Apple developer certificate, so macOS treats each new build as a different app. After rebuilding, remove the old Sweep entry from Full Disk Access and add the new one.

## How to use

1. Click **Scan Now** (⌘R). A full scan takes under a minute.
2. Open a section in the sidebar, tick what you want to remove, and click **Clean**.
3. Chat app media is cleared inside each app. Sweep's **Open** button takes you there.
4. Use **Space Map** and **Applications** to explore and remove things one at a time.

For a terminal report, run `Sweep.app/Contents/MacOS/Sweep --report` (or `--report devCaches` for a single section).

---

Made with ❤️ by Auro
