import AppKit
import Foundation
import Observation
import Sparkle

/// Observable wrapper around Sparkle's `SPUStandardUpdaterController` for menu bar & Settings UI.
@Observable
final class UpdateController {
    private let _controller: SPUStandardUpdaterController
    private var _canCheckObservation: NSKeyValueObservation?

    private(set) var canCheckForUpdates = false

    var automaticallyChecksForUpdates: Bool {
        get {
            access(keyPath: \.automaticallyChecksForUpdates)
            return _controller.updater.automaticallyChecksForUpdates
        }
        set {
            withMutation(keyPath: \.automaticallyChecksForUpdates) {
                _controller.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    init(startingUpdater: Bool = true) {
        self._controller = SPUStandardUpdaterController(
            startingUpdater: startingUpdater,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.canCheckForUpdates = _controller.updater.canCheckForUpdates
        self._canCheckObservation = _controller.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] updater, _ in
            let canCheck = updater.canCheckForUpdates
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = canCheck
            }
        }
    }

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        _controller.checkForUpdates(nil)
    }

    static var appVersionDescription: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(shortVersion) (\(buildNumber))"
    }
}
