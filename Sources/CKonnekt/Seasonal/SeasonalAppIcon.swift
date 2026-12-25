import AppKit
import CKonnektKit

/// The app icon while the app is running.
///
/// Only `NSApp.applicationIconImage` is swapped, and only in memory. The
/// bundled `AppIcon.icns` / `Assets.car` on disk are never touched, so the
/// installed app bundle keeps the standard icon at all times.
///
/// AppKit keeps one icon image of its own and replaces its contents in place
/// whenever a new image is assigned, so the object `NSApp.applicationIconImage`
/// hands back is never a safe place to keep the standard icon. The standard
/// icon is therefore captured once as TIFF data, every icon handed to AppKit
/// is a fresh image, and the two states are told apart by their pixels.
@MainActor
final class SeasonalAppIcon {
    static let shared = SeasonalAppIcon()

    /// The standard icon as TIFF data, captured before the first swap.
    private var baseData: Data?
    private var cache: [SeasonalTheme: NSImage] = [:]
    private var observer: NSObjectProtocol?

    /// The theme currently drawn over the base icon, or nil for the standard icon.
    private(set) var appliedTheme: SeasonalTheme?

    private init() {}

    var isInstalled: Bool { baseData != nil }
    var baseIconSize: NSSize? { baseIcon?.size }
    var usesSeasonalIcon: Bool { appliedTheme != nil }

    /// A fresh standard icon decoded from the captured data.
    private var baseIcon: NSImage? {
        baseData.flatMap(NSImage.init(data:))
    }

    /// True when the Dock is showing the standard icon again.
    var showsBaseIcon: Bool {
        appliedTheme == nil && Self.samePixels(NSApp.applicationIconImage, baseIcon)
    }

    /// True when the Dock is showing the composed seasonal image for its theme.
    var showsComposedIcon: Bool {
        guard let appliedTheme, cache[appliedTheme] != nil else { return false }
        return Self.samePixels(NSApp.applicationIconImage, baseIcon) == false
    }

    /// Saves the standard icon and follows theme changes for the rest of the run.
    func install() {
        if baseData == nil {
            let icon = NSApp.applicationIconImage ?? NSImage(named: NSImage.applicationIconName)
            baseData = icon?.tiffRepresentation
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: .seasonalThemeDidChange, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.apply(theme: SeasonalStore.shared.theme)
                }
            }
        }
        apply(theme: SeasonalStore.shared.theme)
    }

    /// Reapplies the current theme, e.g. after the activation policy changed.
    func applyCurrentTheme() {
        apply(theme: SeasonalStore.shared.theme)
    }

    func apply(theme: SeasonalTheme?) {
        guard let baseData else { return }
        if let theme, let composed = image(for: theme, baseData: baseData) {
            NSApp.applicationIconImage = composed
            appliedTheme = theme
        } else {
            NSApp.applicationIconImage = baseIcon
            appliedTheme = nil
        }
    }

    private func image(for theme: SeasonalTheme, baseData: Data) -> NSImage? {
        if let cached = cache[theme] { return cached }
        guard let base = NSImage(data: baseData),
              let overlay = SeasonalArt.nsImage("appicon_\(theme.rawValue)"),
              let composed = Self.composite(base: base, overlay: overlay) else { return nil }
        cache[theme] = composed
        return composed
    }

    /// Draws the seasonal overlay over the standard icon, clipped to the
    /// icon's own alpha so the rounded shape is kept.
    static func composite(base: NSImage, overlay: NSImage) -> NSImage? {
        let width = max(base.size.width, 1024)
        let height = max(base.size.height, 1024)
        let size = NSSize(width: width, height: height)
        let composed = NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
            overlay.draw(in: rect, from: .zero, operation: .sourceAtop, fraction: 1)
            return true
        }
        return composed
    }

    /// The same picture drawn into one small bitmap, so formats and metadata
    /// cannot flatter the comparison.
    private static func samePixels(_ a: NSImage?, _ b: NSImage?) -> Bool {
        guard let a, let b else { return false }
        return rasterized(a) == rasterized(b)
    }

    private static func rasterized(_ image: NSImage, side: Int = 64) -> Data? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        bitmap.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(
            in: NSRect(x: 0, y: 0, width: side, height: side),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.tiffRepresentation
    }
}
