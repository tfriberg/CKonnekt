import Foundation

/// One property of a vCard: its name, its parameters and its value.
struct VCardProperty: Sendable, Equatable {
    /// The name of the property, such as `FN` or `TEL`.
    let name: String
    /// The parameters that came with it, such as `CHARSET` or `ENCODING`.
    let parameters: [String: String]
    /// The value as the phone wrote it, before anything is decoded.
    let rawValue: String

    /// The value as text.
    var value: String {
        VCardText.decode(rawValue, parameters: parameters)
    }
}

/// A vCard the phone sent.
///
/// The phone writes the card in the version 2.1 shape, and a name with
/// letters outside plain ASCII comes quoted-printable, with the character
/// set named in the property:
///
/// ```text
/// FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74
/// ```
///
/// The reader has to undo both the escaping and the character set, or the
/// name on screen reads as a row of `=53=C3=B6` instead of the person.
///
/// A long quoted-printable value is written over several lines, with a "="
/// at the end of every line but the last. The "=" says the value goes on,
/// and the next line is part of it:
///
/// ```text
/// FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=C3=85=74=65=72=76=69=6E=6E=69=6E=67=73=63=65=6E=74=72=61=6C=20=53=C3=
/// =B6=64=72=61=20=4D=C3=A5=6C=65
/// ```
enum VCard {
    /// The properties of a card, in the order the phone wrote them.
    static func properties(in card: String) -> [VCardProperty] {
        // The phone ends its lines with a carriage return and a line feed. In
        // Swift those two are one character, so the lines are split on any
        // newline and not on a line feed alone.
        let lines = card.split(whereSeparator: \.isNewline).map(String.init)
        var parsed: [(name: String, parameters: [String: String], value: String)] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            // A folded line continues the one before it. A photograph is
            // written in pieces, and every piece but the first starts with
            // a space.
            if line.first == " " || line.first == "\t", parsed.isEmpty == false {
                parsed[parsed.count - 1].value += line.dropFirst()
                index += 1
                continue
            }
            guard let colon = valueSeparator(in: line) else { index += 1; continue }
            let head = String(line[..<colon])
            var value = String(line[line.index(after: colon)...])
            let parts = splitParameters(head)
            guard let first = parts.first, first.isEmpty == false else { index += 1; continue }
            // A property can belong to a group, as in `item1.TEL`.
            let name = first.split(separator: ".").last.map(String.init) ?? first
            let parameters = parameters(in: parts)
            // A quoted-printable value can be written over several lines.
            // The "=" at the end of a line says the value goes on, and the
            // next line is part of it.
            if parameters["ENCODING"]?.uppercased() == "QUOTED-PRINTABLE" {
                while value.hasSuffix("="), index + 1 < lines.count {
                    value.removeLast()
                    index += 1
                    var piece = lines[index]
                    if piece.first == " " { piece.removeFirst() }
                    value += piece
                }
            }
            parsed.append((name: name.uppercased(), parameters: parameters, value: value))
            index += 1
        }
        return parsed.map {
            VCardProperty(name: $0.name, parameters: $0.parameters, rawValue: $0.value)
        }
    }

    /// The parameters that came with a property.
    ///
    /// The first part is the name of the property, and the rest are its
    /// parameters, as in `CHARSET=UTF-8`.
    private static func parameters(in parts: [String]) -> [String: String] {
        var parameters: [String: String] = [:]
        for part in parts.dropFirst() {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { continue }
            let key = pair[0].trimmingCharacters(in: .whitespaces).uppercased()
            var text = pair[1].trimmingCharacters(in: .whitespaces)
            if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
                text = String(text.dropFirst().dropLast())
            }
            parameters[key] = text
        }
        return parameters
    }

    /// The colon that starts the value of a property.
    ///
    /// A parameter may hold a colon inside quotes, as in `TEL;LABEL="a:b"`,
    /// and that colon is not the one that starts the value.
    private static func valueSeparator(in line: String) -> String.Index? {
        var quoted = false
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "\"" {
                quoted.toggle()
            } else if character == ":", quoted == false {
                return index
            }
            index = line.index(after: index)
        }
        return nil
    }

    /// The name of a property and its parameters, split apart.
    private static func splitParameters(_ head: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var quoted = false
        for character in head {
            if character == "\"" {
                quoted.toggle()
                current.append(character)
            } else if character == ";", quoted == false {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        return parts
    }
}

/// The text of a vCard value, after the phone's encoding is undone.
enum VCardText {
    /// The text of a value, with the escaping and the character set undone.
    static func decode(_ raw: String, parameters: [String: String]) -> String {
        let encoding = parameters["ENCODING"]?.uppercased() ?? ""
        guard encoding == "QUOTED-PRINTABLE" else { return raw }
        return string(from: quotedPrintableBytes(raw), charset: parameters["CHARSET"])
    }

    /// The bytes of a quoted-printable value.
    ///
    /// Every byte comes as `=XX`, a soft line break at the end of a line is
    /// nothing at all, and an `=` that starts nothing else is an `=`.
    static func quotedPrintableBytes(_ raw: String) -> [UInt8] {
        var bytes: [UInt8] = []
        let characters = Array(raw)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character == "=" else {
                bytes.append(contentsOf: Array(String(character).utf8))
                index += 1
                continue
            }
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            let after = index + 2 < characters.count ? characters[index + 2] : nil
            if let next, let after, next.isHexDigit, after.isHexDigit {
                let hex = String([next, after])
                bytes.append(UInt8(hex, radix: 16) ?? 0)
                index += 3
                continue
            }
            // A soft line break, or an `=` that stands for itself.
            index += 1
        }
        return bytes
    }

    /// The text of some bytes, in the character set the phone named.
    ///
    /// The phone writes UTF-8. A card that names another character set is
    /// read in that one, and bytes that are not UTF-8 are read the way a
    /// phone reads them, one letter per byte.
    static func string(from bytes: [UInt8], charset: String?) -> String {
        let name = charset?.uppercased() ?? ""
        switch name {
        case "ISO-8859-1", "ISO8859-1", "LATIN1", "LATIN-1", "US-ASCII", "ASCII":
            return latin1(bytes)
        default:
            if let text = String(bytes: bytes, encoding: .utf8) { return text }
            return latin1(bytes)
        }
    }

    /// The text of some bytes, one byte per letter.
    static func latin1(_ bytes: [UInt8]) -> String {
        String(String.UnicodeScalarView(bytes.map { UnicodeScalar($0) }))
    }
}
