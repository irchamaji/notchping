# NotchPing

Minimal, open-source macOS ping monitor that turns your MacBook notch outline into an ambient latency indicator.

<p align="center">
  <img src="docs/demo.gif" alt="NotchPing ambient notch stroke animation showing healthy green fade-out, moderate yellow beat, high/RTO red beat, and hover latency pill" width="760" />
</p>

## Features

- **Ambient Winged Notch Hairline (`‾\_/‾`):** 0.5pt Retina hairline with tapered horizontal tips and subtle glow:
  - **Color transitions** sweep symmetrically outward from the center bottom along a leading beat pulse.
  - **Green (`< 50 ms`):** Sweeps in on startup or recovery, holds briefly, then fades out smoothly so the notch stays invisible when healthy.
  - **Yellow (`50–120 ms`):** Stays visible with a calm symmetrical beat radiating outward from center.
  - **Red (`> 120 ms` / RTO / loss):** Stays visible with a firmer symmetrical center-outward beat.
- **Hover Latency Pill:** Hover over the notch to reveal live latency (`26 ms` / `RTO`) and softly preview the hairline without intercepting clicks.
- **Fullscreen Auto-Hide:** Automatically hides during fullscreen videos (YouTube, movies, native fullscreen Spaces).
- **Minimal Menu Bar & Settings (`⌘,`):** `LSUIElement` app (no Dock icon) with target switcher (`Cloudflare 1.1.1.1`, `Google 8.8.8.8`, `Custom`), interval selector (`1s / 1.5s / 2s / 5s`), rolling stats (`Min · Avg · Max · Loss`), and option to **hide the menu bar icon** (reopen NotchPing via Spotlight or Finder anytime to open Settings).
- **Zero-Root Native ICMP:** Uses Darwin `SOCK_DGRAM` `IPPROTO_ICMP` / `IPPROTO_ICMPV6` sockets directly (no root privileges, no `/sbin/ping` subprocesses).
- **Auto-Updates:** Built-in [Sparkle 2](https://sparkle-project.org/) updater with Ed25519-signed `.dmg` releases.

## Requirements

- macOS 15.0 or later
- MacBook with a physical display notch (Apple Silicon)

## Install

Download the latest `NotchPing-<version>.dmg` from [GitHub Releases](https://github.com/irchamaji/notchping/releases/latest), drag **NotchPing.app** into `/Applications`, and launch it.

> [!NOTE]
> Releases are currently ad-hoc signed (not notarized with an Apple Developer ID). On first launch, right-click **NotchPing.app** → **Open** (or allow it in **System Settings → Privacy & Security**).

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
./scripts/bump-version.sh 1.0.1

# 2. Update CHANGELOG.md and commit
git add Config/Version.xcconfig CHANGELOG.md
git commit -m "chore(release): bump version to v1.0.1"

# 3. Tag & publish DMG + Sparkle appcast to GitHub Releases
./scripts/release.sh
```

## Architecture

- `NotchPing/Models/` — `PingTarget`, `PingSample`, `PingStatistics`, `NotchBeatWave`, `AppSettings`.
- `NotchPing/Services/` — `ICMPPacketCodec`, `ICMPPingClient`, `PingMonitor`, `NotchHoverMonitor`, `FullscreenDetector`, `UpdateController`.
- `NotchPing/UI/` — `NotchGeometry`, `NotchOutlineShape`, `NotchOverlayView`, `NotchOverlayPanel`, `NotchOverlayController`, `MenuBarMenuView`, `SettingsView`, `SettingsWindowController`, `CustomTargetPrompt`.
- `NotchPingTests/` — Swift Testing unit tests.

## License

MIT © 2026 Ircham Aji Nugroho. See [LICENSE](LICENSE).
