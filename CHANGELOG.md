# Changelog

All notable changes to NotchPing are documented in this file.

## [Unreleased]

## [1.6.0] - 2026-12-12

### Added
- **Keyboard Typing Pulse Module:** New **Settings → Modules → Keyboard** pane that pulses as you type in any app, using a listen-only event tap (Input Monitoring permission). Only the physical key position is used; keystrokes are never logged, stored, or sent, and macOS hides password fields entirely.
- **Key-Aware Motions:** Letters spark white at the key's position, with distinct motions for **Space**, **Delete**, **Return**, **Tab / ⇧Tab**, **Caps Lock**, and **arrow keys**.
- **Shortcut Pulses:** ⌘ / ⌃ / ⌥ combinations glow in a separate accent color: **⌘C** splits in two, **⌘V** pours in and blooms, and other shortcuts light a bridge between the modifier and the key.
- **Bottom-of-Screen Mode:** Choose **Show Pulses On: Notch / Bottom of Screen**. The bottom mode draws a straight line along the bottom edge so each pulse lands right above the key you pressed.
- **Letter Styles & Live Meter:** **Key Position**, **Center Ripple**, and **Speed Glow** styles, key and shortcut color pickers, glow strength, a live WPM meter, and test buttons for every motion.

### Improved
- **Audio-Only Music Capture:** Music Beat now uses CoreAudio Process Tap and only needs the **System Audio Recording Only** permission instead of Screen & System Audio Recording.

## [1.5.3] - 2026-12-11

### Improved
- **Logarithmic Spectrum Chart & Threshold Slider:** Switched the 5-band Frequency × dB meter, Amplitude → Glow output bar, and dB Threshold slider to a matching perceptual logarithmic scale with Y-axis dB ticks (`0`, `-12`, `-24`, `-40`) and upgraded band separation to a 2-pole (`12 dB/oct`) crossover.
- **Persistent System Audio Permission Across Updates:** Added `CGPreflightScreenCaptureAccess()` pre-check, auto-resume on app activation, quick **Open Privacy Settings / Check Again** buttons in **Settings → Modules → Music**, and stable certificate signing in `scripts/build-release.sh` so macOS preserves Screen & System Audio Recording permission across future Sparkle updates.
- **Pulse Style Default & Order:** Reordered the **Pulse Style** dropdown with **Outward Wave (Center → Edge)** as the default first option, followed by **Edge Pinch (Inward Wave)**, **Rim Flash**, **Amplitude Bar**, and **3-Zone Spectrum**.

## [1.5.2] - 2026-12-11

### Added
- **5 Music Pulse Styles (Dropdown Selector):** Choose between **Rim Flash (Full-Notch Glow)**, **Amplitude Bar (VU Meter)**, **3-Zone Spectrum (Bass · Mid · Treble)**, **Edge Pinch (Inward Wave)**, and **Outward Wave (Center → Edge)** in **Settings → Modules → Music**.
- **5-Band Frequency × dB Triggering:** Independently monitors Low Bass, Bass, Midrange, Lower Treble, and Upper Treble against the Y-axis **dB Threshold** so any enabled frequency band crossing above the dB line triggers a pulse in its own frequency color.
- **Live Spectrum Chart & Band Toggles:** Added a real-time 5-band Frequency × dB bar graph with a horizontal dB threshold line and quick **Bass / Midrange / Treble** enable chips in **Settings → Modules → Music**.

## [1.5.1] - 2026-12-11

### Added
- **Dedicated Music Module (`Settings → Modules → Music`):** Moved Music Beat Pulse into its own sidebar module and Overview status row with live frequency and amplitude-to-glow meters plus one-click notch test beats.
- **Frequency Color Gradient (Bass → Treble):** Real-time 5-band spectral analysis maps each beat across a customizable Low Frequency (Bass) to High Frequency (Treble) gradient with built-in presets (*Neon*, *Thermal*, *Sunset*, *Ocean*) and native color pickers.
- **Amplitude-Driven Glow & Detection Tuning:** Beat loudness and onset punch dynamically drive notch glow intensity, blur radius, and soft bloom, with user-tunable low-pass trigger frequency (`60–500 Hz`), amplitude gate (`-60 to -15 dBFS`), beat sensitivity, and glow scale (`40–200%`).
- **Music Focus Mode:** Optional toggle in the Music module and menu bar that hides Ping, AI Agents, and Battery notch pulses while Music Beat Pulse is active.

## [1.5.0] - 2026-12-11

### Added
- **Music Beat Pulse:** Toggle from the menu bar or **Settings → Appearance** to pulse the notch outline to the bass of whatever audio your Mac is playing. Uses system-audio capture (requires **Screen & System Audio Recording** permission); audio is analyzed live and never recorded.

## [1.4.2] - 2026-12-11

### Added
- **Raw Hardware Battery Precision (`AppleSmartBattery`):** Reads `AppleRawCurrentCapacity` and `AppleRawMaxCapacity` mAh values directly via `IOKit` to display 4-decimal raw pack percentages in **Settings → Battery** and detect micro-charge progress during trickle charging.
- **Music Beat Pulse:** Optional system-audio beat detector (`ScreenCaptureKit`) in **Appearance** and the menu bar that pulses the notch outline in sync with music bass without recording audio.

### Changed
- **Not Charging Stall Thresholds:** Increased charging stall detection to **10 minutes** (Amber warning) and **15 minutes** (Red critical), with micro-mAh trickle increments resetting the timer cleanly near full charge.

## [1.4.1] - 2026-12-10

### Added
- **Expanding Notch Rim Pulse:** Combined expanding AI agent alerts with the live `NotchSignalCompositor` pulse so the active priority signal (beat waves, sweeps, or glow) animates directly along the expanding notch outline, controlled by a new **Sync Rim Pulse with Notch Signal** toggle.
- **Dedicated Notch Priority Pane:** Moved **Notch Priority Queue** out of **Overview** into its own **Notch Priority** sidebar tab, and turned **Overview** into a clean live status & active signal dashboard.
- **Per-Signal Amber & Red Status Label Controls:** Split the auto-show status label setting into individual Amber and Red signal toggles inside **Settings → Appearance**.

### Changed
- **Refined Settings Layout & Dependencies:** Split expanding alert preferences into **Needs You** and **Finished** sections, replaced conditional hide/show controls with `.disabled(...)` states, moved Ping controls into the Status header, removed duplicate Battery alert-label controls, and expanded the default Settings window size to `700×560`.

## [1.4.0] - 2026-12-10

### Added
- **Expanding Notch Alerts for AI Agents:** When an AI assistant needs your attention, finishes a task, or hits an error, a compact interactive card grows smoothly out of the notch with priority queueing ("Needs you" interrupts "Finished"), hover-to-hold, flick-up to dismiss, and click-to-focus on the agent window.
- **Direct Herdr Monitoring (No Mod Needed):** Automatically watches running Herdr terminals (local and remote) via `hc events`, extracts the question or reply summary, and retracts alerts when you answer or move on.
- **Cursor Hooks & Richer CLI Alerts:** Added one-click hook installation for **Cursor** (`~/.cursor/hooks.json`) alongside Claude Code, Gemini CLI, Antigravity, and Codex, plus `--message`, `--space`, and `--tab` flags on `notchctl`.
- **Alert Sounds, Settings & Liquid Glass Accents:** Configure visibility, display duration, custom macOS notification sounds, volume, mute, live previews, and optional Liquid Glass alert accents (macOS 26+) inside **Settings → AI Agents**.
- **Smart Notch Signal Queue & Priority Order:** Preempted one-shot notch pulses queue cleanly behind higher-priority signals and support customizable signal priority ordering.

### Behavior
- Expanding notch alerts automatically hide during fullscreen apps and videos, matching the ambient notch hairline.

## [1.3.0] - 2026-12-10

### Added
- **Battery & Charging Milestones on Your Notch:**
  - **Charger Connected:** Soft 3x slow inward green pulse (edge → center) when you plug in.
  - **Every 5% Charging Milestone:** Calm 5x slow inward green pulse at each 5% step, with a hover badge (`⚡ 75%`) that stays visible while the battery remains on that milestone percentage.
  - **Low & Critical Battery Glow Pulse:** Smooth full-stroke breathing glow across the entire notch outline when unplugged and low (**Amber** at ≤20%, **Red** at ≤10%).
  - **Not Charging Stall Warnings:** Full-stroke glow pulse if your Mac is plugged in (<100%) with no battery percentage increase after **5 minutes** (Amber) and **10 minutes** (Red).
- **Auto-Show Alert Label (Amber & Red):** New toggle in Settings (**Appearance** & **Battery**) to automatically reveal the status label below the notch for any Amber or Red alert without needing to hover.
- **Battery Settings Tab & Live Previews:** Dedicated **Battery** pane in Settings with live power status and one-click previews for every battery animation.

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
