import AppKit
import Foundation

/// What is on the Mac clipboard right now.
///
/// The Clipboard page shows it, so the user can see what is waiting to be
/// pasted on the phone before sending it.
struct ClipboardNow: Equatable {
    /// The text on the clipboard, when there is text.
    var text: String = ""
    /// The picture on the clipboard, when there is one.
    var image: Data?

    var hasText: Bool { text.isEmpty == false }
    var hasImage: Bool { image != nil }
    var isEmpty: Bool { hasText == false && hasImage == false }

    /// What the pasteboard holds, as the app sees it.
    static func read(_ pasteboard: NSPasteboard) -> ClipboardNow {
        ClipboardNow(
            text: pasteboard.string(forType: .string) ?? "",
            image: ClipboardImage.pngData(from: pasteboard)
        )
    }
}
