import AppKit

/// Native alert dialog prompting the user for a custom ping target host or IP address.
enum CustomTargetPrompt {
    static func prompt(initialHost: String?) -> String? {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Custom Ping Target"
        alert.informativeText = "Enter an IP address or hostname (e.g. 9.9.9.9 or cloudflare.com)."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Set Target")
        alert.addButton(withTitle: "Cancel")

        let inputField = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        inputField.placeholderString = "1.1.1.1 or example.com"
        inputField.stringValue = initialHost ?? ""
        alert.accessoryView = inputField
        alert.window.initialFirstResponder = inputField

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        return PingTarget.sanitizedHost(from: inputField.stringValue)
    }
}
