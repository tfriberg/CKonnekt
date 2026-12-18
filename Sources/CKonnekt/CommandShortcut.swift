/// The keyboard shortcuts of the commands that act on a device.
///
/// The app's own Device menu carries these, and the menu bar item carries
/// none: the menu bar item lists every paired device, and a shortcut there
/// would have no single device to act on.
///
/// Every one of them is a Command shortcut, the way macOS does it, and
/// every one of them is a key macOS leaves free for another meaning.
enum CommandShortcut {
    /// Pair another device.
    static let pair: Character = "n"

    /// Make the device ring, so it can be found in the room.
    ///
    /// Command-F is the key macOS uses for "find", and finding the phone is
    /// what this does.
    static let locate: Character = "f"

    /// Show what the device can do.
    ///
    /// Command-I is the key macOS uses for "info", and this shows the
    /// device's information.
    static let features: Character = "i"

    /// The shortcut as AppKit wants it: the key on its own.
    static func keyEquivalent(_ shortcut: Character) -> String {
        String(shortcut)
    }
}
