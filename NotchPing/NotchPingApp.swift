import SwiftUI

@main
struct NotchPingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var _appDelegate

    var body: some Scene {
        @Bindable var settings = _appDelegate.settings

        MenuBarExtra(isInserted: $settings.showMenuBarIcon) {
            MenuBarMenuView(
                monitor: _appDelegate.monitor,
                agentMonitor: _appDelegate.agentMonitor,
                settings: _appDelegate.settings,
                updater: _appDelegate.updater,
                onOpenSettings: _appDelegate.showSettings
            )
        } label: {
            Image(systemName: _menuBarSymbol)
                .accessibilityLabel("NotchPing")
        }
        .menuBarExtraStyle(.menu)
    }

    private var _menuBarSymbol: String {
        switch _appDelegate.monitor.status {
        case .timeout:
            return "exclamationmark.circle"
        case .paused:
            if _appDelegate.settings.aiAgentsEnabled, _appDelegate.agentMonitor.topSession != nil {
                return "sparkles"
            }
            return "pause.circle"
        case .connecting, .good, .moderate, .high:
            if _appDelegate.settings.aiAgentsEnabled,
               let top = _appDelegate.agentMonitor.topSession,
               top.state == .attention || top.state == .error {
                return "sparkles"
            }
            return "waveform.path.ecg"
        }
    }
}
