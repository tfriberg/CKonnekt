import AppKit
import SwiftUI

/// The bundled seasonal vector art, loaded from the app's Resources folder.
/// The source files live in `Icon/Seasonal/` and `build.sh` copies every SVG
/// into `Contents/Resources`.
enum SeasonalArt {
    static func url(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "svg")
    }

    static func nsImage(_ name: String) -> NSImage? {
        guard let url = url(name) else { return nil }
        return NSImage(contentsOf: url)
    }

    static func image(_ name: String) -> Image? {
        nsImage(name).map { Image(nsImage: $0) }
    }
}

/// A fixed-size illustrated ornament. Decoration only: hidden from VoiceOver
/// and never takes clicks.
struct SeasonalArtImage: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Group {
            if let image = SeasonalArt.image(name) {
                image
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
