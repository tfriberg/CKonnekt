import AppKit

/// Keeps the Dock icon in step with the app's window.
///
/// The app is a normal Mac app while its window is open: it has a Dock icon
/// and its own menus, which is what Bounce does and what the menu bar only
/// KDE Connect build does not. When the window is closed the app stays in the
/// menu bar, where the phone is still one click away, and the Dock icon goes
/// away with the window.
///
/// The icon is put back as soon as a window is there again, so the app never
/// looks like a different app than the one the user last used.
@MainActor
final class DockPresence {
    /// The one the app uses.
    static let shared = DockPresence()

    /// The observers that tell the app when a window came or went.
    private var observers: [NSObjectProtocol] = []

    /// Whether the app should have a Dock icon.
    ///
    /// The decision is a plain function of the windows, so it can be checked
    /// without a screen.
    static func shouldShowDockIcon(visibleWindowCount: Int) -> Bool {
        visibleWindowCount > 0
    }

    /// Starts watching the windows.
    func install() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            },
            center.addObserver(
                forName: NSWindow.willCloseNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let closing = note.object as? NSWindow
                MainActor.assumeIsolated { self?.update(without: closing) }
            },
        ]
        update()
    }

    /// Stops watching the windows.
    func remove() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }

    /// Puts the Dock icon where the windows say it belongs.
    ///
    /// The app is a regular app with a Dock icon while a window is open, and
    /// an accessory app without one while none is.
    ///
    /// The window that is closing is left out of the count, because it is
    /// still on screen when the notification arrives.
    func update(without closing: NSWindow? = nil) {
        let count = NSApp.windows.filter { window in
            window !== closing && window.isVisible && window.canBecomeMain
        }.count
        let wanted: NSApplication.ActivationPolicy = Self.shouldShowDockIcon(visibleWindowCount: count)
            ? .regular
            : .accessory
        // Setting the policy starts the app over in the Dock and the menu
        // bar, so it is only done when the answer has changed.
        guard NSApp.activationPolicy() != wanted else { return }
        NSApp.setActivationPolicy(wanted)
        SeasonalAppIcon.shared.applyCurrentTheme()
    }
}
