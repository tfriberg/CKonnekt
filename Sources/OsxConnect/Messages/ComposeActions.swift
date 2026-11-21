import Foundation
import OsxConnectKit

/// The actions that open and finish the sheet for a new text.
///
/// The sheet lives above the whole app, so a contact can start a message
/// without leaving the Contacts page. These helpers keep its one-shot
/// recipient and text from leaking into the next new message.
extension AppModel {
    /// Opens the sheet for a new text.
    ///
    /// A recipient is optional. When one is given, the sheet starts with
    /// that number and puts the cursor in the message field.
    func beginCompose(recipient: String = "", text: String = "") {
        composePreset = recipient
        composeTextPreset = text
        isComposePresented = true
    }

    /// Closes the sheet and forgets the values it was opened with.
    func endCompose() {
        isComposePresented = false
        composePreset = ""
        composeTextPreset = ""
    }

    /// Sends the text and opens its conversation.
    ///
    /// The conversation is made before the text goes out. An existing
    /// conversation with the same number is reused, even when the number is
    /// written in another way.
    @discardableResult
    func sendComposedMessage(address: String, text: String) -> MessageThread? {
        let number = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard number.isEmpty == false, SmsCompose.canSend(text) else { return nil }

        let thread = conversation(with: number)
        guard sendText(text, to: thread) else { return nil }
        openConversation(thread)
        sidebar = .messages
        endCompose()
        return thread
    }
}
