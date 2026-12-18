import ApplicationServices

/// The macOS permission needed for synthetic pointer, keyboard, and media
/// key events.
@MainActor
enum MacAccessibility {
    /// True when the user has trusted CKonnekt in Accessibility settings.
    ///
    /// The network layer reads this from its own threads when a link comes
    /// up, so this check deliberately does not require the main actor.
    nonisolated static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// True after the automatic prompt has been shown.
    private static var askedForPermission = false

    /// Checks the permission and shows the system prompt once.
    ///
    /// The Settings button can call `request()` directly when the user asks
    /// for the prompt again. Remote-control packets use this quieter path so
    /// several requests do not stack up several prompts.
    static func ensureTrusted() -> Bool {
        if isTrusted { return true }
        if askedForPermission == false {
            askedForPermission = true
            _ = request()
        }
        return isTrusted
    }

    /// Shows the macOS Accessibility prompt.
    @discardableResult
    static func request() -> Bool {
        // The public constant for this key is imported as mutable global
        // state, which Swift 6 will not let the main actor read. Its value
        // is stable and documented by the Accessibility API.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
