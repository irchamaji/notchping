import AppKit
import SwiftUI

/// Settings tab for configuring AI Agent notch signals, expanding alerts, one-click hook installation, and CLI helpers.
struct AgentSettingsView: View {
    let agentMonitor: AgentMonitor
    let herdrMonitor: HerdrMonitor
    let hookInstaller: AgentHookInstaller
    let soundPlayer: AlertSoundPlayer
    @Bindable var settings: AppSettings
    let onPreviewAlert: (Bool) -> Void

    @State private var _hookStatuses: [AgentIntegration: AgentHookStatus] = [:]
    @State private var _actionError: String?
    @State private var _copiedFeedback: String?
    @State private var _copiedResetTask: Task<Void, Never>?

    var body: some View {
        let agentsEnabled = settings.aiAgentsEnabled
        let alertsEnabled = agentsEnabled && settings.agentAlertsEnabled
        let needsYouEnabled = alertsEnabled && settings.showBlockedAlerts
        let finishedEnabled = alertsEnabled && settings.showDoneAlerts
        let audioEnabled = alertsEnabled && !settings.alertSoundsMuted

        Form {
            Section {
                Toggle("Enable AI Agent Signals", isOn: $settings.aiAgentsEnabled)

                HStack(spacing: 8) {
                    Circle()
                        .fill(agentMonitor.isListening ? Color(red: 0.19, green: 0.86, blue: 0.43) : .secondary)
                        .frame(width: 7, height: 7)
                    Text(agentMonitor.isListening ? "Local Unix socket listening" : "Socket stopped")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Toggle("Monitor Herdr Terminals Automatically", isOn: $settings.herdrMonitorEnabled)
                    .disabled(!agentsEnabled)

                HStack(spacing: 8) {
                    Circle()
                        .fill(_herdrStatusColor)
                        .frame(width: 7, height: 7)
                    Text(_herdrStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } header: {
                Text("AI Agents")
            }

            Section {
                Toggle("Show Expanding Alerts from Notch", isOn: $settings.agentAlertsEnabled)
                    .disabled(!agentsEnabled)

                Toggle("Sync Rim Pulse with Notch Signal", isOn: $settings.expandingAlertPulseEnabled)
                    .disabled(!alertsEnabled)

                if #available(macOS 26, *) {
                    Toggle("Liquid Glass Alert Accents", isOn: $settings.liquidGlassAlertsEnabled)
                        .disabled(!alertsEnabled)
                }
            } header: {
                Text("Expanding Notch Alerts")
            } footer: {
                Text("Sync Rim Pulse drives the expanded notch outline with the live Notch Priority signal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Expanding Alerts — Needs You") {
                Toggle("Show \"Needs you\" alerts", isOn: $settings.showBlockedAlerts)
                    .disabled(!alertsEnabled)

                Picker("Needs you stays for", selection: $settings.blockedAlertSeconds) {
                    ForEach(AppSettings.ALERT_DURATION_OPTIONS, id: \.self) { sec in
                        Text("\(sec) seconds").tag(sec)
                    }
                }
                .disabled(!needsYouEnabled)

                Picker("Needs you sound", selection: $settings.blockedAlertSound) {
                    Text(AlertSoundPlayer.none).tag(AlertSoundPlayer.none)
                    Divider()
                    ForEach(AlertSoundPlayer.availableSounds) { sound in
                        Text(sound.name).tag(sound.name)
                    }
                }
                .onChange(of: settings.blockedAlertSound) { _, name in
                    soundPlayer.play(name: name, volume: settings.alertSoundVolume)
                }
                .disabled(!needsYouEnabled || settings.alertSoundsMuted)

                HStack {
                    Spacer()
                    Button("Preview \"Needs you\"") {
                        onPreviewAlert(true)
                    }
                    .controlSize(.small)
                    .disabled(!alertsEnabled)
                }
            }

            Section("Expanding Alerts — Finished") {
                Toggle("Show \"Finished\" alerts", isOn: $settings.showDoneAlerts)
                    .disabled(!alertsEnabled)

                Picker("Finished stays for", selection: $settings.doneAlertSeconds) {
                    ForEach(AppSettings.ALERT_DURATION_OPTIONS, id: \.self) { sec in
                        Text("\(sec) seconds").tag(sec)
                    }
                }
                .disabled(!finishedEnabled)

                Picker("Finished sound", selection: $settings.doneAlertSound) {
                    Text(AlertSoundPlayer.none).tag(AlertSoundPlayer.none)
                    Divider()
                    ForEach(AlertSoundPlayer.availableSounds) { sound in
                        Text(sound.name).tag(sound.name)
                    }
                }
                .onChange(of: settings.doneAlertSound) { _, name in
                    soundPlayer.play(name: name, volume: settings.alertSoundVolume)
                }
                .disabled(!finishedEnabled || settings.alertSoundsMuted)

                HStack {
                    Spacer()
                    Button("Preview \"Finished\"") {
                        onPreviewAlert(false)
                    }
                    .controlSize(.small)
                    .disabled(!alertsEnabled)
                }
            }

            Section("Expanding Alert Audio") {
                Toggle("Mute Alert Sounds", isOn: $settings.alertSoundsMuted)
                    .disabled(!alertsEnabled)

                HStack(spacing: 10) {
                    Text("Alert Volume")
                    Spacer()
                    Image(systemName: "speaker.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $settings.alertSoundVolume, in: 0...1) {
                        Text("Alert Volume")
                    } onEditingChanged: { editing in
                        if !editing {
                            soundPlayer.play(name: settings.doneAlertSound, volume: settings.alertSoundVolume)
                        }
                    }
                    .frame(width: 150)
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .disabled(!audioEnabled)
            }

            Section {
                let sessions = agentMonitor.activeSessions
                if sessions.isEmpty {
                    Text("No active AI agent sessions")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sessions) { session in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(_color(for: session.state))
                                .frame(width: 7, height: 7)
                            Text(session.menuSummary)
                                .font(.callout)
                                .lineLimit(1)
                            Spacer()
                            Button("Clear") {
                                agentMonitor.clearSession(id: session.id)
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Active Sessions")
                    Spacer()
                    if !agentMonitor.activeSessions.isEmpty {
                        Button("Clear All") {
                            agentMonitor.clearAll()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
            .disabled(!agentsEnabled)

            Section("Hook Integrations") {
                ForEach(AgentIntegration.allCases) { integration in
                    let status = _hookStatuses[integration] ?? .notInstalled
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(integration.displayName)
                            Text(integration.configDisplayPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        switch status {
                        case .installed:
                            Text("Installed")
                                .font(.caption)
                                .foregroundStyle(Color(red: 0.19, green: 0.86, blue: 0.43))
                            Button("Remove") {
                                _uninstall(integration)
                            }
                            .controlSize(.small)

                        case .notInstalled:
                            Button("Install Hooks") {
                                _install(integration)
                            }
                            .controlSize(.small)

                        case .error:
                            Text("Invalid JSON")
                                .font(.caption)
                                .foregroundStyle(.red)
                            Button("Retry") {
                                _refreshStatuses()
                            }
                            .controlSize(.small)
                        }
                    }
                }

                if let error = _actionError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .disabled(!agentsEnabled)

            Section("Generic CLI & Scripts") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Use notchctl from build scripts, CI tasks, or custom hooks over the local Unix socket.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Button("Copy notchctl Path") {
                            try? hookInstaller.ensureHelperScriptsInstalled()
                            _copyToPasteboard(hookInstaller.cliScriptURL.path, label: "Path copied")
                        }
                        .controlSize(.small)

                        Button("Copy Wrap Example") {
                            try? hookInstaller.ensureHelperScriptsInstalled()
                            _copyToPasteboard(hookInstaller.cliExampleCommand, label: "Example copied")
                        }
                        .controlSize(.small)

                        Spacer()

                        if let feedback = _copiedFeedback {
                            Text(feedback)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Preview Agent States") {
                HStack(spacing: 8) {
                    NotchPreviewStateButton(.agentRunning, settings: settings)
                    NotchPreviewStateButton(.agentApproval, settings: settings)
                    NotchPreviewStateButton(.agentDone, settings: settings)
                    NotchPreviewStateButton(.agentError, settings: settings)
                    Spacer()
                }
                .disabled(!agentsEnabled)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: _refreshStatuses)
        .onDisappear {
            _copiedResetTask?.cancel()
            _copiedResetTask = nil
        }
    }

    private func _refreshStatuses() {
        var next: [AgentIntegration: AgentHookStatus] = [:]
        for integration in AgentIntegration.allCases {
            next[integration] = hookInstaller.status(for: integration)
        }
        _hookStatuses = next
    }

    private func _install(_ integration: AgentIntegration) {
        _actionError = nil
        do {
            try hookInstaller.install(for: integration)
            if settings.aiAgentsEnabled && !agentMonitor.isListening {
                agentMonitor.start()
            }
            _refreshStatuses()
        } catch {
            _actionError = "Failed to install \(integration.displayName) hooks: \(error.localizedDescription)"
        }
    }

    private func _uninstall(_ integration: AgentIntegration) {
        _actionError = nil
        do {
            try hookInstaller.uninstall(for: integration)
            _refreshStatuses()
        } catch {
            _actionError = "Failed to remove \(integration.displayName) hooks: \(error.localizedDescription)"
        }
    }

    private func _copyToPasteboard(_ string: String, label: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)

        _copiedFeedback = label
        _copiedResetTask?.cancel()
        _copiedResetTask = Task {
            do {
                try await Task.sleep(for: .seconds(1.8))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            _copiedFeedback = nil
        }
    }

    private var _herdrStatusColor: Color {
        guard settings.aiAgentsEnabled, settings.herdrMonitorEnabled else { return .secondary }
        if herdrMonitor.isConnected {
            return Color(red: 0.19, green: 0.86, blue: 0.43)
        }
        return herdrMonitor.isCLIAvailable ? NotchSignalColor.amber.swiftUIColor : .secondary
    }

    private var _herdrStatusText: String {
        guard settings.aiAgentsEnabled, settings.herdrMonitorEnabled else {
            return "Herdr monitor disabled"
        }
        if herdrMonitor.isConnected {
            return "Connected to Herdr (hc events)"
        }
        return herdrMonitor.isCLIAvailable
            ? "Herdr CLI found · waiting for Herdr server"
            : "Herdr CLI (hc) not installed"
    }

    private func _color(for state: AgentState) -> Color {
        switch state {
        case .running:
            NotchSignalColor.cyan.swiftUIColor
        case .attention:
            NotchSignalColor.amber.swiftUIColor
        case .done:
            NotchSignalColor.green.swiftUIColor
        case .error:
            NotchSignalColor.red.swiftUIColor
        case .clear:
            .secondary
        }
    }
}
