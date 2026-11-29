import Foundation

/// Hides the secrets in a phone's alert before the Mac shows them.
///
/// Android and GrapheneOS keep the content of a notification that holds a
/// password or a one-time code out of sight, so it cannot be read from a
/// lock screen or over a shoulder. The phone does not say which of its
/// alerts are private, so the Mac looks for the shapes those alerts have:
/// a code with words around it, and a password with its value after it.
///
/// The rules are deliberately narrow. A number is only hidden when the alert
/// talks about a code, and a password is only hidden when the word is
/// followed by something that looks like a secret. A message that merely
/// mentions the word "password" is left alone.
public enum SensitiveContent {
    /// The text of an alert with its secrets hidden.
    public struct Masked: Sendable, Equatable {
        /// The title, with the secrets hidden.
        public let title: String
        /// The body, with the secrets hidden.
        public let text: String
        /// The action titles, with the secrets hidden.
        public let actionTitles: [String]
        /// The conversation, with the secrets hidden.
        public let conversation: [ConversationMessage]
        /// True when a secret was found and hidden.
        public let holdsSecret: Bool

        public init(
            title: String,
            text: String,
            actionTitles: [String],
            conversation: [ConversationMessage] = [],
            holdsSecret: Bool
        ) {
            self.title = title
            self.text = text
            self.actionTitles = actionTitles
            self.conversation = conversation
            self.holdsSecret = holdsSecret
        }
    }

    /// Hides the secrets in an alert from the phone.
    public static func mask(_ alert: PhoneAlert) -> Masked {
        mask(
            title: alert.title,
            text: alert.text,
            actionTitles: alert.actionTitles,
            appName: alert.appName,
            conversation: alert.conversation
        )
    }

    /// Hides the secrets in the parts of an alert that are shown.
    ///
    /// The whole alert decides what counts as a secret. A title that says
    /// "Sign-in code" makes the number in the body a code, even when the
    /// body itself says nothing about it.
    public static func mask(
        title: String,
        text: String,
        actionTitles: [String] = [],
        appName: String = "",
        conversation: [ConversationMessage] = []
    ) -> Masked {
        let context = context(
            title: title,
            text: text,
            actionTitles: actionTitles,
            appName: appName,
            conversation: conversation
        )
        let maskedTitle = hideSecrets(in: title, context: context)
        let maskedText = hideSecrets(in: text, context: context)
        let maskedActions = actionTitles.map { hideSecrets(in: $0, context: context) }
        let maskedConversation = conversation.map {
            ConversationMessage(
                sender: $0.sender,
                content: hideSecrets(in: $0.content, context: context)
            )
        }
        let holdsSecret = maskedTitle != title
            || maskedText != text
            || zip(actionTitles, maskedActions).contains { $0 != $1 }
            || zip(conversation, maskedConversation).contains { $0 != $1 }
        return Masked(
            title: maskedTitle,
            text: maskedText,
            actionTitles: maskedActions,
            conversation: maskedConversation,
            holdsSecret: holdsSecret
        )
    }

    // MARK: - The rules

    /// The words that mean the alert holds a one-time code.
    ///
    /// The list is short on purpose. It only has to recognise the alerts
    /// that carry a code, and every word in it makes the numbers in that
    /// alert look like a code.
    private static let codeWords = [
        "code",
        "otp",
        "2fa",
        "two-factor",
        "two factor",
        "authenticator",
        "one-time",
        "one time",
        "passcode",
    ]

    /// The words that mean the alert holds a password.
    private static let passwordWords = [
        "password",
        "passcode",
        "passwd",
        "passphrase",
        "pwd",
        "pin",
        "secret",
        "lösenord",
        "passwort",
        "mot de passe",
    ]

    /// The words that are never the secret itself.
    ///
    /// They are the words between "password" and the value, or the words
    /// that say the password was changed and no value follows.
    private static let stopWords: Set<String> = [
        "is", "are", "was", "were", "be", "been", "has", "have", "had", "will",
        "would", "can", "could", "should", "must", "to", "for", "of", "and", "or",
        "the", "a", "an", "that", "this", "these", "those", "not", "no", "you",
        "your", "my", "it", "in", "on", "at", "with", "from", "as", "by", "new",
        "now", "again", "just", "only", "changed", "change", "reset", "expires",
        "expired", "updated", "update", "incorrect", "wrong", "required",
        "field", "fields", "manager", "settings", "hint", "forgotten", "unknown",
        "empty", "blank", "null", "none", "never", "sent", "received", "created",
        "deleted", "removed", "accepted", "confirmed", "successfully", "success",
        "failed", "error", "needs", "need", "used", "using",
    ]

    /// What the whole alert says about the secrets it may hold.
    private struct Context {
        /// True when the alert talks about a code.
        let hasCodeContext: Bool
    }

    /// Reads the context out of the whole alert.
    private static func context(
        title: String,
        text: String,
        actionTitles: [String],
        appName: String,
        conversation: [ConversationMessage]
    ) -> Context {
        let everything = (
            [title, text, appName]
                + actionTitles
                + conversation.flatMap { [$0.sender, $0.content] }
        )
            .joined(separator: " ")
        var hasCodeContext = containsAny(codeWords, in: everything)
        if isCodeOnItsOwn(title) { hasCodeContext = true }
        // An authenticator sends the code as the action itself. That makes
        // it a code even when the words around it say nothing.
        for action in actionTitles where isCodeOnItsOwn(action) {
            hasCodeContext = true
        }
        return Context(hasCodeContext: hasCodeContext)
    }

    /// Hides the secrets in one piece of text.
    private static func hideSecrets(in text: String, context: Context) -> String {
        guard text.isEmpty == false else { return text }
        var result = hidePasswords(in: text)
        if context.hasCodeContext {
            result = hideCodes(in: result)
        }
        return result
    }

    /// Hides the value that follows the word "password".
    private static func hidePasswords(in text: String) -> String {
        let pattern = passwordWords.map { phrasePattern($0) }.joined(separator: "|")
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var result = text
        // The matches are handled from the back, so the ranges of the ones
        // before it stay valid while the text changes length.
        for match in matches.reversed() {
            guard let keyword = Range(match.range, in: result),
                  let value = passwordValue(in: result, after: keyword.upperBound)
            else { continue }
            result.replaceSubrange(value, with: bullets(for: result[value]))
        }
        return result
    }

    /// The secret that follows the word "password".
    ///
    /// A few words may stand between the word and the value: "password is",
    /// "password was", "new password:". The value itself has to look like a
    /// secret, so "password requirements" is left alone.
    private static func passwordValue(in text: String, after start: String.Index) -> Range<String.Index>? {
        var cursor = start
        for _ in 0..<4 {
            cursor = skipSpaces(in: text, from: cursor)
            guard cursor < text.endIndex else { return nil }
            let character = text[cursor]
            if character == ":" || character == "=" || character == "-" {
                cursor = text.index(after: cursor)
                continue
            }
            guard let word = firstWord(in: text, from: cursor) else { return nil }
            let wordText = String(text[word])
            if stopWords.contains(wordText.lowercased()) {
                cursor = word.upperBound
                continue
            }
            guard looksLikeSecret(wordText) else { return nil }
            return word
        }
        return nil
    }

    /// True when a word looks like a secret rather than a sentence.
    private static func looksLikeSecret(_ word: String) -> Bool {
        let characters = Array(word)
        guard characters.count >= 3 else { return false }
        let hasLetter = characters.contains { $0.isLetter }
        let hasDigit = characters.contains { $0.isNumber }
        let hasUpper = characters.contains { $0.isUppercase }
        let hasLower = characters.contains { $0.isLowercase }
        let hasSymbol = characters.contains { !$0.isLetter && !$0.isNumber }
        if hasDigit && characters.count >= 4 { return true }
        if hasUpper && hasLower && characters.count >= 6 { return true }
        if hasSymbol && characters.count >= 6 && (hasLetter || hasDigit) { return true }
        return false
    }

    /// Hides the numbers that look like a code.
    ///
    /// A code is a block of four to ten digits, or a short mix of letters
    /// and digits. The stock desktop client looks for the same block of
    /// digits, so the two agree on what a code is.
    private static func hideCodes(in text: String) -> String {
        let pattern = "\\b[0-9]{4,10}\\b"
            + "|\\b(?=[A-Za-z0-9]{6,10}\\b)(?=[A-Za-z0-9]*[0-9])(?=[A-Za-z0-9]*[A-Za-z])[A-Za-z0-9]+\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var result = text
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: bullets(for: result[range]))
        }
        return result
    }

    /// True when a piece of text is nothing but a code.
    private static func isCodeOnItsOwn(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return false }
        return trimmed.range(of: "^[0-9]{4,10}$", options: .regularExpression) != nil
    }

    /// The dots that stand in for a secret.
    private static func bullets(for secret: Substring) -> String {
        String(repeating: "•", count: min(secret.count, 12))
    }

    /// True when one of the phrases is in the text.
    private static func containsAny(_ phrases: [String], in text: String) -> Bool {
        for phrase in phrases {
            let pattern = phrasePattern(phrase)
            if text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    /// A pattern that finds a phrase as whole words.
    private static func phrasePattern(_ phrase: String) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        var pattern = ""
        if let first = phrase.first, first.isLetter || first.isNumber {
            pattern += "\\b"
        }
        pattern += escaped
        if let last = phrase.last, last.isLetter || last.isNumber {
            pattern += "\\b"
        }
        return pattern
    }

    /// The first place after an index that is not a space.
    private static func skipSpaces(in text: String, from index: String.Index) -> String.Index {
        var cursor = index
        while cursor < text.endIndex, text[cursor].isWhitespace {
            cursor = text.index(after: cursor)
        }
        return cursor
    }

    /// The word that starts at an index, up to the first space or full stop.
    private static func firstWord(in text: String, from index: String.Index) -> Range<String.Index>? {
        guard index < text.endIndex else { return nil }
        var end = index
        while end < text.endIndex {
            let character = text[end]
            if character.isWhitespace
                || character == "."
                || character == ","
                || character == ";"
                || character == "!"
                || character == "?"
            {
                break
            }
            end = text.index(after: end)
        }
        guard end > index else { return nil }
        return index..<end
    }
}
