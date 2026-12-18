import AppKit
import CoreGraphics
import CKonnektKit

/// Sends the macOS media keys that control the current media player.
@MainActor
final class MacMultimediaController {
    /// What happened when the phone asked for a media action.
    enum Result {
        case performed
        case unsupported
        case accessibilityRequired
    }

    /// The media key numbers from IOKit's HID event map.
    private enum MediaKey: Int {
        case play = 16
        case next = 17
        case previous = 18
    }

    /// Carries out one command from the phone.
    @discardableResult
    func perform(_ action: MultimediaControlAction) -> Result {
        let key: MediaKey
        switch action {
        case .play, .pause, .playPause:
            key = .play
        case .next:
            key = .next
        case .previous:
            key = .previous
        case .fastForward, .rewind, .stop:
            return .unsupported
        }

        guard MacAccessibility.ensureTrusted() else {
            return .accessibilityRequired
        }

        send(key)
        return .performed
    }

    /// The media keys are system-defined HID events. macOS gives them the
    /// same shape whether they came from a keyboard or another program.
    private func send(_ key: MediaKey) {
        for isDown in [true, false] {
            let flags: UInt = isDown ? 0xa00 : 0xb00
            guard let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: flags),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: (key.rawValue << 16) | Int(flags),
                data2: -1
            ) else { continue }
            event.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
