import AppKit
import SwiftUI

/// Opens macOS's native character picker beside a message field.
///
/// AppKit's Character Viewer is the same system picker used by text fields
/// throughout macOS. The message field keeps focus, so the chosen character
/// is inserted into the draft.
///
/// The button is the size of the text it sits beside. A bigger one makes the
/// field taller than the line of text in it, and the picker then hangs below
/// the line instead of standing on it.
struct EmojiPickerButton: View {
    /// Gives the message field focus before the system picker opens.
    let prepareToInsert: () -> Void

    var body: some View {
        Button {
            prepareToInsert()
            // Let SwiftUI apply the focus change before AppKit asks the
            // active text-input client for the insertion range.
            DispatchQueue.main.async {
                NSApp.orderFrontCharacterPalette(nil)
            }
        } label: {
            Image(systemName: "face.smiling")
        }
        .buttonStyle(.plain)
        .controlSize(.small)
        .frame(width: ComposeLayout.emojiSize, height: ComposeLayout.emojiSize)
        .contentShape(Rectangle())
        .help("Open Emoji & Symbols")
        .accessibilityLabel("Emoji and Symbols")
    }
}
