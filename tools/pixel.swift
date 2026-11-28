import AppKit
import Foundation

// Prints the colors in a part of a picture, and the contrast between the
// text and the paper behind it.
//
// Called by tools/pixel.sh: swift tools/pixel.swift <image> [x y w h]
//
// Why this exists: the provider accepts at most 8 images in one prompt, and
// reading a screenshot into the model is what has stopped work over and
// over. This measures a picture without reading it, so a contrast decision
// can be made from numbers: is the label lighter than the value, and by
// how much.
//
// The rectangle is in pixels, with the origin at the top left, the same way
// tools/ocr.sh prints its boxes.

func relativeLuminance(_ red: Double, _ green: Double, _ blue: Double) -> Double {
    func channel(_ value: Double) -> Double {
        value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
}

func contrastRatio(_ one: Double, _ two: Double) -> Double {
    let high = max(one, two)
    let low = min(one, two)
    return (high + 0.05) / (low + 0.05)
}

func hex(_ red: Int, _ green: Int, _ blue: Int) -> String {
    String(format: "#%02X%02X%02X", red, green, blue)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let path = arguments.first else {
    FileHandle.standardError.write(Data("usage: swift tools/pixel.swift <image> [x y w h]\n".utf8))
    exit(2)
}
guard let image = NSImage(contentsOfFile: path),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("\(path): cannot read the image")
    exit(1)
}

let width = cg.width
let height = cg.height
var rect = CGRect(x: 0, y: 0, width: width, height: height)
if arguments.count >= 5,
   let x = Double(arguments[1]),
   let y = Double(arguments[2]),
   let w = Double(arguments[3]),
   let h = Double(arguments[4]) {
    rect = CGRect(x: x, y: y, width: w, height: h)
}

let representative = NSBitmapImageRep(cgImage: cg)
var counts: [Int: Int] = [:]
var luminance: [Int: Double] = [:]
var textCounts: [Int: Int] = [:]
var sampled = 0

let step = max(1, Int(max(rect.width, rect.height) / 600))
let x0 = max(0, Int(rect.minX))
let y0 = max(0, Int(rect.minY))
let x1 = min(width, Int(rect.maxX))
let y1 = min(height, Int(rect.maxY))

for y in stride(from: y0, to: y1, by: step) {
    for x in stride(from: x0, to: x1, by: step) {
        guard let color = representative.colorAt(x: x, y: y) else { continue }
        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        let key = (red << 16) | (green << 8) | blue
        counts[key, default: 0] += 1
        luminance[key] = relativeLuminance(color.redComponent, color.greenComponent, color.blueComponent)
        sampled += 1
    }
}

guard sampled > 0 else {
    print("\(path): nothing to measure")
    exit(1)
}

// The paper is the color that covers most of the rectangle.
let backgroundKey = counts.max { counts[$0.key]! < counts[$1.key]! }?.key ?? 0
let backgroundLuminance = luminance[backgroundKey] ?? 0

// The ink is the color that stands out from the paper the most.
let inkKey = counts.keys.max {
    contrastRatio(luminance[$0] ?? 0, backgroundLuminance) < contrastRatio(luminance[$1] ?? 0, backgroundLuminance)
} ?? backgroundKey
let inkLuminance = luminance[inkKey] ?? 0

for (key, count) in counts where count > sampled / 100 {
    let ratio = contrastRatio(luminance[key] ?? 0, backgroundLuminance)
    if ratio >= 3 {
        textCounts[key, default: 0] += count
    }
}

print("=== \(path) (\(width)x\(height)) ===")
print(String(format: "rect %.0f,%.0f %.0fx%.0f, %d pixels sampled", rect.minX, rect.minY, rect.width, rect.height, sampled))
print("paper  \(hex((backgroundKey >> 16) & 0xFF, (backgroundKey >> 8) & 0xFF, backgroundKey & 0xFF))"
    + String(format: "  %.1f%% of the area", 100 * Double(counts[backgroundKey] ?? 0) / Double(sampled)))
print("ink    \(hex((inkKey >> 16) & 0xFF, (inkKey >> 8) & 0xFF, inkKey & 0xFF))"
    + String(format: "  contrast %.2f:1 against the paper", contrastRatio(inkLuminance, backgroundLuminance)))

let common = counts.sorted { $0.value > $1.value }.prefix(6)
for (key, count) in common {
    let red = (key >> 16) & 0xFF
    let green = (key >> 8) & 0xFF
    let blue = key & 0xFF
    print(String(format: "  %@  %5d pixels  %5.1f%%  contrast %.2f:1",
                 hex(red, green, blue), count,
                 100 * Double(count) / Double(sampled),
                 contrastRatio(luminance[key] ?? 0, backgroundLuminance)))
}

if let textKey = textCounts.max(by: { textCounts[$0.key]! < textCounts[$1.key]! })?.key {
    let red = (textKey >> 16) & 0xFF
    let green = (textKey >> 8) & 0xFF
    let blue = textKey & 0xFF
    print("text   \(hex(red, green, blue))"
        + String(format: "  %.1f%% of the area is ink that stands out from the paper",
                 100 * Double(textCounts[textKey] ?? 0) / Double(sampled)))
}
