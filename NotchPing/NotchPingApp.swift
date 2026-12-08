import SwiftUI

@main
struct NotchPingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var _appDelegate

    var body: some Scene {
        @Bindable var settings = _appDelegate.settings

        MenuBarExtra(isInserted: $settings.showMenuBarIcon) {
            MenuBarMenuView(
                monitor: _appDelegate.monitor,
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
        case .paused:
            "pause.circle"
        case .timeout:
            "exclamationmark.circle"
        case .connecting, .good, .moderate, .high:
            "waveform.path.ecg"
        }
    }
}
