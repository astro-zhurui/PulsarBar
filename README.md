<h1 align="center">
  <img src="Resources/AppIcon-1024.png" width="144" height="144" alt="PulsarBar"><br>
  PulsarBar
</h1>

<p align="center">
  A lightweight, native macOS menu bar dashboard for <strong>AI coding agent quotas</strong>, <strong>local Mac system telemetry</strong>, and <strong>remote Linux / GPU servers</strong>.<br>
  Created by <a href="https://astro-zhurui.github.io"><strong>Rui Zhu (朱睿)</strong></a> (<a href="https://github.com/astro-zhurui">@astro-zhurui</a>)
</p>

<p align="center">
  <a href="https://github.com/astro-zhurui/PulsarBar/releases/latest"><img src="https://img.shields.io/github/v/release/astro-zhurui/PulsarBar?logo=github&label=release&color=2563eb" alt="Latest Release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111827?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/UI-English%20%C2%B7%20%E4%B8%AD%E6%96%87-0ea5e9" alt="UI: English · 中文">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/astro-zhurui/PulsarBar?color=22c55e" alt="License: MIT"></a>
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
- **Zero-Config First Launch, Bilingual UI & Fast Local Build**
  - Automatically detects locally installed AI coding tools on first launch (Antigravity, Codex, Claude, Cursor, Gemini, Windsurf, Kiro), with one-click re-scan in Preferences and instant hot-reload via `~/.config/pulsarbar/config.json`.
  - Bilingual English & Simplified Chinese interface (`language`: `"system"` auto-detects Chinese on Chinese macOS and English elsewhere, with manual override in Preferences).
  - Zero third-party Swift package dependencies, compiling in ~12 seconds with Apple Command Line Tools (no full Xcode required).

## Install

### Option 1: Ask Your AI Agent to Install (Recommended)

Copy and paste either prompt below into your AI coding agent (Antigravity, Codex, Claude Code, Cursor, etc.), and it will handle downloading, installing, and initial setup for you.

**English**

```text
Please install PulsarBar from https://github.com/astro-zhurui/PulsarBar on my Mac. Check my macOS version (14+) and CPU architecture first. On Apple Silicon (arm64), download the latest arm64 zip from GitHub Releases, unpack it with ditto into /Applications/PulsarBar.app, run `xattr -cr /Applications/PulsarBar.app`, and launch it. On Intel Macs (or if I ask to customize it), clone the repo and run `./Scripts/fetch_engine.sh` followed by `./Scripts/build_app.sh --relaunch`. After launching, check `~/.config/pulsarbar/config.json` and help me configure the AI providers I use locally.
```

**中文**

```text
请帮我在当前 Mac 上安装 PulsarBar（仓库地址：https://github.com/astro-zhurui/PulsarBar）。先检查我的 macOS 版本（需 14+）和芯片架构。如果是 Apple Silicon（arm64），直接从 GitHub Releases 下载最新的 arm64 压缩包，用 ditto 解压并安装到 /Applications/PulsarBar.app，执行 `xattr -cr /Applications/PulsarBar.app` 清除隔离属性后启动。如果是 Intel Mac（或我想自定义源码），请克隆仓库并依次运行 `./Scripts/fetch_engine.sh` 和 `./Scripts/build_app.sh --relaunch`。启动后，再帮我检查 `~/.config/pulsarbar/config.json`，按我本机实际使用的 AI 工具配置好额度监控。
```

### Option 2: Download Prebuilt App (Apple Silicon, macOS 14+)

1. Download the latest `PulsarBar-*-macos-arm64.zip` from [GitHub Releases](https://github.com/astro-zhurui/PulsarBar/releases/latest).
2. Unzip and drag `PulsarBar.app` into `/Applications`.
3. Because the prebuilt app is ad-hoc signed without paid Apple notarization, remove the macOS quarantine attribute once before first launch:

```bash
xattr -cr /Applications/PulsarBar.app
```

### Option 3: Build from Source (macOS 14+)

```bash
# 1. Fetch the MIT-licensed CodexBarCLI engine from upstream steipete/CodexBar
./Scripts/fetch_engine.sh

# 2. Build, ad-hoc sign, install to /Applications/PulsarBar.app, and launch
./Scripts/build_app.sh --relaunch
```

The pre-rendered app icon is included. If you edit `Resources/AppIcon.svg` or `Resources/AppIcon-small.svg`, run `./Scripts/generate_icon.sh` (`brew install librsvg` required).

## Configuration

PulsarBar creates `~/.config/pulsarbar/config.json` automatically on first launch by scanning locally installed AI tools, and hot-reloads whenever you save changes.

Key fields:
- `language`: `"system"` (Chinese on Chinese macOS, English elsewhere), `"en"`, or `"zh"`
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
