import Foundation
import Testing
@testable import NotchPing

@Suite("App Settings")
struct AppSettingsTests {
    @Test("Defaults to showing menu bar icon and persists changes")
    func menuBarIconPersistence() {
        let suiteName = "dev.ircham.NotchPingTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.showMenuBarIcon)

        initial.showMenuBarIcon = false

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.showMenuBarIcon)
    }
}
