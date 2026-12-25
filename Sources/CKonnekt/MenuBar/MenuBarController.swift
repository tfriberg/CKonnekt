import AppKit
import CKonnektKit

/// What the menu bar shows.
///
/// The menu is built when it opens, so the values are always the ones of
/// that moment.
struct MenuSnapshot {
    /// The paired devices, each with the commands that act on it.
    var devices: [MenuDevice] = []
    /// How many discovered devices are not paired.
    var discoveredDeviceCount: Int = 0
    /// Whether the Mac clipboard has something to send.
    var clipboardHasContent: Bool = false
}

/// One device in the menu bar.
///
/// The commands in a device's menu act on that device. The device travels
/// with every one of them, so a command can never land on another device by
/// accident.
struct MenuDevice {
    /// The device id.
    var id: String
    /// The name of the device.
    var name: String
    /// The state of the device in one word.
    var status: String
    /// The battery level in percent, or nil when the device has not said.
    var batteryPercent: Int?
    /// Whether the device is charging.
    var isCharging: Bool
    /// Whether this device is the one the app sends new work to.
    var isSelected: Bool
    /// Whether the device is connected now.
    var isConnected: Bool
    /// Whether the device has a ringer at all.
    ///
    /// A computer has none, so the menu does not offer to locate it. A menu
    /// that shows a command the device cannot carry out is a menu that
    /// asks the user to try something that cannot work.
    var hasRinger: Bool
    /// Whether the device can be located right now.
    var canLocate: Bool
    /// Whether the Mac clipboard can be sent to it now.
    var canSendClipboard: Bool
    /// Whether the device is offline and can be tried again.
    var canReconnect: Bool

    /// The battery line, as the menu shows it.
    var batteryLine: String {
        guard let batteryPercent else { return "Battery: unknown" }
        return isCharging
            ? "Battery: \(batteryPercent)% (Charging)"
            : "Battery: \(batteryPercent)%"
    }
}

/// The menu bar item.
///
/// The menu is an AppKit menu rather than a SwiftUI menu bar extra, because
/// the icon has to take a file drop, and a SwiftUI extra cannot.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    /// The one menu bar item the app has.
    static let shared = MenuBarController()

    private var statusItem: NSStatusItem?
    private var menuBarImage: NSImage?
    private var seasonalObserver: NSObjectProtocol?
    private let dropView = StatusItemDropView()

    /// The SVG that the menu bar icon is made from.
    private enum MenuBarIcon {
        static let resourceName = "menubar_icon"
        static let displaySize = NSSize(width: 18.0, height: 18.0) // grid: ok standard AppKit menu bar icon size

        /// The bundled resource for a theme, or nil for the standard leaf.
        static func resourceName(for theme: SeasonalTheme?) -> String {
            guard let theme else { return resourceName }
            return "menubar_\(theme.rawValue)"
        }

        /// Loads the template icon for a theme. If a seasonal SVG is missing,
        /// the standard leaf is used so the item is never empty.
        static func load(theme: SeasonalTheme?) -> (image: NSImage, resource: String)? {
            let wanted = resourceName(for: theme)
            if let image = loadResource(wanted) {
                return (image, wanted)
            }
            if wanted != resourceName, let image = loadResource(resourceName) {
                return (image, resourceName)
            }
            return nil
        }

        private static func loadResource(_ name: String) -> NSImage? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "svg"),
                  let image = NSImage(contentsOf: url)
            else { return nil }
            image.size = displaySize
            image.isTemplate = true
            image.accessibilityDescription = "CKonnekt"
            return image
        }
    }

    /// The resource name of the icon currently on the item, for self-tests.
    private(set) var menuBarIconResource: String?

    /// The theme of the icon currently on the item, or nil for the standard one.
    var menuBarIconTheme: SeasonalTheme? {
        guard let menuBarIconResource else { return nil }
        return SeasonalTheme.allCases.first { menuBarIconResource == "menubar_\($0.rawValue)" }
    }

    /// True when the bundled SVG is the image AppKit is styling for the
    /// current menu bar appearance.
    var statusItemUsesBundledTemplateImage: Bool {
        guard let currentImage = statusItem?.button?.image,
              let menuBarImage
        else { return false }
        return currentImage === menuBarImage && currentImage.isTemplate
    }

    /// The button of the menu bar item.
    ///
    /// The snapshot mode clicks it, so the menu can be seen as a person sees
    /// it.
    var statusItemButton: NSStatusBarButton? {
        statusItem?.button
    }

    /// The name macOS knows the menu bar item by.
    ///
    /// macOS keeps the place the user dragged the icon to under this name,
    /// so the icon comes back in the same place after a restart.
    var statusItemAutosaveName: String? {
        statusItem?.autosaveName
    }

    /// True when the icon has a real size, so it can be seen and clicked.
    var statusItemHasASize: Bool {
        guard let frame = statusItem?.button?.window?.frame else { return false }
        return frame.width > 0 && frame.height > 0
    }

    /// True when the view that takes a file drop sits on the menu bar icon.
    ///
    /// The drop travels with the icon, wherever macOS puts it.
    var dropTargetSitsOnTheButton: Bool {
        guard let button = statusItem?.button else { return false }
        return button.subviews.contains(dropView)
    }

    /// Where macOS keeps the place of the menu bar item.
    ///
    /// The item is given a name of its own. macOS then writes the place the
    /// user dragged the icon to under that name, and puts the icon back
    /// there after a restart. Without a name macOS calls the first item
    /// `Item-0`, which depends on the order the items were made in.
    private enum RememberedPlace {
        /// The name of CKonnekt's own item.
        static let name = "CKonnekt"

        /// The key macOS uses for the place of an item with no name.
        static let unnamedKey = "NSStatusItem Preferred Position Item-0"

        /// The key macOS uses for the place of CKonnekt's own item.
        static var namedKey: String { "NSStatusItem Preferred Position \(name)" }

        /// Carries the place macOS remembered over to the named item.
        ///
        /// The item used to have no name, so macOS wrote the place the user
        /// dragged the icon to under `Item-0`. The icon keeps that place.
        /// Nothing is calculated here: the number is macOS's own, carried
        /// from one key to another so the icon does not move.
        static func carryOver(in defaults: UserDefaults = .standard) {
            guard defaults.object(forKey: namedKey) == nil,
                  let remembered = defaults.object(forKey: unnamedKey) as? Int,
                  remembered > 0
            else { return }
            defaults.set(remembered, forKey: namedKey)
        }
    }

    /// Carries the place macOS remembered for the menu bar icon over to the
    /// named item.
    ///
    /// The item used to have no name, so macOS wrote the place the user
    /// dragged the icon to under `Item-0`. The icon keeps that place.
    static func carryOverRememberedPlace(in defaults: UserDefaults = .standard) {
        RememberedPlace.carryOver(in: defaults)
    }

    /// True when the icon sits on one of the screens.
    ///
    /// macOS decides where the icon goes. This only says whether it landed
    /// where a person can see it.
    static func isOnScreen(_ button: NSStatusBarButton?) -> Bool {
        guard let frame = button?.window?.frame, frame.width > 0, frame.height > 0 else {
            return false
        }
        return NSScreen.screens.contains { screen in
            screen.frame.contains(NSPoint(x: frame.midX, y: frame.midY))
        }
    }

    /// Puts the icon in the menu bar.
    func install() {
        guard statusItem == nil else { return }
        guard let icon = MenuBarIcon.load(theme: SeasonalStore.shared.theme) else {
            DebugLog.write("[CKonnekt] error: the bundled menu bar icon is missing")
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // macOS decides where the icon sits. The item is given a name of its
        // own, so macOS can remember the place the user dragged it to, and
        // the place macOS remembered for the unnamed item is carried over,
        // so the icon stays where the user put it.
        MenuBarController.carryOverRememberedPlace()
        item.autosaveName = RememberedPlace.name
        statusItem = item

        // The status item button owns the image. AppKit then treats it as a
        // template and chooses the right menu bar foreground color for the
        // current appearance, just as it does for other status items.
        menuBarImage = icon.image
        menuBarIconResource = icon.resource
        item.button?.image = icon.image
        item.button?.imagePosition = .imageOnly
        item.button?.toolTip = "CKonnekt"

        let view = dropView
        view.translatesAutoresizingMaskIntoConstraints = false
        item.button?.addSubview(view)
        if let button = item.button {
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                view.topAnchor.constraint(equalTo: button.topAnchor),
                view.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            ])
        }
        view.onDrop = { files in MenuState.shared.sendFiles(files) }
        view.onRefused = { message in DropAlert.show(message) }

        if seasonalObserver == nil {
            seasonalObserver = NotificationCenter.default.addObserver(
                forName: .seasonalThemeDidChange, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSeasonalIcon() }
            }
        }

        DebugLog.write(
            "[CKonnekt] the menu bar icon: window \(item.button?.window?.frame ?? .zero) "
                + "button \(item.button?.frame ?? .zero) "
                + "on screen \(MenuBarController.isOnScreen(item.button)) "
                + "name \(item.autosaveName ?? "none")"
        )

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Swaps the template image when the seasonal theme changes, keeping the
    /// item's place, menu, drop target and template styling untouched.
    func refreshSeasonalIcon() {
        guard let item = statusItem,
              let icon = MenuBarIcon.load(theme: SeasonalStore.shared.theme) else { return }
        menuBarImage = icon.image
        menuBarIconResource = icon.resource
        item.button?.image = icon.image
    }

    /// Takes the icon out of the menu bar.
    func remove() {
        guard let item = statusItem else { return }
        if let seasonalObserver {
            NotificationCenter.default.removeObserver(seasonalObserver)
            self.seasonalObserver = nil
        }
        NSStatusBar.system.removeStatusItem(item)
        statusItem = nil
    }

    /// Builds the menu when it is about to open.
    ///
    /// The menu is shaped like KDE Connect's: the app opens, every paired
    /// device has a menu of its own with the commands that act on it, and
    /// the app quits.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let snapshot = MenuState.shared.snapshot()

        let open = NSMenuItem(title: "Open CKonnekt", action: #selector(openWindow), keyEquivalent: "")
        open.target = self
        open.toolTip = "Bring the CKonnekt window forward"
        menu.addItem(open)

        menu.addItem(.separator())

        // Pairing is a command of the app. It has no shortcut here, because
        // the menu bar item has none at all.
        let pair = NSMenuItem(title: "Pair Device…", action: #selector(pairDevice), keyEquivalent: "")
        pair.target = self
        pair.toolTip = "Look for another device to pair with this Mac"
        menu.addItem(pair)

        menu.addItem(.separator())
        if snapshot.devices.isEmpty {
            menu.addItem(disabledItem("No paired device"))
        } else {
            for device in snapshot.devices {
                menu.addItem(deviceItem(device))
            }
        }
        if snapshot.discoveredDeviceCount > 0 {
            let noun = snapshot.discoveredDeviceCount == 1 ? "device" : "devices"
            menu.addItem(disabledItem("\(snapshot.discoveredDeviceCount) unpaired \(noun) found"))
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit CKonnekt", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
    }

    /// The menu of one device, with the commands that act on it.
    ///
    /// The commands are the ones the device can carry out. A computer has no
    /// ringer, so it is not rung. A device that is not connected cannot
    /// take the clipboard or files yet, so those commands are greyed.
    ///
    /// There are no keyboard shortcuts here. The menu lists every paired
    /// device, so a shortcut would have no single device to act on. The
    /// shortcuts live in the app's own Device menu, where the device is
    /// named.
    private func deviceItem(_ device: MenuDevice) -> NSMenuItem {
        let item = NSMenuItem(title: device.name, action: nil, keyEquivalent: "")
        if device.isSelected { item.state = .on }

        let submenu = NSMenu()
        submenu.addItem(disabledItem(device.batteryLine))
        submenu.addItem(disabledItem(device.status))
        submenu.addItem(.separator())

        if device.isSelected == false {
            let use = NSMenuItem(title: "Use", action: #selector(useDevice(_:)), keyEquivalent: "")
            use.target = self
            use.representedObject = device
            use.toolTip = "Make \(device.name) the device that receives new clipboard sends, messages, and file transfers"
            submenu.addItem(use)
            submenu.addItem(.separator())
        }

        let clipboard = NSMenuItem(title: "Send Clipboard", action: #selector(sendClipboard(_:)), keyEquivalent: "")
        clipboard.target = self
        clipboard.representedObject = device
        clipboard.isEnabled = device.canSendClipboard
        if device.canSendClipboard {
            clipboard.toolTip = "Send what is on the Mac clipboard to \(device.name), so you can paste it there"
        } else if device.isConnected == false {
            clipboard.toolTip = "\(device.name) is not connected"
        } else {
            clipboard.toolTip = "The clipboard is empty"
        }
        submenu.addItem(clipboard)

        // A device with no ringer has nothing to ring, so the command is
        // not in its menu at all.
        if device.hasRinger {
            let locate = NSMenuItem(title: "Locate", action: #selector(locateDevice(_:)), keyEquivalent: "")
            locate.target = self
            locate.representedObject = device
            locate.isEnabled = device.canLocate
            if device.canLocate {
                locate.toolTip = "Make \(device.name) ring, so you can find it in the room"
            } else {
                locate.toolTip = "\(device.name) is not connected"
            }
            submenu.addItem(locate)
        }

        // A ping is for every device, phone or not, and it only needs the
        // device to be there.
        let ping = NSMenuItem(title: "Ping", action: #selector(pingDevice(_:)), keyEquivalent: "")
        ping.target = self
        ping.representedObject = device
        ping.isEnabled = device.isConnected
        if device.isConnected {
            ping.toolTip = "Tell the person holding \(device.name) that the Mac is there"
        } else {
            ping.toolTip = "\(device.name) is not connected"
        }
        submenu.addItem(ping)

        // Reconnect is for a device that is offline. The item stays in
        // every device's menu, like Locate, and is greyed out while the
        // device is not offline.
        let reconnect = NSMenuItem(title: "Reconnect", action: #selector(reconnectDevice(_:)), keyEquivalent: "")
        reconnect.target = self
        reconnect.representedObject = device
        reconnect.isEnabled = device.canReconnect
        if device.canReconnect {
            reconnect.toolTip = "Try \(device.name) again now. The Mac does not keep trying a device it cannot reach."
        } else {
            reconnect.toolTip = "\(device.name) is not offline"
        }
        submenu.addItem(reconnect)

        let files = NSMenuItem(title: "Send Files…", action: #selector(sendFiles(_:)), keyEquivalent: "")
        files.target = self
        files.representedObject = device
        files.isEnabled = device.isConnected
        files.toolTip = "Choose files and send them to \(device.name)"
        submenu.addItem(files)

        let messages = NSMenuItem(title: "SMS Messages…", action: #selector(sendMessages(_:)), keyEquivalent: "")
        messages.target = self
        messages.representedObject = device
        messages.isEnabled = device.isConnected
        messages.toolTip = "Write a text from \(device.name)"
        submenu.addItem(messages)

        item.submenu = submenu
        return item
    }

    /// Brings the window forward.
    @objc private func openWindow() {
        MenuState.shared.openWindow()
    }

    /// Looks for another device to pair with this Mac.
    @objc private func pairDevice() {
        MenuState.shared.pairDevice()
    }

    /// Quits the app.
    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    /// Sends the clipboard to one device.
    @objc private func sendClipboard(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        MenuState.shared.sendClipboardTo(device.id)
    }

    /// Locates one device.
    @objc private func locateDevice(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        MenuState.shared.locateDevice(device.id)
    }

    /// Pings one device.
    @objc private func pingDevice(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        MenuState.shared.pingDevice(device.id)
    }

    /// Tries one device again now.
    @objc private func reconnectDevice(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        MenuState.shared.reconnectDevice(device.id)
    }

    /// Lets the user choose files, and sends them to one device.
    @objc private func sendFiles(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Choose files to send to \(device.name)"
        panel.prompt = "Send"
        guard panel.runModal() == .OK else { return }
        MenuState.shared.sendFilesTo(device.id, panel.urls)
    }

    /// Starts a new text from one device.
    @objc private func sendMessages(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        MenuState.shared.openMessages(device.id)
    }

    /// Makes one device the target for new work.
    @objc private func useDevice(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MenuDevice else { return }
        MenuState.shared.useDevice(device.id)
    }

    /// A line of text that cannot be chosen.
    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
