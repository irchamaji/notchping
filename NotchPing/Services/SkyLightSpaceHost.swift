import AppKit
import Darwin
import Foundation
import OSLog

/// Pins an app-owned overlay window to a dedicated absolute-level SkyLight Space so macOS
/// never slides the window sideways during four-finger Space swipes or Mission Control.
///
/// Uses runtime symbol loading (`dlopen`/`dlsym`) against `SkyLight.framework` with automatic
/// no-op fallback if any private symbol is unavailable on future macOS versions.
final class SkyLightSpaceHost {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "SkyLightSpaceHost")
    private static let FRAMEWORK_PATH = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"

    /// Above normal Desktop Spaces, native fullscreen Spaces, and Mission Control (`0`),
    /// while remaining below SecurityAgent (`200`), ScreenLock (`300`), and VoiceOver (`600`).
    static let ABSOLUTE_LEVEL: Int32 = 100

    /// `kCGSSpaceIncludesCurrent | kCGSSpaceIncludesOthers | kCGSSpaceIncludesUser`
    private static let ALL_USER_SPACES_MASK: Int32 = 7

    private struct Symbols {
        typealias MainConnectionID = @convention(c) () -> Int32
        typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
        typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
        typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Void
        typealias HideSpaces = @convention(c) (Int32, CFArray) -> Void
        typealias SpaceAddWindowsAndRemoveFromSpaces = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void
        typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Int32

        let mainConnectionID: MainConnectionID
        let spaceCreate: SpaceCreate
        let spaceSetAbsoluteLevel: SpaceSetAbsoluteLevel
        let showSpaces: ShowSpaces
        let hideSpaces: HideSpaces
        let spaceAddWindowsAndRemoveFromSpaces: SpaceAddWindowsAndRemoveFromSpaces
        let spaceDestroy: SpaceDestroy

        static func load(from path: String) -> Symbols? {
            guard let handle = dlopen(path, RTLD_LAZY) else {
                return nil
            }

            func resolve<T>(_ name: String, as type: T.Type) -> T? {
                guard let pointer = dlsym(handle, name) else {
                    return nil
                }
                return unsafeBitCast(pointer, to: type)
            }

            guard let mainConnectionID = resolve("SLSMainConnectionID", as: MainConnectionID.self),
                  let spaceCreate = resolve("SLSSpaceCreate", as: SpaceCreate.self),
                  let spaceSetAbsoluteLevel = resolve("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self),
                  let showSpaces = resolve("SLSShowSpaces", as: ShowSpaces.self),
                  let hideSpaces = resolve("SLSHideSpaces", as: HideSpaces.self),
                  let spaceAddWindowsAndRemoveFromSpaces = resolve(
                      "SLSSpaceAddWindowsAndRemoveFromSpaces",
                      as: SpaceAddWindowsAndRemoveFromSpaces.self
                  ),
                  let spaceDestroy = resolve("SLSSpaceDestroy", as: SpaceDestroy.self) else {
                return nil
            }

            return Symbols(
                mainConnectionID: mainConnectionID,
                spaceCreate: spaceCreate,
                spaceSetAbsoluteLevel: spaceSetAbsoluteLevel,
                showSpaces: showSpaces,
                hideSpaces: hideSpaces,
                spaceAddWindowsAndRemoveFromSpaces: spaceAddWindowsAndRemoveFromSpaces,
                spaceDestroy: spaceDestroy
            )
        }
    }

    private let _frameworkPath: String
    private var _didAttemptLoad = false
    private var _symbols: Symbols?
    private var _connectionID: Int32 = 0
    private var _spaceID: UInt64 = 0

    var isSpaceActive: Bool {
        _spaceID != 0
    }

    init(frameworkPath: String = SkyLightSpaceHost.FRAMEWORK_PATH) {
        self._frameworkPath = frameworkPath
    }

    /// Moves `window` into the dedicated absolute-level SkyLight Space so it remains anchored
    /// to the physical screen across Space transitions. Returns `false` if SkyLight is unavailable.
    @discardableResult
    func pin(_ window: NSWindow) -> Bool {
        let windowNumber = window.windowNumber
        guard windowNumber > 0 else {
            return false
        }

        guard let symbols = _ensureSpace() else {
            return false
        }

        let windows = [NSNumber(value: windowNumber)] as CFArray
        symbols.spaceAddWindowsAndRemoveFromSpaces(
            _connectionID,
            _spaceID,
            windows,
            Self.ALL_USER_SPACES_MASK
        )
        return true
    }

    /// Hides and destroys the dedicated SkyLight Space if one was created.
    func teardown() {
        guard _spaceID != 0, let symbols = _symbols else { return }
        let spaces = [NSNumber(value: _spaceID)] as CFArray
        symbols.hideSpaces(_connectionID, spaces)
        _ = symbols.spaceDestroy(_connectionID, _spaceID)
        Self._logger.debug("Destroyed SkyLight overlay space \(self._spaceID, privacy: .public)")
        _spaceID = 0
    }

    private func _ensureSpace() -> Symbols? {
        if !_didAttemptLoad {
            _didAttemptLoad = true
            _symbols = Symbols.load(from: _frameworkPath)
            if _symbols == nil {
                Self._logger.notice("SkyLight symbols unavailable; using AppKit space fallback")
            }
        }

        guard let symbols = _symbols else {
            return nil
        }

        if _spaceID != 0 {
            return symbols
        }

        let cid = symbols.mainConnectionID()
        guard cid != 0 else {
            Self._logger.notice("SkyLight main connection ID unavailable; using AppKit space fallback")
            return nil
        }

        let sid = symbols.spaceCreate(cid, 1, nil)
        guard sid != 0 else {
            Self._logger.notice("SkyLight space creation failed; using AppKit space fallback")
            return nil
        }

        let levelStatus = symbols.spaceSetAbsoluteLevel(cid, sid, Self.ABSOLUTE_LEVEL)
        if levelStatus != 0 {
            Self._logger.notice(
                "SkyLight space level assignment returned \(levelStatus, privacy: .public); tearing down space"
            )
            _ = symbols.spaceDestroy(cid, sid)
            return nil
        }

        symbols.showSpaces(cid, [NSNumber(value: sid)] as CFArray)
        _connectionID = cid
        _spaceID = sid
        Self._logger.info("Created SkyLight overlay space \(sid, privacy: .public) at level \(Self.ABSOLUTE_LEVEL, privacy: .public)")
        return symbols
    }
}
