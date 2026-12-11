import SwiftUI

/// Dedicated Settings module for Music Beat Pulse: frequency gradient colors,
/// amplitude-to-glow response, beat detection thresholds, live meter, and Focus Mode.
struct MusicSettingsView: View {
    let musicBeatMonitor: MusicBeatMonitor
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Music Beat Monitor") {
                Toggle("Enable Music Beat Pulse", isOn: $settings.musicBeatEnabled)

                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Music Focus Mode (Hide Other Pulses)", isOn: $settings.musicFocusMode)
                        .disabled(!settings.musicBeatEnabled)
                    Text("Temporarily hides Ping, AI Agents, and Battery pulses on the notch so only music beats are shown.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Circle()
                        .fill(_statusColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(_statusTitle)
                            .font(.headline)
                        Text(_statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(musicBeatMonitor.errorMessage != nil && settings.musicBeatEnabled ? .orange : .secondary)
                    }
                    Spacer()
                }

                if settings.musicBeatEnabled && (musicBeatMonitor.permissionStatus == .needed || musicBeatMonitor.errorMessage != nil) {
                    HStack(spacing: 8) {
                        Button("Open Privacy Settings") {
                            musicBeatMonitor.openPrivacySettings()
                        }
                        .controlSize(.small)

                        Button("Check Again") {
                            if !musicBeatMonitor.refreshPermissionAndResumeIfNeeded() {
                                musicBeatMonitor.requestPermission()
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("Live Spectrum (Frequency × dB)") {
                _liveSpectrumChart
                _liveAmplitudeGlowMeter
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Pulse Style", selection: $settings.musicPulseStyle) {
                        ForEach(MusicPulseStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: settings.musicPulseStyle) { _, _ in
                        musicBeatMonitor.triggerTestBeat(amplitude: 0.9, frequencyPosition: 0.15)
                    }

                    Text(settings.musicPulseStyle.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Interactive bass → treble gradient bar
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    settings.musicLowColor.swiftUIColor,
                                    settings.musicHighColor.swiftUIColor,
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 12)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                        }

                    HStack {
                        Text("Lowest Freq (Bass)")
                        Spacer()
                        Text("Mid")
                        Spacer()
                        Text("Highest Freq (Treble)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                // Quick gradient presets
                HStack(spacing: 8) {
                    Text("Presets")
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(MusicGradientPreset.allPresets) { preset in
                        Button {
                            settings.applyMusicGradientPreset(preset)
                        } label: {
                            HStack(spacing: 5) {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [preset.lowColor.swiftUIColor, preset.highColor.swiftUIColor],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: 18, height: 8)
                                Text(preset.name)
                                    .font(.caption)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                _isSelectedPreset(preset)
                                    ? Color.accentColor.opacity(0.16)
                                    : Color.primary.opacity(0.05),
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        _isSelectedPreset(preset)
                                            ? Color.accentColor.opacity(0.55)
                                            : Color.primary.opacity(0.10),
                                        lineWidth: 0.75
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                ColorPicker(
                    "Low Frequency Color (Bass)",
                    selection: _lowColorBinding,
                    supportsOpacity: false
                )

                ColorPicker(
                    "High Frequency Color (Treble)",
                    selection: _highColorBinding,
                    supportsOpacity: false
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Amplitude → Glow Strength")
                        Spacer()
                        Text("\(Int((settings.musicAmplitudeGlowScale * 100).rounded()))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.musicAmplitudeGlowScale,
                        in: MusicBeatTuning.GLOW_SCALE_RANGE,
                        step: 0.1
                    )
                    Text("Louder beats expand the glow intensity and blur radius along the notch.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text("Frequency Gradient & Glow")
                    Spacer()
                    if !settings.isDefaultMusicSettings {
                        Button("Reset Defaults") {
                            settings.resetMusicSettings()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }

            Section("Beat Trigger Parameters") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Active Frequency Bands (X-Axis)")
                    HStack(spacing: 8) {
                        _bandToggleChip(
                            title: "Bass",
                            subtitle: "20–350 Hz",
                            color: settings.musicLowColor.swiftUIColor,
                            isOn: $settings.musicBassEnabled
                        )
                        _bandToggleChip(
                            title: "Midrange",
                            subtitle: "350–1.2k Hz",
                            color: MusicBeatRGB.lerp(settings.musicLowColor, settings.musicHighColor, t: 0.5).swiftUIColor,
                            isOn: $settings.musicMidEnabled
                        )
                        _bandToggleChip(
                            title: "Treble",
                            subtitle: "1.2k–20k Hz",
                            color: settings.musicHighColor.swiftUIColor,
                            isOn: $settings.musicTrebleEnabled
                        )
                        Spacer()
                    }
                    Text("Any enabled band whose level crosses above the dB threshold line fires a pulse in that frequency's color.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("dB Threshold (Y-Axis)")
                        Spacer()
                        Text("\(Int(settings.musicMinLevelDB.rounded())) dBFS")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: _logThresholdBinding,
                        in: Self._logMeterFraction(forDB: MusicBeatTuning.MIN_LEVEL_RANGE.lowerBound)...Self._logMeterFraction(forDB: MusicBeatTuning.MIN_LEVEL_RANGE.upperBound)
                    )
                    Text("Logarithmic scale matching the spectrum chart above — finer precision in active music range (-35 to -10 dBFS).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Hit Sensitivity (Peak Ratio)")
                        Spacer()
                        Text(String(format: "%.2f×", settings.musicThreshold))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.musicThreshold,
                        in: MusicBeatTuning.THRESHOLD_RANGE,
                        step: 0.05
                    )
                    Text("1.00× triggers whenever a band stays above the dB line; higher values require a sharper beat spike.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Test Pulse on Notch") {
                HStack(spacing: 8) {
                    _testBeatButton("Soft Bass", amplitude: 0.35, frequencyPosition: 0.05)
                    _testBeatButton("Heavy Bass", amplitude: 1.0, frequencyPosition: 0.08)
                    _testBeatButton("Mid", amplitude: 0.70, frequencyPosition: 0.50)
                    _testBeatButton("Loud Treble", amplitude: 0.95, frequencyPosition: 0.95)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            musicBeatMonitor.refreshPermissionAndResumeIfNeeded()
        }
    }

    // MARK: - Live Visualizers

    private var _liveSpectrumChart: some View {
        let telemetry = musicBeatMonitor.telemetry
        let bandDBs = telemetry.bandDBs.count == MusicBeatDetector.BAND_COUNT
            ? telemetry.bandDBs
            : Array(repeating: MusicBeatDetector.SILENCE_DB, count: MusicBeatDetector.BAND_COUNT)
        let enabledFlags: [Bool] = [
            settings.musicBassEnabled,
            settings.musicBassEnabled,
            settings.musicMidEnabled,
            settings.musicTrebleEnabled,
            settings.musicTrebleEnabled,
        ]
        let thresholdNorm = Self._logMeterFraction(forDB: settings.musicMinLevelDB)
        let axisTicks: [Double] = [0, -12, -24, -40]

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Band Levels vs. dB Threshold (Log Scale)")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("Threshold: \(Int(settings.musicMinLevelDB.rounded())) dBFS")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: 6) {
                // Non-linear / logarithmic Y-axis dB scale labels
                GeometryReader { axisProxy in
                    let h = max(1, axisProxy.size.height - 8)
                    ZStack(alignment: .topTrailing) {
                        ForEach(axisTicks, id: \.self) { tickDB in
                            let frac = Self._logMeterFraction(forDB: tickDB)
                            let y = 4 + h * (1.0 - frac)
                            Text("\(Int(tickDB))")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .position(x: axisProxy.size.width - 10, y: min(axisProxy.size.height - 5, max(5, y)))
                        }
                    }
                }
                .frame(width: 22, height: 96)

                GeometryReader { proxy in
                    let height = max(1, proxy.size.height)
                    let innerHeight = max(1, height - 8)
                    let thresholdY = 4 + innerHeight * (1.0 - thresholdNorm)

                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.05))

                        // Subtle horizontal log-scale grid lines
                        ForEach(axisTicks, id: \.self) { tickDB in
                            let frac = Self._logMeterFraction(forDB: tickDB)
                            let y = 4 + innerHeight * (1.0 - frac)
                            Path { path in
                                path.move(to: CGPoint(x: 4, y: y))
                                path.addLine(to: CGPoint(x: proxy.size.width - 4, y: y))
                            }
                            .stroke(Color.primary.opacity(0.07), lineWidth: 0.5)
                        }

                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(0..<MusicBeatDetector.BAND_COUNT, id: \.self) { index in
                                let db = bandDBs[index]
                                let norm = Self._logMeterFraction(forDB: db)
                                let pos = MusicBeatDetector.BAND_POSITIONS[index]
                                let color = MusicBeatRGB.lerp(settings.musicLowColor, settings.musicHighColor, t: pos).swiftUIColor
                                let isEnabled = enabledFlags[index]
                                let exceedsThreshold = isEnabled && db >= settings.musicMinLevelDB

                                VStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(color.opacity(isEnabled ? (exceedsThreshold ? 0.95 : 0.45) : 0.14))
                                        .frame(height: max(3, innerHeight * norm))
                                        .shadow(
                                            color: exceedsThreshold ? color.opacity(0.85) : .clear,
                                            radius: exceedsThreshold ? 6 : 0
                                        )
                                        .animation(.easeOut(duration: 0.07), value: norm)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)

                        // Horizontal Y-axis dB threshold line
                        Path { path in
                            path.move(to: CGPoint(x: 4, y: thresholdY))
                            path.addLine(to: CGPoint(x: proxy.size.width - 4, y: thresholdY))
                        }
                        .stroke(
                            Color.primary.opacity(0.60),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                        )
                    }
                }
                .frame(height: 96)
            }

            HStack(spacing: 8) {
                ForEach(0..<MusicBeatDetector.BAND_COUNT, id: \.self) { index in
                    Text(MusicBeatDetector.BAND_LABELS[index])
                        .font(.caption2)
                        .foregroundStyle(enabledFlags[index] ? .secondary : .quaternary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.leading, 38)
            .padding(.trailing, 10)
        }
    }

    /// Perceptual logarithmic-style meter curve: compresses quiet background (`-70...-40 dBFS`)
    /// near the bottom and expands active musical dynamics (`-35...0 dBFS`) across most of the height.
    private static func _logMeterFraction(forDB db: Double) -> Double {
        let floorDB: Double = -70.0
        let clamped = min(0.0, max(floorDB, db))
        let linear = (clamped - floorDB) / (0.0 - floorDB)
        return pow(linear, 2.4)
    }

    /// Exact inverse of `_logMeterFraction(forDB:)` so the threshold slider tracks the chart Y-axis 1:1.
    private static func _db(forLogMeterFraction fraction: Double) -> Double {
        let floorDB: Double = -70.0
        let clamped = min(1.0, max(0.0, fraction))
        return floorDB + (0.0 - floorDB) * pow(clamped, 1.0 / 2.4)
    }

    private var _logThresholdBinding: Binding<Double> {
        Binding(
            get: { Self._logMeterFraction(forDB: settings.musicMinLevelDB) },
            set: { newFraction in
                let rawDB = Self._db(forLogMeterFraction: newFraction)
                let rounded = (rawDB * 2.0).rounded() / 2.0
                settings.musicMinLevelDB = min(
                    MusicBeatTuning.MIN_LEVEL_RANGE.upperBound,
                    max(MusicBeatTuning.MIN_LEVEL_RANGE.lowerBound, rounded)
                )
            }
        )
    }

    private func _bandToggleChip(
        title: String,
        subtitle: String,
        color: Color,
        isOn: Binding<Bool>
    ) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(isOn.wrappedValue ? color : .secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
                    .shadow(color: isOn.wrappedValue ? color.opacity(0.7) : .clear, radius: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                isOn.wrappedValue ? color.opacity(0.14) : Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isOn.wrappedValue ? color.opacity(0.45) : Color.primary.opacity(0.10),
                        lineWidth: 0.75
                    )
            }
        }
        .buttonStyle(.plain)
    }

    private var _liveAmplitudeGlowMeter: some View {
        let telemetry = musicBeatMonitor.telemetry
        let activeColor = MusicBeatRGB.lerp(
            settings.musicLowColor,
            settings.musicHighColor,
            t: telemetry.frequencyPosition
        ).swiftUIColor
        let dbNormalized = Self._logMeterFraction(forDB: telemetry.levelDB)
        let gateNormalized = Self._logMeterFraction(forDB: settings.musicMinLevelDB)
        let glowPercent = Int((min(2.0, telemetry.amplitude * settings.musicAmplitudeGlowScale) * 100).rounded())

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Amplitude → Glow Output")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(String(format: "%.0f dBFS · Glow %d%%", telemetry.levelDB, glowPercent))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                let fillWidth = width * dbNormalized
                let gateX = width * gateNormalized
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: 8)

                    Capsule()
                        .fill(activeColor)
                        .frame(width: max(0, fillWidth), height: 8)
                        .shadow(
                            color: activeColor.opacity(min(1.0, telemetry.amplitude * settings.musicAmplitudeGlowScale)),
                            radius: CGFloat(1.0 + 4.5 * telemetry.amplitude * settings.musicAmplitudeGlowScale)
                        )
                        .animation(.easeOut(duration: 0.07), value: dbNormalized)

                    // Amplitude threshold gate tick
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.primary.opacity(0.75))
                        .frame(width: 2, height: 14)
                        .offset(x: max(0, min(width - 2, gateX - 1)))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)
        }
    }

    // MARK: - Helpers

    private var _lowColorBinding: Binding<Color> {
        Binding(
            get: { settings.musicLowColor.swiftUIColor },
            set: { settings.musicLowColor = MusicBeatRGB(swiftUIColor: $0) }
        )
    }

    private var _highColorBinding: Binding<Color> {
        Binding(
            get: { settings.musicHighColor.swiftUIColor },
            set: { settings.musicHighColor = MusicBeatRGB(swiftUIColor: $0) }
        )
    }

    private func _isSelectedPreset(_ preset: MusicGradientPreset) -> Bool {
        settings.musicLowColor == preset.lowColor && settings.musicHighColor == preset.highColor
    }

    private func _testBeatButton(_ title: String, amplitude: Double, frequencyPosition: Double) -> some View {
        let color = MusicBeatRGB.lerp(
            settings.musicLowColor,
            settings.musicHighColor,
            t: frequencyPosition
        ).swiftUIColor
        return Button {
            musicBeatMonitor.triggerTestBeat(amplitude: amplitude, frequencyPosition: frequencyPosition)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                    .shadow(color: color.opacity(amplitude), radius: CGFloat(1 + 3 * amplitude))
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(color.opacity(0.4), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }

    private var _statusColor: Color {
        guard settings.musicBeatEnabled else { return .secondary }
        if musicBeatMonitor.errorMessage != nil { return .orange }
        if musicBeatMonitor.isRunning {
            return MusicBeatRGB.lerp(
                settings.musicLowColor,
                settings.musicHighColor,
                t: musicBeatMonitor.telemetry.frequencyPosition
            ).swiftUIColor
        }
        return .secondary
    }

    private var _statusTitle: String {
        guard settings.musicBeatEnabled else { return "Disabled" }
        if musicBeatMonitor.errorMessage != nil { return "Permission Required" }
        if musicBeatMonitor.isRunning {
            return settings.musicFocusMode ? "Listening · Focus Mode" : "Listening to System Audio"
        }
        return "Starting Capture…"
    }

    private var _statusSubtitle: String {
        guard settings.musicBeatEnabled else {
            return "Enable to pulse the notch outline to live music beats."
        }
        if let error = musicBeatMonitor.errorMessage {
            return error
        }
        return "Audio is analyzed in real time and never recorded or saved."
    }

    private func _formatHz(_ hz: Double) -> String {
        if hz >= 1000 {
            return String(format: "%.1f kHz", hz / 1000.0)
        }
        return "\(Int(hz.rounded())) Hz"
    }
}
