import AppKit
import CKonnektKit

/// What the menu bar shows.
///
/// The menu is built when it opens, so the values are always the ones of
/// that moment.
struct MenuSnapshot {
    /// The name of the device, when there is one.
    var deviceName: String = ""
    /// The device's state and battery in one line.
    var deviceSummary: String = ""
    /// Whether a paired device is selected as the target.
    var hasDevice: Bool = false
    /// How many devices are paired.
    var pairedDeviceCount: Int = 0
    /// How many discovered devices are not paired.
    var discoveredDeviceCount: Int = 0
    /// Whether the selected target is connected now.
    var isTargetConnected: Bool = false
    /// Whether the Mac clipboard has something to send.
    var clipboardHasContent: Bool = false
    /// Whether Send Clipboard can work right now.
    var canSendClipboard: Bool = false

    /// The title that names the exact clipboard target.
    var clipboardActionTitle: String {
        hasDevice ? "Send Clipboard to \(deviceName)" : "Send Clipboard"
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
    private let dropView = StatusItemDropView()

    /// The SVG that the menu bar icon is made from.
    private enum MenuBarIcon {
        static let resourceName = "menubar_icon"
        static let displaySize = NSSize(width: 18.0, height: 18.0) // grid: ok standard AppKit menu bar icon size

        static func load() -> NSImage? {
            guard let url = Bundle.main.url(forResource: resourceName, withExtension: "svg"),
                  let image = NSImage(contentsOf: url)
            else { return nil }
            image.size = displaySize
            image.isTemplate = true
            image.accessibilityDescription = "CKonnekt"
            return image
        }
    }

    /// True when the bundled SVG is the image AppKit is styling for the
    /// current menu bar appearance.
    var statusItemUsesBundledTemplateImage: Bool {
        guard let currentImage = statusItem?.button?.image,
              let menuBarImage
        else { return false }
        return currentImage === menuBarImage && currentImage.isTemplate
    }

    /// Puts the icon in the menu bar.
    func install() {
        guard statusItem == nil else { return }
        guard let icon = MenuBarIcon.load() else {
            DebugLog.write("[CKonnekt] error: the bundled menu bar icon is missing")
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item

        // The status item button owns the image. AppKit then treats it as a
        // template and chooses the right menu bar foreground color for the
        // current appearance, just as it does for other status items.
        menuBarImage = icon
        item.button?.image = icon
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
        view.onRefused = { message in MenuBarController.show(message) }

        DebugLog.write(
            "[CKonnekt] the menu bar icon: window \(item.button?.window?.frame ?? .zero) "
                + "button \(item.button?.frame ?? .zero)"
        )

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Takes the icon out of the menu bar.
    func remove() {
        guard let item = statusItem else { return }
        NSStatusBar.system.removeStatusItem(item)
        statusItem = nil
    }

    /// Builds the menu when it is about to open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let snapshot = MenuState.shared.snapshot()

        if snapshot.hasDevice {
            menu.addItem(disabledItem(snapshot.deviceName))
            menu.addItem(disabledItem(snapshot.deviceSummary))
        } else {
            menu.addItem(disabledItem("No paired device"))
        }
        if snapshot.pairedDeviceCount > 1 {
            menu.addItem(disabledItem("\(snapshot.pairedDeviceCount) paired devices"))
        }
        if snapshot.discoveredDeviceCount > 0 {
            let noun = snapshot.discoveredDeviceCount == 1 ? "device" : "devices"
            menu.addItem(disabledItem("\(snapshot.discoveredDeviceCount) unpaired \(noun) found"))
        }
        menu.addItem(.separator())

        let send = NSMenuItem(
            title: snapshot.clipboardActionTitle,
            action: #selector(sendClipboard),
            keyEquivalent: ""
        )
        send.target = self
        send.isEnabled = snapshot.canSendClipboard
        if snapshot.canSendClipboard {
            send.toolTip = "Send what is on the Mac clipboard to \(snapshot.deviceName), so you can paste it there"
        } else if snapshot.hasDevice == false {
            send.toolTip = "No paired device is selected"
        } else if snapshot.isTargetConnected == false {
            send.toolTip = "The selected device is not connected"
        } else {
            send.toolTip = "The clipboard is empty"
        }
        menu.addItem(send)

        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open CKonnekt", action: #selector(openWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
    }

    /// Sends the clipboard to the phone.
    @objc private func sendClipboard() {
        MenuState.shared.sendClipboard()
    }

    /// Brings the window forward.
    @objc private func openWindow() {
        MenuState.shared.openWindow()
    }

    /// A line of text that cannot be chosen.
    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// Says something to the user, when a drop is refused.
    private static func show(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Too many files"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
