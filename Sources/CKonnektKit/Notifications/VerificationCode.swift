import Foundation

/// Finds a likely verification code in a phone notification.
///
/// The stock KDE Connect desktop client looks for a block of four to ten
/// digits. That keeps the rule independent of the language the notification
/// is written in. Some Android apps put an invisible separator between the
/// digits, so that character is removed before the code is found.
public enum VerificationCode {
    /// The code in one piece of text, when there is one.
    public static func find(in text: String) -> String? {
        let sanitized = text.replacingOccurrences(of: "\u{2063}", with: "")
        let pattern = "\\b[0-9]{4,10}\\b"
        guard let range = sanitized.range(of: pattern, options: .regularExpression) else {
            return nil
        }
        return String(sanitized[range])
    }

    /// The code in an alert from the phone.
    ///
    /// The phone's action titles are checked first. This follows the stock
    /// desktop client, whose authentication-code actions carry the code in
    /// the action title. The visible title and body are checked next, then
    /// the recent conversation.
    public static func find(in alert: PhoneAlert) -> String? {
        find(
            actionTitles: alert.actionTitles,
            title: alert.title,
            text: alert.text,
            conversation: alert.conversation
        )
    }

    /// The code in the parts of an alert that can carry it.
    public static func find(
        actionTitles: [String] = [],
        title: String = "",
        text: String = "",
        conversation: [ConversationMessage] = []
    ) -> String? {
        for actionTitle in actionTitles {
            if let code = find(in: actionTitle) {
                return code
            }
        }
        for candidate in [title, text] + conversation.map(\.content) {
            if let code = find(in: candidate) {
                return code
            }
        }
        return nil
    }
}
