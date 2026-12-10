import AppKit
import Darwin
import Foundation
import OSLog

/// Focuses the originating terminal or AI agent application when a user clicks an expanding notch alert.
nonisolated enum AgentActivator {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "AgentActivator")

    @MainActor
    static func canActivate(_ alert: AgentAlert) -> Bool {
        guard !alert.preview else { return false }
        if alert.source == "herdr" {
            return _findHerdrCLI() != nil || _findHerdrApp() != nil
        }
        if let pid = alert.pid, _findRunningGUIApp(forPID: pid) != nil {
            return true
        }
        return _findRunningApp(for: alert.agentKind) != nil
    }

    @MainActor
    static func activate(_ alert: AgentAlert) {
        guard !alert.preview else { return }

        if alert.source == "herdr" {
            _activateHerdrTerminal(alert.terminal)
            return
        }

        if let pid = alert.pid, let app = _findRunningGUIApp(forPID: pid) {
            app.activate()
            return
        }

        if let app = _findRunningApp(for: alert.agentKind) {
            app.activate()
        }
    }

    @MainActor
    private static func _activateHerdrTerminal(_ terminalID: String) {
        let address = terminalID.hasPrefix("herdr:")
            ? String(terminalID.dropFirst("herdr:".count))
            : terminalID

        if let cli = _findHerdrCLI(),
           let data = try? JSONSerialization.data(withJSONObject: ["terminal": address]),
           let json = String(data: data, encoding: .utf8) {
            let process = Process()
            process.executableURL = cli
            process.arguments = ["do", "agent.focus", json]
            process.terminationHandler = { finished in
                if finished.terminationStatus != 0 {
                    Self._logger.debug("herdr-app agent.focus exited with \(finished.terminationStatus)")
                }
            }
            do {
                try process.run()
            } catch {
                Self._logger.debug("Couldn't run herdr-app: \(error.localizedDescription, privacy: .public)")
            }
        }

        if let appURL = _findHerdrApp() {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error {
                    Self._logger.debug("Couldn't open Herdr.app: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private static func _findHerdrCLI(fileManager: FileManager = .default) -> URL? {
        let path = fileManager.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/herdr-app")
        return fileManager.isExecutableFile(atPath: path.path) ? path : nil
    }

    private static func _findHerdrApp(fileManager: FileManager = .default) -> URL? {
        let candidates = [
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Herdr.app"),
            URL(fileURLWithPath: "/Applications/Herdr.app"),
        ]
        return candidates.first { fileManager.fileExists(atPath: $0.path) }
    }

    /// Walks up the BSD process tree from `pid` until it finds a GUI application registered with NSRunningApplication.
    @MainActor
    private static func _findRunningGUIApp(forPID pid: Int32) -> NSRunningApplication? {
        var currentPID = pid
        var visited = Set<Int32>()

        for _ in 0..<16 {
            guard currentPID > 1, visited.insert(currentPID).inserted else { break }
            if let app = NSRunningApplication(processIdentifier: currentPID),
               app.activationPolicy == .regular {
                return app
            }
            guard let parent = _parentPID(of: currentPID) else { break }
            currentPID = parent
        }
        return nil
    }

    @MainActor
    private static func _findRunningApp(for kind: AgentKind) -> NSRunningApplication? {
        let nameHints: [String]
        switch kind {
        case .cursor:
            nameHints = ["Cursor"]
        case .antigravity:
            nameHints = ["Antigravity"]
        case .claude:
            nameHints = ["Claude"]
        case .codex:
            nameHints = ["Codex", "Ghostty", "iTerm2", "Terminal", "Warp"]
        case .gemini:
            nameHints = ["Ghostty", "iTerm2", "Terminal", "Warp"]
        case .generic:
            return nil
        }

        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for hint in nameHints {
            if let match = running.first(where: {
                ($0.localizedName?.localizedCaseInsensitiveContains(hint) == true)
                    || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(hint) == true)
            }) {
                return match
            }
        }
        return nil
    }

    private static func _parentPID(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        let status = sysctl(&mib, u_int(mib.count), &info, &size, nil, 0)
        guard status == 0, size > 0 else { return nil }
        let ppid = info.kp_eproc.e_ppid
        return ppid > 0 ? ppid : nil
    }
}
