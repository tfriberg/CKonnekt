import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=all,starred limits the pages. Add "settings" to include Settings.
/// Add APP_SNAPSHOT_SIZE=760x480 to capture the minimum supported window size.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    /// A menu that a timer in the menu's own run loop mode has to reach.
    ///
    /// The timer that draws an open menu must be `@Sendable`, and a menu
    /// belongs to the main thread. The box says so, and the menu is only
    /// ever used there.
    private final class MenuBox: @unchecked Sendable {
        let menu: NSMenu
        init(_ menu: NSMenu) { self.menu = menu }
    }

    /// True when the app was started to take screenshots.
    static var isRunning: Bool {
        !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty
    }

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            resizeMainWindow(using: env["APP_SNAPSHOT_SIZE"])
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for page in SidebarItem.allCases where only?.contains(page.rawValue) ?? true {
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(0.8))
                    if page == .phoneFiles {
                        // Opening the page asks the phone for its files, and
                        // there is no phone to answer in a snapshot. The
                        // sample goes back in, so the picture shows the
                        // browser as it looks after a folder was opened.
                        SeedData.showSamplePhoneFiles(into: model)
                        try? await Task.sleep(for: .seconds(0.4))
                    }
                    capture(to: "\(dir)/\(page.rawValue)-\(mode).png")
                }
            }
            if only == nil || only?.contains("sheets") == true {
                await captureSheets(model: model, into: dir)
            }
            if only == nil || only?.contains("status-menu") == true {
                captureStatusMenu(into: dir)
            }
            if only == nil || only?.contains("device-menu") == true {
                captureDeviceMenu(into: dir)
            }
            if only == nil || only?.contains("settings") == true {
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                openSettings()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png",
                                window: settingsWindow(besides: main))
                    }
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Resizes the main window for a narrow-layout snapshot run.
    private static func resizeMainWindow(using value: String?) {
        guard let value else { return }
        let parts = value.split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let width = Double(parts[0]),
              let height = Double(parts[1]),
              width >= 760,
              height >= 480
        else {
            print("SNAPSHOT ignored invalid APP_SNAPSHOT_SIZE \(value)")
            return
        }
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else { return }
        window.setContentSize(NSSize(width: width, height: height))
    }

    /// The devices the sheet's list shows.
    ///
    /// The sample data puts two devices on the dashboard. Three more are
    /// added here, so the list has five devices in it, which is what the
    /// list is made to fit.
    private static let sampleListDevices: [LiveDevice] = [
        LiveDevice(
            id: SeedData.sampleDeviceId,
            name: "Sample Phone",
            type: "phone",
            host: "192.0.2.42",
            port: 1716,
            status: .connected,
            isPaired: true,
            lastSeen: Date(timeIntervalSinceNow: -45),
            batteryPercent: 82,
            isCharging: false,
            incomingCapabilities: SeedData.samplePhoneAccepts,
            outgoingCapabilities: SeedData.samplePhoneSends,
            hasAdvertisedCapabilities: true
        ),
        LiveDevice(
            id: SeedData.sampleComputerId,
            name: "Sample Desktop",
            type: "desktop",
            host: "192.0.2.77",
            port: 1716,
            status: .offline,
            isPaired: true,
            lastSeen: Date(timeIntervalSinceNow: -5_400)
        ),
        LiveDevice(
            id: "ckonnektsampletablet00000000001",
            name: "Sample Tablet",
            type: "tablet",
            host: "192.0.2.51",
            port: 1716,
            status: .discovered,
            isPaired: false,
            lastSeen: Date(timeIntervalSinceNow: -20)
        ),
        LiveDevice(
            id: "ckonnektsamplelaptop00000000001",
            name: "Sample Laptop",
            type: "laptop",
            host: "192.0.2.52",
            port: 1716,
            status: .discovered,
            isPaired: false,
            lastSeen: Date(timeIntervalSinceNow: -30)
        ),
        LiveDevice(
            id: "ckonnektsampletv000000000000000001",
            name: "Sample TV",
            type: "tv",
            host: "192.0.2.53",
            port: 1716,
            status: .discovered,
            isPaired: false,
            lastSeen: Date(timeIntervalSinceNow: -40)
        ),
    ]

    /// The Settings window.
    ///
    /// The menu bar item is a window too, and it sits above the normal level.
    /// Only a normal window that can become main is the settings window.
    private static func settingsWindow(besides main: NSWindow?) -> NSWindow? {
        let candidates = NSApp.windows.filter {
            $0.isVisible && $0 !== main && !$0.isSheet && $0.level == .normal && $0.canBecomeMain
        }
        return candidates.first { $0.identifier?.rawValue.contains("Settings") == true } ?? candidates.first
    }

    /// Captures the sheets: the list of phones, and the pairing that follows.
    private static func captureSheets(model: AppModel, into dir: String) async {
        let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
        // The device list is made for five devices. The snapshot shows five,
        // so the height of the sheet can be seen.
        model.showSampleDevices(sampleListDevices)
        model.showFindPhone()
        try? await Task.sleep(for: .seconds(1))
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            try? await Task.sleep(for: .seconds(0.6))
            capture(to: "\(dir)/find-phone-\(mode).png", window: main?.attachedSheet)
        }

        // The pairing sheet, waiting for the phone to say yes.
        model.pairing = PairingSheetState(
            deviceId: SeedData.sampleDeviceId,
            name: "Sample Phone",
            phase: .waiting
        )
        try? await Task.sleep(for: .seconds(0.8))
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            try? await Task.sleep(for: .seconds(0.6))
            capture(to: "\(dir)/pairing-\(mode).png", window: main?.attachedSheet)
        }

        model.isFindPhonePresented = false
        try? await Task.sleep(for: .seconds(0.5))

        // The sheet that says what the phone can do. The sample phone does
        // not have the Telephony plugin, so the sheet has a row that is not
        // advertised and rows that are.
        model.showDeviceFeatures(for: SeedData.sampleDeviceId)
        try? await Task.sleep(for: .seconds(1))
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            try? await Task.sleep(for: .seconds(0.6))
            capture(to: "\(dir)/features-\(mode).png", window: main?.attachedSheet)
        }
        model.closeDeviceFeatures()
        try? await Task.sleep(for: .seconds(0.5))

        // The sheet for a new text, over the Messages page. The recipient
        // field starts with a name, so the list of matches is there to see.
        let page = model.sidebar
        model.sidebar = .messages
        model.beginCompose(recipient: "an")
        try? await Task.sleep(for: .seconds(1))
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            try? await Task.sleep(for: .seconds(0.6))
            capture(to: "\(dir)/compose-\(mode).png", window: main?.attachedSheet)
        }
        model.endCompose()
        model.sidebar = page
        try? await Task.sleep(for: .seconds(0.5))

        // The same sheet with a long message, to see that the field grows
        // with the text and that the picker and the send button stand on
        // its last line.
        model.sidebar = .messages
        model.beginCompose(
            recipient: "an",
            text: "Line one\nLine two\nLine three\nLine four\nLine five\nLine six\nLine seven"
        )
        try? await Task.sleep(for: .seconds(1))
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            try? await Task.sleep(for: .seconds(0.6))
            capture(to: "\(dir)/compose-long-\(mode).png", window: main?.attachedSheet)
        }
        model.endCompose()
        model.sidebar = page
        try? await Task.sleep(for: .seconds(0.5))
    }

    /// Captures the menu bar menu, the way the user sees it.
    ///
    /// The keyboard shortcuts are printed in this menu and nowhere else, so
    /// the menu is drawn here as well. It is opened off the screen and drawn
    /// without the screen, so no permission for the screen is needed.
    private static func captureStatusMenu(into dir: String) {
        let menu = NSMenu()
        menu.delegate = MenuBarController.shared
        // The menu is built by the same code that builds it in the menu bar.
        MenuBarController.shared.menuNeedsUpdate(menu)
        let path = "\(dir)/status-menu.png"
        let box = MenuBox(menu)
        // The menu takes the run loop while it is open, so the drawing
        // happens in a timer that runs in the common modes.
        let timer = Timer(timeInterval: 0.8, repeats: false) { _ in
            MainActor.assumeIsolated {
                write(menuWindow: box.menu, to: path)
                box.menu.cancelTracking()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        menu.popUp(positioning: nil, at: NSPoint(x: 40, y: 40), in: nil)
    }

    /// Captures the app's own Device menu.
    ///
    /// The keyboard shortcuts are printed in this menu, and the commands name
    /// the device they act on, so the menu is drawn here as well.
    private static func captureDeviceMenu(into dir: String) {
        let deviceMenu = NSApp.mainMenu?.items
            .first(where: { $0.title == "Device" })?
            .submenu
        guard let deviceMenu else {
            print("SNAPSHOT no device menu")
            return
        }
        let path = "\(dir)/device-menu.png"
        let box = MenuBox(deviceMenu)
        // The menu takes the run loop while it is open, so the drawing
        // happens in a timer that runs in the common modes.
        let timer = Timer(timeInterval: 0.8, repeats: false) { _ in
            MainActor.assumeIsolated {
                write(menuWindow: box.menu, to: path)
                box.menu.cancelTracking()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        deviceMenu.popUp(positioning: nil, at: NSPoint(x: 40, y: 40), in: nil)
    }

    /// Draws the window a menu made and writes it as a PNG.
    private static func write(menuWindow: NSMenu, to path: String) {
        let window = NSApp.windows.first {
            String(describing: type(of: $0)).contains("PopupMenu")
        }
        guard let window,
              let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else {
            print("SNAPSHOT no menu window")
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print("SNAPSHOT \(path)")
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    private static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}
