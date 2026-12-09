import AppKit
import SwiftUI

/// Simple native macOS settings window for configuring target, interval, and menu bar icon visibility.
struct SettingsView: View {
    let monitor: PingMonitor
    @Bindable var settings: AppSettings
    @Bindable var updater: UpdateController

    @State private var _selectedPreset: TargetPreset = .cloudflare
    @State private var _selectedInterval: PingInterval = .oneAndHalfSeconds
    @State private var _customHostText: String = ""
    @State private var _customHostError: String?
    @State private var _previewResetTask: Task<Void, Never>?

    private enum TargetPreset: Hashable {
        case cloudflare
        case google
        case custom
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Status") {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(_statusColor)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(monitor.menuHeader)
                                .font(.headline)
                                .monospacedDigit()
                            Text(monitor.statistics.menuSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer()
                    }
                }

                Section("Ping") {
                    Picker("Target", selection: $_selectedPreset) {
                        Text("Cloudflare (1.1.1.1)").tag(TargetPreset.cloudflare)
                        Text("Google (8.8.8.8)").tag(TargetPreset.google)
                        Text("Custom").tag(TargetPreset.custom)
                    }
                    .onChange(of: _selectedPreset) { _, newValue in
                        _handlePresetSelection(newValue)
                    }

                    if _selectedPreset == .custom {
                        HStack(spacing: 8) {
                            TextField("IP or hostname", text: $_customHostText)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(_applyCustomHost)

                            Button("Apply", action: _applyCustomHost)
                                .disabled(PingTarget.sanitizedHost(from: _customHostText) == nil)
                        }

                        if let error = _customHostError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    Picker("Interval", selection: $_selectedInterval) {
                        ForEach(PingInterval.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .onChange(of: _selectedInterval) { _, newValue in
                        monitor.selectInterval(newValue)
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Stroke Thickness")
                            Spacer()
                            Text(String(format: "%.2f pt", settings.strokeWidth))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(
                            value: $settings.strokeWidth,
                            in: AppSettings.STROKE_WIDTH_RANGE,
                            step: 0.25
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Glow")
                            Spacer()
                            Text(_glowLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(
                            value: $settings.glowIntensity,
                            in: AppSettings.GLOW_INTENSITY_RANGE,
                            step: 0.1
                        )
                    }
                } header: {
                    HStack {
                        Text("Appearance")
                        Spacer()
                        if !settings.isDefaultAppearance {
                            Button("Reset") {
                                settings.resetAppearance()
                                _triggerAppearancePreview()
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                }

                Section("Menu Bar") {
                    Toggle("Show Menu Bar Icon", isOn: $settings.showMenuBarIcon)

                    if !settings.showMenuBarIcon {
                        Text("Reopen NotchPing from Spotlight or Finder anytime to open Settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Updates") {
                    Toggle("Automatically Check for Updates", isOn: $updater.automaticallyChecksForUpdates)

                    HStack {
                        Text(UpdateController.appVersionDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Check for Updates...") {
                            updater.checkForUpdates()
                        }
                        .disabled(!updater.canCheckForUpdates)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack(spacing: 10) {
                Button(monitor.isPaused ? "Resume" : "Pause") {
                    monitor.togglePause()
                }

                Button("Reset Stats") {
                    monitor.resetStatistics()
                }

                Spacer()

                Button("Quit NotchPing") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: _syncFromMonitor)
        .onChange(of: monitor.target) { _, _ in
            _syncFromMonitor()
        }
        .onChange(of: monitor.interval) { _, newValue in
            if _selectedInterval != newValue {
                _selectedInterval = newValue
            }
        }
        .onChange(of: settings.strokeWidth) { _, _ in
            _triggerAppearancePreview()
        }
        .onChange(of: settings.glowIntensity) { _, _ in
            _triggerAppearancePreview()
        }
        .onDisappear {
            _previewResetTask?.cancel()
            _previewResetTask = nil
            settings.isPreviewingAppearance = false
        }
    }

    private var _glowLabel: String {
        settings.glowIntensity <= 0.001
            ? "Off"
            : "\(Int((settings.glowIntensity * 100).rounded()))%"
    }

    private func _triggerAppearancePreview() {
        settings.isPreviewingAppearance = true
        _previewResetTask?.cancel()
        _previewResetTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(1500))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            settings.isPreviewingAppearance = false
        }
    }

    private var _statusColor: Color {
        switch monitor.status.category {
        case .good:
            Color(red: 0.19, green: 0.86, blue: 0.43)
        case .moderate:
            Color(red: 1.0, green: 0.77, blue: 0.14)
        case .alert:
            Color(red: 1.0, green: 0.27, blue: 0.25)
        case .connecting, .paused:
            .secondary
        }
    }

    private func _syncFromMonitor() {
        switch monitor.target {
        case .cloudflare:
            _selectedPreset = .cloudflare
        case .google:
            _selectedPreset = .google
        case .custom(let host):
            _selectedPreset = .custom
            _customHostText = host
        }
        if _customHostText.isEmpty, let lastCustom = monitor.lastCustomHost {
            _customHostText = lastCustom
        }
        _selectedInterval = monitor.interval
        _customHostError = nil
    }

    private func _handlePresetSelection(_ preset: TargetPreset) {
        _customHostError = nil
        switch preset {
        case .cloudflare:
            monitor.selectTarget(.cloudflare)
        case .google:
            monitor.selectTarget(.google)
        case .custom:
            if let existing = PingTarget.sanitizedHost(from: _customHostText) {
                monitor.selectTarget(.custom(existing))
            }
        }
    }

    private func _applyCustomHost() {
        guard let sanitized = PingTarget.sanitizedHost(from: _customHostText) else {
            _customHostError = "Enter a valid IP address or hostname."
            return
        }
        _customHostError = nil
        _customHostText = sanitized
        monitor.selectTarget(.custom(sanitized))
    }
}
