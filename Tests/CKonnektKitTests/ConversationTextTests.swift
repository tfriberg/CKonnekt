import Foundation
import Testing

@testable import CKonnektKit

@Suite("Conversation text")
struct ConversationTextTests {
    /// The sender is written in front of every message.
    @Test("Every message gets its sender")
    func writesTheSender() {
        let text = ConversationText.body(
            title: "Ada",
            messages: [
                ConversationMessage(sender: "Bo", content: "Are we still on?"),
                ConversationMessage(sender: "Bo", content: "For tonight?"),
            ]
        )
        #expect(text == "Bo:\nAre we still on?\nFor tonight?")
    }

    /// The title is usually the name of the sender, so the first message does
    /// not repeat it. This is what the stock desktop client does.
    @Test("The first message does not repeat the title")
    func doesNotRepeatTheTitle() {
        let text = ConversationText.body(
            title: "Ada",
            messages: [ConversationMessage(sender: "Ada", content: "hello")]
        )
        #expect(text == "hello")
    }

    /// A message from another person gets its name in front of it, even when
    /// it follows one from the title's sender.
    @Test("A change of sender is written down")
    func writesAChangeOfSender() {
        let text = ConversationText.body(
            title: "Ada",
            messages: [
                ConversationMessage(sender: "Ada", content: "hello"),
                ConversationMessage(sender: "Bo", content: "hi Ada"),
            ]
        )
        #expect(text == "hello\nBo:\nhi Ada")
    }

    /// An empty conversation has no text.
    @Test("An empty conversation has no text")
    func anEmptyConversationHasNoText() {
        #expect(ConversationText.body(title: "Ada", messages: []) == "")
    }
}
