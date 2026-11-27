import AppKit
import CoreGraphics
import CKonnektKit

/// Turns KDE Connect remote pointer and keyboard packets into macOS events.
///
/// macOS only lets a trusted application create events that reach other
/// applications. The trust prompt is therefore shown when the phone first
/// asks for remote input, rather than when CKonnekt starts.
@MainActor
final class MacRemoteInput {
    enum Result {
        case handled
        case ignored
        case accessibilityRequired
    }

    /// True while the left mouse button is held down. A held button makes
    /// later pointer movement a drag instead of ordinary movement.
    private var leftButtonPressed = false

    /// Handles one remote input request.
    ///
    /// - Parameter keystrokesAllowed: Whether the phone may type. The KDE
    ///   Connect apps let the user turn the keyboard off and keep the
    ///   pointer, and this app does the same.
    func handle(_ request: RemoteInputRequest, keystrokesAllowed: Bool = true) -> Result {
        let hasPointerAction = request.singleClick
            || request.doubleClick
            || request.middleClick
            || request.rightClick
            || request.singleHold
            || request.singleRelease
            || request.scroll
        let hasMovement = request.deltaX != nil
            || request.deltaY != nil
            || request.absoluteX != nil
            || request.absoluteY != nil
        guard hasPointerAction || request.isKeyboardRequest || hasMovement else {
            return .ignored
        }

        guard MacAccessibility.ensureTrusted() else {
            return .accessibilityRequired
        }

        if request.singleClick {
            click(button: .left, clickState: 1)
            leftButtonPressed = false
        } else if request.doubleClick {
            click(button: .left, clickState: 1)
            click(button: .left, clickState: 2)
            leftButtonPressed = false
        } else if request.middleClick {
            click(button: .center, clickState: 1)
        } else if request.rightClick {
            click(button: .right, clickState: 1)
        } else if request.singleHold {
            mouseEvent(type: .leftMouseDown, button: .left, clickState: 1)
            leftButtonPressed = true
        } else if request.singleRelease {
            mouseEvent(type: .leftMouseUp, button: .left, clickState: 1)
            leftButtonPressed = false
        } else if request.scroll {
            scroll(horizontal: request.deltaX ?? 0, vertical: request.deltaY ?? 0)
        } else if request.isKeyboardRequest {
            // The keyboard can be turned off while the pointer stays on.
            guard keystrokesAllowed else { return .ignored }
            type(request)
        } else {
            movePointer(request)
        }
        return .handled
    }

    // MARK: - Pointer

    private func movePointer(_ request: RemoteInputRequest) {
        guard let current = CGEvent(source: nil)?.location,
              let destination = request.pointerDestination(from: RemotePointerPosition(
                x: Double(current.x),
                y: Double(current.y)
              ))
        else { return }

        let type: CGEventType = leftButtonPressed ? .leftMouseDragged : .mouseMoved
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: CGPoint(x: CGFloat(destination.x), y: CGFloat(destination.y)),
            mouseButton: .left
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func click(button: CGMouseButton, clickState: Int64) {
        let down: CGEventType
        let up: CGEventType
        switch button {
        case .left:
            down = .leftMouseDown
            up = .leftMouseUp
        case .right:
            down = .rightMouseDown
            up = .rightMouseUp
        default:
            down = .otherMouseDown
            up = .otherMouseUp
        }
        mouseEvent(type: down, button: button, clickState: clickState)
        mouseEvent(type: up, button: button, clickState: clickState)
    }

    private func mouseEvent(type: CGEventType, button: CGMouseButton, clickState: Int64) {
        guard let location = CGEvent(source: nil)?.location,
              let event = CGEvent(
                mouseEventSource: nil,
                mouseType: type,
                mouseCursorPosition: location,
                mouseButton: button
              )
        else { return }
        event.setIntegerValueField(.mouseEventClickState, value: clickState)
        event.post(tap: .cghidEventTap)
    }

    private func scroll(horizontal: Double, vertical: Double) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: scrollAmount(vertical),
            wheel2: scrollAmount(horizontal, inverted: true),
            wheel3: 0
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    /// Turns one network scroll value into the 32-bit number Quartz wants.
    ///
    /// The value comes from the network, so an extreme number must not trap
    /// while it is being converted.
    private func scrollAmount(_ value: Double, inverted: Bool = false) -> Int32 {
        guard value.isFinite else { return 0 }
        let whole = value < 0 ? value.rounded(.up) : value.rounded(.down)
        let bounded = min(max(whole, -2_147_483_648.0), 2_147_483_647.0)
        let signed = inverted ? -bounded : bounded
        return Int32(exactly: Int64(signed)) ?? 0
    }

    // MARK: - Keyboard

    private func type(_ request: RemoteInputRequest) {
        guard let delivery = request.keyboardDelivery else { return }
        switch delivery {
        case .text(let text):
            typeText(text)
        case .shortcut(let text, let modifiers):
            typeShortcut(text, modifiers: modifiers)
        case .specialKey(let specialKey, let modifiers):
            typeSpecialKey(specialKey, modifiers: modifiers)
        case .presentationFullscreen:
            // The stock Android Presenter sends F5 for Fullscreen. Keynote
            // and the other macOS presentation apps use Option-Command-P.
            typeShortcut("p", modifiers: KeyboardModifiers(option: true, command: true))
        }
    }

    /// The modifier state carried by a native key event.
    ///
    /// The state is carried by the key event itself. Posting separate
    /// synthetic modifier presses changes how AppKit matches shortcuts and
    /// can stop the shortcut from reaching the focused application.
    private func modifierFlags(for modifiers: KeyboardModifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.control { flags.insert(.maskControl) }
        if modifiers.option { flags.insert(.maskAlternate) }
        if modifiers.shift { flags.insert(.maskShift) }
        if modifiers.command { flags.insert(.maskCommand) }
        return flags
    }

    private func keyEvent(code: CGKeyCode, down: Bool, flags: CGEventFlags) {
        guard let event = CGEvent(
            keyboardEventSource: nil,
            virtualKey: code,
            keyDown: down
        ) else { return }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    /// Sends ordinary text as Unicode, one character at a time.
    ///
    /// Every character has a matching release. Without it, a Unicode key can
    /// remain logically pressed and the next remote character can be treated
    /// as part of the same key press.
    private func typeText(_ text: String) {
        for character in text {
            var characters = Array(String(character).utf16)
            guard !characters.isEmpty else { continue }
            guard let down = unicodeEvent(characters: &characters, down: true, flags: []) else {
                continue
            }
            down.post(tap: .cghidEventTap)

            var releaseCharacters = characters
            guard let up = unicodeEvent(characters: &releaseCharacters, down: false, flags: []) else {
                continue
            }
            up.post(tap: .cghidEventTap)
        }
    }

    /// Sends modified text as a native keyboard shortcut.
    ///
    /// A Unicode event can type the right character, but macOS applications
    /// only recognize a shortcut when the event has a native virtual key.
    private func typeShortcut(_ text: String, modifiers: KeyboardModifiers) {
        let baseFlags = modifierFlags(for: modifiers)
        for character in text {
            var flags = baseFlags
            if let key = MacKeyboardLayout.virtualKey(for: String(character)) {
                if key.requiresShift, modifiers.shift == false {
                    flags.insert(.maskShift)
                }
                keyEvent(code: key.code, down: true, flags: flags)
                keyEvent(code: key.code, down: false, flags: flags)
            } else {
                typeUnicodeFallback(String(character), flags: flags)
            }
        }
    }

    /// Sends one of KDE Connect's numbered special keys.
    private func typeSpecialKey(
        _ specialKey: RemoteInputSpecialKey,
        modifiers: KeyboardModifiers
    ) {
        guard let code = specialKey.macVirtualKeyCode else { return }
        var flags = modifierFlags(for: modifiers)

        // The phone's Home button sends the Command special key and also
        // sets the Command modifier. The special key is the modifier press,
        // so it must not be posted twice.
        if let modifier = specialKey.keyboardModifier {
            flags.remove(flag(for: modifier))
        }

        keyEvent(code: code, down: true, flags: flags)
        keyEvent(code: code, down: false, flags: flags)
    }

    private func flag(for modifier: KeyboardModifier) -> CGEventFlags {
        switch modifier {
        case .control: .maskControl
        case .option: .maskAlternate
        case .shift: .maskShift
        case .command: .maskCommand
        }
    }

    /// Uses Unicode for a modified character that has no native key.
    private func typeUnicodeFallback(_ text: String, flags: CGEventFlags) {
        for character in text {
            var characters = Array(String(character).utf16)
            guard !characters.isEmpty else { continue }
            guard let down = unicodeEvent(characters: &characters, down: true, flags: flags) else {
                continue
            }
            down.post(tap: .cghidEventTap)

            var releaseCharacters = characters
            guard let up = unicodeEvent(characters: &releaseCharacters, down: false, flags: flags) else {
                continue
            }
            up.post(tap: .cghidEventTap)
        }
    }

    private func unicodeEvent(
        characters: inout [UniChar],
        down: Bool,
        flags: CGEventFlags
    ) -> CGEvent? {
        guard let event = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0,
            keyDown: down
        ) else { return nil }
        event.flags = flags
        event.keyboardSetUnicodeString(
            stringLength: characters.count,
            unicodeString: &characters
        )
        return event
    }
}
