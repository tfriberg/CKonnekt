import AppKit

/// Says why a drop was not sent.
///
/// The words come from `DroppedFiles`, so the menu bar icon, the window and
/// the Files page all refuse a drop with the same sentence.
enum DropAlert {
    static func show(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Files were not sent"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
