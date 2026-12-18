import Foundation

/// A phone number, in the ways the phone and the Mac write it.
///
/// The phone writes a number the way the network gives it: `+12025550101`.
/// A person writes the same number the way they dial it: `02025550101`.
/// They are one number, so the app has to know that, or the conversations
/// and the contacts do not line up.
///
/// The rules are the ones a phone's own contact list uses:
///
///   - the `00` in front of a country code is an international prefix,
///   - the `0` in front of a national number is a trunk prefix,
///   - a number without a country code is compared by its last nine digits.
public enum PhoneNumber {
    /// The digits of the number.
    public static func digits(_ raw: String) -> String {
        raw.filter { $0 >= "0" && $0 <= "9" }
    }

    /// The number without the prefixes that only say how it is dialled.
    ///
    /// The country code stays, because it says which number this is.
    public static func normalized(_ raw: String) -> String {
        var number = digits(raw)
        // "00" is how a country code is written when there is no plus sign.
        if number.hasPrefix("00") {
            number.removeFirst(2)
        } else if number.hasPrefix("0"), number.count > 1 {
            // A national number starts with a trunk zero.
            number.removeFirst()
        }
        return number
    }

    /// True when the number is written with a country code.
    public static func isInternational(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("+") || trimmed.hasPrefix("00")
    }

    /// True when both are the same number.
    ///
    /// Two numbers that both carry a country code are only the same when
    /// they agree all the way, so `+12025550101` and `+447700900001` stay
    /// two numbers. When only one carries a country code, the last nine
    /// digits are compared, because that is the part both of them have.
    public static func same(_ first: String, _ second: String) -> Bool {
        let a = normalized(first)
        let b = normalized(second)
        // Not a number at all: the name a service gives its messages, such
        // as "Telegram". Two of the same name are the same conversation.
        if a.isEmpty || b.isEmpty {
            guard a.isEmpty, b.isEmpty else { return false }
            let x = first.trimmingCharacters(in: .whitespacesAndNewlines)
            let y = second.trimmingCharacters(in: .whitespacesAndNewlines)
            return x.isEmpty == false && x == y
        }
        if a == b { return true }
        if isInternational(first), isInternational(second) { return false }
        let tail = 9
        guard a.count >= tail, b.count >= tail else { return false }
        return String(a.suffix(tail)) == String(b.suffix(tail))
    }

    /// The way to show the number.
    ///
    /// The country code is kept when one of the two has it, because that is
    /// the way to dial the number from another country.
    public static func preferred(_ first: String, _ second: String) -> String {
        let a = first.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = second.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        if isInternational(b), isInternational(a) == false { return b }
        return a
    }
}
