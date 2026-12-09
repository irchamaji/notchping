# Changelog

All notable changes to NotchPing are documented in this file.

## [1.1.0] - 2026-12-09

### Added
- Native macOS app icon featuring a dark obsidian notch bezel with glowing emerald hairline (`AppIcon.appiconset`).
- Appearance section in Settings to customize **Stroke Thickness** (`0.50–3.00 pt`) and **Glow** intensity (`Off` / `10%–250%`) with live notch preview and one-click Reset.

### Fixed
- Pinned the notch overlay to a dedicated SkyLight absolute Space (with AppKit fallback) so the stroke stays locked to the physical notch during four-finger Space swipes and Mission Control.
- Completed in-flight color sweep and beat glow waves all the way to the outer edge before starting a new color transition from center.

## [1.0.0] - 2026-12-08

### Added
- 0.5pt Retina winged notch hairline (`‾\_/‾`) with tapered horizontal tips and subtle glow.
- Ambient category transitions: color changes sweep symmetrically outward from center bottom along a leading beat pulse.
- Green (`< 50 ms`) fades out smoothly after confirmation; yellow (`50–120 ms`) and red (`> 120 ms` / RTO) stay visible with symmetrical center-outward beats.
- Hover latency pill revealing real-time ms or RTO without stealing mouse clicks.
- Automatic hide during fullscreen video (YouTube, movies, native fullscreen Spaces).
- Native non-privileged Darwin `SOCK_DGRAM` ICMP/ICMPv6 ping engine (Cloudflare `1.1.1.1`, Google `8.8.8.8`, or custom host/IP).
- Settings window (`⌘,`) with target/interval controls and toggle to hide the menu bar icon.
- Sparkle 2 auto-updates signed with Ed25519 (`appcast.xml`) and `.dmg` release packaging.
