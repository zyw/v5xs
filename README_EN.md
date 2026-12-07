<p align="center"><a href="README.md">简体中文</a> | <strong>English</strong></p>

# v5xs

Keep a lively little animal in your macOS menu bar — it runs faster the busier your system gets — while you monitor CPU, GPU, memory, disk, network, temperature, and audio/privacy activity in real time, and deeply clean up unwanted apps and startup items.

v5xs is a native macOS menu-bar system monitor written in **SwiftUI + AppKit**. It shows a single animal silhouette in the menu bar: the busier the system, the faster it runs, staying smooth even at low load. Left-click opens the floating monitor panel; right-click swaps the character, switches themes, or opens Settings.

<p align="center">
  <img src="promo/v5xs-shipinhao-cover-landscape.png" width="100%" alt="v5xs v0.3.2 promotional overview" />
</p>

<p align="center">
  🎬 <strong>Promo Videos</strong>:
  <a href="promo/v5xs-shipinhao-24s-clean-workflow-landscape-groove.mp4">24s Landscape Promo (WeChat Channels)</a> ·
  <a href="promo/v5xs-douyin-24s-dark-cinema-portrait-synthwave.mp4">24s Dark Portrait (Douyin)</a> ·
  <a href="promo/v5xs-xiaohongshu-24s-pastel-island-portrait-upbeat.mp4">24s Light Portrait (Xiaohongshu)</a> ·
  <a href="promo/v5xs-promo-60s.mp4">60s Full Walkthrough</a>
</p>

## ✨ Features

- **21 Animated Menu Bar Animals**: runs at your CPU's pace; choose from 21 characters (Cat, Rabbit, Sprinter, Bolt, Dragon, Panda, Tiger, Cheetah, Wolf, Deer, Squirrel, Kangaroo, Swallow, Swimmer, Dog, Horse, Dinosaur, Frog, Chicken, Duck, and Fish). A logo icon shows while animation is paused, with on-demand animation timers.
- **Real-Time System Monitoring**: CPU usage & core topology, GPU activity & temperature (`GPU xx°C · Chip`), Activity Monitor–aligned memory & pressure (`Normal` / `Elevated` / `High` + compressed memory), disk usage health scoring & read/write throughput, network up/down chart, and thermal state.
- **Compact Media & Privacy Card**: adjust default output device volume, mute/unmute with one click, and jump straight to macOS Sound Settings; uses the CoreAudio process object API alongside Camera and Microphone indicators to show which app is actively playing audio.
- **Peripheral Battery**: accurately distinguishes Mac battery states (`Charging` / `Connected to Power` / `On Battery`), displayed in circular rings alongside connected Bluetooth mice and keyboards.
- **Top 10 High-Usage Processes**: scrollable top 10 list sorted by memory or CPU; protected process guard prevents terminating core macOS/session processes; **Terminate** sends a standard quit event to GUI apps first, while **Force Quit** asks for confirmation and uses a two-stage grace period.
- **Home Hidden Files Manager**: Scans every hidden file and folder in your home directory, backed by a 50+ entry dotfile knowledge base with four risk levels (`Safe` / `Caution` / `Dangerous` / `Protected`); supports seven-color tags & searchable notes, filtering by category / tag / keyword, trash-backed deletion with one-click undo, and one-click safe cleanup of whitelisted caches; nested child items get hover actions & context menus (open in terminal / editor, copy name / path), with nested-aware delete & undo that keeps parent sizes in sync.
- **Deep App Uninstaller**: click **App Manager** at the top of the panel to open a dedicated window; sort by name / size / last-used / install date; scans remnants across `~/Library`, underscore bundle IDs, `Vendor/Product` subfolders, `~/.*`, XDG directories, and `/var/folders/.../T/`; keeps `Group Containers` opt-in, filters symlinks & high-risk dotfiles, and runs `launchctl bootout` before trashing `LaunchAgents`; selections survive refreshes.
- **Startup Items Manager**: lists login items, LaunchAgents & LaunchDaemons grouped by source, with one-click enable / disable and summary cards for total / enabled items.
- **Four Built-in Themes**: **Forest (Dark)**, **Midnight (Dark)**, **Mist (Light)**, and **Warm Paper (Light)** applied consistently across all windows, paired with a global `4pt` trackless hover-only overlay scrollbar.
- **App List Caching**: scan results are cached locally; the cache duration is adjustable in Settings (default 30 days).
- **Automatic Updates**: downloads, verifies, replaces and relaunches on background threads — or just notifies you and lets you decide when to install. Supports rendered Markdown release notes and Ed25519-signed manifests.
- **Configurable Refresh Rate**: 0.5 / 1 / 2 / 5 seconds, applied immediately; lightweight core metrics (CPU / GPU / memory / disk / network / temperature / battery) sample continuously while awake, while heavy collectors (processes, privacy, peripherals) run only when the panel is visible, with post-sleep chart gaps cleaned up automatically.
- **Three Languages**: Simplified Chinese, Traditional Chinese and English, switchable in Settings without a restart.

## 📸 Screenshots

| 🖥️ Monitor (Forest) | 📁 Home Hidden Files (Forest) | 🗑️ Uninstaller (Forest) | ⚙️ Startup Items (Forest) | ⚙️ Settings & Themes |
| --- | --- | --- | --- | --- |
| <img src="images/monitor2.png" width="180" alt="Monitor panel" /> | <img src="images/home3.png" width="220" alt="Home Hidden Files" /> | <img src="images/uninstall1.png" width="220" alt="Uninstaller" /> | <img src="images/start-item4.png" width="220" alt="Startup items" /> | <img src="images/setting1.png" width="200" alt="Settings & Themes" /> |
| Live metrics, volume & privacy card, Top 10 processes | 50+ dotfile knowledge base, 4-level risk tags & notes | Multi-path remnant scan & per-item review | Grouped login items & background agents | 21 animals, 4 themes, monitoring & language settings |

### 🎨 Four Themes

| Forest (Dark) | Midnight (Dark) | Mist (Light) | Warm Paper (Light) |
| --- | --- | --- | --- |
| <img src="images/monitor2.png" width="210" alt="Monitor panel in Forest Dark theme" /> | <img src="images/monitor3.png" width="210" alt="Monitor panel in Midnight Dark theme" /> | <img src="images/monitor4.png" width="210" alt="Monitor panel in Mist Light theme" /> | <img src="images/monitor1.png" width="210" alt="Monitor panel in Warm Paper Light theme" /> |

<details>
<summary>📂 Expand to view more theme screenshots (Home Hidden Files / Uninstaller / Startup Items) & promo assets</summary>

#### Home Hidden Files (Four Themes)

| Forest (Dark) | Midnight (Dark) | Mist (Light) | Warm Paper (Light) |
| --- | --- | --- | --- |
| <img src="images/home3.png" width="210" alt="Home Hidden Files Forest Dark" /> | <img src="images/home4.png" width="210" alt="Home Hidden Files Midnight Dark" /> | <img src="images/home.png" width="210" alt="Home Hidden Files Mist Light" /> | <img src="images/home2.png" width="210" alt="Home Hidden Files Warm Paper Light" /> |

#### App Uninstaller (Four Themes)

| Forest (Dark) | Midnight (Dark) | Mist (Light) | Warm Paper (Light) |
| --- | --- | --- | --- |
| <img src="images/uninstall1.png" width="210" alt="Uninstaller Forest Dark" /> | <img src="images/uninstall2.png" width="210" alt="Uninstaller Midnight Dark" /> | <img src="images/uninstall3.png" width="210" alt="Uninstaller Mist Light" /> | <img src="images/uninstall4.png" width="210" alt="Uninstaller Warm Paper Light" /> |

#### Startup Items Manager (Four Themes)

| Forest (Dark) | Midnight (Dark) | Mist (Light) | Warm Paper (Light) |
| --- | --- | --- | --- |
| <img src="images/start-item4.png" width="210" alt="Startup Items Forest Dark" /> | <img src="images/start-item3.png" width="210" alt="Startup Items Midnight Dark" /> | <img src="images/start-item2.png" width="210" alt="Startup Items Mist Light" /> | <img src="images/start-item1.png" width="210" alt="Startup Items Warm Paper Light" /> |

#### Promo Covers & Videos

| WeChat Channels Cover (Clean Workflow) | Douyin Cover (Dark Cinema) | Xiaohongshu Cover (Pastel Island) |
| --- | --- | --- |
| <img src="promo/v5xs-shipinhao-cover-landscape.png" width="280" alt="v5xs WeChat Channels landscape cover" /> | <img src="promo/v5xs-douyin-cover-landscape.png" width="280" alt="v5xs Douyin landscape cover" /> | <img src="promo/v5xs-xiaohongshu-cover-landscape.png" width="280" alt="v5xs Xiaohongshu landscape cover" /> |

| WeChat Channels Portrait (3:4) | Douyin Portrait (3:4) | Xiaohongshu Portrait (3:4) |
| --- | --- | --- |
| <img src="promo/v5xs-shipinhao-cover-portrait.png" width="220" alt="v5xs WeChat Channels portrait cover" /> | <img src="promo/v5xs-douyin-cover-portrait.png" width="220" alt="v5xs Douyin portrait cover" /> | <img src="promo/v5xs-xiaohongshu-cover-portrait.png" width="220" alt="v5xs Xiaohongshu portrait cover" /> |

- 🎬 [24s Landscape Promo (WeChat Channels · Clean Workflow)](promo/v5xs-shipinhao-24s-clean-workflow-landscape-groove.mp4)
- 🎬 [24s Dark Portrait Promo (Douyin · Dark Cinema)](promo/v5xs-douyin-24s-dark-cinema-portrait-synthwave.mp4)
- 🎬 [24s Light Portrait Promo (Xiaohongshu · Pastel Island)](promo/v5xs-xiaohongshu-24s-pastel-island-portrait-upbeat.mp4)
- 🎬 [60s Full Walkthrough](promo/v5xs-promo-60s.mp4)

</details>

> Earlier design docs and a clickable prototype for the uninstaller are in [docs/uninstall-design.md](docs/uninstall-design.md) and [docs/uninstall-prototype.html](docs/uninstall-prototype.html) (the prototype uses demo data and never moves files).

## 🚀 Installation

### Run directly (recommended)

Download the latest DMG from [Releases](../../releases) (e.g. `v5xs-0.3.2-macOS-26.4-arm64.dmg`) and drag v5xs into the “Applications” folder.

> Gatekeeper may block the first launch (the build is ad-hoc signed); allow it under System Settings → Privacy & Security.
> Once `0.1.x`, `0.2.x`, `0.3.0`, `0.3.1` or `0.3.2` is installed, later versions can update themselves from within the app.

### Build from source

Requires **macOS 14+**, **Swift 6** and a matching macOS SDK. A full Xcode installation is recommended:

```bash
swift test
swift build
./scripts/build-app.sh
open dist/v5xs.app
```

If the Command Line Tools compiler and SwiftPM library versions don't match on your machine, use the scripts directly (no full Xcode needed):

```bash
bash scripts/test-local.sh   # run tests
bash scripts/build-app.sh    # build the .app
open dist/v5xs.app
```

To build the DMG (with a drag-to-Applications install window):

```bash
bash scripts/build-dmg.sh
```

> The DMG script uses `uv` to fetch `dmgbuild`. To use a specific SDK, set `MACOS_SDK=/path/to/MacOSX.sdk`.

Package the static website:

```bash
bash scripts/build-website.sh
```

This produces a deployable `website/dist/` (both language pages plus all image and video assets) and `dist/v5xs-website-<version>.zip`. The script verifies that every referenced asset exists.

## 🖱️ Usage

- **Left-click the menu bar animal**: open / close the monitor panel.
- **Right-click the menu bar animal**: switch character, switch among the 4 themes, pause animation, enable launch at login, check for updates, open Settings, or quit.
- **Click “App Manager” at the top of the panel**: open the App Manager window, with three tabs at the top: **Uninstall / Startup Items / ~ Hidden Files**.
- **Media & Privacy card**: drag the slider to adjust default output volume, click the speaker icon to mute/unmute, or click the gear icon to open macOS Sound Settings (hover to see the active output device name); below it, live indicators show Camera, Microphone, and Audio Output usage.
- **Right-click menu → Check for Updates…**: opens Settings on the “Updates” section and checks immediately; the item shows the version number once an update is found.
- **Right-click menu → Settings…**: opens Settings, always on the “General” page. A sidebar splits it into General / Monitoring / Updates / Language / About.

## 🧭 Data & Limitations

- CPU usage, memory, disk, network, Mac battery and processes come from live system data.
- CPU core counts and P/E-core topology are read from `ProcessInfo` / `sysctl`; GPU core count and activity come from System Profiler / `IOAccelerator`.
- CPU / GPU temperatures are read from SMC keys verified on a `Mac14,2` (MacBook Air M2), displaying `GPU xx°C · Chip` at the bottom of the Thermal card. On other models or when unavailable they show “—” while thermal state continues to work.
- Memory calculation uses `(internal - purgeable) + wired + compressor` to align with Activity Monitor, displaying memory pressure (`Normal` / `Elevated` / `High`) and compressed memory.
- The top score is an **estimate** based on thermal state, CPU, memory usage, and disk utilization (> 85% applies a penalty) — not a hardware diagnostic. Battery status distinguishes `Charging`, `Connected to Power`, and `On Battery`.
- Audio output detection uses the CoreAudio process object API to identify apps currently playing audio alongside Camera and Microphone indicators.
- Uninstaller: last-used comes from Spotlight (shows “unknown” when unavailable); sizes are scanned estimates. Related files are matched across the current user's `~/Library`, underscore bundle IDs, `Vendor/Product` subfolders, `~/.*`, XDG directories (`~/.config`, `~/.cache`, `~/.local`), and `/var/folders/.../T/`; symlinks and high-risk paths (`~/.ssh`, `~/.git`, `~/.zshrc`, etc.) are filtered out; `Group Containers` and files of unclear ownership are unchecked by default; `~/Library/LaunchAgents/*.plist` files are unloaded with `launchctl bootout` before moving to Trash. The app list is cached locally (default 30 days, adjustable in Settings).
- Startup items: login items, LaunchAgents & LaunchDaemons are shown grouped by source. User-level agents can be toggled directly; system agents & daemons require admin privileges; third-party login items are best managed in “System Settings → General → Login Items”.
- Top 10 processes resolve full path and start time via `libproc` / `sysctl`, so non-GUI processes — java, helpers, daemons — work too; a protected process guard blocks terminating core system processes (`kernel_task`, `launchd`, `WindowServer`, `Dock`, `Finder`, self, and other-user processes). **Terminate** sends a standard quit event to GUI apps without escalating to `SIGKILL`; **Force Quit** prompts for confirmation, allows a `0.8s` `SIGTERM` grace period, and re-verifies path and start time to avoid killing a recycled PID. **Sandbox distribution cannot use these cross-app termination operations**.

## 🔄 Automatic Updates

v5xs can download, verify, replace and relaunch itself — or simply notify you and let you decide when to install.
**User-facing guide: [docs/auto-update-guide.md](docs/auto-update-guide.md).**

1. On launch it checks in the background if the last check is older than 24 hours; you can also trigger it from the right-click menu or Settings.
2. The client fetches the `update.json` manifest from `V5XSUpdateFeedURL` in `Info.plist` via `URLSession` — a fixed-name file published as a **GitHub Release asset** (`releases/latest/download/update.json` always points at the newest; override with `V5XS_UPDATE_FEED` for local testing).
3. The manifest carries the version, build number, minimum system version, Markdown release notes, per-architecture download URL / size / SHA-256, and an **Ed25519 signature**.
4. The client compares `CFBundleVersion` (falling back to semantic version when equal); a newer build is accepted only after the signature verifies.
5. "Download Update" runs on background threads: download → SHA-256 check → mount DMG → verify bundle ID → copy into a staging dir on the same volume. If automatic restart is off, click "Update and Restart" beside the version; otherwise the app quits immediately, the script swaps the bundle atomically (rolling back on failure), and the app relaunches.

Three progressive toggles in the Updates page: auto-check (on), auto-download (off), auto-install (off).

Publishing uses `scripts/make-update-manifest.sh`, which signs the manifest by default and pairs with [.github/workflows/publish-update-feed.yml](.github/workflows/publish-update-feed.yml) to upload `update.json` as a release asset. A signing secret must be configured in the repository first — see [docs/update-signing.md](docs/update-signing.md); release flow in [docs/update-publish.md](docs/update-publish.md); design comparison in [docs/update-research.md](docs/update-research.md).

<p align="center">
  <img src="website/assets/update-settings.png" width="420" alt="Updates section in Settings" />
</p>

**Security model**: the build is ad-hoc signed, so code-signature verification can't establish identity. The trust root for updates is the **Ed25519 public key compiled into the app** — a manifest is only accepted if it carries a signature made with the matching private key. This matters because the SHA-256 inside a manifest comes from the same HTTPS response as the manifest itself: if the feed is hijacked, both can be swapped together and checksums prove nothing.

Hard checks before installing (any failure aborts): manifest signature → package size & SHA-256 → bundle ID inside the package → free disk space → whether the app runs from a read-only location → whether multiple instances are running.

**Known limits**: no downgrade path; when `/Applications` is not writable the app tells you to install manually rather than failing silently.

## ✅ Tested Environment

| Item | Version / Model |
| --- | --- |
| OS | macOS 26.4 (build 25E246) |
| Chip | Apple M2 (arm64) |
| Machine | MacBook Air (Mac14,2) |
| Toolchain | Swift 6 / macOS SDK |

> Temperature reading is validated against the `Mac14,2` SMC keys; on other machines the related metrics show “—” while everything else is unaffected (see “Data & Limitations”).

## 🧰 Tech Stack

- Swift 6 · SwiftUI · AppKit · Charts · CoreAudio
- Swift Package Manager (`Package.swift`)
- Sampling: CPU / GPU / network use the configurable refresh rate (default 1s; 0.5 / 1 / 2 / 5s); temperature and other metrics less frequently; bounded in-memory history.
- Localization: runtime string table injected through the SwiftUI environment; switching language needs no restart.
- Update verification: CryptoKit (Ed25519 + SHA-256).

## 📄 License

[MIT](LICENSE) © 2026 [zhuyanwei](mailto:zyw090111@163.com)

## 🙏 Credits

- UI design references: [docs/prototype.svg](docs/prototype.svg) and [docs/uninstall-design.md](docs/uninstall-design.md).
- Uninstaller interaction concept inspired by [Mole](https://github.com/tw93/Mole) (independent implementation, no dependency).

## ⭐ Star History

If you like this project, give it a ⭐! Here's the growth trend:

<p align="center">
  <a href="https://star-history.com/#zyw/v5xs&Date">
    <img src="https://api.star-history.com/svg?repos=zyw/v5xs&type=Date" alt="v5xs Star History" width="80%">
  </a>
</p>
