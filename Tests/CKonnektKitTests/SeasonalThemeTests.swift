import Foundation
import Testing
@testable import CKonnektKit

@Suite("Seasonal themes")
struct SeasonalThemeTests {
    private let stockholm = SeasonalCalendar.localGregorian(timeZone: TimeZone(identifier: "Europe/Stockholm")!)

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var parts = DateComponents()
        parts.calendar = stockholm
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        parts.second = second
        return stockholm.date(from: parts)!
    }

    private func theme(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> SeasonalTheme? {
        SeasonalCalendar.theme(for: date(year, month, day, hour), calendar: stockholm)
    }

    @Test("The four themes cover the calendar")
    func themeNames() {
        #expect(SeasonalTheme.allCases.map(\.rawValue) == ["christmas", "newyear", "easter", "midsummer"])
    }

    @Test("Christmas runs from Dec 1 through Jan 6")
    func christmasWindow() {
        #expect(theme(2026, 11, 30) == nil)
        #expect(theme(2026, 12, 1) == .christmas)
        #expect(theme(2026, 12, 24) == .christmas)
        #expect(theme(2026, 12, 30) == .christmas)
        #expect(theme(2027, 1, 2) == .christmas)
        #expect(theme(2027, 1, 6) == .christmas)
        #expect(theme(2027, 1, 7) == nil)
        #expect(theme(2027, 12, 1) == .christmas)
    }

    @Test("New Year's Eve outranks Christmas for Dec 31 and Jan 1")
    func newYearPrecedence() {
        #expect(theme(2026, 12, 30) == .christmas)
        #expect(theme(2026, 12, 31, 0) == .newyear)
        #expect(theme(2026, 12, 31, 23) == .newyear)
        #expect(theme(2027, 1, 1, 0) == .newyear)
        #expect(theme(2027, 1, 1, 23) == .newyear)
        #expect(theme(2027, 1, 2, 0) == .christmas)
        #expect(theme(2027, 1, 6, 23) == .christmas)
        #expect(theme(2027, 1, 7, 0) == nil)
    }

    @Test("The date is the Mac's local date, not UTC")
    func localDateBoundary() {
        // 2026-12-01 00:30 in Stockholm is still 2026-11-30 in UTC.
        let local = date(2026, 12, 1, 0, 30)
        #expect(SeasonalCalendar.theme(for: local, calendar: stockholm) == .christmas)
        let utc = SeasonalCalendar.localGregorian(timeZone: TimeZone(identifier: "UTC")!)
        #expect(SeasonalCalendar.theme(for: local, calendar: utc) == nil)
    }

    @Test("Gregorian Easter Sunday dates from the computus")
    func easterComputus() {
        let known: [(Int, Int, Int)] = [
            (2024, 3, 31),
            (2025, 4, 20),
            (2026, 4, 5),
            (2027, 3, 28),
            (2028, 4, 16),
            (2038, 4, 25),
        ]
        for (year, month, day) in known {
            let result = SeasonalCalendar.easterSunday(year: year)
            #expect(result.month == month)
            #expect(result.day == day)
        }
    }

    @Test("Easter runs Good Friday through Easter Monday")
    func easterWindow() {
        // 2027: Easter Sunday is Mar 28; Good Friday Mar 26, Monday Mar 29.
        #expect(theme(2027, 3, 25) == nil)
        #expect(theme(2027, 3, 26) == .easter)
        #expect(theme(2027, 3, 27) == .easter)
        #expect(theme(2027, 3, 28) == .easter)
        #expect(theme(2027, 3, 29) == .easter)
        #expect(theme(2027, 3, 30) == nil)

        // 2028: Easter Sunday is Apr 16; Apr 14 – 17.
        #expect(theme(2028, 4, 13) == nil)
        #expect(theme(2028, 4, 14) == .easter)
        #expect(theme(2028, 4, 17) == .easter)
        #expect(theme(2028, 4, 18) == nil)
    }

    @Test("Midsummer Eve is the Friday between Jun 19 and 25")
    func midsummerEve() {
        #expect(SeasonalCalendar.midsummerEveDay(year: 2027, calendar: stockholm) == 25)
        #expect(SeasonalCalendar.midsummerEveDay(year: 2028, calendar: stockholm) == 23)
        #expect(SeasonalCalendar.midsummerEveDay(year: 2026, calendar: stockholm) == 19)
    }

    @Test("Midsummer runs from Midsummer Eve through Midsummer Day")
    func midsummerWindow() {
        #expect(theme(2027, 6, 24) == nil)
        #expect(theme(2027, 6, 25) == .midsummer)
        #expect(theme(2027, 6, 26) == .midsummer)
        #expect(theme(2027, 6, 27) == nil)

        #expect(theme(2028, 6, 22) == nil)
        #expect(theme(2028, 6, 23) == .midsummer)
        #expect(theme(2028, 6, 24) == .midsummer)
        #expect(theme(2028, 6, 25) == nil)
    }

    @Test("APP_SEASON overrides the calendar, including none")
    func overrideParsing() {
        #expect(SeasonalSelection.parse(nil) == .calendar)
        #expect(SeasonalSelection.parse("") == .calendar)
        #expect(SeasonalSelection.parse("christmas") == .forced(.christmas))
        #expect(SeasonalSelection.parse("NewYear") == .forced(.newyear))
        #expect(SeasonalSelection.parse("easter") == .forced(.easter))
        #expect(SeasonalSelection.parse("midsummer") == .forced(.midsummer))
        #expect(SeasonalSelection.parse("none") == .off)
        #expect(SeasonalSelection.parse("something-else") == .calendar)

        let july = date(2027, 7, 1)
        #expect(SeasonalSettings(selection: .forced(.christmas)).theme(at: july, calendar: stockholm) == .christmas)
        #expect(SeasonalSettings(selection: .off).theme(at: july, calendar: stockholm) == nil)
        #expect(SeasonalSettings(selection: .calendar).theme(at: july, calendar: stockholm) == nil)
    }

    @Test("Turning decorations off removes the theme, even with an override")
    func optOutWins() {
        let christmas = date(2026, 12, 24)
        #expect(SeasonalSettings(decorationsEnabled: true, selection: .calendar)
            .theme(at: christmas, calendar: stockholm) == .christmas)
        #expect(SeasonalSettings(decorationsEnabled: false, selection: .calendar)
            .theme(at: christmas, calendar: stockholm) == nil)
        #expect(SeasonalSettings(decorationsEnabled: false, selection: .forced(.easter))
            .theme(at: christmas, calendar: stockholm) == nil)
    }

    @Test("The New Year greeting runs until noon on Jan 1")
    func newYearGreeting() {
        #expect(SeasonalCalendar.showsNewYearGreeting(at: date(2026, 12, 31, 23, 59), calendar: stockholm) == false)
        #expect(SeasonalCalendar.showsNewYearGreeting(at: date(2027, 1, 1, 0, 0), calendar: stockholm))
        #expect(SeasonalCalendar.showsNewYearGreeting(at: date(2027, 1, 1, 11, 59), calendar: stockholm))
        #expect(SeasonalCalendar.showsNewYearGreeting(at: date(2027, 1, 1, 12, 0), calendar: stockholm) == false)
        #expect(SeasonalCalendar.showsNewYearGreeting(at: date(2027, 1, 2, 9, 0), calendar: stockholm) == false)
    }

    @Test("The Easter egg hunt has four eggs and completes once")
    func eggHunt() {
        var hunt = SeasonalEggHunt()
        #expect(hunt.total == 4)
        #expect(hunt.count == 0)
        #expect(hunt.isComplete == false)
        hunt.find(.sidebarFooter)
        hunt.find(.sidebarFooter)
        #expect(hunt.count == 1)
        hunt.find(.connectionPill)
        hunt.find(.deviceCardCorner)
        #expect(hunt.isComplete == false)
        hunt.find(.emptyState)
        #expect(hunt.isComplete)
        #expect(hunt.count == 4)
    }
}
