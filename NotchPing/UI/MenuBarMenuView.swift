import AppKit
import SwiftUI

/// Compact native menu bar dropdown for switching targets, intervals, and quitting.
struct MenuBarMenuView: View {
    let monitor: PingMonitor
    let agentMonitor: AgentMonitor
    let settings: AppSettings
    let updater: UpdateController
    let onOpenSettings: () -> Void

    var body: some View {
        Text(monitor.menuHeader)
        Text(monitor.statistics.menuSummary)

        if settings.aiAgentsEnabled, !agentMonitor.activeSessions.isEmpty {
            Divider()

            Section("AI Agents") {
                ForEach(agentMonitor.activeSessions) { session in
                    Text(session.menuSummary)
                }

                Button("Clear AI Agents") {
                    agentMonitor.clearAll()
                }
            }
        }

        Divider()

        Section("Target") {
            _targetButton(title: "Cloudflare (1.1.1.1)", target: .cloudflare)
            _targetButton(title: "Google (8.8.8.8)", target: .google)

            if case .custom(let host) = monitor.target {
                _targetButton(title: "Custom (\(host))", target: .custom(host))
            }

            Button("Custom...") {
                if let host = CustomTargetPrompt.prompt(initialHost: monitor.lastCustomHost) {
                    monitor.selectTarget(.custom(host))
                }
            }
        }

        Menu("Interval (\(monitor.interval.label))") {
            ForEach(PingInterval.allCases) { option in
                Button {
                    monitor.selectInterval(option)
                } label: {
                    if monitor.interval == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        }

        Divider()

        Toggle("Music Beat Pulse", isOn: Binding(
            get: { settings.musicBeatEnabled },
            set: { settings.musicBeatEnabled = $0 }
        ))

        if settings.musicBeatEnabled {
            Toggle("Music Focus Mode", isOn: Binding(
                get: { settings.musicFocusMode },
                set: { settings.musicFocusMode = $0 }
            ))
        }

        Button(monitor.isPaused ? "Resume" : "Pause") {
            monitor.togglePause()
        }

        Button("Reset Stats") {
            monitor.resetStatistics()
        }

        Divider()

        Button("Check for Updates...") {
            updater.checkForUpdates()
        }
        .disabled(!updater.canCheckForUpdates)

        Button("Settings...") {
            onOpenSettings()
        }
        .keyboardShortcut(",")

        Button("Quit NotchPing") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    @ViewBuilder
    private func _targetButton(title: String, target: PingTarget) -> some View {
        Button {
            monitor.selectTarget(target)
        } label: {
            if monitor.target == target {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}
