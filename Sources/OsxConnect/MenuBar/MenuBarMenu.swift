import AppKit
import SwiftUI

/// The menu bar dropdown.
///
/// It shows the phone and its battery, sends the clipboard, and opens the
/// window. The window stays the place where things are read; the menu is for
/// the one action people want without looking for the window.
struct MenuBarMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let device = model.primaryDevice {
            Text(device.name)
            Text(summary(for: device))
            Divider()
        } else {
            Text("No phone connected")
            Divider()
        }
        Button("Send Clipboard Now") {
            model.sendClipboardNow()
        }
        .disabled(model.canSendClipboard == false)
        .help(model.canSendClipboard ? "Send what is on the Mac clipboard" : "The clipboard is empty")
        Divider()
        Button("Open OsxConnect") {
            openWindow(id: "main")
            NSApp.activate()
        }
    }

    /// The phone's state and battery in one line, since a menu has no room
    /// for a pill.
    private func summary(for device: LiveDevice) -> String {
        var parts: [String] = []
        switch device.status {
        case .connected: parts.append("Connected")
        case .connecting, .discovered: parts.append("Connecting…")
        case .offline: parts.append("Offline")
        }
        if let percent = device.batteryPercent {
            parts.append(device.isCharging == true ? "Charging \(percent)%" : "\(percent)%")
        } else {
            parts.append("Battery unknown")
        }
        return parts.joined(separator: " · ")
    }
}
