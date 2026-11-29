import CKonnektKit

/// The text of an alert, the same way Notification Center shows it.
///
/// An alert that carries a conversation shows the conversation, not only the
/// last message. The stock desktop client does the same, so the Mac and the
/// phone say the same thing about a chat.
enum AlertBody {
    /// The body of an alert.
    ///
    /// The masked version is given when the secrets in the alert are hidden.
    static func text(
        title: String,
        body: String,
        conversation: [ConversationMessage],
        masked: SensitiveContent.Masked?
    ) -> String {
        if conversation.isEmpty == false {
            return ConversationText.body(
                title: title,
                messages: masked?.conversation ?? conversation
            )
        }
        return masked?.text ?? body
    }
}
