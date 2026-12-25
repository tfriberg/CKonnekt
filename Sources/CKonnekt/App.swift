import AppKit
import CKonnektKit
import SwiftData
import SwiftUI

// CKonnekt
//   CKonnekt                      the app
//   APP_STORE=<file> CKonnekt     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> CKonnekt   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 CKonnekt           fill an empty /tmp store with sample items (tools/snap.sh)
//   CKonnekt --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   CKonnekt --session-check      run as usual, and write what the app can see about itself and the phone
//                                 to ~/Library/Application Support/CKonnekt/Session/session-check.json
//   APP_ACCENT=<id> CKonnekt      run with another accent from Theme.all (UI/Theme.swift)
//   APP_SEASON=<season> CKonnekt  force a seasonal theme for snapshots/tests:
//                                 christmas, newyear, easter, midsummer, or none
//   APP_REDUCE_MOTION=1 CKonnekt  freeze seasonal motion for a snapshot (same as Reduce Motion)
//   APP_GRID=1 CKonnekt           draw the 8 pt grid and the layout probes over the window

@main
struct CKonnektApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(
        container: Store.makeContainer(),
        packetSender: CommandLine.arguments.contains("--selftest")
            ? SelfTestPacketTransport.shared.sender
            : nil
    )
    @ObservedObject private var menu = MenuState.shared

    var body: some Scene {
        Window("CKonnekt", id: "main") {
            ContentView()
                .themed()
                .overlay(alignment: .top) { SeasonalGarlandLayer() }
                .contentUnderTitlebar()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                // The window has a proper minimum width. A device card
                // holds a name, a state, a last-seen time, two actions and a
                // battery, and it needs the room for them: at a narrower
                // window the name was squeezed into a column of single
                // letters.
                .frame(minWidth: 920, minHeight: 480)
                // The model is set on the whole window content, so views in
                // the overlays above see it too.
                .environment(model)
        }
        .modelContainer(model.container)
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandMenu("Device") {
                Button("Pair Device…") { model.showFindPhone() }
                    .keyboardShortcut(KeyEquivalent(CommandShortcut.pair))
                Divider()
                Button(model.deviceCommand("Locate")) { locateThePhone() }
                    .disabled(!menu.canLocate)
                    .keyboardShortcut(KeyEquivalent(CommandShortcut.locate))
                    .help("Make the phone ring and show its Found it banner, so you can find it")
                Button(model.deviceCommand("Ping")) { pingTheDevice() }
                    .disabled(!menu.canPing)
                    .help("Send a ping to the device, so the person holding it knows the Mac is there")
                Button(model.deviceCommand("Reconnect")) { reconnectTheDevice() }
                    .disabled(!menu.canReconnect)
                    .help("Try the device again now. The Mac does not keep trying a device it cannot reach.")
                Button("Features…") { showDeviceFeatures() }
                    .disabled(model.selectedDevice == nil)
                    .keyboardShortcut(KeyEquivalent(CommandShortcut.features))
                    .help("What the selected device can do")
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        // The settings window reads the same store as the main window.
        .modelContainer(model.container)
        .windowResizability(.contentSize)
    }

    /// Locates the selected phone.
    ///
    /// The target is resolved when the menu item is pressed. The menu's
    /// cached name is only used to draw the menu, so a stale copy can never
    /// make the wrong phone ring.
    private func locateThePhone() {
        guard let deviceId = model.selectedDevice?.id else { return }
        model.locate(deviceId: deviceId)
    }

    /// Pings the selected device.
    ///
    /// The target is resolved when the menu item is pressed, the same way
    /// the Locate item does it.
    private func pingTheDevice() {
        guard let deviceId = model.selectedDevice?.id else { return }
        model.ping(deviceId: deviceId)
    }

    /// Opens the sheet that says what the selected device can do.
    private func showDeviceFeatures() {
        guard let deviceId = model.selectedDevice?.id else { return }
        model.showDeviceFeatures(for: deviceId)
    }

    /// Tries the selected device again.
    ///
    /// The target is resolved when the menu item is pressed, the same way
    /// the Locate item does it.
    private func reconnectTheDevice() {
        guard let deviceId = model.selectedDevice?.id else { return }
        model.reconnect(deviceId: deviceId)
    }
}

/// What the menus need to know about the phone.
///
/// SwiftUI builds the menus outside the observation of the model, so the
/// values the menus read are mirrored here. The App watches this object, so
/// the menus redraw when the phone comes and goes.
@MainActor final class MenuState: ObservableObject {
    static let shared = MenuState()

    /// The device id of the paired phone.
    @Published private(set) var pairedDeviceId: String?
    /// Whether there is a phone to locate.
    @Published private(set) var canLocate = false
    /// Whether the selected device is offline and can be tried again.
    @Published private(set) var canReconnect = false
    /// Whether the selected device can be pinged.
    @Published private(set) var canPing = false

    /// What the menu bar shows, asked for when the menu opens.
    var snapshot: () -> MenuSnapshot = { MenuSnapshot() }
    /// Brings the main window forward.
    var openWindow: () -> Void = {}
    /// Opens the sheet that looks for devices to pair with.
    var pairDevice: () -> Void = {}
    /// Sends files the user dropped on the menu bar icon.
    var sendFiles: ([URL]) -> Void = { _ in }
    /// Sends the Mac clipboard to one device.
    var sendClipboardTo: (String) -> Void = { _ in }
    /// Sends files the user chose to one device.
    var sendFilesTo: (String, [URL]) -> Void = { _, _ in }
    /// Locates one device.
    var locateDevice: (String) -> Void = { _ in }
    /// Pings one device.
    var pingDevice: (String) -> Void = { _ in }
    /// Tries one device again now.
    var reconnectDevice: (String) -> Void = { _ in }
    /// Starts a new text from one device.
    var openMessages: (String) -> Void = { _ in }
    /// Makes one device the target for new work.
    var useDevice: (String) -> Void = { _ in }

    func update(paired: LiveDevice?) {
        let id = paired?.id
        if pairedDeviceId != id { pairedDeviceId = id }
        // Locate is a live network action. It is available only while the
        // selected device is connected, and only for a device that has a
        // ringer at all.
        let canLocateNow = paired?.status == .connected
            && DeviceKind(rawType: paired?.type ?? "").canBeLocated
        if canLocate != canLocateNow { canLocate = canLocateNow }
        // Reconnect is for a device that is offline. The Mac does not keep
        // trying a device it cannot reach, so this is the way back to it.
        let canReconnectNow = paired?.status == .offline
        if canReconnect != canReconnectNow { canReconnect = canReconnectNow }

        // A ping is a live network action, and it is only worth offering
        // while the device can answer it.
        let canPingNow = paired?.status == .connected
        if canPing != canPingNow { canPing = canPingNow }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Held for the life of the app; see applicationDidFinishLaunching.
    private var napActivity: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The app is a normal app with a window, so it shows a Dock icon.
        // The policy is set before the menu bar item is made, because a
        // status item made under the wrong policy ends up in a menu bar
        // that is never seen.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Started from a terminal, the log is a file. Line buffering keeps it
        // readable while the app runs.
        setvbuf(stdout, nil, _IOLBF, 0)
        #endif
        // The app is never napped.
        //
        // With the window closed the app is a UIElement process with no
        // visible windows, which is exactly what App Nap throttles and what
        // App Sleep suspends. A napped app stops announcing itself, so the
        // phone can no longer find the Mac and shows it as not reachable.
        // Measured live on 2026-12-19: with the window closed the app sent
        // zero bytes in 90 seconds, and the phone connected the moment the
        // window was opened. The activity is held for the life of the app;
        // it asks for user-initiated priority without keeping the Mac awake.
        // NSAppSleepDisabled in Info.plist.in is the second opt-out, against
        // the harder App Sleep suspension. See docs/research/platform.md.
        napActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "CKonnekt holds the only link to the phone and must keep announcing itself"
        )
        // The seasonal clock decides the theme by the Mac's local date and
        // APP_SEASON. Start it before the status item is made, so the first
        // icon is already the seasonal template.
        SeasonalStore.shared.start()
        // The menu bar icon is an AppKit status item, because it has to
        // take a file drop.
        MenuBarController.shared.install()
        // The Dock icon belongs to the window, not to the app.
        DockPresence.shared.install()
        // The seasonal Dock icon is composed at runtime and never touches
        // the bundle's icon files.
        SeasonalAppIcon.shared.install()
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.activate()
    }

    /// The app stays in the menu bar when its window is closed.
    ///
    /// The phone is still one click away then, so there is no reason to make
    /// the user open a window to reach it. The Dock icon goes away with the
    /// window and comes back with it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        // The session check writes its last report before the app takes its
        // parts away, so the report still says where the menu bar icon was.
        SessionCheck.shared.writeNow()
        DockPresence.shared.remove()
        MenuBarController.shared.remove()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives: ~/Library/Application Support/CKonnekt/CKonnekt.store
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    /// The folder the app keeps its data in.
    ///
    /// The folder holds the messages, the contacts, the notification text and
    /// the clipboard history, so it is readable only by the user. The
    /// credentials folder already worked that way; this is the same rule for
    /// the rest of the app's data.
    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "CKonnekt", directoryHint: .isDirectory)
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        FilePrivacy.makePrivateDirectory(at: directory)
        return directory.appending(path: "CKonnekt.store")
    }

    static func makeContainer() -> ModelContainer {
        do {
            let migration = try LegacyMigration.migrateIfNeeded()
            if migration.copiedSupportData || migration.copiedPreferences {
                DebugLog.write("[CKonnekt] migrated local data from the former app")
            }
        } catch {
            fatalError("Could not migrate local data to CKonnekt: \(error)")
        }

        let schema = Schema([
            Device.self,
            MessageThread.self,
            Message.self,
            MessageAttachment.self,
            PhoneNotification.self,
            NotificationApp.self,
            ClipboardEntry.self,
            Transfer.self,
            Contact.self,
            CallRecord.self,
        ])
        do {
            let storeURL = url
            let container = try ModelContainer(
                for: schema,
                configurations: ModelConfiguration(url: storeURL)
            )
            protectStore(at: storeURL)
            return container
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }

    /// Keeps the database readable only by the user.
    ///
    /// The database holds the messages, the contacts and the notification
    /// text. The folder is closed to other accounts, and the files in it are
    /// closed as well, so a file that is copied out of the folder does not
    /// carry its permissions with it.
    private static func protectStore(at storeURL: URL) {
        FilePrivacy.makePrivateDirectory(at: storeURL.deletingLastPathComponent())
        FilePrivacy.makePrivateFile(at: storeURL)
        for suffix in ["-wal", "-shm"] {
            FilePrivacy.makePrivateFile(
                at: URL(fileURLWithPath: storeURL.path + suffix)
            )
        }
    }
}
