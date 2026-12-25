import AppKit
import CryptoKit
import SwiftData
import CKonnektKit

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/CKonnekt-self.store ~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            let context = model.container.mainContext

            checkRelativeTime()
            checkMenuBarIcon()
            checkSeasonal()
            checkDockPresence()
            checkBuildInfo()
            checkDeviceList(model: model)
            checkRemovedDevices(model: model, context: context)
            checkDevicesThatLeft(model: model, context: context)
            checkRemovedDevicesThatLeft(model: model)
            checkMessagesSplit(model: model)
            checkPhoneFilesSplit(model: model)
            checkSearchFailure(model: model)
            checkStoredDevice(context: context)
            checkPairingSheet(model: model)
            checkStoredConversations(context: context)
            checkMirroredAlerts(model: model, context: context)
            checkConversationAlerts(model: model, context: context)
            checkBlockedApps(model: model, context: context)
            checkTexts(model: model, context: context)
            checkDuplicateThreads(model: model, context: context)
            checkRingAndClipboard(model: model, context: context)
            checkCalls(model: model, context: context)
            checkUnreadBadges(model: model, context: context)
            checkQuickNotificationWins(model: model, context: context)
            checkRemoteControl()
            checkPrivacy(model: model)
            checkDrops()
            checkClipboardImage(context: context)
            checkPhoneFiles()
            checkDialing()
            checkSettings()
            checkDeviceFeatures()
            checkTransfers(model: model, context: context)
            checkContacts(model: model, context: context)
            checkMultiplePhones(model: model, context: context)
            checkSensitiveAlerts(model: model, context: context)
            checkComputerPeer(model: model)
            checkUnknownPeer(model: model)
            checkStoredItems(context: context)
            // The menu bar menu is checked last, because it puts devices on
            // the model to see what the menu says about them.
            checkMenuBarMenu(model: model)

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// The words the app uses for how long ago something was.
    private static func checkRelativeTime() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        check("a moment ago reads as just now",
              RelativeTime.describe(now.addingTimeInterval(-30), now: now) == "just now")
        check("one minute stays singular",
              RelativeTime.describe(now.addingTimeInterval(-60), now: now) == "1 minute ago")
        check("minutes are counted",
              RelativeTime.describe(now.addingTimeInterval(-180), now: now) == "3 minutes ago")
        check("hours are counted",
              RelativeTime.describe(now.addingTimeInterval(-7200), now: now) == "2 hours ago")
        check("a day is counted",
              RelativeTime.describe(now.addingTimeInterval(-86_400), now: now) == "1 day ago")
        check("no date reads as never",
              RelativeTime.describe(nil, now: now) == "never")
    }

    /// The menu bar icon is rendered by AppKit, so it follows the menu bar's
    /// light or dark appearance like the other status items do.
    private static func checkMenuBarIcon() {
        check("the bundled menu bar icon is a template image",
              MenuBarController.shared.statusItemUsesBundledTemplateImage)
        check("the menu bar icon has a name of its own, so macOS remembers where the user puts it",
              MenuBarController.shared.statusItemAutosaveName == "CKonnekt")
        check("the menu bar icon has a real size, so it can be seen and clicked",
              MenuBarController.shared.statusItemHasASize)
        check("the view that takes a file drop rides on the menu bar icon",
              MenuBarController.shared.dropTargetSitsOnTheButton)
        checkMenuBarIconKeepsItsPlace()
    }

    /// The seasonal themes: opt-out, menu bar template, runtime Dock icon,
    /// New Year's one-shot firework, and the Easter egg hunt.
    private static func checkSeasonal() {
        let store = SeasonalStore.shared
        let oldSelection = store.selection
        let oldDecorations = store.decorationsEnabled
        let hadDecorationsKey = UserDefaults.standard.object(forKey: SeasonalStore.decorationsKey) != nil
        let oldBurst = UserDefaults.standard.object(forKey: SeasonalStore.burstYearKey)
        let eggYear = 2027
        let eggKey = "\(SeasonalStore.foundEggsKeyPrefix)\(eggYear)"
        let oldEggs = UserDefaults.standard.object(forKey: eggKey)
        defer {
            if let oldBurst {
                UserDefaults.standard.set(oldBurst, forKey: SeasonalStore.burstYearKey)
            } else {
                UserDefaults.standard.removeObject(forKey: SeasonalStore.burstYearKey)
            }
            if let oldEggs {
                UserDefaults.standard.set(oldEggs, forKey: eggKey)
            } else {
                UserDefaults.standard.removeObject(forKey: eggKey)
            }
            store.setSelection(oldSelection)
            store.decorationsEnabled = oldDecorations
            if hadDecorationsKey == false {
                UserDefaults.standard.removeObject(forKey: SeasonalStore.decorationsKey)
            }
            store.refresh(now: Date())
        }

        let calendar = SeasonalCalendar.localGregorian()
        func localDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
            var parts = DateComponents()
            parts.calendar = calendar
            parts.year = year
            parts.month = month
            parts.day = day
            parts.hour = hour
            parts.minute = minute
            return calendar.date(from: parts)!
        }

        check("seasonal decorations are installed", SeasonalAppIcon.shared.isInstalled)
        check("the Dock icon swaps at runtime",
              SeasonalAppIcon.shared.baseIconSize != nil)

        store.decorationsEnabled = true
        for season in SeasonalTheme.allCases {
            store.setSelection(.forced(season))
            check("the \(season.rawValue) theme is selected", store.theme == season)
            check("the \(season.rawValue) menu bar mark stays a template",
                  MenuBarController.shared.menuBarIconTheme == season
                    && MenuBarController.shared.statusItemUsesBundledTemplateImage)
            check("the \(season.rawValue) Dock icon is composed in memory",
                  SeasonalAppIcon.shared.appliedTheme == season && SeasonalAppIcon.shared.showsComposedIcon)
        }

        // The single switch turns every seasonal surface off and restores
        // the standard icons at once.
        store.decorationsEnabled = false
        check("turning seasonal decorations off removes the theme", store.theme == nil)
        check("turning seasonal decorations off restores the standard menu bar icon",
              MenuBarController.shared.menuBarIconTheme == nil
                && MenuBarController.shared.statusItemUsesBundledTemplateImage)
        check("turning seasonal decorations off restores the standard Dock icon",
              SeasonalAppIcon.shared.appliedTheme == nil && SeasonalAppIcon.shared.showsBaseIcon)
        check("turning seasonal decorations off is kept",
              UserDefaults.standard.object(forKey: SeasonalStore.decorationsKey) as? Bool == false)

        store.setSelection(.forced(.christmas))
        store.decorationsEnabled = true
        check("turning seasonal decorations on brings the theme back",
              store.theme == .christmas && SeasonalAppIcon.shared.appliedTheme == .christmas)

        // New Year: the greeting lasts until noon, and the firework is one
        // shot per year, pending on Jan 1 until the Dashboard takes it.
        store.setSelection(.forced(.newyear))
        UserDefaults.standard.removeObject(forKey: SeasonalStore.burstYearKey)
        store.refresh(now: localDate(2027, 12, 31, 23, 59))
        check("no firework is pending on New Year's Eve", store.newYearBurstPending == false)
        store.refresh(now: localDate(2028, 1, 1, 0, 0))
        check("a firework is pending at New Year's midnight", store.newYearBurstPending)
        check("the New Year greeting shows in the morning",
              store.greetingVisible && store.theme == .newyear)
        check("the first Dashboard draw takes the firework once",
              store.consumeNewYearBurst() && store.consumeNewYearBurst() == false)
        check("the firework is kept for the year",
              UserDefaults.standard.integer(forKey: SeasonalStore.burstYearKey) == 2028)
        store.refresh(now: localDate(2028, 1, 1, 9, 0))
        check("the firework does not come back on the same New Year's Day",
              store.newYearBurstPending == false && store.greetingVisible)
        store.refresh(now: localDate(2028, 1, 1, 12, 0))
        check("the New Year greeting ends at noon", store.greetingVisible == false)

        // Easter: four hidden eggs, each found once, with a completion line.
        UserDefaults.standard.removeObject(forKey: eggKey)
        store.setSelection(.forced(.easter))
        store.refresh(now: localDate(eggYear, 3, 27, 12, 0))
        check("the Easter hunt starts empty", store.theme == .easter && store.eggHunt.count == 0)
        check("finding an egg records it once", store.findEgg(.sidebarFooter) && store.findEgg(.sidebarFooter) == false)
        check("one hidden egg is found", store.eggHunt.count == 1 && store.eggHunt.contains(.sidebarFooter))
        store.findEgg(.connectionPill)
        store.findEgg(.deviceCardCorner)
        check("three eggs are not complete yet", store.eggHunt.isComplete == false)
        store.findEgg(.emptyState)
        check("all four eggs complete the hunt",
              store.eggHunt.isComplete && SeasonalEggHunt.completionMessage == "You found every egg")
        check("the found eggs are kept", UserDefaults.standard.stringArray(forKey: eggKey)?.count == 4)
        store.decorationsEnabled = false
        check("turning decorations off hides the eggs", store.theme == nil && store.findEgg(.emptyState) == false)
    }

    /// The place macOS remembered for the menu bar icon is carried over to
    /// the named item, so the icon stays where the user dragged it.
    private static func checkMenuBarIconKeepsItsPlace() {
        let suiteName = "CKonnektSelfTestMenuBarPlace"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            check("the place macOS remembered for the menu bar icon is kept", false)
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // A Mac that has never seen the icon has no place to remember.
        MenuBarController.carryOverRememberedPlace(in: defaults)
        check("without a remembered place the menu bar icon is left to macOS",
              defaults.object(forKey: "NSStatusItem Preferred Position CKonnekt") == nil)

        // A Mac where the user dragged the icon has one, under the name the
        // item had before it had a name of its own.
        defaults.set(1040, forKey: "NSStatusItem Preferred Position Item-0")
        MenuBarController.carryOverRememberedPlace(in: defaults)
        check("the place macOS remembered for the menu bar icon is kept",
              defaults.integer(forKey: "NSStatusItem Preferred Position CKonnekt") == 1040)

        // A place the user has since moved is not overwritten.
        defaults.set(900, forKey: "NSStatusItem Preferred Position CKonnekt")
        MenuBarController.carryOverRememberedPlace(in: defaults)
        check("a place the user has moved the menu bar icon to is kept",
              defaults.integer(forKey: "NSStatusItem Preferred Position CKonnekt") == 900)
    }

    /// The Dock icon belongs to the window, not to the app.
    ///
    /// The app stays in the menu bar when the window is closed, so the phone
    /// is still one click away, and the Dock icon goes away with the window.
    private static func checkDockPresence() {
        check("a window brings the Dock icon back",
              DockPresence.shouldShowDockIcon(visibleWindowCount: 1))
        check("no window takes the Dock icon away",
              DockPresence.shouldShowDockIcon(visibleWindowCount: 0) == false)
        check("the app does not quit when its window is closed",
              NSApp.delegate?.applicationShouldTerminateAfterLastWindowClosed?(NSApp) == false)
        // A napped app stops announcing itself, and the phone can no longer
        // find the Mac. The plist key opts the app out of App Sleep; the
        // App Nap activity is begun in AppDelegate and cannot be read back,
        // so the key is the wiring that can be checked here.
        check("the app tells macOS not to put it to sleep in the menu bar",
              Bundle.main.infoDictionary?["NSAppSleepDisabled"] as? Bool == true)
    }

    /// The menu bar menu, with its commands grouped by device.
    ///
    /// The menu is shaped like KDE Connect's: the app opens, every paired
    /// device has a menu of its own, and the app quits.
    private static func checkMenuBarMenu(model: AppModel) {
        model.showSampleDevices([
            LiveDevice(id: "menu-phone", name: "Menu Phone", type: "phone",
                       status: .connected, isPaired: true, batteryPercent: 82),
            LiveDevice(id: "menu-computer", name: "Menu Computer", type: "desktop",
                       status: .offline, isPaired: true),
            LiveDevice(id: "menu-sleeping-phone", name: "Menu Sleeping Phone",
                       type: "phone", status: .offline, isPaired: true),
        ])
        // The menu bar asks the model what it should show. The self-test
        // starts a second model on the way, so the menu is pointed at this
        // one before it is built.
        MenuState.shared.snapshot = { model.menuSnapshot() }
        // The keyboard shortcuts belong to the selected device, so one device
        // is chosen before the menu is built.
        model.selectDevice("menu-phone")
        let menu = NSMenu()
        MenuBarController.shared.menuNeedsUpdate(menu)
        let titles = menu.items.map(\.title)
        check("the menu opens the app", titles.first == "Open CKonnekt")
        check("the menu quits the app", titles.last == "Quit CKonnekt")

        let deviceItems = menu.items.filter { $0.submenu != nil }
        check("the menu has a group for every paired device",
              deviceItems.count == model.pairedDevices.count)
        check("the menu names every device it groups",
              deviceItems.contains { $0.title == "Menu Phone" }
                && deviceItems.contains { $0.title == "Menu Computer" }
                && deviceItems.contains { $0.title == "Menu Sleeping Phone" })

        let phone = deviceItems.first { $0.title == "Menu Phone" }?.submenu?.items.map(\.title) ?? []
        check("the device menu shows the battery",
              phone.contains { $0.hasPrefix("Battery: ") })
        check("the device menu says when the device is connected",
              phone.contains("Connected"))
        check("the device menu sends the clipboard", phone.contains("Send Clipboard"))
        check("the device menu locates the device", phone.contains("Locate"))
        check("the device menu pings the device", phone.contains("Ping"))
        check("every device menu offers Reconnect",
              deviceItems.allSatisfy { item in
                  item.submenu?.items.contains { $0.title == "Reconnect" } == true
              })
        let phoneReconnect = deviceItems.first { $0.title == "Menu Phone" }?
            .submenu?.items.first { $0.title == "Reconnect" }
        check("a connected device cannot be reconnected from the menu bar",
              phoneReconnect?.isEnabled == false)
        check("the device menu sends files", phone.contains("Send Files…"))
        check("the device menu writes a message", phone.contains("SMS Messages…"))

        // A phone that is not connected still has a ringer, so the command
        // is there and greyed out.
        let sleepingItems = deviceItems.first { $0.title == "Menu Sleeping Phone" }?
            .submenu?.items ?? []
        check("another device's menu offers Use",
              sleepingItems.contains { $0.title == "Use" })
        let sleeping = sleepingItems.first { $0.title == "Locate" }
        check("a phone that is not connected cannot be located yet",
              sleeping?.isEnabled == false)
        let sleepingPing = sleepingItems.first { $0.title == "Ping" }
        check("a phone that is not connected cannot be pinged yet",
              sleepingPing?.isEnabled == false)
        let sleepingReconnect = sleepingItems.first { $0.title == "Reconnect" }
        check("an offline phone can be reconnected from its menu bar menu",
              sleepingReconnect?.isEnabled == true)

        // Pressing the item acts on the device whose menu it is in.
        var askedToReconnect: String?
        let savedReconnect = MenuState.shared.reconnectDevice
        MenuState.shared.reconnectDevice = { deviceId in askedToReconnect = deviceId }
        if let sleepingReconnect, let action = sleepingReconnect.action {
            _ = NSApp.sendAction(action, to: sleepingReconnect.target, from: sleepingReconnect)
        }
        MenuState.shared.reconnectDevice = savedReconnect
        check("pressing Reconnect tries the device whose menu it is in",
              askedToReconnect == "menu-sleeping-phone")

        let computer = deviceItems.first { $0.title == "Menu Computer" }?.submenu?.items.map(\.title) ?? []
        check("the device menu sends the clipboard to a computer",
              computer.contains("Send Clipboard"))
        check("a computer has no ringer, so it is not located",
              computer.contains("Locate") == false)
        check("a computer can still take files",
              computer.contains("Send Files…"))
        check("a computer can be pinged",
              computer.contains("Ping"))
        let computerReconnect = deviceItems.first { $0.title == "Menu Computer" }?
            .submenu?.items.first { $0.title == "Reconnect" }
        check("an offline computer can be reconnected from its menu bar menu",
              computerReconnect?.isEnabled == true)

        // The menu bar item has no keyboard shortcut. It lists every paired
        // device, so a shortcut there would have no single device to act on.
        let everyItem = menu.items + deviceItems.flatMap { $0.submenu?.items ?? [] }
        check("the menu bar menu carries no keyboard shortcut",
              everyItem.allSatisfy { $0.keyEquivalent.isEmpty })

        // The app's own menu carries the shortcuts, and it says which device
        // they act on.
        check("the app's menu names the device a command acts on",
              model.deviceCommand("Ping")
                == "Ping \(model.deviceDisplayName(for: "menu-phone"))")
    }

    /// The build information shown in Settings > Build.
    private static func checkBuildInfo() {
        let build = BuildInfo.current
        check("the app has a version", build.version.isEmpty == false && build.version != "development")
        check("the app has a nanosecond build number",
              build.number.isEmpty == false
                && build.number != "local"
                && build.number.count >= 19
                && build.number.allSatisfy(\.isNumber))
        let bundleVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let versionParts = bundleVersion.split(separator: ".", omittingEmptySubsequences: false)
        check("the Apple bundle version has a valid shape",
              (1...3).contains(versionParts.count)
                && versionParts.allSatisfy { $0.allSatisfy(\.isNumber) }
                && versionParts.enumerated().allSatisfy { index, part in
                    let maximum = index == 0 ? 4 : 2
                    return part.count <= maximum
                })
        check("the build tab shows the Apple bundle version", build.version == bundleVersion)
        check("the build names its source", build.commit.isEmpty == false && build.commit != "unknown")
        check("the build names the branch it came from", build.branch.isEmpty == false)
        check("the source row names the branch of a development build",
              build.branch == "main" || build.branch == "unknown"
                || build.sourceDescription.contains(build.branch))
        check("the build names its configuration", build.configuration.isEmpty == false)
        check("the build names when it was made", build.builtAt.isEmpty == false && build.builtAt != "unknown")
        check("the build time is readable",
              build.builtAtDescription.contains("UTC") && build.builtAtDescription != build.builtAt)
        check("the build says when its inputs were dirty",
              build.hasUncommittedChanges
                ? build.sourceDescription.contains("uncommitted changes")
                : (build.sourceDescription.contains("clean build inputs")
                    || build.sourceDescription == "Unknown source"))
        check("the build names its signature", build.signing.isEmpty == false)
        check("the signature is in words people can read",
              build.signingDescription != build.signing
                && build.signingDescription != "Unknown")
        // A release build made from main shows the version only. The branch,
        // the commit and the build time are for the person building CKonnekt.
        check("a release build shows the version only",
              !BuildInfo(
                version: "0.1.0",
                number: "17958079954854819775",
                commit: "abcdef123456",
                branch: "main",
                hasUncommittedChanges: false,
                configuration: "release",
                builtAt: "2026-11-27T19:33:37Z",
                signing: "self-signed"
              ).showsBuildDetails)
        check("a development build shows where it came from",
              BuildInfo(
                version: "0.1.0",
                number: "17958079954854819775",
                commit: "abcdef123456",
                branch: "main",
                hasUncommittedChanges: false,
                configuration: "debug",
                builtAt: "2026-11-27T19:33:37Z",
                signing: "self-signed"
              ).showsBuildDetails)
        // A build installed from a development branch is a build someone is
        // testing, even in release configuration, and it says which line it
        // came from.
        let branchBuild = BuildInfo(
            version: "0.1.0",
            number: "17958079954854819775",
            commit: "abcdef123456",
            branch: "feat/example",
            hasUncommittedChanges: false,
            configuration: "release",
            builtAt: "2026-11-27T19:33:37Z",
            signing: "self-signed"
        )
        check("a branch build shows its build details", branchBuild.showsBuildDetails)
        check("a branch build names its branch and its commit",
              branchBuild.sourceDescription.contains("feat/example")
                && branchBuild.sourceDescription.contains("abcdef123456"))
        check("a main build is not called a development branch",
              !BuildInfo(
                version: "0.1.0",
                number: "17958079954854819775",
                commit: "abcdef123456",
                branch: "main",
                hasUncommittedChanges: false,
                configuration: "release",
                builtAt: "2026-11-27T19:33:37Z",
                signing: "self-signed"
              ).isDevelopmentBranch)
        // The kind of signature decides whether macOS delivers the phone's
        // alerts to Notification Center, so the words have to say which one
        // it is, and an ad-hoc build has to say that it is blocked.
        check("an ad-hoc build says that Notification Center is blocked",
              BuildInfo(
                version: "1.0.0",
                number: "17958079954854819775",
                commit: "abcdef123456",
                branch: "main",
                hasUncommittedChanges: false,
                configuration: "release",
                builtAt: "2026-11-27T19:33:37Z",
                signing: "adhoc"
              ).signingDescription.contains("blocked"))
        check("a self-signed build says that it is trusted on this Mac",
              BuildInfo(
                version: "1.0.0",
                number: "17958079954854819775",
                commit: "abcdef123456",
                branch: "main",
                hasUncommittedChanges: false,
                configuration: "release",
                builtAt: "2026-11-27T19:33:37Z",
                signing: "self-signed"
              ).signingDescription.contains("this Mac"))
        check("a Developer ID build says that it is trusted everywhere",
              BuildInfo(
                version: "1.0.0",
                number: "17958079954854819775",
                commit: "abcdef123456",
                branch: "main",
                hasUncommittedChanges: false,
                configuration: "release",
                builtAt: "2026-11-27T19:33:37Z",
                signing: "developer-id"
              ).signingDescription.contains("every Mac"))
    }

    /// The phone list the dashboard shows.
    private static func checkDeviceList(model: AppModel) {
        model.showSampleDevices([
            LiveDevice(id: "zebra", name: "Zebra", status: .connected),
            LiveDevice(id: "alex", name: "Alex's Phone", status: .connected, isPaired: true),
        ])
        check("the paired phone comes first", model.primaryDevice?.name == "Alex's Phone")
        check("both phones are known", model.devices.count == 2)
        check("the phones are sorted by name",
              model.devices.map(\.name) == ["Alex's Phone", "Zebra"])

        // The phone tells us its battery when the level changes, and not
        // every time the link comes up. A phone that says nothing about its
        // battery has not lost it.
        model.updateDevices([
            LiveDevice(id: "battery-phone", name: "Battery Phone", status: .connected,
                       isPaired: true, batteryPercent: 69, isCharging: false),
        ])
        model.updateDevices([
            LiveDevice(id: "battery-phone", name: "Battery Phone", status: .connected,
                       isPaired: true),
        ])
        let kept = model.devices.first { $0.id == "battery-phone" }
        check("a phone that says nothing about its battery keeps the last one",
              kept?.batteryPercent == 69)

        // A phone that tells us a new level is believed.
        model.updateDevices([
            LiveDevice(id: "battery-phone", name: "Battery Phone", status: .connected,
                       isPaired: true, batteryPercent: 42, isCharging: true),
        ])
        let changed = model.devices.first { $0.id == "battery-phone" }
        check("a new battery level is taken", changed?.batteryPercent == 42)
        check("a charging phone is known", changed?.isCharging == true)
    }

    /// The devices the user takes out of the list.
    ///
    /// A network can hold a lot of devices that are not the user's own. The
    /// app forgets the ones the user does not want to see, and it keeps them
    /// so they can be shown again.
    private static func checkRemovedDevices(model: AppModel, context: ModelContext) {        model.showSampleDevices([
            LiveDevice(id: "kept-phone", name: "Kept Phone", status: .connected, isPaired: true),
            LiveDevice(id: "test-phone", name: "Test Phone", status: .offline, isPaired: false),
        ])
        model.ignoreDevice("test-phone")
        check("a device taken out of the list is not listed",
              model.listedDevices.allSatisfy { $0.id != "test-phone" })
        check("the paired device stays in the list",
              model.listedDevices.contains { $0.id == "kept-phone" })
        check("the removed device is kept, so it can be shown again",
              model.ignoredDevices["test-phone"] == "Test Phone")
        check("the old rows of a removed device still know its name",
              model.deviceName(for: "test-phone") == "Test Phone")

        // The store keeps no row for a device that was taken out.
        let record = Device(deviceId: "test-phone", name: "Test Phone", type: "phone")
        context.insert(record)
        try? context.save()
        model.ignoreDevice("test-phone")
        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        check("the store keeps no row for a removed device",
              stored.allSatisfy { $0.deviceId != "test-phone" })

        // A device that is heard from again does not come back on its own.
        model.updateDevices([
            LiveDevice(id: "test-phone", name: "Test Phone", status: .discovered, isPaired: false),
        ])
        check("a device that was taken out stays out of the list",
              model.listedDevices.allSatisfy { $0.id != "test-phone" })

        model.restoreDevice("test-phone")
        check("a removed device can be shown again",
              model.ignoredDevices["test-phone"] == nil)

        // Every unpaired device can be taken out at once.
        model.showSampleDevices([
            LiveDevice(id: "kept-phone", name: "Kept Phone", status: .connected, isPaired: true),
            LiveDevice(id: "test-phone", name: "Test Phone", status: .offline, isPaired: false),
            LiveDevice(id: "other-phone", name: "Other Phone", status: .offline, isPaired: false),
        ])
        model.removeUnpairedDevices()
        check("every unpaired device can be taken out at once",
              model.listedDevices.allSatisfy { $0.isPaired })
        check("the paired device is still there",
              model.listedDevices.contains { $0.id == "kept-phone" })
        model.restoreDevice("test-phone")
        model.restoreDevice("other-phone")

        // The removed devices can be forgotten in one go.
        model.removeUnpairedDevices()
        check("every unpaired device can be taken out at once",
              model.listedDevices.allSatisfy { $0.isPaired })
        model.forgetAllRemovedDevices()
        check("the removed devices can be forgotten in one go",
              model.ignoredDevices.isEmpty)
    }

    /// The devices that are on the network now.
    ///
    /// A device that is not paired is only a device that was on the network.
    /// One that has stopped announcing itself is forgotten, so the list does
    /// not fill up with devices that were here once.
    private static func checkDevicesThatLeft(model: AppModel, context: ModelContext) {
        model.showSampleDevices([
            LiveDevice(id: "kept-phone", name: "Kept Phone", status: .connected, isPaired: true),
            LiveDevice(id: "here-phone", name: "Here Phone", status: .discovered,
                       isPaired: false, lastSeen: Date()),
            LiveDevice(id: "gone-phone", name: "Gone Phone", status: .offline,
                       isPaired: false, lastSeen: Date(timeIntervalSinceNow: -600)),
        ])
        model.updateDevices([
            LiveDevice(id: "kept-phone", name: "Kept Phone", status: .connected, isPaired: true),
            LiveDevice(id: "here-phone", name: "Here Phone", status: .discovered,
                       isPaired: false, lastSeen: Date()),
            LiveDevice(id: "gone-phone", name: "Gone Phone", status: .offline,
                       isPaired: false, lastSeen: Date(timeIntervalSinceNow: -600)),
        ])
        check("a device that left the network is not in the list",
              model.listedDevices.allSatisfy { $0.id != "gone-phone" })
        check("a device that is still there is in the list",
              model.listedDevices.contains { $0.id == "here-phone" })
        check("a paired device stays in the list when it is quiet",
              model.listedDevices.contains { $0.id == "kept-phone" })

        // The store keeps no row for a device that has left the network.
        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        check("the store keeps no row for a device that left the network",
              stored.allSatisfy { $0.deviceId != "gone-phone" })

        // The menu bar counts the devices the list would show. A device the
        // user took out is not counted.
        let before = model.menuSnapshot().discoveredDeviceCount
        model.ignoreDevice("here-phone")
        check("the menu does not count a device that was taken out",
              model.menuSnapshot().discoveredDeviceCount == before - 1)
        model.restoreDevice("here-phone")
    }

    /// The removed devices that have left the network.
    ///
    /// A removed device is kept only while it is still on the network, so it
    /// does not come straight back. One that has gone is forgotten for good,
    /// and the list of removed devices stays short.
    private static func checkRemovedDevicesThatLeft(model: AppModel) {
        model.showSampleDevices([
            LiveDevice(id: "here-phone", name: "Here Phone", status: .discovered,
                       isPaired: false, lastSeen: Date()),
            LiveDevice(id: "gone-phone", name: "Gone Phone", status: .offline,
                       isPaired: false, lastSeen: Date(timeIntervalSinceNow: -600)),
        ])
        model.ignoreDevice("here-phone")
        model.ignoreDevice("gone-phone")
        check("both removed devices are kept at first",
              model.ignoredDevices.count == 2)

        // The device that is still on the network is seen again.
        model.updateDevices([
            LiveDevice(id: "here-phone", name: "Here Phone", status: .discovered,
                       isPaired: false, lastSeen: Date()),
            LiveDevice(id: "gone-phone", name: "Gone Phone", status: .offline,
                       isPaired: false, lastSeen: Date(timeIntervalSinceNow: -600)),
        ])
        check("a removed device that is still on the network is kept",
              model.ignoredDevices["here-phone"] != nil)
        check("a removed device that has left the network is forgotten",
              model.ignoredDevices["gone-phone"] == nil)
        check("the forgotten device is not listed",
              model.listedDevices.allSatisfy { $0.id != "gone-phone" })

        // The scan asks the network again.
        model.scanForDevices()
        check("the scan says that it is looking", model.isScanning)

        model.forgetAllRemovedDevices()
        check("the removed devices can be forgotten in one go",
              model.ignoredDevices.isEmpty)
    }

    /// The split between the thread list and the conversation.
    ///
    /// The two columns are the same width to begin with, and the divider
    /// can be dragged, so the list can be made narrower or wider. The list
    /// keeps room for a name and the conversation keeps room to read.
    private static func checkMessagesSplit(model: AppModel) {
        // The default window: the page is 880 points, and the two columns
        // are the same width.
        let page = 880
        let room = CGFloat(page) - MessagesLayout.dividerWidth
        let half = MessagesLayout.listWidth(fraction: 0.5, room: room)
        check("the thread list takes half of the messages page",
              half == room / 2)
        check("the conversation takes the other half",
              room - half == room / 2)

        // A narrower window: the list keeps room for a name, and the
        // conversation keeps room to read.
        let narrowRoom = CGFloat(700) - MessagesLayout.dividerWidth
        let narrow = MessagesLayout.listWidth(fraction: 0.5, room: narrowRoom)
        check("the thread list keeps room for a name",
              narrow >= MessagesLayout.listMinWidth)
        check("the conversation keeps room to read",
              narrowRoom - narrow >= MessagesLayout.conversationMinWidth)
        check("the edge of the conversation sits on the grid",
              narrow.truncatingRemainder(dividingBy: 4) == 0)

        // The divider can be dragged, and the list can be made narrower or
        // wider, but not past what the two columns need.
        let narrowList = MessagesLayout.listWidth(fraction: 0.1, room: room)
        check("the thread list can be made narrower", narrowList < half)
        check("the thread list does not get too narrow",
              narrowList >= MessagesLayout.listMinWidth)
        let wideList = MessagesLayout.listWidth(fraction: 0.9, room: room)
        check("the thread list can be made wider", wideList > half)
        check("the conversation does not get too narrow",
              room - wideList >= MessagesLayout.conversationMinWidth)

        // The share the user chose is kept.
        model.messagesListFraction = 0.25
        check("the share of the thread list is kept",
              model.messagesListFraction == 0.25)
    }

    /// The split between the places and the files on the phone.
    ///
    /// The two columns are the same width to begin with, and the divider
    /// can be dragged, so the places can be made narrower or wider. The
    /// places keep room for a folder name and the files keep room to be
    /// read in.
    private static func checkPhoneFilesSplit(model: AppModel) {
        // The default window: the page is 880 points, and the two columns
        // are the same width.
        let page = 880
        let room = CGFloat(page) - PhoneFilesLayout.dividerWidth
        let half = PhoneFilesLayout.placesWidth(fraction: 0.5, room: room)
        check("the places take half of the phone files page",
              half == room / 2)
        check("the files take the other half",
              room - half == room / 2)

        // The smallest window: the places keep room for a folder name, and
        // the files keep room to be read in.
        let narrowRoom = CGFloat(540) - PhoneFilesLayout.dividerWidth
        let narrow = PhoneFilesLayout.placesWidth(fraction: 0.5, room: narrowRoom)
        check("the places keep room for a folder name",
              narrow >= PhoneFilesLayout.placesMinWidth)
        check("the files keep room to be read in",
              narrowRoom - narrow >= PhoneFilesLayout.contentsMinWidth)
        check("the edge of the files sits on the grid",
              narrow.truncatingRemainder(dividingBy: 4) == 0)

        // The divider can be dragged, and the places can be made narrower
        // or wider, but not past what the two columns need.
        let narrowPlaces = PhoneFilesLayout.placesWidth(fraction: 0.1, room: room)
        check("the places can be made narrower", narrowPlaces < half)
        check("the places do not get too narrow",
              narrowPlaces >= PhoneFilesLayout.placesMinWidth)
        let widePlaces = PhoneFilesLayout.placesWidth(fraction: 0.9, room: room)
        check("the places can be made wider", widePlaces > half)
        check("the files do not get too narrow",
              room - widePlaces >= PhoneFilesLayout.contentsMinWidth)

        // The share the user chose is kept.
        model.phoneFilesPlacesFraction = 0.25
        check("the share of the places is kept",
              model.phoneFilesPlacesFraction == 0.25)
    }

    /// The failure of the search for devices.
    ///
    /// A link that fails is not a search that failed. The sheet must not
    /// say that it cannot look for devices on the network while it is
    /// showing the devices it found, and the failure must not stay after
    /// the search works again.
    private static func checkSearchFailure(model: AppModel) {
        model.handle(.discoveryFailed(.transport("The search for phones could not be started.")))
        check("the sheet says that the search failed",
              model.discoveryError == "The search for phones could not be started.")

        // A link that fails is a different thing: the device was found, and
        // the dashboard says that it is offline.
        model.handle(.failure(.transport("The connection closed.")))
        check("a failed link is not a failed search",
              model.discoveryError == "The search for phones could not be started.")

        // A device that is seen again proves that the search works.
        model.updateDevices([
            LiveDevice(id: "seen-phone", name: "Seen Phone", status: .discovered,
                       isPaired: false, lastSeen: Date()),
        ])
        check("the failure is forgotten when a device is seen",
              model.discoveryError == nil)

        // A scan asks the network again, so the failure of the last search
        // no longer stands.
        model.handle(.discoveryFailed(.transport("The search for phones could not be started.")))
        check("the sheet says that the search failed again",
              model.discoveryError != nil)
        model.scanForDevices()
        check("a scan forgets the failure of the last search",
              model.discoveryError == nil)
    }

    /// The phone the store keeps.
    private static func checkStoredDevice(context: ModelContext) {        let record = Device(deviceId: "stored-device-0000000000000000", name: "Stored Phone", type: "phone")
        record.batteryPercent = 55
        record.isReachable = true
        context.insert(record)
        try? context.save()

        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        let found = stored.first { $0.deviceId == record.deviceId }
        check("the phone is stored", found != nil)
        check("the battery is stored", found?.batteryPercent == 55)
        check("the phone is stored as reachable", found?.isReachable == true)

        if let found { context.delete(found) }
        try? context.save()
    }

    /// The sheet that pairs with a phone.
    private static func checkPairingSheet(model: AppModel) {
        model.pairing = PairingSheetState(deviceId: "pixel", name: "Sample Phone", phase: .waiting)
        check("the pairing sheet shows the phone", model.pairing?.name == "Sample Phone")
        check("the pairing sheet starts by waiting", model.pairing?.phase == .waiting)

        model.pairing?.phase = .rejected
        check("a rejected pairing is shown", model.pairing?.phase == .rejected)

        model.pairing?.phase = .failed("Unable to pair with this device.")
        check("a failed pairing keeps its reason",
              model.pairing?.phase == .failed("Unable to pair with this device."))

        model.pairing = nil
        check("the pairing sheet closes", model.pairing == nil)
    }

    /// The conversations the store keeps.
    private static func checkStoredConversations(context: ModelContext) {
        let thread = MessageThread(threadId: "thread-1", address: "+1 202 555 0100", contactName: "Alex")
        let message = Message(messageId: "message-1", body: "Hello there")
        message.thread = thread
        context.insert(message)
        context.insert(thread)
        try? context.save()

        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let found = threads.first { $0.threadId == "thread-1" }
        check("the conversation is stored", found != nil)
        check("the message belongs to the conversation", found?.messages.first?.body == "Hello there")

        if let found { context.delete(found) }
        try? context.save()
    }

    /// The conversations that are the same number in two ways.
    ///
    /// The phone can know one number by two ids, and the Mac can be left
    /// with two rows for it. One number is one row.
    private static func checkDuplicateThreads(model: AppModel, context: ModelContext) {
        // The row the Mac made when the user wrote the number without the
        // country code.
        let mine = MessageThread(
            threadId: "02025550101",
            address: "02025550101",
            deviceId: "alex"
        )
        let myMessage = Message(messageId: "mine-1", body: "Hello from the Mac")
        myMessage.thread = mine
        context.insert(myMessage)
        context.insert(mine)

        // The row the phone made, with the country code.
        let theirs = MessageThread(
            threadId: "2",
            address: "+12025550101",
            deviceId: "alex"
        )
        theirs.phoneThreadIds = ["2"]
        let theirMessage = Message(messageId: "theirs-1", body: "Hello from the phone")
        theirMessage.thread = theirs
        context.insert(theirMessage)
        context.insert(theirs)
        try? context.save()

        model.mergeDuplicateThreads()

        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let rows = threads.filter { PhoneNumber.same($0.address, "02025550101") }
        check("one number is one conversation", rows.count == 1)
        check("the conversation keeps the number with the country code",
              rows.first?.address == "+12025550101")
        check("the conversation keeps both messages", rows.first?.messages.count == 2)
        check("the conversation knows both of the phone's ids",
              rows.first?.phoneThreadIds.contains("2") == true)

        // A message from the phone in another way of writing the number
        // lands in the same conversation.
        let echo = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(3),
                    "thread_id": .number(2),
                    "addresses": .array([.object(["address": .string("+12025550101")])]),
                    "body": .string("Hello again"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(1),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(echo), deviceId: "alex")
        let after = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let rowsAfter = after.filter { PhoneNumber.same($0.address, "02025550101") }
        check("a message in another way of writing the number stays in the conversation",
              rowsAfter.count == 1)
        check("the message is in the conversation",
              rowsAfter.first?.messages.contains { $0.body == "Hello again" } == true)

        // The test leaves the store as it found it.
        for row in rowsAfter { context.delete(row) }
        try? context.save()
    }

    /// The alerts that come in from the phone.
    private static func checkMirroredAlerts(model: AppModel, context: ModelContext) {
        var packet = NetworkPacket(type: .notification, body: [
            "id": .string("mirrored-1"),
            "appName": .string("Signal"),
            "title": .string("Alex"),
            "text": .string("Bring the good bread"),
            "time": .string("1795108634821"),
            "isClearable": .bool(true),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            check("the alert from the phone is read", false)
            return
        }
        check("the alert from the phone is read", true)
        let isNew = model.record(alert)
        check("a new alert is shown", isNew)
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let kept = stored.first { $0.notificationId == "mirrored-1" }
        check("the alert from the phone is kept", kept != nil)
        check("the alert keeps its title", kept?.title == "Alex")
        check("the alert keeps its body", kept?.text == "Bring the good bread")
        check("a new notification is unread", kept?.isRead == false)
        model.markNotificationsRead()
        check("opening notifications marks them read", kept?.isRead == true)

        // The phone repeats the alerts in its shade. An alert the Mac has
        // already shown is not shown again, or the banner would sound every
        // time the Mac asks the phone what it is showing.
        check("the alert the phone repeats is not shown again",
              model.record(alert) == false)
        let changedPacket = NetworkPacket(type: .notification, body: [
            "id": .string("mirrored-1"),
            "appName": .string("Signal"),
            "title": .string("Alex"),
            "text": .string("Bring the good bread and the wine"),
        ])
        guard let changed = PhoneAlert.parse(changedPacket) else {
            check("a changed alert is read", false)
            return
        }
        check("an alert with new words is shown again", model.record(changed) == true)

        // The phone takes the alert away.
        packet.body["isCancel"] = .bool(true)
        guard let dismissed = PhoneAlert.parse(packet) else {
            check("a dismissed alert is read", false)
            return
        }
        check("a dismissed alert is read", dismissed.isCancelled)
        model.record(dismissed)

        let after = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert the phone took away is gone",
              after.first { $0.notificationId == "mirrored-1" } == nil)

        // An alert the phone posts again after it was taken away is new, and
        // is shown again.
        check("an alert the phone posts again is shown again",
              model.record(alert) == true)
        model.record(PhoneAlert(
            id: alert.id,
            appName: alert.appName,
            title: alert.title,
            text: alert.text,
            timestamp: alert.timestamp,
            actionTitles: alert.actionTitles,
            replyId: alert.replyId,
            isClearable: alert.isClearable,
            isSilent: alert.isSilent,
            isCancelled: true,
            conversation: alert.conversation
        ))

        // A fresh snapshot marks an alert the phone no longer has, while
        // keeping one that arrived in answer to the request. An alert that is
        // missing from two snapshots in a row is gone.
        let requestedAt = Date.now
        let stalePacket = NetworkPacket(type: .notification, body: [
            "id": .string("stale-snapshot-1"),
            "appName": .string("Refresh Test"),
            "title": .string("Old alert"),
        ])
        let currentPacket = NetworkPacket(type: .notification, body: [
            "id": .string("current-snapshot-1"),
            "appName": .string("Refresh Test"),
            "title": .string("Current alert"),
        ])
        guard let staleAlert = PhoneAlert.parse(stalePacket),
              let currentAlert = PhoneAlert.parse(currentPacket) else {
            check("the alerts for a fresh snapshot are read", false)
            return
        }
        model.record(staleAlert, from: "phone", receivedAt: requestedAt.addingTimeInterval(-60))
        model.record(currentAlert, from: "phone", receivedAt: requestedAt.addingTimeInterval(1))
        model.beginNotificationRefresh(deviceId: "phone", requestedAt: requestedAt)

        let marked = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert missing from a fresh snapshot is marked, not retired",
              marked.first { $0.notificationId == "stale-snapshot-1" } != nil)
        check("an alert in a fresh snapshot is kept",
              marked.first { $0.notificationId == "current-snapshot-1" } != nil)

        // The phone does not carry it in the next answer either, so it is gone.
        model.beginNotificationRefresh(deviceId: "phone", requestedAt: requestedAt.addingTimeInterval(2))
        let retired = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert missing from two snapshots is retired",
              retired.first { $0.notificationId == "stale-snapshot-1" } == nil)
        check("an alert in a fresh snapshot is still kept",
              retired.first { $0.notificationId == "current-snapshot-1" } != nil)
        for row in retired where row.notificationId == "current-snapshot-1" {
            context.delete(row)
        }
        for row in retired where row.notificationId == "mirrored-1" {
            context.delete(row)
        }
        try? context.save()
    }

    /// The alerts that carry a conversation.
    ///
    /// The phone sends the messages of a conversation as objects, each with a
    /// `sender` and a `content`. The stock desktop client shows the whole
    /// conversation in the body of the notification, not only the last
    /// message. An alert the phone calls silent is kept in the app and shown
    /// no popup, because the phone sends the alerts it already had when the
    /// Mac asks for them with that flag.
    private static func checkConversationAlerts(model: AppModel, context: ModelContext) {
        let packet = NetworkPacket(type: .notification, body: [
            "id": .string("conversation-1"),
            "appName": .string("Messages"),
            "title": .string("Robin"),
            "text": .string("Your verification code is 481529"),
            "conversation": .array([
                .object(["sender": .string("Robin"), "content": .string("Your verification code is 481529")]),
            ]),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            check("an alert with a conversation is read", false)
            return
        }
        check("the conversation is read", alert.conversation.count == 1)
        check("the conversation keeps the sender",
              alert.conversation.first?.sender == "Robin")
        check("the conversation keeps the message",
              alert.conversation.first?.content == "Your verification code is 481529")
        check("an alert with a conversation is a conversation", alert.isConversation)

        // The notification shows the conversation, not only the last message.
        let body = NotificationPresenter.body(for: alert)
        check("the notification shows the conversation", body == "Your verification code is 481529")

        // The code in the conversation can still be copied.
        check("the code in the conversation is found",
              VerificationCode.find(in: alert) == "481529")

        // The store keeps the conversation, so the code is still there later.
        model.record(alert, from: "phone")
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let row = stored.first { $0.notificationId == "conversation-1" }
        check("the conversation is kept in the store", row?.conversation.count == 1)
        check("the code is found in the stored conversation",
              model.verificationCode(for: row ?? PhoneNotification(notificationId: "none")) == "481529")

        // A group chat is named after the group.
        let groupPacket = NetworkPacket(type: .notification, body: [
            "id": .string("group-1"),
            "appName": .string("Messages"),
            "title": .string("Weekend plans"),
            "groupName": .string("Weekend plans"),
            "conversation": .array([
                .object(["sender": .string("Bo"), "content": .string("Are we still on?")]),
            ]),
        ])
        guard let group = PhoneAlert.parse(groupPacket) else {
            check("a group alert is read", false)
            return
        }
        check("the name of the group is read", group.groupName == "Weekend plans")
        check("a group alert is a group", group.isGroupConversation)
        check("the group is the name of the alert", group.displayTitle == "Weekend plans")
        check("the reply names the group",
              NotificationPresenter.replyPlaceholder(for: group) == "Reply in Weekend plans…")

        // An alert the phone calls silent is kept, but shown no popup.
        var silentPacket = packet
        silentPacket.body["id"] = .string("silent-1")
        silentPacket.body["silent"] = .bool(true)
        guard let silent = PhoneAlert.parse(silentPacket) else {
            check("a silent alert is read", false)
            return
        }
        check("a silent alert is read as silent", silent.isSilent)
        check("a silent alert is recorded without being shown",
              AlertPolicy.decision(for: silent, blockedApps: []) == .recordOnly)

        // The test leaves the store as it found it.
        for row in stored where row.notificationId == "conversation-1" {
            context.delete(row)
        }
        try? context.save()
    }

    /// The apps the user stops, so they do not reach the Mac.
    private static func checkBlockedApps(model: AppModel, context: ModelContext) {
        var packet = NetworkPacket(type: .notification, body: [
            "id": .string("blocked-1"),
            "appName": .string("Spotify"),
            "title": .string("A song"),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            check("the alert from the phone is read", false)
            return
        }

        // The app is remembered, so the settings screen can list it.
        model.record(alert)
        check("the app is remembered", model.notificationApps().contains { $0.appName == "Spotify" })

        // The user stops the app.
        guard let spotify = model.notificationApps().first(where: { $0.appName == "Spotify" }) else {
            check("the app can be stopped", false)
            return
        }
        model.setAllowed(false, for: spotify)
        check("turning the switch off blocks the app",
              model.allowsNotifications(for: spotify) == false
                && model.blockedApps().contains("Spotify"))

        // The list of blocked apps survives a restart of the app.
        let stored = (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        check("the blocked app is in the store",
              stored.first { $0.appName == "Spotify" }?.isBlocked == true)

        // A new alert from the blocked app does not reach the Mac.
        let decision = AlertPolicy.decision(for: alert, blockedApps: model.blockedApps())
        check("an alert from a blocked app is dropped", decision == .drop)

        // A dismissal still goes through, so the phone and the Mac agree.
        packet.body["isCancel"] = .bool(true)
        guard let dismissed = PhoneAlert.parse(packet) else {
            check("a dismissed alert is read", false)
            return
        }
        let dismissal = AlertPolicy.decision(for: dismissed, blockedApps: model.blockedApps())
        check("a dismissal from a blocked app still goes through", dismissal == .remove)

        // Turning the switch on lets the app through again.
        model.setAllowed(true, for: spotify)
        check("turning the switch on allows the app",
              model.allowsNotifications(for: spotify)
                && model.blockedApps().isEmpty)

        // The test leaves the store as it found it.
        let alerts = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        for alert in alerts where alert.notificationId == "blocked-1" {
            context.delete(alert)
        }
        context.delete(spotify)
        try? context.save()
    }

    /// The conversations the phone lists, and the texts the Mac sends.
    private static func checkTexts(model: AppModel, context: ModelContext) {
        // The phone answers a request for the conversations with the newest
        // message of each conversation, as `kdeconnect.sms.messages`.
        let conversation = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(1),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("Bring the good bread"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(1),
                    "read": .number(0),
                ]),
            ]),
        ])
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.merge(SmsMessage.parse(conversation), deviceId: "alex")

        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let alex = threads.first { $0.phoneThreadIds.contains("42") }
        check("the conversation from the phone is kept", alex != nil)
        check("the conversation keeps the phone's id", alex?.threadId == "42")
        check("the conversation keeps the number", alex?.address == "+1 202 555 0100")
        check("the message from the phone is kept",
              alex?.messages.contains { $0.body == "Bring the good bread" } == true)
        check("a message that came in is not sent", alex?.messages.first?.isOutgoing == false)
        check("a message that came in has no outgoing delivery state",
              alex?.messages.first?.deliveryState.isEmpty == true)
        check("a received message never claims Android confirmation",
              SmsDelivery.status(
                for: alex?.messages.first?.deliveryState ?? "sent",
                isOutgoing: false
              ) == nil)
        check("the conversation keeps its unread count", alex?.unreadCount == 1)
        check("the sidebar counts the unread messages", model.unreadTotal == 1)

        guard let alex else { return }

        // An empty text is not sent.
        check("an empty text is not sent", model.sendText("   \n", to: alex) == false)

        // A text the Mac sends shows at once. The deterministic transport
        // accepts the packet, so the bubble waits for an Android echo. This
        // does not claim that a real phone received the text.
        check("a text can be sent", model.sendText("See you at seven", to: alex))
        let pending = alex.messages.first { $0.body == "See you at seven" }
        check("the sent text is in the store", pending != nil)
        check("the simulated transport accepted the text",
              pending?.deliveryState == "sending")
        check("the accepted text shows sending",
              pending.map { SmsDelivery.shortStatus(for: $0.deliveryState) } == "sending")
        check("the text request was aimed at the owning phone",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == "alex")
        check("the conversation shows the sent text", alex.snippet == "See you at seven")

        // The app writes down every text it puts on the wire, and says who
        // asked for it. That is what tells a send from the Mac apart from a
        // send from the phone.
        check("the app writes down every text it puts on the wire",
              pending.map { SessionLedger.shared.sendCount(for: $0.uid) == 1 } == true)
        check("a text the user wrote is marked as the user's own doing",
              SessionLedger.shared.sends.last?.reason == .written)

        // The phone says nothing about a text it was asked to send. The only
        // proof that it went out is the text in the phone's own message
        // database, and the phone sends that only when it is asked. So the
        // Mac asks for the conversation the text went to.
        check("the Mac asks for the conversation the text went to",
              SelfTestPacketTransport.shared.attempts.contains {
                  $0.packet.type == NetworkPacket.PacketType.smsRequestConversation.rawValue
                      && $0.deviceId == "alex"
              })

        // A text the phone is not ready for waits for it instead of being
        // lost.
        SelfTestPacketTransport.shared.reset(outcome: .linkNotReady)
        check("a text can be written while the phone is away",
              model.sendText("I will call you later", to: alex))
        let waiting = alex.messages.first { $0.body == "I will call you later" }
        check("the text waits for the phone",
              waiting?.deliveryState == SmsDelivery.queued.rawValue)
        check("the waiting text says what it is waiting for",
              waiting?.deliveryError == SmsDelivery.queuedReason)
        check("the waiting text shows waiting",
              waiting.map { SmsDelivery.shortStatus(for: $0.deliveryState) } == "waiting")
        // A text that waits for the phone never left the Mac. That is the
        // rule that keeps a text from going out twice.
        check("a text that waits for the phone never left the Mac",
              waiting?.wentToTheWire == false)

        // The phone comes back, and the text goes out.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.sendTextsThatWaited(deviceId: "alex")
        check("the waiting text goes out when the phone is back",
              waiting?.deliveryState == SmsDelivery.sending.rawValue)
        check("a text that waited for the phone says so in the ledger",
              SessionLedger.shared.sends.last?.reason == .waitedForPhone)

        // The same thing without the user doing anything: the phone's link
        // comes up, and the text that waited for it goes out by itself.
        model.updateDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .offline, isPaired: true),
        ])
        SelfTestPacketTransport.shared.reset(outcome: .linkNotReady)
        check("a text can be written while the phone is away",
              model.sendText("The phone is back soon", to: alex))
        let waitingForTheLink = alex.messages.first { $0.body == "The phone is back soon" }
        check("the text waits for the phone",
              waitingForTheLink?.deliveryState == SmsDelivery.queued.rawValue)
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.updateDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .connected, isPaired: true),
        ])
        check("the waiting text goes out when the link comes up",
              waitingForTheLink?.deliveryState == SmsDelivery.sending.rawValue)

        // A waiting text can be taken out of the queue.
        SelfTestPacketTransport.shared.reset(outcome: .linkNotReady)
        check("a text can be written while the phone is away",
              model.sendText("Never mind then", to: alex))
        if let neverMind = alex.messages.first(where: { $0.body == "Never mind then" }) {
            model.cancelWaitingText(neverMind)
            check("a waiting text can be taken out of the queue",
                  alex.messages.contains { $0.body == "Never mind then" } == false)
        } else {
            check("a waiting text can be taken out of the queue", false)
        }
        SelfTestPacketTransport.shared.reset(outcome: .sent)

        if let pending {
            // A rejected transport makes the same bubble retryable. Retrying
            // reuses its row instead of making a duplicate.
            pending.deliveryState = SmsDelivery.failed.rawValue
            SelfTestPacketTransport.shared.reset(outcome: .noPhone)
            check("a failed text can be sent again", model.retry(pending))
            check("the retry kept the same bubble",
                  alex.messages.filter { $0.body == "See you at seven" }.count == 1)
            check("the rejected retry is failed again",
                  pending.deliveryState == SmsDelivery.failed.rawValue)

            SelfTestPacketTransport.shared.reset(outcome: .sent)
            check("a retry can be sent again", model.retry(pending))
            check("the accepted retry waits for Android",
                  pending.deliveryState == SmsDelivery.sending.rawValue)
            check("the retry still used the same bubble",
                  alex.messages.filter { $0.body == "See you at seven" }.count == 1)
            check("a text the user sends again is marked as the user's own doing",
                  SessionLedger.shared.sends.last?.reason == .sentAgain)
            check("the app wrote down the retry as well",
                  SessionLedger.shared.sendCount(for: pending.uid) == 2)
            // The retry is the user's own doing, so it does not count as the
            // app sending the text again on its own.
            check("the app did not send the text twice on its own",
                  SessionLedger.shared.sendsWithoutTheUser(for: pending.uid) == 1)
        } else {
            check("a failed text can be sent again", false)
            check("the retry kept the same bubble", false)
            check("the rejected retry is failed again", false)
            check("a retry can be sent again", false)
            check("the accepted retry waits for Android", false)
            check("the retry still used the same bubble", false)
        }

        // A text that was on the wire when the phone went away is never sent
        // again by the app. The phone may have it, and the phone's own rows
        // are the only proof that it arrived.
        //
        // The conversation has a row the Mac already knows, so the phone's
        // answer for it can be told apart from a push of rows that changed.
        let proofThread = MessageThread(
            threadId: "91",
            address: "+1 202 555 0191",
            deviceId: "alex"
        )
        context.insert(proofThread)
        let knownRow = Message(
            messageId: UUID().uuidString,
            body: "An old text",
            isOutgoing: false
        )
        knownRow.phoneId = "90"
        knownRow.thread = proofThread
        context.insert(knownRow)
        let lostOnTheWire = Message(
            messageId: UUID().uuidString,
            body: "Lost on the wire",
            isOutgoing: true
        )
        lostOnTheWire.deliveryState = SmsDelivery.sending.rawValue
        lostOnTheWire.wentToTheWire = true
        lostOnTheWire.thread = proofThread
        context.insert(lostOnTheWire)
        try? context.save()

        // The phone goes away. The text keeps its own state, because the
        // phone may have it.
        model.updateDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .offline, isPaired: true),
        ])
        check("a text that was on the wire keeps its state when the phone goes away",
              lostOnTheWire.deliveryState == SmsDelivery.sending.rawValue)
        check("a text that was on the wire is not put back in the queue",
              SmsDelivery.isQueued(lostOnTheWire.deliveryState) == false)

        // The phone comes back. The Mac asks for the phone's rows and waits
        // for them. The text is not sent again.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.updateDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .connected, isPaired: true),
        ])
        check("a text that was on the wire is not sent again",
              SelfTestPacketTransport.shared.attempts.contains {
                  $0.packet.type == NetworkPacket.PacketType.smsRequest.rawValue
                      && $0.deviceId == "alex"
              } == false)
        check("the phone is asked for the conversation with the text",
              SelfTestPacketTransport.shared.attempts.contains {
                  $0.packet.type == NetworkPacket.PacketType.smsRequestConversation.rawValue
                      && $0.deviceId == "alex"
              })

        // The phone's rows come back and they do not hold the text. The
        // phone may never have had it, but the app does not guess: the text
        // waits for the user.
        let conversationWithoutTheText = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(92),
                    "thread_id": .number(91),
                    "addresses": .array([.object(["address": .string("+1 202 555 0191")])]),
                    "body": .string("A newer text"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000 - 300),
                    "type": .number(2),
                    "read": .number(1),
                ]),
                .object([
                    "_id": .number(90),
                    "thread_id": .number(91),
                    "addresses": .array([.object(["address": .string("+1 202 555 0191")])]),
                    "body": .string("An old text"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000 - 600),
                    "type": .number(2),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(conversationWithoutTheText), deviceId: "alex")
        check("a text the phone's rows do not hold is not sent again",
              lostOnTheWire.deliveryState == SmsDelivery.sending.rawValue)
        check("the text that waits is still one bubble",
              proofThread.messages.filter { $0.body == "Lost on the wire" }.count == 1)

        // A text the phone does hold is confirmed by the phone's rows, and
        // it is not sent again.
        let heldByThePhone = Message(
            messageId: UUID().uuidString,
            body: "The phone has it",
            isOutgoing: true
        )
        heldByThePhone.deliveryState = SmsDelivery.sending.rawValue
        heldByThePhone.wentToTheWire = true
        heldByThePhone.thread = proofThread
        context.insert(heldByThePhone)
        try? context.save()
        model.updateDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .offline, isPaired: true),
        ])
        check("a text the phone has keeps its state when the phone goes away",
              heldByThePhone.deliveryState == SmsDelivery.sending.rawValue)
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.updateDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .connected, isPaired: true),
        ])
        let echoOfTheText = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(93),
                    "thread_id": .number(91),
                    "addresses": .array([.object(["address": .string("+1 202 555 0191")])]),
                    "body": .string("The phone has it"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(2),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(echoOfTheText), deviceId: "alex")
        check("a text the phone has is confirmed, not sent again",
              heldByThePhone.deliveryState == SmsDelivery.sent.rawValue)
        check("a confirmed text is not sent again",
              SelfTestPacketTransport.shared.attempts.contains {
                  $0.packet.type == NetworkPacket.PacketType.smsRequest.rawValue
                      && $0.deviceId == "alex"
              } == false)

        // The conversation belongs to this check alone, so it does not
        // change what the rest of the self-test asks the phone for.
        context.delete(proofThread)
        try? context.save()

        // A text that was on the wire when the app was closed keeps its
        // state too, and is never sent again on its own.
        let afterRestart = MessageThread(
            threadId: "94",
            address: "+1 202 555 0194",
            deviceId: "restarted-phone"
        )
        context.insert(afterRestart)
        let lostWhileClosed = Message(
            messageId: UUID().uuidString,
            body: "Lost while the app was closed",
            isOutgoing: true
        )
        lostWhileClosed.deliveryState = SmsDelivery.sending.rawValue
        lostWhileClosed.wentToTheWire = true
        lostWhileClosed.thread = afterRestart
        context.insert(lostWhileClosed)
        try? context.save()
        model.updateDevices([
            LiveDevice(id: "restarted-phone", name: "Restarted Phone", status: .offline, isPaired: true),
        ])
        check("a text that was on the wire is not queued when the phone is away",
              lostWhileClosed.deliveryState == SmsDelivery.sending.rawValue)

        // A row from an older version that was put back in the queue after
        // it was on the wire becomes a text with no answer. The app never
        // sends such a text again on its own.
        let oldQueueRow = Message(
            messageId: UUID().uuidString,
            body: "An old queue row",
            isOutgoing: true
        )
        oldQueueRow.deliveryState = SmsDelivery.queued.rawValue
        oldQueueRow.wentToTheWire = true
        oldQueueRow.thread = afterRestart
        context.insert(oldQueueRow)
        try? context.save()
        model.lookAfterTextsOnTheirWay()
        check("a text from an older version is not sent again",
              oldQueueRow.deliveryState == SmsDelivery.unconfirmed.rawValue)
        check("a text from an older version says that it may still send",
              oldQueueRow.deliveryError == SmsDelivery.unconfirmedReason)
        context.delete(afterRestart)
        try? context.save()

        // A text that went out waits for the phone's echo.
        let onItsWay = Message(messageId: UUID().uuidString, body: "On my way", isOutgoing: true)
        onItsWay.deliveryState = "sending"
        onItsWay.thread = alex
        context.insert(onItsWay)
        try? context.save()
        check("a text on its way is waiting", onItsWay.deliveryState == "sending")

        // The phone echoes it back, so the bubble is confirmed, not doubled.
        let echo = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(2),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("On my way"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(2),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(echo), deviceId: "alex")
        let sent = alex.messages.filter { $0.body == "On my way" }
        check("Android reports the text sent", sent.first?.deliveryState == "sent")
        check("the bubble shows one short status word",
              sent.first.map { SmsDelivery.shortStatus(for: $0.deliveryState) } == "sent")
        check("the echo does not double the bubble", sent.count == 1)

        // Android can report that its provider is still working on the
        // text. That remains an Android status; it never becomes the
        // misleading "status unavailable" state after a timeout.
        let stillSending = Message(messageId: UUID().uuidString, body: "Still sending", isOutgoing: true)
        stillSending.deliveryState = "sending"
        stillSending.thread = alex
        context.insert(stillSending)
        try? context.save()
        let inProgress = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(30),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("Still sending"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(4),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(inProgress), deviceId: "alex")
        stillSending.deliveryStartedAt = Date.now.addingTimeInterval(-SmsDelivery.timeout - 60)
        model.lookAfterTextsOnTheirWay()
        check("Android's in-progress status stays in progress",
              stillSending.deliveryState == SmsDelivery.androidSending.rawValue)
        check("Android's in-progress status shows sending",
              SmsDelivery.shortStatus(for: stillSending.deliveryState) == "sending")
        check("Android's in-progress status warns about a duplicate",
              SmsDelivery.resendTitle(for: stillSending.deliveryState) == "Send again")

        // A text the phone could not send is called failed, not sent.
        let lost = Message(messageId: UUID().uuidString, body: "No signal", isOutgoing: true)
        lost.deliveryState = "sending"
        lost.thread = alex
        context.insert(lost)
        try? context.save()
        let failure = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(3),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("No signal"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(5),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(failure), deviceId: "alex")
        check("Android's failed status is kept", lost.deliveryState == "androidFailed")
        check("the failed text shows not sent",
              SmsDelivery.shortStatus(for: lost.deliveryState) == "not sent")
        check("a known Android failure can be tried again",
              SmsDelivery.resendTitle(for: lost.deliveryState) == "Try again")

        // A retry gets a new provider attempt. A late echo from the old
        // attempt must not confirm or fail the new one.
        let originalDate = lost.date
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        check("an Android failure can be retried", model.retry(lost))
        check("the retry waits for the new provider attempt",
              lost.deliveryState == SmsDelivery.sending.rawValue)
        let lateOldEcho = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(3),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("No signal"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(2),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(lateOldEcho), deviceId: "alex")
        check("a late echo from the retired attempt is ignored",
              lost.deliveryState == SmsDelivery.sending.rawValue)
        let currentEcho = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(31),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("No signal"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(2),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(currentEcho), deviceId: "alex")
        check("the current provider echo confirms the retry",
              lost.deliveryState == SmsDelivery.sent.rawValue)
        check("the provider date is kept separately from the local date",
              lost.providerDate != nil && lost.date == originalDate)
        check("the retry did not make another bubble",
              alex.messages.filter { $0.body == "No signal" }.count == 1)

        // An earlier attempt can time out before CKonnekt learns Android's
        // provider id. The stock protocol has no request id in the echo, so
        // neither a late old echo nor the new echo can be assigned with
        // certainty. The bubble stays one bubble, and neither record is
        // reported as proof that the retry was sent.
        let unidentified = Message(
            messageId: UUID().uuidString,
            body: "Unidentified retry",
            isOutgoing: true
        )
        unidentified.deliveryState = SmsDelivery.unconfirmed.rawValue
        unidentified.phoneId = ""
        unidentified.thread = alex
        context.insert(unidentified)
        try? context.save()
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        check("an unconfirmed text can be sent again", model.retry(unidentified))
        check("the repeated attempt waits for its provider record",
              unidentified.deliveryState == SmsDelivery.sending.rawValue)
        func unidentifiedEcho(id: Double) -> NetworkPacket {
            NetworkPacket(type: .smsMessages, body: [
                "version": .number(2),
                "messages": .array([
                    .object([
                        "_id": .number(id),
                        "thread_id": .number(42),
                        "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                        "body": .string("Unidentified retry"),
                        "date": .number(Date.now.timeIntervalSince1970 * 1000),
                        "type": .number(2),
                        "read": .number(1),
                    ]),
                ]),
            ])
        }
        model.merge(SmsMessage.parse(unidentifiedEcho(id: 50)), deviceId: "alex")
        check("a late echo without an attempt id is not called sent",
              unidentified.deliveryState == SmsDelivery.unconfirmed.rawValue)
        model.merge(SmsMessage.parse(unidentifiedEcho(id: 51)), deviceId: "alex")
        check("a later matching record does not confirm an uncertain retry",
              unidentified.deliveryState == SmsDelivery.unconfirmed.rawValue)
        check("an uncertain retry still keeps one bubble",
              alex.messages.filter { $0.body == "Unidentified retry" }.count == 1)
        check("the uncertain provider record is retained exactly",
              unidentified.retiredPhoneIds == ["50", "51"])

        // Two identical local attempts cannot be told apart by Android's
        // provider id. The phone sends its rows newest first, so the newest
        // row belongs to the newest attempt, and the older attempt keeps
        // waiting for its own row.
        _ = model.sendText("Ambiguous text", to: alex)
        _ = model.sendText("Ambiguous text", to: alex)
        let ambiguousBubbles = alex.messages
            .filter { $0.body == "Ambiguous text" }
            .sorted { $0.attemptedAt < $1.attemptedAt }
        let olderAmbiguous = ambiguousBubbles.first
        let newerAmbiguous = ambiguousBubbles.last
        if ambiguousBubbles.count == 2 {
            ambiguousBubbles[0].attemptedAt = Date(timeIntervalSince1970: 1_000)
            ambiguousBubbles[1].attemptedAt = Date(timeIntervalSince1970: 2_000)
            ambiguousBubbles[0].phoneId = "40"
            ambiguousBubbles[1].phoneId = "41"
        }
        func ambiguousEcho(
            id: Double,
            address: String,
            body: String = "Ambiguous text",
            threadId: Double = 42
        ) -> NetworkPacket {
            NetworkPacket(type: .smsMessages, body: [
                "version": .number(2),
                "messages": .array([
                    .object([
                        "_id": .number(id),
                        "thread_id": .number(threadId),
                        "addresses": .array([.object(["address": .string(address)])]),
                        "body": .string(body),
                        "date": .number(Date.now.timeIntervalSince1970 * 1000),
                        "type": .number(2),
                        "read": .number(1),
                    ]),
                ]),
            ])
        }
        model.merge(SmsMessage.parse(ambiguousEcho(id: 42, address: alex.address)), deviceId: "alex")
        check("the newest of two identical texts takes the phone's newest row",
              newerAmbiguous?.deliveryState == SmsDelivery.sent.rawValue
                && olderAmbiguous?.deliveryState == SmsDelivery.sending.rawValue)
        model.merge(SmsMessage.parse(ambiguousEcho(id: 40, address: alex.address)), deviceId: "alex")
        check("an exact provider id resolves the older identical text",
              olderAmbiguous?.deliveryState == SmsDelivery.sent.rawValue)

        // A provider echo for another number cannot update this bubble.
        let wrongNumber = Message(messageId: UUID().uuidString, body: "Wrong number", isOutgoing: true)
        wrongNumber.deliveryState = SmsDelivery.sending.rawValue
        // A provider id must not make a record for another recipient
        // authoritative for this bubble, even if the ids happen to match.
        wrongNumber.phoneId = "43"
        wrongNumber.thread = alex
        context.insert(wrongNumber)
        try? context.save()
        model.merge(
            SmsMessage.parse(ambiguousEcho(
                id: 43,
                address: "+1 202 555 0199",
                body: "Wrong number",
                threadId: 99
            )),
            deviceId: "alex"
        )
        check("a provider echo for another number is ignored",
              wrongNumber.deliveryState == SmsDelivery.sending.rawValue)
        let wrongThread = model.conversations().first {
            PhoneNumber.same($0.address, "+1 202 555 0199")
        }
        check("the other number's provider record keeps its own conversation",
              wrongThread?.deviceId == "alex"
                && wrongThread?.messages.contains(where: { $0.body == "Wrong number" }) == true)

        // The phone's own copy of a text the Mac sent.
        //
        // Android's provider writes such a row as an incoming message when
        // the network delivers the text back to the phone, which is what
        // happens in a conversation with the phone's own number. The copy
        // belongs to the bubble the Mac drew for that text, so the
        // conversation shows the text once, the way the stock desktop client
        // shows it.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        _ = model.sendText("Copy of my own text", to: alex)
        let copyBubble = alex.messages.first { $0.body == "Copy of my own text" }
        func phoneCopy(
            id: Double,
            body: String = "Copy of my own text",
            address: String = "+1 202 555 0100"
        ) -> NetworkPacket {
            NetworkPacket(type: .smsMessages, body: [
                "version": .number(2),
                "messages": .array([
                    .object([
                        "_id": .number(id),
                        "thread_id": .number(42),
                        "addresses": .array([.object(["address": .string(address)])]),
                        "body": .string(body),
                        "date": .number(Date.now.timeIntervalSince1970 * 1000),
                        "type": .number(1),
                        "read": .number(0),
                    ]),
                ]),
            ])
        }
        let unreadBeforeTheCopy = alex.unreadCount
        model.merge(SmsMessage.parse(phoneCopy(id: 70)), deviceId: "alex")
        check("the phone's copy of a text joins the bubble the Mac drew",
              copyBubble?.deliveryState == SmsDelivery.phoneHasIt.rawValue)
        check("the conversation shows the text once",
              alex.messages.filter { $0.body == "Copy of my own text" }.count == 1)
        check("the bubble stands for the phone's row",
              copyBubble?.phoneId == "70")
        check("a text the phone holds is not sent again",
              SmsDelivery.isRetryable(copyBubble?.deliveryState ?? "") == false)
        check("the bubble shows the short status sent",
              SmsDelivery.shortStatus(for: copyBubble?.deliveryState ?? "") == "sent")
        check("the phone's copy does not make the conversation unread",
              alex.unreadCount == unreadBeforeTheCopy)

        // The phone sends the same row again every time the conversation is
        // asked for. It stays the bubble's own row.
        model.merge(SmsMessage.parse(phoneCopy(id: 70)), deviceId: "alex")
        check("the phone's row does not come back as a second message",
              alex.messages.filter { $0.body == "Copy of my own text" }.count == 1)

        // A copy that comes back long after the send is something else, such
        // as a reply with the same words. It stays a message of its own.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        _ = model.sendText("Late copy", to: alex)
        let lateBubble = alex.messages.first { $0.body == "Late copy" }
        lateBubble?.wentOnTheWireAt = Date.now
            .addingTimeInterval(-SmsPhoneCopyMatcher.window - 60)
        model.merge(SmsMessage.parse(phoneCopy(id: 71, body: "Late copy")), deviceId: "alex")
        check("a copy that comes back too late is a message of its own",
              alex.messages.filter { $0.body == "Late copy" }.count == 2)
        check("the late copy does not change the bubble",
              lateBubble?.deliveryState == SmsDelivery.sending.rawValue)

        // A copy for another number belongs to that conversation.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        _ = model.sendText("Copy for another number", to: alex)
        model.merge(
            SmsMessage.parse(phoneCopy(
                id: 72,
                body: "Copy for another number",
                address: "+1 202 555 0199"
            )),
            deviceId: "alex"
        )
        check("a copy for another number is not this text",
              alex.messages.filter { $0.body == "Copy for another number" }.count == 1)

        // A text that was on its way when the app was closed becomes
        // unconfirmed when Android gives no confirmation. It may still send.
        let stale = Message(messageId: UUID().uuidString, body: "Sent yesterday", isOutgoing: true)
        stale.deliveryState = "sending"
        stale.date = Date.now.addingTimeInterval(-SmsDelivery.timeout - 60)
        stale.deliveryStartedAt = stale.date
        stale.thread = alex
        context.insert(stale)
        try? context.save()
        model.lookAfterTextsOnTheirWay()
        check("a text left on its way is unconfirmed, not failed",
              stale.deliveryState == SmsDelivery.unconfirmed.rawValue)
        check("the bubble says the status is unknown",
              SmsDelivery.shortStatus(for: stale.deliveryState) == "unknown")
        check("the explanation says the text may still send",
              SmsDelivery.explanation(for: stale.deliveryState).contains("It may still send"))
        check("an unconfirmed text can be sent again",
              SmsDelivery.isRetryable(stale.deliveryState))
        check("the resend action says Send again",
              SmsDelivery.resendTitle(for: stale.deliveryState) == "Send again")

        // The phone's own copy of a text can confirm a Mac attempt that is
        // still on its way, so the open conversation is asked for again while
        // a text is on its way. A text the phone never answered is not asked
        // for again and again: the phone has said everything it will say. It
        // is asked for once more when the phone comes back.
        // This conversation belongs to a phone of its own, so it does not
        // change what is asked of alex below.
        let unconfirmedThread = MessageThread(
            threadId: "78",
            address: "+1 202 555 0178",
            deviceId: "dana"
        )
        let unconfirmed = Message(
            messageId: UUID().uuidString,
            body: "Never answered",
            isOutgoing: true
        )
        unconfirmed.deliveryState = SmsDelivery.unconfirmed.rawValue
        unconfirmed.thread = unconfirmedThread
        context.insert(unconfirmedThread)
        context.insert(unconfirmed)
        try? context.save()
        check("a conversation with an unconfirmed text is not asked for again",
              model.shouldAskForTheConversationAgain(unconfirmedThread) == false)
        let stillOnItsWay = Message(
            messageId: UUID().uuidString,
            body: "Still on its way",
            isOutgoing: true
        )
        stillOnItsWay.deliveryState = SmsDelivery.sending.rawValue
        stillOnItsWay.thread = unconfirmedThread
        context.insert(stillOnItsWay)
        try? context.save()
        check("a conversation with a text on its way is asked for again",
              model.shouldAskForTheConversationAgain(unconfirmedThread))
        let settledThread = MessageThread(
            threadId: "77",
            address: "+1 202 555 0177",
            deviceId: "alex"
        )
        let settled = Message(
            messageId: UUID().uuidString,
            body: "Already confirmed",
            isOutgoing: true
        )
        settled.deliveryState = SmsDelivery.sent.rawValue
        settled.thread = settledThread
        context.insert(settledThread)
        context.insert(settled)
        try? context.save()
        check("a conversation where every text is confirmed is not asked for again",
              model.shouldAskForTheConversationAgain(settledThread) == false)

        // When the link comes back, the Mac asks the phone for the
        // conversations that hold a text still waiting. An older text only
        // comes back in the answer to a question about its own conversation.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.askForTheTextsThatWaited(deviceId: "alex")
        let waitingAsks = SelfTestPacketTransport.shared.attempts
        check("the phone is asked for the conversation with a text that is waiting",
              waitingAsks.count == 1 && waitingAsks.first?.packet["threadID"] == .number(42))
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.askForTheTextsThatWaited(deviceId: "bob")
        check("another phone's conversations are not asked for",
              SelfTestPacketTransport.shared.attempts.isEmpty)

        // Opening the Messages page clears every unread conversation. Opening
        // one conversation also clears that conversation's count.
        model.markAllMessagesRead()
        check("opening Messages clears its unread count", alex.unreadCount == 0)
        check("the sidebar badge goes away", model.unreadTotal == 0)
        alex.unreadCount = 1
        model.markRead(alex)
        check("reading the conversation clears its unread count", alex.unreadCount == 0)

        // The packets the app asks the phone with are the ones the phone reads.
        let ask = SmsRequests.conversation(threadId: alex.remoteThreadIds.first ?? "")
        check("the conversation is asked for by its phone id", ask["threadID"] == .number(42))
        let request = SmsRequests.send(address: alex.address, body: "See you at seven")
        check("a text goes out as a request", request.type == NetworkPacket.PacketType.smsRequest.rawValue)
        check("the text is in the request", request["messageBody"] == .string("See you at seven"))
        check("the number is in the request",
              request["addresses"] == .array([.object(["address": .string("+1 202 555 0100")])]))

        // A contact can start the same new-message flow from another page.
        model.beginCompose(recipient: alex.address, deviceId: alex.deviceId)
        check("a contact opens the new-message sheet",
              model.isComposePresented && model.composePreset == alex.address)
        check("the new-message sheet keeps its phone",
              model.composeDeviceId == alex.deviceId)
        let composed = model.sendComposedMessage(address: alex.address, text: "From a contact")
        check("a message started from a contact is sent", composed != nil)
        check("the contact's conversation is opened",
              model.openThreadUid == alex.uid && model.sidebar == .messages)
        check("the new-message sheet closes after sending",
              model.isComposePresented == false && model.composePreset.isEmpty)

        // A picture attached to a message is kept with the message.
        let preview = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let pictureMessage = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(4),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("Look at this"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(1),
                    "read": .number(1),
                    "attachments": .array([
                        .object([
                            "part_id": .number(77),
                            "mime_type": .string("image/png"),
                            "encoded_thumbnail": .string(preview),
                            "unique_identifier": .string("photo.png"),
                        ]),
                    ]),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(pictureMessage), deviceId: "alex")
        let attachments = (try? context.fetch(FetchDescriptor<MessageAttachment>())) ?? []
        let attachment = attachments.first { $0.uniqueIdentifier == "photo.png" }
        check("the picture is attached to the message", attachment != nil)
        check("the picture keeps its preview", attachment?.thumbnailData?.isEmpty == false)
        model.applySmsAttachment(uniqueIdentifier: "photo.png", data: Data([1, 2, 3, 4]))
        check("the full picture can be put in the message", attachment?.data?.count == 4)

        // The session report is built while the conversation is still there,
        // so it sees the texts that went on the wire.
        checkSessionReport(model: model)

        // The test leaves the store as it found it.
        context.delete(alex)
        try? context.save()
    }

    /// The session check writes down what the app can see about itself and
    /// the phone. The report must hold facts and rules, and never a message.
    private static func checkSessionReport(model: AppModel) {
        let report = SessionCheck.shared.makeReport(model: model)
        let texts = report.texts
        check("the session report holds the texts the app sent", texts.contains { $0.macSends > 0 })
        // The report and the app agree about the wire: a text that went out
        // was counted, and one that never left the Mac was not. This is the
        // fact the report exists for, and it does not depend on which text
        // the report happens to list first.
        check("the session report counts a send exactly for the texts that left the Mac",
              texts.allSatisfy { ($0.macSends > 0) == $0.wentToTheWire })
        // A text the user asked to send again carries those sends too, so the
        // count is never below the user's own.
        check("the session report never counts fewer sends than the user asked for",
              texts.allSatisfy { $0.macSends >= $0.userSends })
        check("the session report keeps a text that was on the wire out of the queue",
              report.queue.allSatisfy { $0.wentToTheWire == false })
        check("the session report's rule against sending a text twice holds",
              report.checks.first {
                  $0.id == "the-mac-never-sent-a-text-twice-on-its-own"
              }?.ok == true)
        check("the session report's rule against queueing a sent text holds",
              report.checks.first {
                  $0.id == "a-text-that-was-on-the-wire-is-never-queued"
              }?.ok == true)
        check("the session report names a text by its words and not by its id alone",
              texts.contains { $0.macSends > 0 && $0.fingerprint.isEmpty == false })

        // The report is read by a person and may be pasted into a bug
        // report, so it may not carry a message body.
        let encoder = JSONEncoder()
        let body = (try? encoder.encode(report)).flatMap { String(data: $0, encoding: .utf8) }
        check("the session report never carries a message body",
              body?.contains("See you at seven") == false)
        check("the session report says what it is and when",
              body?.contains("generatedAt") == true && body?.contains("checks") == true)
    }

    /// Locating the phone, and the clipboard in both directions.
    private static func checkRingAndClipboard(model: AppModel, context: ModelContext) {
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        // A second locate right after the first is ignored.
        check("the simulated transport accepted the first locate",
              model.locate(deviceId: SeedData.sampleDeviceId))
        check("the locate packet was aimed at the requested phone",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == SeedData.sampleDeviceId)
        check("a second locate is ignored", model.locate(deviceId: SeedData.sampleDeviceId) == false)
        check("the ignored locate did not make another packet",
              SelfTestPacketTransport.shared.attempts.count == 1)

        // A ping is the other way round: the Mac tells the phone it is
        // there. The phone has a Send ping action, and the stock desktop
        // client can do this too.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        check("the Mac can ping the phone",
              model.ping(deviceId: SeedData.sampleDeviceId))
        check("the ping is a ping packet",
              SelfTestPacketTransport.shared.attempts.last?.packet.type
                == NetworkPacket.PacketType.ping.rawValue)
        check("the ping was aimed at the requested phone",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == SeedData.sampleDeviceId)
        check("the Mac says it can take a ping",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.ping.rawValue))
        check("the Mac does not claim it can run commands on the phone",
              NetworkPacket.outgoingCapabilities.contains(NetworkPacket.PacketType.runCommand.rawValue)
                == false)

        // The self-test puts the Mac clipboard back the way it found it.
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        // Text from the phone lands on the Mac clipboard.
        model.applyClipboard(from: "https://example.org/tickets/4821")
        check("the phone's text is on the Mac clipboard",
              pasteboard.string(forType: .string) == "https://example.org/tickets/4821")
        let clips = (try? context.fetch(
            FetchDescriptor<ClipboardEntry>(
                sortBy: [SortDescriptor(\ClipboardEntry.timestamp, order: .reverse)]
            )
        )) ?? []
        check("the phone's text is in the history",
              clips.first?.content == "https://example.org/tickets/4821")
        check("the history says where it came from", clips.first?.source == "phone")

        // Phone clipboard timestamps are compared only with the same phone.
        // The Mac clock never decides whether a phone update is fresh.
        let phoneTime = Date(timeIntervalSince1970: 1_700_000_000)
        model.applyClipboard(
            from: "From phone A",
            from: "phone-a",
            updatedAt: phoneTime
        )
        model.applyClipboard(
            from: "Older phone A value",
            from: "phone-a",
            updatedAt: phoneTime.addingTimeInterval(-60)
        )
        check("an older clipboard update from one phone is ignored",
              pasteboard.string(forType: .string) == "From phone A")
        model.applyClipboard(
            from: "From phone B",
            from: "phone-b",
            updatedAt: phoneTime.addingTimeInterval(-60)
        )
        check("another phone's clipboard timestamp is independent",
              pasteboard.string(forType: .string) == "From phone B")

        // The per-phone history is saved beside the store, so a replay is
        // still stale after the app has restarted.
        let restarted = AppModel(container: model.container)
        restarted.applyClipboard(
            from: "Older phone A value after restart",
            from: "phone-a",
            updatedAt: phoneTime.addingTimeInterval(-60)
        )
        check("phone clipboard freshness survives an app restart",
              pasteboard.string(forType: .string) == "From phone B")

        // The app's own write is not a new copy, and not sent back.
        let before = (try? context.fetch(FetchDescriptor<ClipboardEntry>()))?.count ?? 0
        model.recordClipboardChange()
        let after = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("the app's own write is not a new copy", after.count == before)
        check("the phone's text is not sent back to the phone", model.lastClipboardSent == nil)

        // A copy on the Mac is kept in the history. Automatic sharing is off
        // until the user opts in.
        check("automatic clipboard sharing is off by default",
              model.sharesClipboardAutomatically == false)
        pasteboard.clearContents()
        pasteboard.setString("See you at seven", forType: .string)
        model.recordClipboardChange()
        let copied = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("copied text is in the history", copied.contains { $0.content == "See you at seven" })
        check("the history keeps the newest twenty", copied.count <= 20)
        check("a copy on the Mac is not sent to the phone", model.lastClipboardSent == nil)
        check("automatic sharing made no clipboard packet",
              SelfTestPacketTransport.shared.attempts.count == 1)
        check("the page can show what is on the clipboard",
              model.clipboardNow.text == "See you at seven")

        // The same clip is one row. A screenshot that is copied twice, or a
        // text that is written again and again, does not fill the list with
        // copies of itself.
        pasteboard.clearContents()
        pasteboard.setString("See you at seven", forType: .string)
        model.recordClipboardChange()
        let repeatedText = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("the same text copied again is one row in the history",
              repeatedText.filter { $0.content == "See you at seven" }.count == 1)

        // The clipboard goes through the deterministic transport when the
        // user asks for it. This proves the packet path, not phone receipt.
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        check("the clipboard send is accepted when the user asks",
              model.sendClipboardNow())
        check("the simulated transport received the clipboard text",
              model.lastClipboardSent == "See you at seven")
        check("the clipboard packet was aimed at the selected phone",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == model.selectedDeviceId)
        check("the clipboard state says the packet left the Mac",
              model.clipboardDelivery == .sent)
        check("the clipboard status names its target",
              model.clipboardTargetName == model.deviceDisplayName(for: model.selectedDeviceId ?? "")
                && model.clipboardDeliveryDescription.contains(model.clipboardTargetName))

        // A picture that is copied twice is one row as well. The picture is
        // compared by its bytes, because the name of the file is different
        // every time.
        let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=") ?? Data()
        pasteboard.clearContents()
        pasteboard.setData(picture, forType: .png)
        model.recordClipboardChange()
        pasteboard.clearContents()
        pasteboard.setData(picture, forType: .png)
        model.recordClipboardChange()
        let repeatedPicture = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("the same picture copied again is one row in the history",
              repeatedPicture.filter { $0.kind == "image" && $0.imageData == picture }.count == 1)
        // The clipboard goes back to the text, for the tests that follow.
        pasteboard.clearContents()
        pasteboard.setString("See you at seven", forType: .string)
        model.recordClipboardChange()
        // The menu bar groups its commands by device, the way KDE Connect
        // does, so the menu carries the device each command acts on.
        let menu = model.menuSnapshot()
        check("the menu has a group for every paired device",
              menu.devices.count == model.pairedDevices.count)
        let connected = model.pairedDevices.first { $0.status == .connected }
        let menuDevice = menu.devices.first { $0.id == connected?.id }
        check("the menu names the device it groups",
              menuDevice?.name == model.deviceDisplayName(for: connected?.id ?? ""))
        check("the menu enables clipboard sending for a connected target",
              menuDevice?.canSendClipboard == true)
        check("the menu shows the battery of the device",
              menuDevice?.batteryLine.hasPrefix("Battery: ") == true)

        // Automatic sharing is opt-in. Once enabled, a copied text follows
        // the selected phone while that phone is connected.
        model.sharesClipboardAutomatically = true
        pasteboard.clearContents()
        pasteboard.setString("Automatic clipboard", forType: .string)
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.recordClipboardChange()
        check("automatic sharing sends newly copied text",
              model.lastClipboardSent == "Automatic clipboard")
        check("automatic sharing follows the selected phone",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == model.selectedDeviceId)

        // A copy made while the phone is offline is not claimed as sent and
        // is not silently queued for later.
        model.showSampleDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .offline, isPaired: true),
        ])
        pasteboard.clearContents()
        pasteboard.setString("Offline clipboard", forType: .string)
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.recordClipboardChange()
        check("automatic sharing does not claim an offline copy was sent",
              SelfTestPacketTransport.shared.attempts.isEmpty)
        check("the menu disables clipboard sending while the target is offline",
              model.menuSnapshot().devices.first { $0.id == "alex" }?.canSendClipboard == false)
        model.showSampleDevices([
            LiveDevice(id: "alex", name: "Alex's Phone", status: .connected, isPaired: true),
        ])
        model.sharesClipboardAutomatically = false

        // A phone request uses the same deterministic packet path.
        pasteboard.clearContents()
        pasteboard.setString("Paste this", forType: .string)
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        model.answerClipboardRequest()
        check("the simulated transport received a requested clipboard value",
              model.lastClipboardSent == "Paste this")

        // Put the clipboard back, and take the test entries out of the store.
        pasteboard.clearContents()
        if let saved { pasteboard.setString(saved, forType: .string) }
        for entry in (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        where entry.content == "https://example.org/tickets/4821"
            || entry.content == "See you at seven"
            || entry.content == "Automatic clipboard"
            || entry.content == "Offline clipboard"
            || entry.content == "Paste this"
            || entry.content == "From phone A"
            || entry.content == "From phone B"
            || entry.content == "Older phone A value after restart"
            || entry.kind == "image" {
            context.delete(entry)
        }
        try? context.save()
    }

    /// The calls the phone reports.
    private static func checkCalls(model: AppModel, context: ModelContext) {
        check("a new app session has no call event", model.lastCallEventReceivedAt == nil)

        func packet(_ body: [String: JSONValue]) -> NetworkPacket {
            NetworkPacket(type: .telephony, body: body)
        }
        let ringing = PhoneCall.parse(packet([
            "event": .string("ringing"),
            "phoneNumber": .string("+1 202 555 0100"),
            "contactName": .string("Alex"),
        ]))
        check("a ringing call is read", ringing?.event == .ringing)
        check("a ringing call names the caller", ringing?.notice?.title == "Alex")
        check("the call alert says who is calling",
              ringing?.notice?.body == "Incoming call from Alex")

        let missed = PhoneCall.parse(packet([
            "event": .string("missedCall"),
            "phoneNumber": .string("+1 202 555 0101"),
        ]))
        check("a missed call is a different alert", missed?.notice?.isMissed == true)

        let talking = PhoneCall.parse(packet([
            "event": .string("talking"),
            "phoneNumber": .string("+1 202 555 0101"),
        ]))
        check("a call being talked on raises no alert", talking?.notice == nil)

        // The call goes in the history, so the Calls page has it.
        let number = "+1 202 555 0100"
        if let ringing { model.record(call: ringing) }
        check("a call is in the history", model.callHistory().first?.number == number)
        check("a call that is ringing says so", model.callHistory().first?.kind == "ringing")
        check("a new call is unread", model.callHistory().first?.isRead == false)
        model.markCallsRead()
        check("opening calls marks them read", model.callHistory().first?.isRead == true)
        check("the call event is remembered for this session", model.lastCallEventReceivedAt != nil)

        // The phone says the call was answered.
        model.record(call: PhoneCall(event: .talking, phoneNumber: number, contactName: "Alex"))
        check("a call that was answered says so", model.callHistory().first?.kind == "answered")

        // The phone says the call is over.
        model.record(call: PhoneCall(event: .ringing, phoneNumber: number, isCancelled: true))
        check("a call that was answered stays answered", model.callHistory().first?.kind == "answered")

        // A later call with the same number is a new call, not an update of
        // the old one.
        model.record(call: PhoneCall(event: .ringing, phoneNumber: number, contactName: "Alex"))
        model.record(call: PhoneCall(event: .talking, phoneNumber: number, contactName: "Alex"))
        model.record(call: PhoneCall(event: .ringing, phoneNumber: number, isCancelled: true))
        let answeredCalls = model.callHistory().filter { $0.number == number }
        check("each answered call has its own row", answeredCalls.count == 2)
        check("both answered calls are in the history",
              answeredCalls.allSatisfy { $0.kind == "answered" })

        // A call that rang and was never answered was missed.
        let other = "+1 202 555 0101"
        model.record(call: PhoneCall(event: .ringing, phoneNumber: other))
        model.record(call: PhoneCall(event: .ringing, phoneNumber: other, isCancelled: true))
        check("a call that rang and ended is over",
              model.callHistory().first { $0.number == other }?.kind == "ended")
        model.record(call: PhoneCall(event: .missedCall, phoneNumber: other))
        check("a call that was missed says so",
              model.callHistory().first { $0.number == other }?.kind == "missed")
        check("a missed call has one row",
              model.callHistory().filter { $0.number == other }.count == 1)

        // The phone can write the same number in two ways. The end of the
        // call still belongs to the row that was made when it rang.
        let international = "+1 202 555 0198"
        let national = "02025550198"
        model.record(call: PhoneCall(event: .ringing, phoneNumber: international))
        model.record(call: PhoneCall(event: .ringing, phoneNumber: national, isCancelled: true))
        let reformatted = model.callHistory().filter { PhoneNumber.same($0.number, international) }
        check("the end of a call is found when its number is written another way",
              reformatted.count == 1 && reformatted.first?.kind == "ended")

        // An old ended call must not be turned into a new missed call.
        let oldEnded = CallRecord(number: "+1 202 555 0193",
                                  contactName: "Old call",
                                  kind: "ended",
                                  date: Date.now.addingTimeInterval(-2 * 24 * 60 * 60))
        context.insert(oldEnded)
        try? context.save()
        model.record(call: PhoneCall(event: .missedCall, phoneNumber: oldEnded.number))
        check("an old ended call is left alone",
              oldEnded.kind == "ended")
        check("a new missed call gets its own row",
              model.callHistory().filter { $0.number == oldEnded.number }.count == 2)

        // A call cannot still be active after the app has stopped. Starting
        // the app again closes it instead of leaving a stale ringing row.
        let interrupted = CallRecord(number: "+1 202 555 0196",
                                    contactName: "Interrupted",
                                    kind: "ringing")
        interrupted.isActive = true
        context.insert(interrupted)
        try? context.save()
        let restarted = AppModel(container: model.container)
        check("a call interrupted by a restart is closed",
              interrupted.isActive == false && interrupted.kind == "ended")
        check("a restarted app session has no call event",
              restarted.lastCallEventReceivedAt == nil)

        // The test leaves the store as it found it.
        for call in model.callHistory() { context.delete(call) }
        try? context.save()
    }

    /// Opening one unread page clears only that page's badge.
    private static func checkUnreadBadges(model: AppModel, context: ModelContext) {
        let thread = MessageThread(
            threadId: "badge-thread",
            address: "+1 202 555 0195",
            deviceId: "badge-phone"
        )
        thread.unreadCount = 1
        let message = Message(messageId: "badge-message", body: "Unread message", isOutgoing: false)
        message.isRead = false
        message.thread = thread
        context.insert(message)
        context.insert(thread)

        let call = CallRecord(
            number: "+1 202 555 0194",
            contactName: "Unread call",
            kind: "missed",
            deviceId: "badge-phone"
        )
        context.insert(call)

        let notification = PhoneNotification(
            notificationId: "badge-notification",
            deviceId: "badge-phone",
            appName: "Badge Test",
            title: "Unread notification"
        )
        context.insert(notification)
        try? context.save()

        model.markAllMessagesRead()
        check("opening Messages clears only the message badge",
              thread.unreadCount == 0
                && message.isRead
                && call.isRead == false
                && notification.isRead == false)

        model.markCallsRead()
        check("opening Calls clears only the call badge",
              call.isRead
                && notification.isRead == false
                && thread.unreadCount == 0)

        model.markNotificationsRead()
        check("opening Notifications clears only the notification badge",
              notification.isRead && call.isRead && thread.unreadCount == 0)

        context.delete(thread)
        context.delete(call)
        context.delete(notification)
        try? context.save()
    }

    /// The quick notification and call wins from roadmap item R-002.
    private static func checkQuickNotificationWins(model: AppModel, context: ModelContext) {
        // The stock Android telephony plugin accepts an empty mute packet.
        let mute = TelephonyRequests.muteRinger()
        check("the phone can be asked to mute its ringer",
              mute.type == "kdeconnect.telephony.request_mute" && mute.body.isEmpty)
        check("muting the ringer is an advertised Mac capability",
              NetworkPacket.outgoingCapabilities.contains(mute.type))
        check("muting does nothing when no phone is paired",
              model.muteRinger() == .noPhone)

        // The likely code follows KDE Connect's rule: a block of four to ten
        // digits, with invisible separators removed.
        let codeAlert = PhoneAlert.parse(NetworkPacket(type: .notification, body: [
            "id": .string("verification-1"),
            "appName": .string("Verification Test"),
            "title": .string("Sign-in code"),
            "text": .string("Your code is 4\u{2063}8\u{2063}2\u{2063}1\u{2063}9\u{2063}3"),
            "actions": .array([.string("Copy 482193")]),
            "payloadHash": .string("5d41402abc4b2a76b9719d911017c592"),
        ]))
        guard let codeAlert else {
            check("the verification alert is read", false)
            return
        }
        check("the verification alert is read", true)
        check("the likely verification code is found",
              VerificationCode.find(in: codeAlert) == "482193")
        check("the phone icon hash is read",
              codeAlert.payloadHash == "5d41402abc4b2a76b9719d911017c592")

        let alertCategory = NotificationPresenter.category(for: codeAlert)
        check("the notification offers a Copy Code action",
              alertCategory.actions.contains { $0.title == "Copy Code" })
        let alertContent = NotificationPresenter.content(for: codeAlert)
        check("the notification carries the code for its action",
              alertContent.userInfo["verificationCode"] as? String == "482193")

        let callCategory = NotificationPresenter.category(
            for: CallNotice(title: "Test", body: "Incoming call", isMissed: false)
        )
        check("a ringing call offers a Mute Ringer action",
              callCategory.actions.contains { $0.title == "Mute Ringer" })

        // The phone's icon is a PNG and can be attached to the notification.
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=") ?? Data()
        check("the phone icon is attached to the notification",
              NotificationPresenter.content(for: codeAlert, iconData: png).attachments.count == 1)
        check("bytes that are not a PNG are not attached",
              NotificationPresenter.content(for: codeAlert, iconData: Data([1, 2, 3])).attachments.isEmpty)

        // Automatic copying is off until the user asks for it.
        let pasteboard = NSPasteboard.general
        let savedClipboard = pasteboard.string(forType: .string)
        check("automatic verification-code copying is off by default",
              model.copiesVerificationCodesAutomatically == false)
        model.record(codeAlert)
        check("an alert is not copied while automatic copying is off",
              pasteboard.string(forType: .string) == savedClipboard)

        // Quiet mode records the alert but keeps it out of Notification Center.
        model.setNotificationSuppression(.oneHour)
        check("quiet mode can be turned on",
              model.notificationsAreSuppressed() && model.notificationSuppressionChoice == .oneHour)
        check("an alert in quiet mode is recorded only",
              model.alertDecision(for: codeAlert) == .recordOnly)
        let quietStored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert in quiet mode is still kept",
              quietStored.first { $0.notificationId == "verification-1" } != nil)
        model.setNotificationSuppression(nil)
        check("quiet mode can be turned off",
              model.notificationsAreSuppressed() == false)
        check("an alert after quiet mode is shown",
              model.alertDecision(for: codeAlert) == .show)

        // The user turns automatic copying on. The next alert is copied.
        model.copiesVerificationCodesAutomatically = true
        pasteboard.clearContents()
        pasteboard.setString("clipboard sentinel", forType: .string)
        model.record(codeAlert)
        check("a likely code is copied automatically after opt-in",
              pasteboard.string(forType: .string) == "482193")
        check("the copied code is remembered",
              model.lastCopiedVerificationCode == "482193")

        // The same alert arriving again does not copy the same code twice.
        pasteboard.clearContents()
        pasteboard.setString("clipboard sentinel", forType: .string)
        model.record(codeAlert)
        check("the same code is not copied twice",
              pasteboard.string(forType: .string) == "clipboard sentinel")

        // The explicit Copy Code action always works, even with automatic
        // copying turned off.
        model.copiesVerificationCodesAutomatically = false
        if let stored = model.alerts().first(where: { $0.notificationId == "verification-1" }) {
            model.copyVerificationCode(from: stored)
            check("a code can be copied explicitly",
                  pasteboard.string(forType: .string) == "482193")
        } else {
            check("a code can be copied explicitly", false)
        }

        // Put the clipboard back and take the test rows out of the store.
        pasteboard.clearContents()
        if let savedClipboard { pasteboard.setString(savedClipboard, forType: .string) }
        for row in (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        where row.notificationId == "verification-1" {
            context.delete(row)
        }
        for app in (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        where app.appName == "Verification Test" {
            context.delete(app)
        }
        for entry in (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        where entry.content == "482193" {
            context.delete(entry)
        }
        try? context.save()
    }

    /// The phone's remote pointer, presenter, and media controls.
    private static func checkRemoteControl() {
        check("the phone can send remote input",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.mousepadRequest.rawValue))
        check("the phone can send the presentation pointer",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.presenter.rawValue))
        check("the phone can ask for media controls",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.mprisRequest.rawValue))
        check("the phone knows the Mac has a remote keyboard",
              NetworkPacket.outgoingCapabilities.contains(NetworkPacket.PacketType.mousepadKeyboardState.rawValue))

        let identity = DeviceIdentity(
            id: String(repeating: "a", count: 32),
            name: "My Mac"
        ).secureIdentityPacket()
        check("the identity packet carries the remote input capability",
              identity.strings("incomingCapabilities")?.contains(NetworkPacket.PacketType.mousepadRequest.rawValue) == true)
        check("the identity packet carries the media capability",
              identity.strings("outgoingCapabilities")?.contains(NetworkPacket.PacketType.mpris.rawValue) == true)

        let pointer = RemoteInputRequest.parse(NetworkPacket(type: .mousepadRequest, body: [
            "dx": .number(12),
            "dy": .number(-4),
        ]))
        check("remote pointer movement is read", pointer?.deltaX == 12 && pointer?.deltaY == -4)

        let absolutePointer = RemoteInputRequest.parse(NetworkPacket(type: .mousepadRequest, body: [
            "x": .number(400),
            "y": .number(250),
        ]))
        check("an absolute pointer position is used",
              absolutePointer?.pointerDestination(from: RemotePointerPosition(x: 10, y: 20))
                == RemotePointerPosition(x: 400, y: 250))

        let shortcut = RemoteInputRequest.parse(NetworkPacket(type: .mousepadRequest, body: [
            "key": .string("c"),
            "ctrl": .bool(true),
        ]))
        check("a modified remote key uses native shortcut delivery",
              shortcut?.keyboardDelivery == .shortcut(
                "c",
                modifiers: KeyboardModifiers(control: true)
              ))
        check("the Mac keyboard layout has a native shortcut key",
              MacKeyboardLayout.virtualKey(for: "c") != nil)
        check("the Mac keyboard layout has a native plus key",
              MacKeyboardLayout.virtualKey(for: "+") != nil)

        let presenter = PresenterRequest.parse(NetworkPacket(type: .presenter, body: [
            "dx": .number(0.01),
            "dy": .number(0.02),
        ]))
        check("presentation pointer movement is read",
              presenter?.deltaX == 0.01 && presenter?.deltaY == 0.02)

        let presenterFullscreen = RemoteInputRequest(specialKey: RemoteInputSpecialKey.f5.rawValue)
        check("the presenter's fullscreen action uses the macOS presentation shortcut",
              presenterFullscreen.keyboardDelivery == .presentationFullscreen)

        let media = MultimediaControlRequest.parse(NetworkPacket(type: .mprisRequest, body: [
            "player": .string(RemoteControlPackets.currentPlayerName),
            "action": .string("Next"),
        ]))
        check("a media action is read", media?.action == .next)

        let players = RemoteControlPackets.mediaPlayerList()
        check("the media player is called Current Player",
              players.strings("playerList") == [RemoteControlPackets.currentPlayerName])
        check("the phone is told that album art is not supported",
              players.bool("supportAlbumArtPayload") == false)

        func statusPacket(in plan: MultimediaControlPlan) -> NetworkPacket? {
            guard let last = plan.steps.last,
                  case .status(let packet) = last
            else { return nil }
            return packet
        }
        func playerListPacket(in plan: MultimediaControlPlan) -> NetworkPacket? {
            guard let first = plan.steps.first,
                  case .playerList(let packet) = first
            else { return nil }
            return packet
        }

        let mediaPlan = RemoteControlPackets.mediaControlPlan(for: MultimediaControlRequest(
            player: RemoteControlPackets.currentPlayerName,
            requestNowPlaying: true,
            requestVolume: true
        ))
        check("the current media player gets a status",
              statusPacket(in: mediaPlan)?.string("player") == RemoteControlPackets.currentPlayerName)
        check("the media status says volume is unknown",
              statusPacket(in: mediaPlan)?.int("volume") == -1)

        let unknownMediaPlan = RemoteControlPackets.mediaControlPlan(for: MultimediaControlRequest(
            player: "Another Player"
        ))
        check("an unknown media player gets the player list",
              playerListPacket(in: unknownMediaPlan)?.strings("playerList") == [RemoteControlPackets.currentPlayerName])
        check("an unknown media player gets no status", statusPacket(in: unknownMediaPlan) == nil)
    }

    /// The things that must not leak, and the switches that must be there.
    ///
    /// The debug log is the big one: it used to hold every message, every
    /// notification and every password in a file that anyone on the machine
    /// could read. The store had the same problem.
    private static func checkPrivacy(model: AppModel) {
        check("the debug log is not in the shared temporary folder",
              DebugLog.path.path.contains("/tmp/") == false)
        check("the debug log is in the app's own folder",
              DebugLog.path.path.contains("Application Support/CKonnekt"))

        // A release build writes no log at all, so there is no file to look
        // at. A debug build has one, and it has to be closed to the other
        // accounts on this Mac.
        if FileManager.default.fileExists(atPath: DebugLog.path.path) {
            check("the debug log is readable only by the user",
                  FilePrivacy.permissions(of: DebugLog.path) == 0o600)
        } else {
            check("a release build writes no debug log", true)
        }

        // The packet body must never reach the log.
        let secret = "the message that must not be logged"
        let event = ConnectionManager.Event.packet(
            deviceId: "phone",
            packet: NetworkPacket(type: .smsMessages, body: ["message": .string(secret)]),
            receivedAt: Date(),
            trustEpoch: UUID()
        )
        check("the log line for a packet does not carry the message",
              event.description.contains(secret) == false)
        check("the log line for a packet names the kind of packet",
              event.description.contains(NetworkPacket.PacketType.smsMessages.rawValue))

        // The name this Mac shows on the phone travels in the clear.
        check("the announced name is not empty", model.announcedDeviceName.isEmpty == false)
        check("the announced name has no character the phone does not take",
              AnnouncedName.sanitize(model.announcedDeviceName) == model.announcedDeviceName)

        // Remote input is on until the user says otherwise, and the user
        // can say otherwise for one phone.
        let phone = "phone-for-the-privacy-check"
        check("remote input is on by default", model.allowsRemoteInput(from: phone))
        model.setRemoteInput(false, for: phone)
        check("remote input can be turned off for one phone",
              model.allowsRemoteInput(from: phone) == false)
        model.setRemoteInput(true, for: phone)
        check("remote input can be turned on again",
              model.allowsRemoteInput(from: phone))

        // The certificate says who this Mac is. It must not say it is KDE.
        let identity = SelfSignedCertificate.make(
            commonName: String(repeating: "a", count: 32),
            privateKey: P256.Signing.PrivateKey()
        )
        let certificateText = String(decoding: identity.certificateData, as: UTF8.self)
        check("the certificate names this app", certificateText.contains("CKonnekt"))
        check("the certificate does not claim to be KDE Connect",
              certificateText.contains("KDE Connect") == false)

        // The code both devices show while pairing.
        let other = SelfSignedCertificate.make(
            commonName: String(repeating: "b", count: 32),
            privateKey: P256.Signing.PrivateKey()
        )
        let key = PairingVerificationKey.make(
            ownCertificate: identity.certificateData,
            peerCertificate: other.certificateData,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        )
        check("the pairing code is eight letters and digits",
              key?.count == 8 && key?.allSatisfy { $0.isHexDigit } == true)
    }

    /// The files that are dropped on the app.
    private static func checkDrops() {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-selftest-drops", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        for index in 0..<60 {
            let file = folder.appending(path: "file-\(index).txt")
            try? Data("hello".utf8).write(to: file)
        }

        // The three places a drop can land all ask the one rule, so what the
        // menu bar icon refuses is what the Files page refuses.
        let one = folder.appending(path: "file-0.txt")
        check("a dropped file is sent", DroppedFiles.outcome(for: [one]) == .send([one]))

        switch DroppedFiles.outcome(for: [folder]) {
        case .send:
            check("a dropped folder is refused with a reason", false)
        case .refuse(let message):
            check("a dropped folder is refused with a reason",
                  message == DroppedFiles.foldersAreNotSent)
        }

        let files = (0..<60).map { folder.appending(path: "file-\($0).txt") }
        switch DroppedFiles.outcome(for: files) {
        case .send:
            check("a drop of too many files is refused with a reason", false)
        case .refuse(let message):
            check("a drop of too many files is refused with a reason",
                  message == DroppedFiles.tooManyFiles())
        }
    }

    /// An image on the Mac clipboard.
    private static func checkClipboardImage(context: ModelContext) {
        // The packet the phone reads for an image on the clipboard.
        let packet = ClipboardPackets.file(filename: "clipboard-1.png", size: 2048, port: 1741)
        check("an image goes out as a clipboard file",
              packet.type == NetworkPacket.PacketType.clipboardFile.rawValue)
        check("the image packet names the file", packet["filename"] == .string("clipboard-1.png"))
        check("the image packet says how big it is", packet.payloadSize == 2048)
        check("the image packet says where to come for it",
              packet.payloadTransferInfo?["port"] == .number(1741))

        // The name an image gets on the phone.
        let name = ClipboardImage.filename(now: Date(timeIntervalSince1970: 1_700_000_000))
        check("the image gets a png name", name.hasSuffix(".png"))

        // An image entry keeps the picture with it.
        let entry = ClipboardEntry(
            kind: "image",
            content: name,
            source: "mac",
            imageData: Data([0x89, 0x50, 0x4E, 0x47])
        )
        context.insert(entry)
        try? context.save()
        let stored = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        let kept = stored.first { $0.content == name }
        check("the image is in the history", kept != nil)
        check("the history keeps the picture", kept?.imageData?.count == 4)
        if let kept { context.delete(kept) }
        try? context.save()
    }

    /// The phone's file server.
    private static func checkPhoneFiles() {
        // The ask.
        let request = SftpPackets.startBrowsing()
        check("the phone is asked for its files",
              request.type == NetworkPacket.PacketType.sftpRequest.rawValue)
        check("the ask says to start browsing", request["startBrowsing"] == .bool(true))

        // The answer.
        let answer = NetworkPacket(type: .sftp, body: [
            "ip": .string("192.0.2.216"),
            "port": .number(1739),
            "user": .string("kdeconnect"),
            "password": .string("secret"),
            "path": .string("/storage/emulated/0"),
        ])
        let server = SftpPackets.parse(answer)
        check("the phone's answer gives the address", server?.host == "192.0.2.216")
        check("the phone's answer gives the port", server?.port == 1739)
        check("the phone's answer gives the login", server?.user == "kdeconnect")
        check("the phone's answer gives the password", server?.password == "secret")

        // A listing.
        let listing = SftpListing.parse("""
        sftp> ls -l /storage/emulated/0
        -rw-r--r--    ? user   wheel         107 Nov 20 12:50 /storage/emulated/0/notes.txt
        drwxr-xr-x    ? user   wheel        4096 Nov 20 12:50 /storage/emulated/0/DCIM
        """)
        check("a folder on the phone is read", listing.entries.count == 2)
        check("a file on the phone is read", listing.entries.first?.name == "notes.txt")
        check("a folder on the phone is told apart from a file",
              listing.entries.last?.isDirectory == true)

        // The phone's own server gives only the name of the file, so the
        // path is made from the folder that was asked for.
        let bare = SftpListing.parse("""
        d---------   2 u0_a999  media_rw     3452 Jul 21 14:20 Alarms
        d---------   4 u0_a999  media_rw     3452 Jul 24 13:15 DCIM
        """, in: "/storage/emulated/0")
        check("the phone's files get their path from the folder",
              bare.entries.first?.path == "/storage/emulated/0/Alarms")
        check("the phone's folders get their path from the folder",
              bare.entries.last?.path == "/storage/emulated/0/DCIM")
    }

    /// Calling a contact from the Mac.
    private static func checkDialing() {
        let url = DialAction.url(for: "+1 202 555 0100")
        check("a contact is dialled with a tel link", url?.absoluteString == "tel:+12025550100")
        check("a contact without a number cannot be dialled", DialAction.url(for: "") == nil)
    }

    /// The appearance and accent the settings screen writes.
    private static func checkSettings() {
        let store = ThemeStore.shared
        let oldAppearance = store.appearanceID
        let oldAccent = store.themeID

        // One tab per topic, and every tab named.
        check("the settings have a tab for each topic",
              SettingsTab.allCases.map(\.rawValue) == ["general", "appearance", "notifications", "build"])
        check("every settings tab has a name and a symbol",
              SettingsTab.allCases.allSatisfy { $0.title.isEmpty == false && $0.symbol.isEmpty == false })

        store.appearanceID = AppearanceMode.dark.rawValue
        check("the appearance setting is kept",
              UserDefaults.standard.string(forKey: "appearance.mode") == "dark")
        check("the appearance applies at once", NSApp.appearance?.name == .darkAqua)

        store.themeID = "teal"
        check("the accent setting is kept",
              UserDefaults.standard.string(forKey: "appearance.accent") == "teal")

        // The self-test leaves the settings as it found them.
        store.appearanceID = oldAppearance
        store.themeID = oldAccent
        check("the settings go back", UserDefaults.standard.string(forKey: "appearance.mode") == oldAppearance)
    }

    /// What the features sheet says about a phone.
    private static func checkDeviceFeatures() {
        // Every feature says what it is, what to do about it, and what the
        // phone has to have for it.
        check("every feature has a name, a symbol and a description",
              DeviceFeature.allCases.allSatisfy {
                  $0.title.isEmpty == false
                    && $0.symbol.isEmpty == false
                    && $0.detail.isEmpty == false
                    && $0.plugin.isEmpty == false
                    && $0.needs.isEmpty == false
              })

        // A phone that has not said yet has not said that it cannot.
        let quiet = LiveDevice(id: "quiet", name: "Quiet", type: "phone")
        check("a phone that has not said yet is waiting",
              DeviceFeature.allCases.allSatisfy { $0.state(for: quiet) == .waiting })

        // A phone that says it takes the clipboard and sends the clipboard
        // has the clipboard, and not the calls.
        let phone = LiveDevice(
            id: "speaking",
            name: "Speaking",
            type: "phone",
            incomingCapabilities: [NetworkPacket.PacketType.clipboard.rawValue],
            outgoingCapabilities: [NetworkPacket.PacketType.clipboard.rawValue],
            hasAdvertisedCapabilities: true
        )
        check("the clipboard is advertised when the phone takes and sends it",
              DeviceFeature.clipboard.state(for: phone) == .advertised)
        check("the calls are not advertised when the phone does not send them",
              DeviceFeature.calls.state(for: phone) == .notAdvertised)
        check("the notifications are not advertised when the phone does not send them",
              DeviceFeature.notifications.state(for: phone) == .notAdvertised)

        // A phone that sends its calls has them.
        let talking = LiveDevice(
            id: "talking",
            name: "Talking",
            type: "phone",
            outgoingCapabilities: [NetworkPacket.PacketType.telephony.rawValue],
            hasAdvertisedCapabilities: true
        )
        check("the calls are advertised when the phone sends them",
              DeviceFeature.calls.state(for: talking) == .advertised)
        check("the remote input is not advertised when the phone does not send it",
              DeviceFeature.remoteInput.state(for: talking) == .notAdvertised)

        // The advice names the plugin that has the feature, and says where
        // to look for it.
        let advice = DeviceFeature.calls.advice(for: talking)
        check("the advice names the plugin and the kind of device",
              advice.contains(DeviceFeature.calls.plugin)
                && advice.contains("phone")
                && advice.contains("Update"))

        // A phone with the Ping plugin can ping the Mac, and can take a ping
        // from it.
        let pinging = LiveDevice(
            id: "pinging",
            name: "Pinging",
            type: "phone",
            incomingCapabilities: [NetworkPacket.PacketType.ping.rawValue],
            outgoingCapabilities: [NetworkPacket.PacketType.ping.rawValue],
            hasAdvertisedCapabilities: true
        )
        check("the ping is advertised when the phone takes and sends it",
              DeviceFeature.ping.state(for: pinging) == .advertised)
        check("the ping is not advertised when the phone only sends it",
              DeviceFeature.ping.state(for: talking) == .notAdvertised)

        // Every state has a word and a symbol.
        check("every state has a word and a symbol",
              [FeatureState.advertised, .notAdvertised, .waiting].allSatisfy {
                  $0.title.isEmpty == false && $0.symbol.isEmpty == false
              })

        // The phone says what its app has, so a phone that has said nothing
        // is waiting and not empty.
        let said = LiveDevice(
            id: "said",
            name: "Said",
            type: "phone",
            incomingCapabilities: [],
            outgoingCapabilities: [],
            hasAdvertisedCapabilities: true
        )
        check("a phone that has said nothing has nothing advertised",
              DeviceFeature.allCases.allSatisfy { $0.state(for: said) == .notAdvertised })
    }

    /// The files that move to and from the phone.
    private static func checkTransfers(model: AppModel, context: ModelContext) {
        // The packet the phone sends when it shares a file.
        let packet = NetworkPacket(
            type: .shareRequest,
            body: ["filename": .string("invoice.pdf")],
            payloadSize: 184_320,
            payloadTransferInfo: ["port": .number(1739)]
        )
        guard let request = ShareRequest.parse(packet) else {
            check("a file from the phone is read", false)
            return
        }
        check("a file from the phone is read", request.filename == "invoice.pdf")
        check("the file says where to fetch it", request.port == 1739)

        // A transfer that is on its way.
        let transfer = Transfer(transferId: "self-transfer", filename: "photo.jpg", direction: "toPhone")
        transfer.state = "running"
        transfer.totalBytes = 1_000
        context.insert(transfer)
        try? context.save()

        model.updateTransfer(transferId: "self-transfer", sent: 400, total: 1_000)
        check("the transfer keeps its progress", transfer.bytesSent == 400)
        check("the transfer keeps its size", transfer.totalBytes == 1_000)

        // A transfer that fails says why.
        model.finishTransfer(transferId: "self-transfer", ok: false, message: "The phone said no")
        check("a failed transfer is marked", transfer.state == "failed")
        check("a failed transfer keeps the reason", transfer.errorMessage == "The phone said no")

        // A transfer that is running can be stopped.
        let running = Transfer(transferId: "self-transfer-2", filename: "movie.mov", direction: "fromPhone")
        running.state = "running"
        context.insert(running)
        try? context.save()
        model.cancelTransfer(running)
        check("a transfer can be cancelled", running.state == "cancelled")

        // A cancelled image transfer is final. A late payload completion
        // cannot change the row or claim that the image reached the phone.
        let cancellationModel = AppModel(container: model.container)
        let cancelledClipboardID = "self-cancelled-clipboard"
        _ = cancellationModel.registerClipboardImageAttempt(
            payload: .image(data: Data([1, 2, 3]), filename: "cancelled.png"),
            deviceId: "alex",
            transferId: cancelledClipboardID,
            deliveryKind: .imageClipboard
        )
        let cancelledClipboard = Transfer(
            transferId: cancelledClipboardID,
            filename: "cancelled.png",
            direction: "toPhone",
            deviceId: "alex"
        )
        cancelledClipboard.state = "running"
        context.insert(cancelledClipboard)
        try? context.save()
        cancellationModel.cancelTransfer(cancelledClipboard)
        check("a cancelled clipboard image is reported as failed",
              cancellationModel.clipboardDeliveryIsFailed)
        cancellationModel.finishTransfer(
            transferId: cancelledClipboardID,
            deviceId: "alex",
            ok: true,
            message: ""
        )
        check("a late clipboard completion cannot revive a cancelled transfer",
              cancelledClipboard.state == "cancelled"
                && cancellationModel.clipboardDeliveryIsFailed)

        context.delete(transfer)
        context.delete(running)
        context.delete(cancelledClipboard)
        try? context.save()
    }

    /// The contacts the phone sends.
    private static func checkContacts(model: AppModel, context: ModelContext) {
        let card = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Alex Sample
        N:Sample;Alex;;;
        TEL;TYPE=CELL:+1 202 555 0100
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-self"), "vCard": .string(card)]),
            ]),
        ])
        let contacts = ContactPackets.parseVCards(packet)
        check("a contact from the phone is read", contacts.first?.name == "Alex Sample")
        check("the contact keeps its number", contacts.first?.number == "+1 202 555 0100")

        model.merge(contacts: contacts, deviceId: "alex")
        let stored = (try? context.fetch(FetchDescriptor<Contact>())) ?? []
        let kept = stored.first { $0.uid == "uid-self" }
        check("the contact is stored", kept != nil)
        check("the stored contact keeps its name", kept?.name == "Alex Sample")

        // The phone sends its contacts one field per contact, with the id of
        // the contact as the name of the field.
        let fromPhone = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-phone")]),
            "uid-phone": .string(card),
        ])
        let phoneContacts = ContactPackets.parseVCards(fromPhone)
        check("the cards the phone sends one by one are read",
              phoneContacts.first?.name == "Alex Sample")

        // The phone writes a name with letters outside plain ASCII
        // quoted-printable, so the name is read as text and not as a row of
        // escapes. The name and the number are made up.
        let escaped = """
        BEGIN:VCARD
        VERSION:2.1
        N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:;=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74;;;
        FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74
        TEL;PREF:202-555-0100
        END:VCARD
        """
        let escapedPacket = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-escaped")]),
            "uid-escaped": .string(escaped),
        ])
        let escapedContacts = ContactPackets.parseVCards(escapedPacket)
        check("a name the phone writes escaped is read as text",
              escapedContacts.first?.name == "Blåbärshuset")
        check("the number of a contact the phone writes escaped is kept",
              escapedContacts.first?.number == "202-555-0100")

        // A long name the phone writes over two lines, with a "=" at the
        // end of the first line.
        let overTwoLines = "BEGIN:VCARD\r\nVERSION:2.1\r\n"
            + "FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=C3=85=74=65=72=76=69=6E=6E=69=6E=67=73=63=65=6E=74=72=61=6C=20=53=C3=\r\n"
            + "=B6=64=72=61=20=4D=C3=A5=6C=65\r\nEND:VCARD"
        let twoLinePacket = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-two-lines")]),
            "uid-two-lines": .string(overTwoLines),
        ])
        check("a name the phone writes over two lines is read whole",
              ContactPackets.parseVCards(twoLinePacket).first?.name == "Återvinningscentral Södra Måle")

        // The list of contact ids comes as words, with a time for each.
        let ids = NetworkPacket(type: .contactsResponseUIDsTimestamps, body: [
            "uids": .array([.string("uid-phone")]),
            "uid-phone": .number(1_700_000_000_000),
        ])
        check("the ids the phone sends as words are read",
              ContactPackets.parseUIDs(ids) == ["uid-phone"])
        check("the time each contact changed is read",
              ContactPackets.parseTimestamps(ids)["uid-phone"] == 1_700_000_000_000)

        // Only the contacts that are new or changed are asked for again.
        model.merge(contacts: [PhoneContact(uid: "uid-phone", name: "Alex Sample",
                                             numbers: ["+1 202 555 0100"],
                                             timestamp: 1_700_000_000_000)],
                    deviceId: "alex")
        let wanted = model.contactsToAsk(uids: ["uid-phone", "uid-new"],
                                         timestamps: ["uid-phone": 1_700_000_000_000,
                                                      "uid-new": 1_700_000_000_001],
                                         deviceId: "alex")
        check("a contact that has not changed is not asked for again",
              wanted == ["uid-new"])
        let changed = model.contactsToAsk(uids: ["uid-phone"],
                                           timestamps: ["uid-phone": 1_700_000_000_999],
                                           deviceId: "alex")
        check("a contact that changed is asked for again",
              changed == ["uid-phone"])

        // The recipient field of the sheet for a new text looks up the
        // contacts of the phone, so a person can be found by name and by
        // number.
        let byName = model.contactRecipients(for: "alex")
        check("the recipient field finds a contact by name",
              byName.first?.name == "Alex Sample")
        let byNumber = model.contactRecipients(for: "202 555 0100")
        check("the recipient field finds a contact by number",
              byNumber.first?.number == "+1 202 555 0100")
        check("the best fit comes first",
              byName.first?.name == "Alex Sample")
        check("one letter is not a search",
              model.contactRecipients(for: "a").isEmpty)
        check("two digits are not a search",
              model.contactRecipients(for: "07").isEmpty)
        check("the list of matches is short",
              model.contactRecipients(for: "alex", limit: 1).count == 1)

        // A name that was written is looked up, so a text never goes to a
        // name instead of a number.
        check("a name is looked up in the contacts",
              model.contactNumber(named: "alex sample") == "+1 202 555 0100")
        check("a name that nobody has is not a number",
              model.contactNumber(named: "nobody at all").isEmpty)

        // A conversation with the number gets the name of the contact, even
        // when the number is written in another way.
        let thread = MessageThread(threadId: "02025550101", address: "+12025550101", deviceId: "alex")
        context.insert(thread)
        try? context.save()
        model.merge(contacts: [PhoneContact(uid: "uid-self", name: "Alex Sample",
                                             numbers: ["02025550101"])],
                    deviceId: "alex")
        let named = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        check("a conversation gets the name of the contact",
              named.first { $0.threadId == "02025550101" }?.contactName == "Alex Sample")

        // The conversations the user had lately are the people a text is
        // usually for.
        check("the conversations they had lately are offered",
              model.recentRecipients().contains { $0.number == "+12025550101" })

        // The test leaves the store as it found it.
        if let kept { context.delete(kept) }
        for row in named where row.threadId == "02025550101" { context.delete(row) }
        for row in stored where row.uid == "uid-phone" { context.delete(row) }
        try? context.save()
        model.reloadContacts()
    }

    /// Two phones at once: every target, record, and removal stays apart.
    private static func checkMultiplePhones(model: AppModel, context: ModelContext) {
        model.showSampleDevices([
            LiveDevice(id: "phone-a", name: "Alpha Phone", status: .connected, isPaired: true),
            LiveDevice(id: "phone-b", name: "Bravo Phone", status: .connected, isPaired: true),
        ])
        model.selectDevice("phone-b")
        check("the chosen phone is selected", model.selectedDeviceId == "phone-b")
        check("the Phone menu follows the chosen phone",
              MenuState.shared.pairedDeviceId == "phone-b")

        // The owner label used by menus and views is exact even when two
        // phones report the same name.
        model.showSampleDevices([
            LiveDevice(id: "phone-a", name: "Sample Phone", status: .connected, isPaired: true),
            LiveDevice(id: "phone-b", name: "Sample Phone", status: .connected, isPaired: true),
            LiveDevice(id: "phone-c", name: "Unique Phone", status: .connected, isPaired: true),
        ])
        let alphaOwner = model.deviceName(for: "phone-a")
        let bravoOwner = model.deviceName(for: "phone-b")
        check("the app gives duplicate phone names different owner labels",
              alphaOwner != bravoOwner)
        check("the app keeps a duplicate phone owner label stable",
              model.deviceName(for: "phone-a") == alphaOwner)
        check("the app does not suffix a unique phone name",
              model.deviceName(for: "phone-c") == "Unique Phone")
        model.showSampleDevices([
            LiveDevice(id: "phone-a", name: "Alpha Phone", status: .connected, isPaired: true),
            LiveDevice(id: "phone-b", name: "Bravo Phone", status: .connected, isPaired: true),
        ])
        model.selectDevice("phone-b")

        // A new clipboard send follows the selected phone.
        let pasteboard = NSPasteboard.general
        let savedClipboard = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString("Bravo clipboard", forType: .string)
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        _ = model.sendClipboardNow()
        check("a clipboard send follows the selected phone",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == "phone-b")

        // The menu bar groups its commands by device, the way KDE Connect
        // does. A command in a device's group acts on that device, and not
        // on the selected one.
        let menu = model.menuSnapshot()
        check("the menu has a group for every paired device",
              menu.devices.count == model.pairedDevices.count)
        check("the menu marks the device the app sends new work to",
              menu.devices.first { $0.id == "phone-b" }?.isSelected == true)
        check("the menu names every device it groups",
              menu.devices.contains { $0.name == "Alpha Phone" }
                && menu.devices.contains { $0.name == "Bravo Phone" })
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        _ = model.sendClipboardNow(to: "phone-a")
        check("a clipboard send follows the device it was chosen from",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == "phone-a")
        model.startMessage(from: "phone-a")
        check("a new message is written from the device it was chosen from",
              model.composeDeviceId == "phone-a")
        model.endCompose()
        model.selectDevice("phone-b")

        // The compose sheet keeps the phone it opened for, even when the
        // selection changes before Send is pressed.
        model.beginCompose(recipient: "+1 202 555 0105", deviceId: "phone-b")
        model.selectDevice("phone-a")
        _ = model.sendComposedMessage(address: "+1 202 555 0105", text: "Captured target")
        check("a new message keeps the phone captured by its sheet",
              SelfTestPacketTransport.shared.attempts.last?.deviceId == "phone-b")
        let capturedThread = (try? context.fetch(FetchDescriptor<MessageThread>()))?
            .first { $0.deviceId == "phone-b" && $0.address == "+1 202 555 0105" }
        check("the captured phone owns the new conversation",
              capturedThread != nil)

        // The same local thread id on two phones makes two separate rows.
        func threadPacket(id: Double, body: String) -> NetworkPacket {
            NetworkPacket(type: .smsMessages, body: [
                "version": .number(2),
                "messages": .array([
                    .object([
                        "_id": .number(id),
                        "thread_id": .number(700),
                        "addresses": .array([.object(["address": .string("+1 202 555 0197")])]),
                        "body": .string(body),
                        "date": .number(Date.now.timeIntervalSince1970 * 1000),
                        "type": .number(1),
                        "read": .number(1),
                    ]),
                ]),
            ])
        }
        model.merge(SmsMessage.parse(threadPacket(id: 701, body: "From Alpha")), deviceId: "phone-a")
        model.merge(SmsMessage.parse(threadPacket(id: 702, body: "From Bravo")), deviceId: "phone-b")
        let duplicateRows = (try? context.fetch(FetchDescriptor<MessageThread>()))?
            .filter { $0.phoneThreadIds.contains("700") } ?? []
        check("the same thread id on two phones makes two rows",
              duplicateRows.count == 2)
        check("each duplicate row keeps its own phone",
              Set(duplicateRows.map(\.deviceId)) == ["phone-a", "phone-b"])

        // An echo from one phone cannot confirm the other phone's bubble.
        guard let alphaThread = duplicateRows.first(where: { $0.deviceId == "phone-a" }) else {
            check("an echo from one phone cannot confirm the other phone's bubble", false)
            check("an echo from the owning phone confirms its bubble", false)
            check("the owning echo does not make a duplicate bubble", false)
            return
        }
        _ = model.sendText("Owner echo", to: alphaThread)
        let alphaBubble = alphaThread.messages.first { $0.body == "Owner echo" }
        func echoPacket(id: Double) -> NetworkPacket {
            NetworkPacket(type: .smsMessages, body: [
                "version": .number(2),
                "messages": .array([
                    .object([
                        "_id": .number(id),
                        "thread_id": .number(700),
                        "addresses": .array([.object(["address": .string("+1 202 555 0197")])]),
                        "body": .string("Owner echo"),
                        "date": .number(Date.now.timeIntervalSince1970 * 1000),
                        "type": .number(2),
                        "read": .number(1),
                    ]),
                ]),
            ])
        }
        model.merge(SmsMessage.parse(echoPacket(id: 703)), deviceId: "phone-b")
        check("an echo from one phone cannot confirm the other phone's bubble",
              alphaBubble?.deliveryState == SmsDelivery.sending.rawValue)
        model.merge(SmsMessage.parse(echoPacket(id: 704)), deviceId: "phone-a")
        check("an echo from the owning phone confirms its bubble",
              alphaBubble?.deliveryState == SmsDelivery.sent.rawValue)
        check("the owning echo does not make a duplicate bubble",
              alphaThread.messages.filter { $0.body == "Owner echo" }.count == 1)

        // A failed clipboard send retries to its original phone, even after
        // another phone is selected.
        model.selectDevice("phone-a")
        pasteboard.clearContents()
        pasteboard.setString("Retry on Alpha", forType: .string)
        SelfTestPacketTransport.shared.reset(outcome: .noPhone)
        _ = model.sendClipboardNow()
        model.selectDevice("phone-b")
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        _ = model.retryClipboard()
        let clipboardAttempts = SelfTestPacketTransport.shared.attempts
        check("the failed clipboard attempt was aimed at Alpha",
              clipboardAttempts.first?.deviceId == "phone-a")
        check("the clipboard retry stays aimed at Alpha",
              clipboardAttempts.last?.deviceId == "phone-a")
        check("the clipboard retry sends the same value",
              clipboardAttempts.allSatisfy {
                  ClipboardPackets.text(in: $0.packet) == "Retry on Alpha"
              })

        // A file can name its target explicitly. With no live peer the row
        // fails at once instead of waiting for ever.
        let file = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-multi-phone-file.txt")
        try? Data("hello".utf8).write(to: file)
        let fileSent = model.sendFile(at: file, to: "phone-b")
        let failedTransfer = (try? context.fetch(FetchDescriptor<Transfer>()))?
            .first { $0.filename == file.lastPathComponent && $0.deviceId == "phone-b" }
        check("a file send with no live peer fails at once", fileSent == false)
        check("the failed file row names its phone",
              failedTransfer?.deviceId == "phone-b")
        check("the failed file row is not left running",
              failedTransfer?.state == "failed")
        try? FileManager.default.removeItem(at: file)

        // Removing one phone leaves the other phone paired and trusted.
        let certificateFolder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-self-certificates-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: certificateFolder) }
        let certificates = CertificateStore(directory: certificateFolder)
        let alphaCertificate = Data([1, 2, 3])
        let bravoCertificate = Data([4, 5, 6])
        try? certificates.pin(alphaCertificate, for: "phone-a")
        try? certificates.pin(bravoCertificate, for: "phone-b")
        let removalModel = AppModel(container: model.container, certificateStore: certificates)
        removalModel.showSampleDevices([
            LiveDevice(id: "phone-a", name: "Alpha Phone", status: .connected, isPaired: true),
            LiveDevice(id: "phone-b", name: "Bravo Phone", status: .connected, isPaired: true),
        ])

        // A phone that takes back its trust uses the same scoped cleanup as
        // Remove Phone. Only that phone's running work is finalized.
        let remoteTransferA = Transfer(
            transferId: "remote-unpair-a",
            filename: "alpha.bin",
            direction: "toPhone",
            deviceId: "phone-a"
        )
        remoteTransferA.state = "running"
        let remoteTransferB = Transfer(
            transferId: "remote-unpair-b",
            filename: "bravo.bin",
            direction: "toPhone",
            deviceId: "phone-b"
        )
        remoteTransferB.state = "running"
        context.insert(remoteTransferA)
        context.insert(remoteTransferB)
        try? context.save()
        _ = removalModel.registerClipboardImageAttempt(
            payload: .image(data: Data([1, 2, 3]), filename: "alpha.png"),
            deviceId: "phone-a",
            transferId: "remote-unpair-a",
            deliveryKind: .imageClipboard
        )
        removalModel.revokeLocalTrust(
            for: "phone-a",
            reason: "The phone's trust relationship ended."
        )
        check("a phone that unpairs the Mac finalizes only its transfer",
              remoteTransferA.state == "cancelled"
                && remoteTransferB.state == "running")
        check("a phone that unpairs the Mac reports its clipboard work failed",
              removalModel.clipboardDeliveryIsFailed)
        check("a phone that unpairs the Mac drops that phone's retry",
              removalModel.clipboardCanRetry == false)

        removalModel.unpair(deviceId: "phone-a")
        check("removing Alpha leaves Bravo paired",
              removalModel.pairedDevices.map(\.id) == ["phone-b"])
        check("removing Alpha removes only Alpha's certificate",
              certificates.pinnedCertificate(for: "phone-a") == nil
                && certificates.pinnedCertificate(for: "phone-b") == bravoCertificate)

        // Put the clipboard and the main test selection back.
        pasteboard.clearContents()
        if let savedClipboard { pasteboard.setString(savedClipboard, forType: .string) }
        model.selectDevice("alex")

        // The test leaves the store as it found it.
        for row in (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        where row.deviceId == "phone-a" || row.deviceId == "phone-b" {
            context.delete(row)
        }
        for row in (try? context.fetch(FetchDescriptor<Transfer>())) ?? []
        where row.deviceId == "phone-a" || row.deviceId == "phone-b" {
            context.delete(row)
        }
        try? context.save()
    }

    /// The alerts, the clipboard, and the transfers the store keeps.
    private static func checkStoredItems(context: ModelContext) {
        let notification = PhoneNotification(
            notificationId: "notification-1",
            appName: "Signal",
            title: "Alex",
            text: "Bring the good bread"
        )
        notification.replyId = "reply-1"
        notification.actionTitles = ["Mark as Read", "Reply"]
        context.insert(notification)

        let clipboard = ClipboardEntry(kind: "text", content: "See you at seven", source: "phone")
        context.insert(clipboard)

        let transfer = Transfer(transferId: "transfer-1", filename: "holiday-photo.jpg", direction: "toPhone")
        transfer.bytesSent = 1024
        transfer.state = "running"
        context.insert(transfer)
        try? context.save()

        let notifications = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let stored = notifications.first { $0.notificationId == "notification-1" }
        check("the alert is stored", stored?.appName == "Signal")
        check("the alert keeps its reply id", stored?.replyId == "reply-1")

        let clips = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("the clipboard entry is stored",
              clips.contains { $0.content == "See you at seven" })

        let transfers = (try? context.fetch(FetchDescriptor<Transfer>())) ?? []
        check("the transfer is stored", transfers.first?.filename == "holiday-photo.jpg")
        check("the transfer keeps its progress", transfers.first?.bytesSent == 1024)

        context.delete(notification)
        context.delete(clipboard)
        context.delete(transfer)
        try? context.save()
    }

    /// The secrets in a phone's alert are hidden.
    ///
    /// The phone does not say which of its alerts are private, so the Mac
    /// hides a code and a password by itself, the way Android and GrapheneOS
    /// keep them out of sight.
    private static func checkSensitiveAlerts(model: AppModel, context: ModelContext) {
        var packet = NetworkPacket(type: .notification, body: [
            "id": .string("secret-1"),
            "appName": .string("Messages"),
            "title": .string("Sign-in code"),
            "text": .string("Your verification code is 482193."),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            check("the alert with a code is read", false)
            return
        }

        let hidden = NotificationPresenter.content(for: alert, hidesSecrets: true)
        check("a code in an alert is hidden from Notification Center",
              hidden.body.contains("482193") == false && hidden.body.contains("••••••"))
        let shown = NotificationPresenter.content(for: alert, hidesSecrets: false)
        check("the alert is shown in full when the hiding is turned off",
              shown.body.contains("482193"))

        // A password is hidden as well.
        packet.body["id"] = .string("secret-2")
        packet.body["title"] = .string("New sign-in")
        packet.body["text"] = .string("Your password is Hunter2")
        guard let password = PhoneAlert.parse(packet) else {
            check("the alert with a password is read", false)
            return
        }
        let hiddenPassword = NotificationPresenter.content(for: password, hidesSecrets: true)
        check("a password in an alert is hidden from Notification Center",
              hiddenPassword.body.contains("Hunter2") == false
                && hiddenPassword.body.contains("•••"))

        // An ordinary alert is left alone.
        packet.body["id"] = .string("secret-3")
        packet.body["title"] = .string("Alex")
        packet.body["text"] = .string("Bring the good bread")
        guard let ordinary = PhoneAlert.parse(packet) else {
            check("the ordinary alert is read", false)
            return
        }
        let kept = NotificationPresenter.content(for: ordinary, hidesSecrets: true)
        check("an ordinary alert is shown as it came",
              kept.body == "Bring the good bread")

        // The store keeps the whole alert, so the code can still be copied.
        model.record(alert)
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let row = stored.first { $0.notificationId == "secret-1" }
        check("the alert keeps its full text in the store",
              row?.text == "Your verification code is 482193.")
        check("the hidden code can still be found",
              model.verificationCode(for: row ?? PhoneNotification(notificationId: "none")) == "482193")
        check("the secrets are shown as the phone sent them by default",
              model.hidesSensitiveContent == false)
        check("the hiding can be turned on",
              {
                  model.hidesSensitiveContent = true
                  let on = model.hidesSensitiveContent
                  model.hidesSensitiveContent = false
                  return on
              }())

        // The user can show one alert in full.
        if let row {
            model.setRevealed(true, for: row)
            check("the user can show one alert in full", row.isRevealed)
            model.setRevealed(false, for: row)
            check("the alert can be hidden again", row.isRevealed == false)
        } else {
            check("the user can show one alert in full", false)
            check("the alert can be hidden again", false)
        }

        // The test leaves the store as it found it.
        for row in stored where row.notificationId == "secret-1" || row.notificationId == "secret-2" {
            context.delete(row)
        }
        try? context.save()
    }

    /// A paired computer is a device like any other, but it has no ringer.
    private static func checkComputerPeer(model: AppModel) {
        model.showSampleDevices([
            LiveDevice(id: "computer-1", name: "Sample Desktop", type: "desktop",
                       status: .connected, isPaired: true),
        ])
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        check("a computer cannot be located", model.locate(deviceId: "computer-1") == false)
        check("a computer gets no locate packet",
              SelfTestPacketTransport.shared.attempts.isEmpty)
        check("the computer is a paired device",
              model.pairedDevices.contains { $0.id == "computer-1" })
        check("the computer is shown as a computer",
              DeviceKind(rawType: "desktop").title == "Computer")
    }

    /// A peer that has not said what it is yet is a device, and not a phone
    /// until it says so.
    private static func checkUnknownPeer(model: AppModel) {
        model.showSampleDevices([
            LiveDevice(id: "mystery-1", name: "Unnamed Device", type: "unknown",
                       status: .connected, isPaired: true),
        ])
        SelfTestPacketTransport.shared.reset(outcome: .sent)
        check("a peer that says nothing is not located",
              model.locate(deviceId: "mystery-1") == false)
        check("a peer that says nothing gets no locate packet",
              SelfTestPacketTransport.shared.attempts.isEmpty)
        check("a peer that says nothing is still a paired device",
              model.pairedDevices.contains { $0.id == "mystery-1" })
        check("a peer that says nothing is not called a phone",
              DeviceKind(rawType: "unknown").title == "Device")
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
