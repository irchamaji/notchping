# Changelog

All notable changes to NotchPing are documented in this file.

## [Unreleased]

## [1.2.1] - 2026-12-09

### Fixed
- **More Reliable AI Agent Signals:** Fixed an issue where status updates from **Claude Code** and other AI assistants could be dropped before appearing on the notch.
- **Large Task Support:** AI agent updates now continue working smoothly even during large edits or long prompts.

## [1.2.0] - 2026-12-09

### Added
- **AI Agent Activity on Your Notch:** See live status pulses when your AI coding assistants are working, waiting for your approval, finished, or encounter an error.
- **Smart Signal Priority:** Ping alerts and AI agent notifications share the notch cleanly so the most urgent status always takes priority.
- **One-Click Agent Setup:** Connect **Claude Code**, **Gemini CLI**, **Antigravity**, and **Codex** directly from Settings with a single click, plus support for custom scripts and terminal workflows.
- **Hover Status Pill:** Hover over the notch to see both live connection latency and active AI agent tasks at a glance.
- **Double-Wave Alerts:** Distinct double-pulse animations when an AI assistant needs approval, finishes a task, or hits an error.
- **Redesigned Settings Window:** New sidebar layout (**Overview**, **Ping**, **AI Agents**, **Appearance**, **Updates**) with one-click live previews for every notch animation.

## [1.1.0] - 2026-12-09

### Added
- Native macOS app icon featuring a dark notch bezel with a glowing green outline.
- Appearance controls in Settings to customize **Stroke Thickness** and **Glow** intensity with a live preview and one-click Reset.

### Fixed
- Kept the notch outline locked to the physical notch when swiping between Spaces or opening Mission Control.
- Smoother color transitions so active pulse waves finish cleanly before switching to a new state.

## [1.0.0] - 2026-12-08

### Added
- Subtle glowing hairline along the MacBook notch that lights up only when needed.
- Color-coded connection status: green fades out when healthy, yellow pulses gently for moderate latency, and red alerts on high latency or timeouts.
- Hover pill over the notch to reveal live latency without blocking clicks.
- Automatic hiding during fullscreen video and apps.
- Choice of Cloudflare, Google, or custom server targets with adjustable check intervals and an option to hide the menu bar icon.
- Built-in automatic update checks.
