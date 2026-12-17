<p align="center">
  <img src="Resources/AppIcon-1024.png" width="108" height="108" alt="PulsarBar">
</p>

<h1 align="center">PulsarBar</h1>

<p align="center">
  A lightweight, native macOS menu bar dashboard for <strong>AI coding agent quotas</strong>, <strong>local Mac system telemetry</strong>, and <strong>remote Linux / GPU servers</strong>.<br>
  Created by <a href="https://astro-zhurui.github.io"><strong>Rui Zhu (朱睿)</strong></a> (<a href="https://github.com/astro-zhurui">@astro-zhurui</a>)
</p>

<p align="center">
  <img src="Resources/screenshot-usage.png" width="46%" alt="PulsarBar AI Quotas">
  &nbsp;&nbsp;
  <img src="Resources/screenshot-system.png" width="46%" alt="PulsarBar Local Mac and Remote GPU Server Telemetry">
</p>

## Highlights

- **Dual Independent Menu Bar Items (Single Process)**
  - **AI Quota Bar**: Compact native rendering for Antigravity, Codex, Claude, Cursor, Gemini, Copilot, DeepSeek, and more, with 5 switchable layouts (`meterBars`, `stacked`, `rings`, `inlineCompact`, `customTemplate`).
  - **System & Server Bar**: Real-time local Mac CPU%, memory bar, and compact live network throughput (`K/s`, `M/s`, `G/s`) in fixed-width columns that never jitter. Hold `⌘` to reposition each menu bar item independently.
- **Native, Unprivileged Local Mac Telemetry (Zero Subprocesses)**
  - Reads CPU user/system ticks & load (`host_statistics`, `getloadavg`), Activity Monitor-aligned memory/swap/pressure (`host_statistics64`, `vm.swapusage`), wrap-free 64-bit physical NIC throughput (`NET_RT_IFLIST2`, excluding `lo`/`utun` to avoid VPN double-counting), and live block storage read/write throughput via `IOKit` (`IOBlockStorageDriver`).
  - Dual-series 30-second live sparklines for network (`↓`/`↑`) and disk I/O (`R`/`W`), with instant 1-second live refresh when the popover opens and lightweight background sampling when closed.
- **Remote Linux / GPU Server Monitoring (Optional)**
  - Classic `htop`-style CPU/GPU/Memory segmented bars over passwordless SSH, automatically switching to a 1-second live stream while the System popover is open and stopping immediately on close.
  - Supports multi-GPU NVIDIA hosts (`nvidia-smi`), disk capacity, and per-user process counts.
- **Live Hot-Reload Configuration & Fast Local Build**
  - Configure via `~/.config/pulsarbar/config.json` or the built-in Preferences window with instant hot reload.
  - Zero third-party Swift package dependencies, compiling in ~12 seconds with Apple Command Line Tools (no full Xcode required).

## Install

### Option 1: Download Prebuilt App (Apple Silicon, macOS 14+)

1. Download `PulsarBar-1.0.0-macos-arm64.zip` from [GitHub Releases](https://github.com/astro-zhurui/PulsarBar/releases/latest).
2. Unzip and drag `PulsarBar.app` into `/Applications`.
3. Because the prebuilt app is ad-hoc signed without paid Apple notarization, remove the macOS quarantine attribute once before first launch:

```bash
xattr -cr /Applications/PulsarBar.app
```

### Option 2: Build from Source (macOS 14+)

```bash
# 1. Fetch the MIT-licensed CodexBarCLI engine from upstream steipete/CodexBar
./Scripts/fetch_engine.sh

# 2. Build, ad-hoc sign, install to /Applications/PulsarBar.app, and launch
./Scripts/build_app.sh --relaunch
```

The pre-rendered app icon is included. If you edit `Resources/AppIcon.svg` or `Resources/AppIcon-small.svg`, run `./Scripts/generate_icon.sh` (`brew install librsvg` required).

## Configuration

PulsarBar creates `~/.config/pulsarbar/config.json` on first launch and hot-reloads automatically on save.

Key fields:
- `displayMode`: `"merged"` or `"separate"`
- `compactStyle`: `"meterBars"`, `"stacked"`, `"rings"`, `"inlineCompact"`, or `"customTemplate"`
- `providers`: enable/disable any provider supported by `CodexBarCLI` (e.g. `antigravity`, `codex`, `claude`, `cursor`, `gemini`, `copilot`, `deepseek`)
- `localSystem`: configure local Mac monitoring (`enabled`, `separateMenuBar`, `showInMenuBar`, `menuBarStyle`: `"cpuMem"` / `"cpuMemNet"` / `"allCompact"`, `refreshIntervalSeconds`)
- `servers`: optional list of SSH hosts (from `~/.ssh/config`) for remote Linux/GPU telemetry (hidden when unconfigured)

## Author

- **Rui Zhu (朱睿)** · [GitHub](https://github.com/astro-zhurui) · [Homepage](https://astro-zhurui.github.io)

## License & Third-Party Attribution

- **PulsarBar** source code, UI design, and original app icon are Copyright © 2026 **Rui Zhu**, licensed under the [MIT License](LICENSE).
- The embedded quota-probing engine (`CodexBarCLI`, fetched via `./Scripts/fetch_engine.sh`) and monochrome provider SVG icons are derived from Peter Steinberger's [CodexBar](https://github.com/steipete/CodexBar) under the MIT License (see [THIRD-PARTY-LICENSES/CodexBar-LICENSE](THIRD-PARTY-LICENSES/CodexBar-LICENSE)).
- All third-party product names, logos, and brands are the property of their respective owners and are used strictly for identification purposes. PulsarBar is an independent open-source project and is not affiliated with Apple, Google, OpenAI, Anthropic, or any other listed provider.
