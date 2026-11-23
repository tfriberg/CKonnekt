import Foundation

/// Dialling a number on the Mac.
///
/// The KDE Connect protocol has no packet that places a call on the phone.
/// The phone's telephony plugin reports the calls that come in and can mute
/// its ringer, and nothing more. So a call from the Contacts page is placed
/// by the Mac itself, with the system's own phone app, which is what a
/// `tel:` link opens.
public enum DialAction {
    /// The URL that dials a number, or nil when there is no number to dial.
    public static func url(for number: String) -> URL? {
        let digits = cleaned(number)
        guard digits.isEmpty == false else { return nil }
        return URL(string: "tel:" + digits)
    }

    /// The number with the punctuation a dialler does not need.
    ///
    /// Spaces, dashes, brackets and dots are how people write numbers down,
    /// not part of them. A leading plus is kept, because it says which
    /// country the number belongs to.
    public static func cleaned(_ number: String) -> String {
        var result = ""
        for character in number {
            if character.isNumber {
                result.append(character)
            } else if character == "+", result.isEmpty {
                result.append(character)
            }
        }
        return result
    }
}
