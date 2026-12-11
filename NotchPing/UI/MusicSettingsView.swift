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
            }

            Section("Live Frequency & Amplitude Glow") {
                _liveFrequencyMeter
                _liveAmplitudeGlowMeter
            }

            Section {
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
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Trigger Frequency (Low-Pass Cutoff)")
                        Spacer()
                        Text("\(Int(settings.musicCutoffHz.rounded())) Hz")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.musicCutoffHz,
                        in: MusicBeatTuning.CUTOFF_RANGE,
                        step: 10
                    )
                    Text("Only audio energy below this frequency triggers a beat (lower = kick/sub-bass only).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Amplitude Threshold (Min Level)")
                        Spacer()
                        Text("\(Int(settings.musicMinLevelDB.rounded())) dBFS")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.musicMinLevelDB,
                        in: MusicBeatTuning.MIN_LEVEL_RANGE,
                        step: 1
                    )
                    Text("Audio quieter than this amplitude gate will not trigger a pulse.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Beat Sensitivity (Energy Ratio)")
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
                    Text("How much louder than the recent average a hit must be to pulse. Lower = more sensitive.")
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
    }

    // MARK: - Live Visualizers

    private var _liveFrequencyMeter: some View {
        let telemetry = musicBeatMonitor.telemetry
        let activeColor = MusicBeatRGB.lerp(
            settings.musicLowColor,
            settings.musicHighColor,
            t: telemetry.frequencyPosition
        ).swiftUIColor

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Dominant Frequency Color")
                    .font(.subheadline.weight(.medium))
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(activeColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: activeColor.opacity(0.8), radius: 3)
                    Text(_formatHz(telemetry.estimatedHz))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                let markerX = width * min(1, max(0, telemetry.frequencyPosition))
                ZStack(alignment: .leading) {
                    Capsule()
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
                        .opacity(settings.musicBeatEnabled || telemetry.amplitude > 0.01 ? 0.85 : 0.32)
                        .frame(height: 8)

                    Circle()
                        .fill(.white)
                        .frame(width: 12, height: 12)
                        .overlay {
                            Circle()
                                .strokeBorder(activeColor, lineWidth: 2)
                        }
                        .shadow(color: activeColor.opacity(0.85), radius: 4)
                        .offset(x: max(0, min(width - 12, markerX - 6)))
                        .animation(.easeOut(duration: 0.08), value: telemetry.frequencyPosition)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)
        }
    }

    private var _liveAmplitudeGlowMeter: some View {
        let telemetry = musicBeatMonitor.telemetry
        let activeColor = MusicBeatRGB.lerp(
            settings.musicLowColor,
            settings.musicHighColor,
            t: telemetry.frequencyPosition
        ).swiftUIColor
        let dbNormalized = min(1.0, max(0.0, (telemetry.levelDB - MusicBeatDetector.SILENCE_DB) / 80.0))
        let gateNormalized = min(1.0, max(0.0, (settings.musicMinLevelDB - MusicBeatDetector.SILENCE_DB) / 80.0))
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
