import Foundation

/// A contact the search looks through.
public struct ContactEntry: Sendable, Equatable {
    /// The phone's id for the contact.
    public let id: String
    /// The name the phone shows.
    public let name: String
    /// The numbers the contact has.
    public let numbers: [String]

    public init(id: String, name: String, numbers: [String]) {
        self.id = id
        self.name = name
        self.numbers = numbers
    }
}

/// One contact that can be picked for a text.
public struct ContactSuggestion: Sendable, Equatable, Identifiable {
    /// The phone's id for the contact.
    public let id: String
    /// The name the phone shows.
    public let name: String
    /// The number to text.
    public let number: String
    /// How well the suggestion fits what was typed. Bigger is better.
    public let score: Int

    public init(id: String, name: String, number: String, score: Int) {
        self.id = id
        self.name = name
        self.number = number
        self.score = score
    }

    /// The suggestion as a person who can be texted.
    public var recipient: SmsRecipient {
        SmsRecipient(id: id, name: name.isEmpty ? number : name, number: number)
    }
}

/// Someone who can be texted.
public struct SmsRecipient: Sendable, Equatable, Identifiable {
    /// What tells this person from another.
    public let id: String
    /// The name to show.
    public let name: String
    /// The number to text.
    public let number: String

    public init(id: String, name: String, number: String) {
        self.id = id
        self.name = name
        self.number = number
    }
}

/// Finds the contacts that fit what the user is typing.
///
/// The phone knows a thousand contacts, and most of them are not who the
/// user is writing to. The search therefore does not offer the whole book:
/// it needs enough of a word or a number to be worth looking for, it puts
/// the best fits first, and it shows only a few.
public enum ContactSearch {
    /// How many suggestions to show at once.
    public static let limit = 8
    /// The shortest word worth searching for.
    ///
    /// One letter is in half the names in the book, so it is not a search.
    public static let minimumNameLength = 2
    /// The shortest number worth searching for.
    ///
    /// Three digits are in a lot of numbers, but not in all of them.
    public static let minimumNumberLength = 3
    /// How much a match for the person using this Mac is raised.
    ///
    /// It puts their own contact above an exact number match and above the
    /// many contacts that share a common surname.
    private static let preferredNameBoost = 50
    /// How many digits a number has when it is written out.
    ///
    /// A shorter number is the start of a number, and is looked for in the
    /// numbers that begin with it.
    private static let fullNumberLength = 7
    /// How many digits a number has when it is dialled from here.
    ///
    /// The country code and the trunk zero are in front of it, and neither
    /// is part of it.
    private static let nationalLength = 9

    /// The contacts that fit the query, the best first.
    ///
    /// - Parameters:
    ///   - query: what the user has typed
    ///   - contacts: the contacts on the phone
    ///   - limit: how many suggestions to give
    ///   - preferredName: the full name of the person using this Mac, when
    ///     the phone has a contact with that name
    public static func suggestions(
        query: String,
        in contacts: [ContactEntry],
        limit: Int = limit,
        preferredName: String? = nil
    ) -> [ContactSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return [] }

        let foldedQuery = folded(trimmed)
        let queryDigits = PhoneNumber.digits(trimmed)
        guard isWorthSearching(foldedQuery: foldedQuery, digits: queryDigits) else { return [] }

        var scored: [ContactSuggestion] = []
        for contact in contacts {
            let numbers = contact.numbers.filter { $0.isEmpty == false }
            guard numbers.isEmpty == false else { continue }

            var best = 0
            var bestNumber = numbers[0]

            let name = folded(contact.name)
            if name.isEmpty == false {
                let score = nameScore(query: foldedQuery, name: name)
                if score > best {
                    best = score
                    bestNumber = numbers[0]
                }
            }

            for number in numbers {
                let score = numberScore(queryDigits: queryDigits, number: number)
                if score > best {
                    best = score
                    bestNumber = number
                }
            }

            guard best > 0 else { continue }
            if let preferredName,
               sameName(contact.name, preferredName) {
                // The person using the Mac often shares a name with many
                // other contacts. Their own contact goes first even when a
                // common surname is all that was typed.
                best += preferredNameBoost
            }
            scored.append(ContactSuggestion(
                id: contact.id,
                name: contact.name,
                number: bestNumber,
                score: best
            ))
        }

        return scored.sorted { first, second in
            if first.score != second.score { return first.score > second.score }
            // The shorter name is the more specific one.
            if first.name.count != second.name.count { return first.name.count < second.name.count }
            // Then the shorter number.
            if first.number.count != second.number.count { return first.number.count < second.number.count }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
        .prefix(limit)
        .map { $0 }
    }

    /// True when the query is worth looking for.
    ///
    /// A word needs two letters and a number needs three digits. One letter
    /// or one digit is in half the book, and a list of half the book is not
    /// a list of answers.
    private static func isWorthSearching(foldedQuery: String, digits: String) -> Bool {
        let letters = foldedQuery.filter { $0.isLetter }
        if letters.isEmpty == false {
            return letters.count >= minimumNameLength
        }
        return digits.count >= minimumNumberLength
    }

    /// How well a name fits the query.
    ///
    /// The whole name is the best fit, then a name that starts with the
    /// word, then a name that has the word at the start of one of its
    /// words, and last a name that has the word somewhere in it.
    private static func nameScore(query: String, name: String) -> Int {
        guard query.isEmpty == false else { return 0 }
        if name == query { return 100 }
        if name.hasPrefix(query) { return 90 }
        let words = name.split(separator: " ")
        if words.contains(where: { $0.hasPrefix(query) }) { return 80 }
        if name.contains(query) { return 60 }
        return 0
    }

    /// How well a number fits the query.
    ///
    /// A person writes a number the way they dial it and the phone writes it
    /// the way the network gives it, so both ways are looked for. The end of
    /// a number is the part that is the same in both, and the beginning is
    /// where a country code lives.
    private static func numberScore(queryDigits: String, number: String) -> Int {
        let digits = PhoneNumber.digits(number)
        guard digits.isEmpty == false, queryDigits.isEmpty == false else { return 0 }
        var best = 0

        // A number that is written out finds the same number in any way.
        if queryDigits.count >= fullNumberLength {
            let forms = [digits, PhoneNumber.normalized(number)]
            for query in [queryDigits, PhoneNumber.normalized(queryDigits)] where query.isEmpty == false {
                for form in forms where form.isEmpty == false {
                    if form == query {
                        best = max(best, 100)
                    } else if form.hasSuffix(query) || query.hasSuffix(form) {
                        best = max(best, 85)
                    } else if form.hasPrefix(query) || query.hasPrefix(form) {
                        best = max(best, 80)
                    }
                }
            }
        }

        // The start of a number finds the numbers that begin with it, the
        // way the number is dialled from here. A trunk zero is in front of a
        // national number and a country code is in front of that, and
        // neither is part of the number the person dials.
        let national = nationalForm(digits)
        for query in [queryDigits, trunkless(queryDigits)] where query.isEmpty == false {
            if national.hasPrefix(query) {
                best = max(best, 90)
            }
        }

        // The end of a number finds the numbers that end with it.
        if digits.hasSuffix(queryDigits) {
            best = max(best, 85)
        }

        // A few digits inside a number is a weak fit, and only a few digits
        // are specific enough to be worth showing.
        if queryDigits.count >= 4, digits.contains(queryDigits) {
            best = max(best, 65)
        }
        return best
    }

    /// The number as it is dialled from here: the last nine digits.
    ///
    /// A number with a country code has the country code in front of it, and
    /// a national number has a trunk zero in front of that. Neither is part
    /// of the number the person dials.
    private static func nationalForm(_ digits: String) -> String {
        guard digits.count > nationalLength else { return digits }
        return String(digits.suffix(nationalLength))
    }

    /// The number without the trunk zero in front of it.
    ///
    /// The "00" in front of a country code is not a trunk zero, so it stays.
    private static func trunkless(_ digits: String) -> String {
        guard digits.hasPrefix("0"), digits.hasPrefix("00") == false, digits.count > 1 else {
            return digits
        }
        return String(digits.dropFirst())
    }

    /// The text without its case and its accents.
    ///
    /// A name is written the way the phone has it, so "Asa" is found by
    /// "asa".
    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// True when two names are the same name.
    ///
    /// Spaces between words do not matter, so a phone that writes a name with
    /// two spaces still has the contact of the person using this Mac.
    private static func sameName(_ first: String, _ second: String) -> Bool {
        func words(_ name: String) -> String {
            folded(name)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
        }
        let left = words(first)
        return left.isEmpty == false && left == words(second)
    }
}
