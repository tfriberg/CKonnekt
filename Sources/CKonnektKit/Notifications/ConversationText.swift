import Foundation

/// The text of a conversation, the way the stock desktop client writes it.
///
/// The desktop client shows the whole conversation in the body of the
/// notification, not only the last message. Every message gets the name of
/// its sender in front of it, unless the message before it came from the
/// same person. The first message does not repeat the title, because the
/// title is usually the name of the sender.
///
/// The desktop client writes this in the same order every time, so the Mac
/// and the phone agree on what an alert says.
public enum ConversationText {
    /// The conversation as one piece of text.
    ///
    /// The title is the name the alert is shown under. It is where the
    /// sender of the first message comes from, so that the name is not
    /// written twice.
    public static func body(title: String, messages: [ConversationMessage]) -> String {
        var text = ""
        var previousSender = title
        for message in messages {
            if message.sender != previousSender {
                text += message.sender
                text += ":\n"
                previousSender = message.sender
            }
            text += message.content
            text += "\n"
        }
        if text.hasSuffix("\n") {
            text.removeLast()
        }
        return text
    }
}
