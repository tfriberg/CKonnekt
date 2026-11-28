import SwiftUI

/// The measurements of the places a message is written in.
///
/// The conversation and the New Message sheet share them, so the field, the
/// emoji picker and the send button are the same size in both. The field is
/// the size of one line of text, and the controls in it are measured against
/// that line, so the emoji picker and the send button stand on the same line
/// as the text.
enum ComposeLayout {
    /// The height of the field for one line of text.
    static let fieldHeight: CGFloat = 32
    /// The size of the emoji picker inside the field.
    static let emojiSize: CGFloat = 24
    /// The size of the send button.
    static let sendSize: CGFloat = 28
}

/// The field a message is written in.
///
/// The conversation and the New Message sheet write their messages in the
/// same field, so the two speak the same language. It is a rounded box with
/// the emoji picker inside it at the trailing edge. The picker stands on the
/// line of the last text, so the field is the height of the text in it and
/// the picker never hangs below the line.
struct ComposeField: View {
    /// The text that is being written.
    @Binding var text: String
    /// The placeholder shown while the field is empty.
    let placeholder: String
    /// Whether the field has the focus.
    var isFocused: FocusState<Bool>.Binding
    /// What Return does. Shift-Return starts a new line.
    let onReturn: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.sm) {
            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused(isFocused)
                .padding(.bottom, Space.xs)
                .onKeyPress(keys: [.return], phases: .down) { press in
                    // Shift-Return starts a new line; Return sends, the way
                    // Messages does.
                    if press.modifiers.contains(.shift) {
                        text += "\n"
                        return .handled
                    }
                    onReturn()
                    return .handled
                }
            EmojiPickerButton {
                // The field keeps the focus, so the chosen character is
                // inserted into the text.
                isFocused.wrappedValue = true
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: Radius.control))
        .overlay {
            // The plain field has no ring of its own, so the box says that
            // the field has the focus.
            RoundedRectangle(cornerRadius: Radius.control)
                .strokeBorder(isFocused.wrappedValue ? Palette.accent : .clear, lineWidth: 2)
        }
    }
}

/// The button that sends the message.
///
/// It is a circle with an arrow in it, the way Messages sends.
struct ComposeSendButton: View {
    /// Whether there is a message to send.
    var isEnabled: Bool
    /// What the button does.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .frame(width: ComposeLayout.sendSize, height: ComposeLayout.fieldHeight)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(isEnabled == false)
        .help("Send the message")
        .accessibilityLabel("Send")
    }
}
