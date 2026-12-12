import SwiftUI

/// Settings module for the Keyboard Typing Pulse: permission, letter style, special-key and shortcut
/// motions with test buttons, key and shortcut colors, glow strength, and live typing speed.
struct KeyboardSettingsView: View {
    let keyboardPulseMonitor: KeyboardPulseMonitor
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Enable Keyboard Typing Pulse", isOn: $settings.keyboardPulseEnabled)

                HStack(spacing: 10) {
                    Circle()
                        .fill(_statusColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(_statusTitle)
                            .font(.headline)
                        Text(_statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(_hasPermissionProblem ? .orange : .secondary)
                    }
                    Spacer()
                }

                if _hasPermissionProblem {
                    HStack(spacing: 8) {
                        Button("Open Privacy Settings") {
                            keyboardPulseMonitor.openPrivacySettings()
                        }
                        .controlSize(.small)

                        Button("Check Again") {
                            if !keyboardPulseMonitor.refreshPermissionAndResumeIfNeeded() {
                                keyboardPulseMonitor.requestPermission()
                            }
                        }
                        .controlSize(.small)
                    }
                }
            } header: {
                Text("Keyboard Typing Pulse")
            } footer: {
                Text("NotchPing only uses which key position was pressed to place the glow. Keystrokes are never logged, stored, or sent, and macOS hides password fields from it entirely.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Live Typing") {
                TimelineView(.periodic(from: .now, by: 0.2)) { context in
                    let keysPerSecond = keyboardPulseMonitor.typingRate.currentKeysPerSecond(at: context.date)
                    let fraction = min(1.0, keysPerSecond / KeyboardPulseTuning.FULL_INTENSITY_KEYS_PER_SECOND)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Typing Speed")
                            Spacer()
                            Text("\(Int((keysPerSecond * 12).rounded())) WPM")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.08))
                                Capsule()
                                    // White key color would vanish on the light Form background.
                                    .fill(settings.keyboardShortcutColor.swiftUIColor)
                                    .frame(width: max(6, proxy.size.width * fraction))
                                    .opacity(fraction > 0.01 ? 1 : 0)
                            }
                        }
                        .frame(height: 8)
                        .animation(.easeOut(duration: 0.2), value: fraction)
                    }
                }
            }

            Section {
                ForEach(Self._motionRows, id: \.title) { row in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                            Text(settings.keyboardPulseLocation == .screenBottom ? (row.lineMotion ?? row.motion) : row.motion)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        ForEach(row.tests, id: \.label) { test in
                            Button(test.label) {
                                keyboardPulseMonitor.triggerTestKeystroke(position: test.position, action: test.action)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            } header: {
                Text("Special Keys & Shortcuts")
            } footer: {
                Text("Shortcuts are any key pressed together with ⌘, ⌃ or ⌥. Shift + letter still counts as normal typing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Show Pulses On", selection: $settings.keyboardPulseLocation) {
                        ForEach(KeyboardPulseLocation.allCases) { location in
                            Text(location.title).tag(location)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: settings.keyboardPulseLocation) { _, _ in
                        _playDemo()
                    }

                    Text(settings.keyboardPulseLocation == .notch
                        ? "Pulses run along the notch hairline at the top of the screen."
                        : "Pulses run along a straight line at the bottom edge of the screen, each one right above the key you pressed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Picker("Pulse Style", selection: $settings.keyboardPulseStyle) {
                        ForEach(KeyboardPulseStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: settings.keyboardPulseStyle) { _, _ in
                        _playDemo()
                    }

                    Text(settings.keyboardPulseStyle.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ColorPicker("Key Color", selection: _keyColorBinding, supportsOpacity: false)
                ColorPicker("Shortcut Color (⌘ ⌃ ⌥ combos)", selection: _shortcutColorBinding, supportsOpacity: false)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Glow Strength")
                        Spacer()
                        Text("\(Int((settings.keyboardGlowScale * 100).rounded()))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.keyboardGlowScale,
                        in: KeyboardPulseTuning.GLOW_SCALE_RANGE,
                        step: 0.1
                    )
                    Text("Faster typing makes each pulse brighter; this scales the overall glow.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text("Style & Colors")
                    Spacer()
                    if !settings.isDefaultKeyboardSettings {
                        Button("Reset Defaults") {
                            settings.resetKeyboardSettings()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            keyboardPulseMonitor.refreshPermissionAndResumeIfNeeded()
        }
    }

    // MARK: - Status

    private var _hasPermissionProblem: Bool {
        settings.keyboardPulseEnabled
            && (keyboardPulseMonitor.permissionStatus == .needed || keyboardPulseMonitor.errorMessage != nil)
    }

    private var _statusColor: Color {
        guard settings.keyboardPulseEnabled else { return .secondary }
        if _hasPermissionProblem { return .orange }
        return keyboardPulseMonitor.isRunning ? settings.keyboardShortcutColor.swiftUIColor : .secondary
    }

    private var _statusTitle: String {
        guard settings.keyboardPulseEnabled else { return "Disabled" }
        if _hasPermissionProblem { return "Input Monitoring Permission Required" }
        return keyboardPulseMonitor.isRunning ? "Following Your Typing" : "Starting…"
    }

    private var _statusSubtitle: String {
        guard settings.keyboardPulseEnabled else { return "Turn on to pulse the notch as you type in any app." }
        if let error = keyboardPulseMonitor.errorMessage { return error }
        if keyboardPulseMonitor.permissionStatus == .needed {
            return "Allow NotchPing in System Settings › Privacy & Security › Input Monitoring."
        }
        return "Type anywhere on your Mac to see the notch respond."
    }

    // MARK: - Helpers

    private var _keyColorBinding: Binding<Color> {
        Binding(
            get: { settings.keyboardKeyColor.swiftUIColor },
            set: { settings.keyboardKeyColor = MusicBeatRGB(swiftUIColor: $0) }
        )
    }

    private var _shortcutColorBinding: Binding<Color> {
        Binding(
            get: { settings.keyboardShortcutColor.swiftUIColor },
            set: { settings.keyboardShortcutColor = MusicBeatRGB(swiftUIColor: $0) }
        )
    }

    private struct _MotionTest {
        let label: String
        let position: Double
        let action: KeyboardKeyAction
    }

    private struct _MotionRow {
        let title: String
        let motion: String
        /// Description on the bottom line, when it differs from the notch.
        var lineMotion: String? = nil
        let tests: [_MotionTest]
    }

    private static func _units(_ value: Double) -> Double {
        value / KeyboardLayoutMap.KEYBOARD_WIDTH_UNITS
    }

    private static let _leftCommand = [_units(3.75)]

    private static let _motionRows: [_MotionRow] = [
        _MotionRow(title: "Letters", motion: "Spark at the key's spot (see Pulse Style)", lineMotion: "Spark right above the key (see Pulse Style)", tests: [
            _MotionTest(label: "Q", position: _units(2.0), action: .character),
            _MotionTest(label: "P", position: _units(11.0), action: .character),
        ]),
        _MotionRow(title: "Space", motion: "Wave from the center out to both wings", tests: [
            _MotionTest(label: "Space", position: 0.5, action: .space),
        ]),
        _MotionRow(title: "Delete", motion: "Bottom edge lights up and retracts to the center", lineMotion: "Dash above Delete slides left and shrinks, like erasing", tests: [
            _MotionTest(label: "Delete", position: _units(14.0), action: .delete),
        ]),
        _MotionRow(title: "Return", motion: "Whole rim flashes, then ripples outward", lineMotion: "Bright burst above Return spreads along the line", tests: [
            _MotionTest(label: "Return", position: _units(13.875), action: .enter),
        ]),
        _MotionRow(title: "Tab", motion: "Comet crosses left → right (⇧Tab: right → left)", tests: [
            _MotionTest(label: "Tab", position: _units(0.75), action: .tab(reverse: false)),
            _MotionTest(label: "⇧Tab", position: _units(0.75), action: .tab(reverse: true)),
        ]),
        _MotionRow(title: "Caps Lock", motion: "Both corners blink twice when on, once when off", lineMotion: "Spot above Caps Lock blinks twice when on, once when off", tests: [
            _MotionTest(label: "On", position: _units(0.875), action: .capsLock(isOn: true)),
            _MotionTest(label: "Off", position: _units(0.875), action: .capsLock(isOn: false)),
        ]),
        _MotionRow(title: "Arrows", motion: "Short dash nudges in the arrow's direction", lineMotion: "← → slide sideways · ↑ swells · ↓ shrinks, above the arrow keys", tests: [
            _MotionTest(label: "←", position: _units(13.0), action: .arrow(.left)),
            _MotionTest(label: "→", position: _units(15.0), action: .arrow(.right)),
            _MotionTest(label: "↑", position: _units(14.0), action: .arrow(.up)),
            _MotionTest(label: "↓", position: _units(14.0), action: .arrow(.down)),
        ]),
        _MotionRow(title: "Copy · Paste", motion: "⌘C splits into two · ⌘V pours in and blooms", lineMotion: "⌘C splits into two · ⌘V sparks converge on the V key", tests: [
            _MotionTest(label: "⌘C", position: _units(4.75), action: .shortcut(.copy, modifierPositions: _leftCommand)),
            _MotionTest(label: "⌘V", position: _units(5.75), action: .shortcut(.paste, modifierPositions: _leftCommand)),
        ]),
        _MotionRow(title: "Other Shortcuts", motion: "Bridge between the modifier and the key", tests: [
            _MotionTest(label: "⌘S", position: _units(3.25), action: .shortcut(.other, modifierPositions: _leftCommand)),
            _MotionTest(label: "⌥⌘L", position: _units(10.25), action: .shortcut(.other, modifierPositions: [_units(2.5), _units(3.75)])),
        ]),
    ]

    /// Plays a short left → right typing run so a newly picked style is visible right away.
    private func _playDemo() {
        let positions: [Double] = [0.15, 0.3, 0.45, 0.6, 0.75, 0.9]
        Task {
            for position in positions {
                keyboardPulseMonitor.triggerTestKeystroke(position: position, action: .character)
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
    }
}
