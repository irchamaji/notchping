# NotchPing

Minimal, open-source macOS ambient notch monitor that turns your MacBook physical notch outline into a unified peripheral status indicator and interactive alert surface for **network latency (ICMP Ping)** and **AI coding agents** (Claude Code, Gemini CLI, Antigravity, Codex, Cursor, Herdr, and generic CLI scripts).

<p align="center">
  <img src="docs/demo.gif" alt="NotchPing ambient notch stroke animation showing healthy green fade-out, moderate yellow beat, high/RTO red beat, and hover latency pill" width="760" />
</p>

## Features

- **Ambient Winged Notch Hairline (`‾\_/‾`):** Customizable Retina hairline (`0.50–3.00 pt`) with tapered horizontal tips, adjustable glow, and SkyLight Space pinning so the stroke stays locked to the physical notch across Space swipes.
- **Unified Priority Queue Compositor:** Multiple signal modules share the notch cleanly without overlapping:
  1. **Ping Alert (`> 120 ms` / RTO / loss):** Red urgent symmetrical beat.
  2. **AI Needs Approval / Error:** Amber / Red rapid **2x burst** wave (`0.15s` stagger) repeating until resolved.
  3. **AI Running:** Cyan calm symmetrical beat while an agent is thinking or executing tools.
  4. **Ping Moderate (`50–120 ms`):** Yellow calm symmetrical beat.
  5. **AI Done:** Green **2x burst** wave that holds briefly and fades out cleanly.
  6. **Ping Healthy (`< 50 ms`):** Green sweep on startup/recovery, then fades out so the notch stays invisible when idle.
- **Expanding Notch Alerts for AI Agents:** Interactive notch card grows smoothly from the notch when an AI agent needs input, hits an error, or finishes a task — with priority queueing ("Needs you" first), hover-to-hold, flick-up to dismiss, click-to-focus, per-type sounds, and optional Liquid Glass accents on macOS 26+.
- **AI Agent Integrations & Local Unix Socket:**
  - Local `0600` Unix domain socket (`~/Library/Application Support/NotchPing/agent.sock`) accepting both HTTP POST (`curl --unix-socket`) and raw JSON lines (`nc -U`), with auto-TTL and PID exit watchers.
  - **Direct Herdr Monitoring:** Automatically subscribes to Herdr's `hc events --json` stream (no Herdr mod required), extracting questions/summaries and focusing terminals on click.
  - **One-click Hook Setup** in Settings (non-destructive JSON merge) for **Claude Code** (`~/.claude/settings.json`), **Gemini CLI** (`~/.gemini/settings.json`), **Antigravity** (`~/.gemini/config/hooks.json`), **Codex** (`~/.codex/hooks.json`), and **Cursor** (`~/.cursor/hooks.json`).
  - **Generic CLI (`notchctl`):** Send manual states (`running`, `attention`, `done`, `error`, `clear`, with optional `--message`, `--space`, `--tab`) or wrap any command (`notchctl wrap --label "Build" -- xcodebuild ...`).
- **Merged Hover Status Pill:** Hover over the notch to reveal live latency and active AI agent status in a compact capsule without intercepting clicks.
- **Fullscreen Auto-Hide:** Automatically hides during fullscreen videos (YouTube, movies, native fullscreen Spaces).
- **Sidebar Settings (`⌘,`) & Live State Previews:** Native macOS sidebar layout (**Overview**, **Ping**, **AI Agents**, **Appearance**, **Updates**) with live per-state preview controls for every Ping and AI Agent animation.
- **Zero-Root Native ICMP:** Uses Darwin `SOCK_DGRAM` `IPPROTO_ICMP` / `IPPROTO_ICMPV6` sockets directly (no root privileges, no `/sbin/ping` subprocesses).
- **Auto-Updates:** Built-in [Sparkle 2](https://sparkle-project.org/) updater with Ed25519-signed `.dmg` releases.

## Requirements

- macOS 15.0 or later
- MacBook with a physical display notch (Apple Silicon)

## Install

Download the latest `NotchPing-<version>.dmg` from [GitHub Releases](https://github.com/irchamaji/notchping/releases/latest), drag **NotchPing.app** into `/Applications`, and launch it.

> [!NOTE]
> Releases are currently ad-hoc signed (not notarized with an Apple Developer ID). On first launch, right-click **NotchPing.app** → **Open** (or allow it in **System Settings → Privacy & Security**).

## AI Agent Setup

Open **Settings (`⌘,`) → AI Agents**:

- **Claude Code / Gemini CLI / Antigravity / Codex / Cursor:** Click **Install Hooks** to safely merge lifecycle hooks into `~/.claude/settings.json`, `~/.gemini/settings.json`, `~/.gemini/config/hooks.json`, `~/.codex/hooks.json`, or `~/.cursor/hooks.json` without touching your other settings or hooks.
- **Herdr:** Enabled automatically when `hc` is installed (`~/.local/bin/hc`) — no Herdr mod required.
- **Generic CLI / Scripts (`notchctl`):**
  ```bash
  # Wrap any build, deploy, or CLI command
  "$HOME/Library/Application Support/NotchPing/notchctl" wrap --label "Build" -- xcodebuild ...

  # Or push explicit states
  "$HOME/Library/Application Support/NotchPing/notchctl" running --agent codex --label "Refactoring"
  "$HOME/Library/Application Support/NotchPing/notchctl" attention --agent codex --label "Needs approval"
  "$HOME/Library/Application Support/NotchPing/notchctl" done --agent codex
  ```

## Build from Source

Open `NotchPing.xcodeproj` in Xcode and press `⌘R`, or use the CLI:

```bash
# Run unit tests
xcodebuild -project NotchPing.xcodeproj -scheme NotchPing -configuration Debug test

# Build Release .dmg + signed Sparkle appcast
./scripts/build-release.sh
```

## Versioning & Releases

Version metadata lives in `Config/Version.xcconfig` (`MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`).

```bash
# 1. Bump version and build number
./scripts/bump-version.sh 1.2.0

# 2. Update CHANGELOG.md and commit
git add Config/Version.xcconfig CHANGELOG.md
git commit -m "chore(release): bump version to v1.2.0"

# 3. Tag & publish DMG + Sparkle appcast to GitHub Releases
./scripts/release.sh
```

## Architecture

- `NotchPing/Models/` — `PingTarget`, `PingSample`, `PingStatistics`, `AgentSignal`, `AlertQueue`, `NotchSignal` (Priority Queue Compositor & `NotchPreviewState`), `NotchBeatWave`, `BatterySignal`, `AppSettings`.
- `NotchPing/Services/` — `ICMPPacketCodec`, `ICMPPingClient`, `PingMonitor`, `AgentSocketServer`, `AgentMonitor`, `AgentHookInstaller`, `HerdrMonitor`, `HerdrScreenParser`, `AgentActivator`, `AlertSoundPlayer`, `NotchHoverMonitor`, `FullscreenDetector`, `SkyLightSpaceHost`, `BatteryMonitor`, `UpdateController`.
- `NotchPing/UI/` — `NotchGeometry`, `NotchOutlineShape`, `NotchOverlayView`, `NotchOverlayPanel`, `NotchOverlayController`, `NotchAlertModel`, `NotchAlertView`, `NotchAlertPanel`, `NotchAlertController`, `MenuBarMenuView`, `SettingsView`, `AgentSettingsView`, `BatterySettingsView`, `SettingsWindowController`, `CustomTargetPrompt`.
- `NotchPingTests/` — Swift Testing unit tests.

## License

MIT © 2026 Ircham Aji Nugroho. See [LICENSE](LICENSE).
