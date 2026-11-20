import AppKit
import SwiftData
import SwiftUI

// OsxConnect
//   OsxConnect                      the app
//   APP_STORE=<file> OsxConnect     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> OsxConnect   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 OsxConnect           fill an empty /tmp store with sample items (tools/snap.sh)
//   OsxConnect --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> OsxConnect      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 OsxConnect           draw the 8 pt grid and the layout probes over the window

@main
struct OsxConnectApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())
    @ObservedObject private var menu = MenuState.shared

    var body: some Scene {
        Window("OsxConnect", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 760, minHeight: 480)
        }
        .modelContainer(model.container)
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandMenu("Phone") {
                Button("Find Phone") { model.showFindPhone() }
                    .keyboardShortcut("f")
                Divider()
                Button("Ring Phone") { ringThePhone() }
                    .disabled(menu.canRing)
                    .help("Make the phone ring, so you can find it")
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

        // The one action worth reaching without the window.
        MenuBarExtra("OsxConnect", systemImage: "iphone.gen3") {
            MenuBarMenu()
                .environment(model)
        }
        .menuBarExtraStyle(.menu)
    }

    /// Makes the paired phone ring.
    private func ringThePhone() {
        guard let deviceId = menu.pairedDeviceId else { return }
        model.ring(deviceId: deviceId)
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
    /// Whether there is a phone to ring.
    @Published private(set) var canRing = false

    func update(paired: LiveDevice?) {
        let id = paired?.id
        if pairedDeviceId != id { pairedDeviceId = id }
        if canRing != (paired != nil) { canRing = paired != nil }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Started from a terminal, the log is a file. Line buffering keeps it
        // readable while the app runs.
        setvbuf(stdout, nil, _IOLBF, 0)
        #endif
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives: ~/Library/Application Support/OsxConnect/OsxConnect.store
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "OsxConnect", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "OsxConnect.store")
    }

    static func makeContainer() -> ModelContainer {
        let schema = Schema([
            Device.self,
            MessageThread.self,
            Message.self,
            PhoneNotification.self,
            NotificationApp.self,
            ClipboardEntry.self,
            Transfer.self,
        ])
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }
}
