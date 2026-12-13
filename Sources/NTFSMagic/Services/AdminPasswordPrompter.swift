import AppKit

@MainActor
enum AdminPasswordPrompter {
    static func prompt(forAction actionDescription: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Administrator Password Required"
        alert.informativeText = "NTFS Magic needs administrator privileges to \(actionDescription)."
        alert.icon = NSApp.applicationIconImage
        alert.addButton(withTitle: "Authenticate")
        alert.addButton(withTitle: "Cancel")

        let passwordField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        passwordField.placeholderString = "Mac Login Password"
        alert.accessoryView = passwordField
        alert.window.initialFirstResponder = passwordField

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            return nil
        }

        return passwordField.stringValue
    }
}
