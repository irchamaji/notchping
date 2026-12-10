import AppKit
import Foundation

/// Discovers macOS notification sounds and plays per-alert audio respecting volume and mute settings.
final class AlertSoundPlayer {
    static let none = "None"
    private static let supportedExtensions: Set<String> = ["aiff", "aif", "wav", "mp3", "m4a", "caf"]

    struct SoundFile: Equatable, Identifiable, Sendable {
        let name: String
        let url: URL
        var id: String { name }
    }

    static let availableSounds: [SoundFile] = discoverSounds()

    private var _playing: NSSound?

    static func discoverSounds(
        fileManager: FileManager = .default,
        userSoundsDirectory: URL? = nil,
        systemSoundsDirectory: URL = URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true)
    ) -> [SoundFile] {
        let userDir = userSoundsDirectory
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Sounds", isDirectory: true)
        var seen = Set<String>()
        var found: [SoundFile] = []

        for folder in [userDir, systemSoundsDirectory] {
            let urls = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard supportedExtensions.contains(url.pathExtension.lowercased()) else { continue }
                let name = url.deletingPathExtension().lastPathComponent
                if seen.insert(name).inserted {
                    found.append(SoundFile(name: name, url: url))
                }
            }
        }
        return found
    }

    func play(name: String, volume: Double) {
        _playing?.stop()
        _playing = nil
        guard name != Self.none,
              let url = Self.availableSounds.first(where: { $0.name == name })?.url,
              let sound = NSSound(contentsOf: url, byReference: true) else {
            return
        }
        sound.volume = Float(min(1.0, max(0.0, volume)))
        sound.play()
        _playing = sound
    }

    /// Plays the configured alert sound. Real alerts honor mute; Settings previews always sound.
    func play(for alert: AgentAlert, settings: AppSettings) {
        guard alert.preview || !settings.alertSoundsMuted else { return }
        let name = alert.blocked ? settings.blockedAlertSound : settings.doneAlertSound
        play(name: name, volume: settings.alertSoundVolume)
    }

    func stop() {
        _playing?.stop()
        _playing = nil
    }
}
