import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Finds the native macOS key for a character on the user's current
/// keyboard layout.
///
/// Modified remote keys need native virtual-key events. A Unicode event can
/// put the right character in a text field, but macOS applications do not
/// recognize it as a keyboard shortcut.
struct MacKeyboardLayout {
    /// A native key and any shift state needed to produce its character.
    struct VirtualKey: Equatable {
        let code: CGKeyCode
        let requiresShift: Bool
    }

    /// Finds the key that produces one character on the current layout.
    static func virtualKey(for character: String) -> VirtualKey? {
        guard character.unicodeScalars.count == 1 else { return nil }
        guard let data = layoutData() else { return nil }

        return data.withUnsafeBytes { rawBuffer in
            guard let layout = rawBuffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return nil
            }

            // Most characters are produced directly by one key.
            for code in 0..<128 {
                guard translate(layout, keyCode: code, shifted: false) == character else {
                    continue
                }
                return VirtualKey(code: CGKeyCode(code), requiresShift: false)
            }

            // These keys exist on every Mac keyboard. They are a reliable
            // fallback for layouts where the main key needs Shift for a plus
            // or minus sign.
            if let code = dedicatedKey(for: character) {
                return VirtualKey(code: code, requiresShift: false)
            }

            // Uppercase letters and other shifted characters use the same
            // physical key as their unshifted form.
            for code in 0..<128 {
                guard translate(layout, keyCode: code, shifted: true) == character else {
                    continue
                }
                return VirtualKey(code: CGKeyCode(code), requiresShift: true)
            }
            return nil
        }
    }

    /// The current layout, with an ASCII-capable layout as a fallback.
    private static func layoutData() -> Data? {
        let current = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        if let data = unicodeLayoutData(from: current) {
            return data
        }

        let ascii = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        return unicodeLayoutData(from: ascii)
    }

    private static func unicodeLayoutData(from source: TISInputSource) -> Data? {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
    }

    /// The numeric-keypad equivalents that are stable across layouts.
    private static func dedicatedKey(for character: String) -> CGKeyCode? {
        switch character {
        case "+": 69
        case "-": 78
        case "=": 81
        default: nil
        }
    }

    /// Translates one physical key using the current keyboard layout.
    private static func translate(
        _ layout: UnsafePointer<UCKeyboardLayout>,
        keyCode: Int,
        shifted: Bool
    ) -> String? {
        var deadKeyState: UInt32 = 0
        var characters = [UniChar](repeating: 0, count: 16)
        var actualLength = 0
        let modifierState: UInt32 = shifted ? UInt32(shiftKey) : 0

        let status = UCKeyTranslate(
            layout,
            UInt16(keyCode),
            UInt16(kUCKeyActionDisplay),
            modifierState,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            characters.count,
            &actualLength,
            &characters
        )
        guard status == noErr, actualLength > 0 else { return nil }
        return String(decoding: characters[..<actualLength], as: UTF16.self)
    }
}
