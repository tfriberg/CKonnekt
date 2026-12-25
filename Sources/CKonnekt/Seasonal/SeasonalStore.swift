import AppKit
import CKonnektKit
import Observation

extension Notification.Name {
    /// Posted on the main queue when the active seasonal theme changes, so
    /// AppKit-only surfaces (the menu bar item, the Dock icon) can redraw.
    static let seasonalThemeDidChange = Notification.Name("CKonnektSeasonalThemeDidChange")
}

/// The running seasonal state: the switch, the `APP_SEASON` override, the
/// theme checked against the Mac's local calendar, the one-shot New Year
/// burst, and the persisted Easter egg hunt.
///
/// All date rules live in `SeasonalCalendar` in CKonnektKit; this class only
/// owns the clock, the settings and the change notifications.
@Observable
final class SeasonalStore {
    static let shared = SeasonalStore()

    static let decorationsKey = "seasonal.decorations"
    static let foundEggsKeyPrefix = "seasonal.easterEggs."
    static let burstYearKey = "seasonal.newYearBurstYear"

    /// The single Settings ▸ Appearance switch. On by default.
    var decorationsEnabled: Bool {
        didSet {
            guard decorationsEnabled != oldValue else { return }
            UserDefaults.standard.set(decorationsEnabled, forKey: Self.decorationsKey)
            refresh(now: Date())
        }
    }

    /// Where the season comes from: the local calendar, or `APP_SEASON`.
    private(set) var selection: SeasonalSelection
    /// The active theme after the switch and override, or nil outside a season.
    private(set) var theme: SeasonalTheme?
    /// True while the quiet "Happy New Year" greeting should show (Jan 1 until noon).
    private(set) var greetingVisible = false
    /// True once the single New Year firework should bloom on the next Dashboard draw.
    private(set) var newYearBurstPending = false
    /// Found Easter eggs for the current Easter year.
    private(set) var eggHunt = SeasonalEggHunt()

    private var calendar: Calendar
    private var now: Date
    private var started = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var loadedEggYear: Int?

    private init() {
        calendar = SeasonalCalendar.localGregorian()
        selection = SeasonalSelection.parse(ProcessInfo.processInfo.environment["APP_SEASON"])
        now = Date()
        decorationsEnabled = (UserDefaults.standard.object(forKey: Self.decorationsKey) as? Bool) ?? true
        refresh(now: now)
    }

    /// Starts watching the clock and the calendar day.
    func start() {
        guard started == false else { return }
        started = true
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(now: Date()) }
        })
        observers.append(center.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.calendar = SeasonalCalendar.localGregorian()
                self.refresh(now: Date())
            }
        })
        calendar = SeasonalCalendar.localGregorian()
        refresh(now: Date())
    }

    /// Recomputes every derived value for `date`. The clock is injected here
    /// and nowhere in a view reads `Date()`.
    func refresh(now date: Date) {
        let previousTheme = theme
        let newDay = calendar.dateComponents([.year, .month, .day], from: date)
        let year = newDay.year ?? 0
        now = date

        let settings = SeasonalSettings(decorationsEnabled: decorationsEnabled, selection: selection)
        let newTheme = settings.theme(at: date, calendar: calendar)
        theme = newTheme
        greetingVisible = newTheme == .newyear
            && SeasonalCalendar.showsNewYearGreeting(at: date, calendar: calendar)

        // One firework per New Year: the first Dashboard draw on Jan 1 gets
        // it once, whether the app crossed midnight or launched that day.
        if newTheme != .newyear || decorationsEnabled == false {
            newYearBurstPending = false
        } else if newYearBurstPending == false,
                  newDay.month == 1, newDay.day == 1,
                  UserDefaults.standard.integer(forKey: Self.burstYearKey) != year {
            newYearBurstPending = true
        }

        if newTheme == .easter {
            if loadedEggYear != year {
                loadedEggYear = year
                eggHunt = Self.loadEggHunt(year: year)
            }
        } else {
            loadedEggYear = nil
            if eggHunt.count > 0 { eggHunt = SeasonalEggHunt() }
        }

        if previousTheme != newTheme {
            NotificationCenter.default.post(name: .seasonalThemeDidChange, object: self)
        }
        scheduleNextRefresh()
    }

    /// Sets the override for self-tests, then the caller restores `selection`.
    func setSelection(_ newSelection: SeasonalSelection) {
        selection = newSelection
        refresh(now: Date())
    }

    /// Marks one egg found for the current Easter year and persists it until
    /// the season ends. Returns true when this was a new find.
    @discardableResult
    func findEgg(_ egg: SeasonalEgg) -> Bool {
        guard theme == .easter, eggHunt.contains(egg) == false else { return false }
        var hunt = eggHunt
        hunt.find(egg)
        eggHunt = hunt
        let year = calendar.component(.year, from: now)
        UserDefaults.standard.set(hunt.found.map(\.rawValue).sorted(), forKey: Self.eggsKey(year: year))
        return true
    }

    /// Consumes the pending New Year firework, so it blooms once only.
    func consumeNewYearBurst() -> Bool {
        guard newYearBurstPending, theme == .newyear, decorationsEnabled else { return false }
        let year = calendar.component(.year, from: now)
        UserDefaults.standard.set(year, forKey: Self.burstYearKey)
        newYearBurstPending = false
        return true
    }

    /// The date of the next boundary that can change the theme or greeting.
    private func nextRefreshDate(after date: Date) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        let nextMidnight = calendar.date(byAdding: .day, value: 1, to: startOfDay)
            ?? date.addingTimeInterval(3_600)
        let parts = calendar.dateComponents([.month, .day, .hour], from: date)
        if parts.month == 1, parts.day == 1, (parts.hour ?? 12) < 12,
           let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date),
           noon > date {
            return min(nextMidnight, noon)
        }
        return nextMidnight
    }

    private func scheduleNextRefresh() {
        guard started else { return }
        timer?.invalidate()
        let next = nextRefreshDate(after: now)
        let timer = Timer(timeInterval: max(0.5, next.timeIntervalSince(now)), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(now: Date()) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func eggsKey(year: Int) -> String {
        "\(foundEggsKeyPrefix)\(year)"
    }

    private static func loadEggHunt(year: Int) -> SeasonalEggHunt {
        let raw = UserDefaults.standard.stringArray(forKey: eggsKey(year: year)) ?? []
        let found = Set(raw.compactMap(SeasonalEgg.init(rawValue:)))
        return SeasonalEggHunt(found: found)
    }
}
