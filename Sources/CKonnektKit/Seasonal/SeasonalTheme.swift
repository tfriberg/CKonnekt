import Foundation

/// The four decorative seasons. A theme is decoration only: it never changes
/// the protocol, the store, or what the app asks of the phone.
public enum SeasonalTheme: String, CaseIterable, Identifiable, Sendable {
    case christmas
    case newyear
    case easter
    case midsummer

    public var id: String { rawValue }

    /// The pair of days around New Year's Eve and Christmas only overlap
    /// because the calendar says so. New Year's Eve wins for those 24 hours.
    public var displayName: String {
        switch self {
        case .christmas: "Christmas"
        case .newyear: "New Year’s Eve"
        case .easter: "Easter"
        case .midsummer: "Midsummer"
        }
    }
}

/// Where the season comes from.
///
/// Normally the Mac's local calendar decides. `APP_SEASON` overrides the
/// calendar for snapshots and tests, matching `APP_ACCENT`; `none` turns the
/// season off even in the middle of a holiday.
public enum SeasonalSelection: Equatable, Sendable {
    case calendar
    case forced(SeasonalTheme)
    case off

    /// Parses `APP_SEASON`. An unset, empty or unknown value follows the calendar.
    public static func parse(_ raw: String?) -> SeasonalSelection {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              raw.isEmpty == false else { return .calendar }
        if raw == "none" || raw == "off" { return .off }
        if let theme = SeasonalTheme(rawValue: raw) { return .forced(theme) }
        return .calendar
    }
}

/// The seasonal rules, with the clock and calendar injected.
///
/// Windows, in the Mac's local Gregorian date:
/// - New Year's Eve: Dec 31 – Jan 1, outranking Christmas.
/// - Christmas: Dec 1 – Jan 6 (the Christmas lights return Jan 2 – 6).
/// - Easter: Good Friday – Easter Monday, from the Gregorian computus.
/// - Midsummer: Midsummer Eve (the Friday between Jun 19 and 25) through
///   Midsummer Day, the next day.
public enum SeasonalCalendar {
    /// The theme the calendar asks for on a local date, or nil outside the
    /// four windows. Precedence is fixed: New Year's Eve, Christmas, Easter,
    /// then Midsummer.
    public static func theme(for date: Date, calendar: Calendar = localGregorian()) -> SeasonalTheme? {
        let parts = calendar.dateComponents([.month, .day, .year], from: date)
        guard let month = parts.month, let day = parts.day, let year = parts.year else {
            return nil
        }

        // New Year's Eve replaces Christmas from Dec 31 through Jan 1.
        if (month == 12 && day == 31) || (month == 1 && day == 1) {
            return .newyear
        }
        // Christmas runs Dec 1 – Jan 6, with Jan 2 – 6 after New Year.
        if month == 12 || (month == 1 && day <= 6) {
            return .christmas
        }
        if isEaster(month: month, day: day, year: year, calendar: calendar) {
            return .easter
        }
        if isMidsummer(month: month, day: day, year: year, calendar: calendar) {
            return .midsummer
        }
        return nil
    }

    /// The theme after the user's switch and the optional `APP_SEASON`
    /// override. Turning decorations off always wins, so the off switch is
    /// never bypassed by an override.
    public static func resolvedTheme(
        for date: Date,
        calendar: Calendar = localGregorian(),
        decorationsEnabled: Bool,
        selection: SeasonalSelection
    ) -> SeasonalTheme? {
        guard decorationsEnabled else { return nil }
        switch selection {
        case .calendar:
            return theme(for: date, calendar: calendar)
        case .forced(let theme):
            return theme
        case .off:
            return nil
        }
    }

    /// True from New Year's midnight through 11:59 on Jan 1, local time.
    public static func showsNewYearGreeting(at date: Date, calendar: Calendar = localGregorian()) -> Bool {
        let parts = calendar.dateComponents([.month, .day, .hour], from: date)
        return parts.month == 1 && parts.day == 1 && (parts.hour ?? 12) < 12
    }

    /// The year's Easter Sunday in the Gregorian calendar (Meeus/Jones/Butcher
    /// computus). Returned as month and day, so no clock enters the rule.
    public static func easterSunday(year: Int) -> (month: Int, day: Int) {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = ((h + l - 7 * m + 114) % 31) + 1
        return (month, day)
    }

    /// The day-of-June (19...25) whose weekday is Friday, local calendar.
    public static func midsummerEveDay(year: Int, calendar: Calendar = localGregorian()) -> Int {
        for day in 19...25 {
            var parts = DateComponents()
            parts.year = year
            parts.month = 6
            parts.day = day
            parts.calendar = calendar
            guard let date = calendar.date(from: parts) else { continue }
            if calendar.component(.weekday, from: date) == 6 {
                return day
            }
        }
        // Every Gregorian year has a Friday between Jun 19 and 25.
        return 25
    }

    private static func isEaster(month: Int, day: Int, year: Int, calendar: Calendar) -> Bool {
        let sunday = easterSunday(year: year)
        let goodFriday = offset(sunday, by: -2, year: year, calendar: calendar)
        let monday = offset(sunday, by: 1, year: year, calendar: calendar)
        let date = month * 100 + day
        let start = goodFriday.month * 100 + goodFriday.day
        let end = monday.month * 100 + monday.day
        return date >= start && date <= end
    }

    private static func isMidsummer(month: Int, day: Int, year: Int, calendar: Calendar) -> Bool {
        guard month == 6 else { return false }
        let eve = midsummerEveDay(year: year, calendar: calendar)
        return day == eve || day == eve + 1
    }

    /// A (month, day) pair moved by whole days in the local calendar.
    private static func offset(
        _ date: (month: Int, day: Int),
        by days: Int,
        year: Int,
        calendar: Calendar
    ) -> (month: Int, day: Int) {
        var parts = DateComponents()
        parts.year = year
        parts.month = date.month
        parts.day = date.day
        parts.calendar = calendar
        guard let base = calendar.date(from: parts),
              let moved = calendar.date(byAdding: .day, value: days, to: base) else {
            return date
        }
        let result = calendar.dateComponents([.month, .day], from: moved)
        return (result.month ?? date.month, result.day ?? date.day)
    }

    /// The Gregorian calendar at the Mac's local time zone. Inject another
    /// calendar in tests to pin a date.
    public static func localGregorian(timeZone: TimeZone = .autoupdatingCurrent) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// The switchable part of the seasonal model: decorations on/off plus the
/// optional override. The date still comes from the injected clock.
public struct SeasonalSettings: Equatable, Sendable {
    public var decorationsEnabled: Bool
    public var selection: SeasonalSelection

    public init(decorationsEnabled: Bool = true, selection: SeasonalSelection = .calendar) {
        self.decorationsEnabled = decorationsEnabled
        self.selection = selection
    }

    public func theme(at date: Date, calendar: Calendar = SeasonalCalendar.localGregorian()) -> SeasonalTheme? {
        SeasonalCalendar.resolvedTheme(
            for: date,
            calendar: calendar,
            decorationsEnabled: decorationsEnabled,
            selection: selection
        )
    }
}

/// The four hidden Easter eggs and how many have been found.
public enum SeasonalEgg: String, CaseIterable, Sendable, Hashable {
    case sidebarFooter
    case connectionPill
    case deviceCardCorner
    case emptyState
}

/// Pure state for the Easter egg hunt: four eggs, each found once. No points,
/// no sound, and nothing leaves the Mac.
public struct SeasonalEggHunt: Equatable, Sendable {
    public static let completionMessage = "You found every egg"

    public private(set) var found: Set<SeasonalEgg>

    public init(found: Set<SeasonalEgg> = []) {
        self.found = found
    }

    public var count: Int { found.count }
    public var total: Int { SeasonalEgg.allCases.count }
    public var isComplete: Bool { found.count == total }

    public mutating func find(_ egg: SeasonalEgg) {
        found.insert(egg)
    }

    public func contains(_ egg: SeasonalEgg) -> Bool {
        found.contains(egg)
    }
}
