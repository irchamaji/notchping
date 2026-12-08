import AppKit
import CoreGraphics
import Observation

/// Detects fullscreen video/apps covering the notch display so the notch stroke auto-hides.
@Observable
final class FullscreenDetector {
    private static let IGNORED_OWNERS: Set<String> = [
        "Dock",
        "Window Server",
        "Control Center",
        "Notification Center",
        "Wallpaper",
        "Spotlight",
        "SystemUIServer",
        "CursorUIViewService"
    ]

    private var _observers: [NSObjectProtocol] = []
    private var _pollTask: Task<Void, Never>?
    private var _targetScreenFrame: CGRect = .zero

    private(set) var isFullscreenActive = false
    var onChange: ((Bool) -> Void)?

    func start(screenFrame: CGRect) {
        _targetScreenFrame = screenFrame
        _installObservers()
        _refresh()

        _pollTask?.cancel()
        _pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
                self?._refresh()
            }
        }
    }

    func update(screenFrame: CGRect) {
        _targetScreenFrame = screenFrame
        _refresh()
    }

    func stop() {
        _pollTask?.cancel()
        _pollTask = nil
        let center = NSWorkspace.shared.notificationCenter
        for observer in _observers {
            center.removeObserver(observer)
        }
        _observers.removeAll()
        isFullscreenActive = false
    }

    private func _installObservers() {
        guard _observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]

        _observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?._refresh()
                }
            }
        }
    }

    private func _refresh() {
        guard !_targetScreenFrame.isEmpty else {
            isFullscreenActive = false
            return
        }

        let detected = Self._hasFullscreenWindow(covering: _targetScreenFrame)
        if detected != isFullscreenActive {
            isFullscreenActive = detected
            onChange?(detected)
        }
    }

    /// Inspects on-screen windows for a non-system window covering the entire notch screen.
    private static func _hasFullscreenWindow(covering cocoaScreenFrame: CGRect) -> Bool {
        guard let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
                ?? NSScreen.screens.first?.frame.height else {
            return false
        }

        let targetCG = CGRect(
            x: cocoaScreenFrame.origin.x,
            y: primaryHeight - cocoaScreenFrame.maxY,
            width: cocoaScreenFrame.width,
            height: cocoaScreenFrame.height
        )

        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let tolerance: CGFloat = 2.0

        for entry in infoList {
            guard let pid = entry[kCGWindowOwnerPID as String] as? Int32, pid != ownPID else {
                continue
            }

            if let owner = entry[kCGWindowOwnerName as String] as? String,
               IGNORED_OWNERS.contains(owner) {
                continue
            }

            let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
            guard layer >= 0 else { continue }

            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.01 else { continue }

            guard let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }

            let coversHorizontally = bounds.minX <= targetCG.minX + tolerance
                && bounds.maxX >= targetCG.maxX - tolerance
            let coversVertically = bounds.minY <= targetCG.minY + tolerance
                && bounds.maxY >= targetCG.maxY - tolerance

            if coversHorizontally && coversVertically {
                return true
            }
        }

        return false
    }
}
