import Foundation

/// One message in a conversation that came with an alert from the phone.
///
/// The phone sends the last few messages of a conversation, newest last.
/// Every message says who wrote it and what they wrote.
///
/// Both reference clients read the two fields with these names. The Android
/// phone app writes them with `put("sender", …)` and `put("content", …)`, and
/// the stock desktop client reads them with `object.value("sender")` and
/// `object.value("content")`.
public struct ConversationMessage: Sendable, Equatable, Hashable, Codable {
    /// Who wrote the message.
    public let sender: String
    /// What was written.
    public let content: String

    public init(sender: String, content: String) {
        self.sender = sender
        self.content = content
    }
}
