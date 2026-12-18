import Foundation
import Testing
@testable import CKonnektKit

@Suite("Sensitive content in phone alerts")
struct SensitiveContentTests {
    @Test("A one-time code is hidden")
    func codeIsHidden() {
        let masked = SensitiveContent.mask(
            title: "Sign-in code",
            text: "Your verification code is 482193."
        )

        #expect(masked.text == "Your verification code is ••••••.")
        #expect(masked.holdsSecret)
    }

    @Test("A number without a code around it is left alone")
    func ordinaryNumberIsKept() {
        let masked = SensitiveContent.mask(
            title: "Delivery",
            text: "Your order 482193 was sent."
        )

        #expect(masked.text == "Your order 482193 was sent.")
        #expect(masked.holdsSecret == false)
    }

    @Test("A code in the title makes the number in the body a code")
    func titleMakesTheBodyACode() {
        let masked = SensitiveContent.mask(
            title: "Verification code",
            text: "Use 482193 to sign in."
        )

        #expect(masked.text == "Use •••••• to sign in.")
        #expect(masked.holdsSecret)
    }

    @Test("A password is hidden")
    func passwordIsHidden() {
        let masked = SensitiveContent.mask(
            title: "New sign-in",
            text: "Your password is Hunter2"
        )

        #expect(masked.text == "Your password is •••••••")
        #expect(masked.holdsSecret)
    }

    @Test("A PIN is hidden")
    func pinIsHidden() {
        let masked = SensitiveContent.mask(
            title: "Card",
            text: "Your PIN is 4821."
        )

        #expect(masked.text == "Your PIN is ••••.")
        #expect(masked.holdsSecret)
    }

    @Test("A password that was changed carries no value")
    func changedPasswordIsKept() {
        let masked = SensitiveContent.mask(
            title: "Account",
            text: "Your password was changed."
        )

        #expect(masked.text == "Your password was changed.")
        #expect(masked.holdsSecret == false)
    }

    @Test("The word password on its own is not a secret")
    func wordPasswordIsKept() {
        let masked = SensitiveContent.mask(
            title: "Password manager",
            text: "Open your password manager to see the entry."
        )

        #expect(masked.text == "Open your password manager to see the entry.")
        #expect(masked.holdsSecret == false)
    }

    @Test("An authenticator action is a code")
    func authenticatorActionIsACode() {
        let masked = SensitiveContent.mask(
            title: "Authenticator",
            text: "Sign in to your account.",
            actionTitles: ["482193"]
        )

        #expect(masked.actionTitles == ["••••••"])
        #expect(masked.holdsSecret)
    }

    @Test("An ordinary action title is left alone")
    func ordinaryActionIsKept() {
        let masked = SensitiveContent.mask(
            title: "Alex",
            text: "Bring the good bread",
            actionTitles: ["Mark as Read", "Reply"]
        )

        #expect(masked.actionTitles == ["Mark as Read", "Reply"])
        #expect(masked.holdsSecret == false)
    }

    @Test("An alert from the phone is hidden the same way")
    func alertFromThePhoneIsHidden() {
        let alert = PhoneAlert(
            id: "code-1",
            appName: "Messages",
            title: "Sign-in code",
            text: "Your verification code is 482193.",
            timestamp: nil,
            actionTitles: [],
            replyId: nil,
            isClearable: true,
            isSilent: false,
            isCancelled: false,
            conversation: []
        )

        let masked = SensitiveContent.mask(alert)

        #expect(masked.text == "Your verification code is ••••••.")
        #expect(masked.title == "Sign-in code")
        #expect(masked.holdsSecret)
    }

    @Test("A short number is not a code")
    func shortNumberIsKept() {
        let masked = SensitiveContent.mask(
            title: "Code",
            text: "The code 482 ends in 10 minutes."
        )

        #expect(masked.text == "The code 482 ends in 10 minutes.")
        #expect(masked.holdsSecret == false)
    }
}
