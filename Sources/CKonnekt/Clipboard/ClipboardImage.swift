import AppKit
import Foundation

/// The image on the Mac clipboard.
///
/// The clipboard keeps images in several shapes, so they are read into one
/// shape: a PNG, which is what the phone can show and what the protocol
/// sends.
enum ClipboardImage {
    /// The PNG bytes of the image on the pasteboard, when there is one.
    ///
    /// A pasteboard that holds a TIFF picture, which is what a screenshot
    /// from another app often is, is converted to a PNG.
    static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let data = pasteboard.data(forType: .png) { return data }
        guard let tiff = pasteboard.data(forType: .tiff) else { return nil }
        guard let image = NSImage(data: tiff),
              let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData)
        else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    /// True when the pasteboard holds an image.
    static func hasImage(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.data(forType: .png) != nil || pasteboard.data(forType: .tiff) != nil
    }

    /// The name the image gets on the phone.
    ///
    /// The clipboard has no name of its own, so the time of the copy is used.
    static func filename(now: Date = .now) -> String {
        "clipboard-\(Int(now.timeIntervalSince1970 * 1000)).png"
    }
}
