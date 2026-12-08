import Foundation
import Observation

/// Persistent user preferences for NotchPing.
@Observable
final class AppSettings {
    private static let SHOW_MENU_BAR_ICON_KEY = "notchping.showMenuBarIcon"

    private let _defaults: UserDefaults

    var showMenuBarIcon: Bool {
        didSet {
            _defaults.set(showMenuBarIcon, forKey: Self.SHOW_MENU_BAR_ICON_KEY)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self._defaults = defaults
        if defaults.object(forKey: Self.SHOW_MENU_BAR_ICON_KEY) == nil {
            self.showMenuBarIcon = true
        } else {
            self.showMenuBarIcon = defaults.bool(forKey: Self.SHOW_MENU_BAR_ICON_KEY)
        }
    }
}
