import Foundation

/// A minimal writer for the DER encoding that X.509 certificates use.
///
/// Only the pieces a self-signed certificate needs are here: integers, bit
/// strings, object identifiers, UTF-8 strings, times, sequences and sets.
public enum DER {
    /// The tag for an integer.
    public static let integerTag: UInt8 = 0x02
    /// The tag for a bit string.
    public static let bitStringTag: UInt8 = 0x03
    /// The tag for an octet string.
    public static let octetStringTag: UInt8 = 0x04
    /// The tag for null.
    public static let nullTag: UInt8 = 0x05
    /// The tag for an object identifier.
    public static let objectIdentifierTag: UInt8 = 0x06
    /// The tag for a UTF-8 string.
    public static let utf8StringTag: UInt8 = 0x0C
    /// The tag for a UTC time.
    public static let utcTimeTag: UInt8 = 0x17
    /// The tag for a sequence.
    public static let sequenceTag: UInt8 = 0x30
    /// The tag for a set.
    public static let setTag: UInt8 = 0x31
    /// The tag for a context specific, constructed, value 0.
    public static let context0Tag: UInt8 = 0xA0
    /// The tag for a context specific, constructed, value 3.
    public static let context3Tag: UInt8 = 0xA3

    /// Wraps a value in a tag and a length.
    public static func element(tag: UInt8, contents: Data) -> Data {
        var out = Data([tag])
        out.append(length(contents.count))
        out.append(contents)
        return out
    }

    /// The DER length for a byte count.
    ///
    /// Short form covers 127 bytes. Longer values use the long form.
    public static func length(_ count: Int) -> Data {
        if count < 0x80 {
            return Data([UInt8(count)])
        }
        var bytes: [UInt8] = []
        var value = count
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    /// An integer from raw big-endian bytes.
    ///
    /// Leading zero bytes are removed and a zero byte is added when the top
    /// bit is set, so the value stays positive.
    public static func integer(_ bytes: Data) -> Data {
        var value = Data(bytes)
        while value.count > 1 && value.first == 0 {
            value.removeFirst()
        }
        if value.isEmpty {
            value = Data([0x00])
        }
        if let first = value.first, first & 0x80 != 0 {
            value.insert(0, at: 0)
        }
        return element(tag: integerTag, contents: value)
    }

    /// An integer from a number.
    public static func integer(_ value: Int) -> Data {
        if value == 0 { return integer(Data([0x00])) }
        var bytes: [UInt8] = []
        var remaining = value
        while remaining > 0 {
            bytes.insert(UInt8(remaining & 0xFF), at: 0)
            remaining >>= 8
        }
        return integer(Data(bytes))
    }

    /// A bit string with no unused trailing bits.
    public static func bitString(_ bytes: Data) -> Data {
        var contents = Data([0x00])
        contents.append(bytes)
        return element(tag: bitStringTag, contents: contents)
    }

    /// An object identifier from its dotted form.
    public static func objectIdentifier(_ dotted: String) -> Data {
        element(tag: objectIdentifierTag, contents: objectIdentifierContent(dotted))
    }

    /// The content bytes of an object identifier, without its tag and length.
    public static func objectIdentifierContent(_ dotted: String) -> Data {
        let parts = dotted.split(separator: ".").compactMap { Int($0) }
        precondition(parts.count >= 2, "An object identifier needs at least two parts")
        var bytes: [UInt8] = [UInt8(parts[0] * 40 + parts[1])]
        for part in parts.dropFirst(2) {
            var group: [UInt8] = [UInt8(part & 0x7F)]
            var rest = part >> 7
            while rest > 0 {
                group.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
                rest >>= 7
            }
            bytes.append(contentsOf: group)
        }
        return Data(bytes)
    }

    /// A UTF-8 string.
    public static func utf8String(_ text: String) -> Data {
        element(tag: utf8StringTag, contents: Data(text.utf8))
    }

    /// A UTC time, as X.509 requires for dates before 2050.
    public static func utcTime(_ date: Date) -> Data {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        let year = parts.year ?? 1970
        let twoDigitYear = year % 100
        let stamp = String(
            format: "%02d%02d%02d%02d%02d%02dZ",
            twoDigitYear,
            parts.month ?? 1,
            parts.day ?? 1,
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
        return element(tag: utcTimeTag, contents: Data(stamp.utf8))
    }

    /// A sequence of already encoded parts.
    public static func sequence(_ parts: [Data]) -> Data {
        element(tag: sequenceTag, contents: parts.reduce(into: Data()) { $0.append($1) })
    }

    /// A set of already encoded parts.
    public static func set(_ parts: [Data]) -> Data {
        element(tag: setTag, contents: parts.reduce(into: Data()) { $0.append($1) })
    }

    /// A context specific, constructed value.
    public static func context(_ number: UInt8, _ parts: [Data]) -> Data {
        element(tag: 0xA0 | number, contents: parts.reduce(into: Data()) { $0.append($1) })
    }
}
