import CKonnektKit
import Foundation
import SwiftUI

/// A test and snapshot override for Reduce Motion. The real setting comes
/// from the system (`accessibilityReduceMotion`); `APP_REDUCE_MOTION=1`
/// freezes the same motion for a snapshot run.
enum SeasonalMotionPreference {
    static var forceReduced: Bool {
        ProcessInfo.processInfo.environment["APP_REDUCE_MOTION"] == "1"
    }
}

/// The holiday palette for seasonal decoration. The user's accent color is
/// never changed: these colors belong only to the ornament layer.
enum SeasonalPalette {
    // Christmas lights
    static let stringGreen = Color(hex: 0x2C6E4F)
    static let bulbCap = Color(hex: 0x34443B)
    static let amber = Color(hex: 0xFFB84D)
    static let bulbRed = Color(hex: 0xE8483E)
    static let bulbGreen = Color(hex: 0x45B86B)
    static let warmWhite = Color(hex: 0xFFE08A)
    static let orange = Color(hex: 0xF28B30)
    static let bulbHighlight = Color(hex: 0xFFF3CF)

    // New Year's Eve gold
    static let newYearString = Color(hex: 0xB8944A)
    static let gold = Color(hex: 0xE8BD5A)
    static let lightGold = Color(hex: 0xFFE9A8)
    static let pinkConfetti = Color(hex: 0xF28B82)

    // Easter pastels and twigs
    static let twig = Color(hex: 0x9A7A52)
    static let leafGreen = Color(hex: 0x9FCF9A)
    static let blossom = Color(hex: 0xFFF8F0)
    static let blossomCenter = Color(hex: 0xF6C453)
    static let eggMint = Color(hex: 0xA9E0CD)
    static let eggPeach = Color(hex: 0xFFC9A8)
    static let eggLavender = Color(hex: 0xD3C1F4)
    static let eggHighlight = Color(hex: 0xF5FFFA)
    static let eggPeachHighlight = Color(hex: 0xFFF6EE)
    static let eggLavenderHighlight = Color(hex: 0xF7F1FF)

    // Midsummer greens and flowers
    static let midsummerStem = Color(hex: 0x9A7A52)
    static let birchLight = Color(hex: 0xA8D5A2)
    static let birchDark = Color(hex: 0x7FBF7A)
    static let daisyPetal = Color(hex: 0xFFFDF4)
    static let daisyCenter = Color(hex: 0xF3C14B)
    static let flowerPink = Color(hex: 0xF39AB8)
    static let flowerPinkCenter = Color(hex: 0xFFE08A)
    static let cornflowerBlue = Color(hex: 0x6C9BE8)
    static let cornflowerDark = Color(hex: 0x3E5FB5)
    static let cornflowerLight = Color(hex: 0xD7E3FF)
    static let buttercup = Color(hex: 0xFFD45C)
    static let buttercupCenter = Color(hex: 0xE7A62B)
}

/// Motion constants for the seasonal ornament layer. Every animation freezes
/// under Reduce Motion.
enum SeasonalMotion {
    static let frameInterval: TimeInterval = 1.0 / 30.0
    static let twinkleSpeed: Double = 1.3
    static let eggBobSpeed: Double = 1.8
    static let eggBobDistance: CGFloat = 1.8
    static let flowerSwaySpeed: Double = 1.2
    static let flowerSwayDegrees: Double = 2.2
    static let fireworkDuration: TimeInterval = 4.0
    static let eggWiggleDegrees: Double = 9
    static let eggWiggleDuration: TimeInterval = 0.09
    static let eggWiggleRepeats: Int = 4
}

/// The egg outline from the proposal, normalized to a 24 × 30 box.
struct EggShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24
        let sy = rect.height / 30
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var path = Path()
        path.move(to: p(12, 2))
        path.addCurve(to: p(2.6, 16.4), control1: p(6.8, 2), control2: p(2.6, 9.4))
        path.addCurve(to: p(12, 28), control1: p(2.6, 23), control2: p(6.8, 28))
        path.addCurve(to: p(21.4, 16.4), control1: p(17.2, 28), control2: p(21.4, 23))
        path.addCurve(to: p(12, 2), control1: p(21.4, 9.4), control2: p(17.2, 2))
        path.closeSubpath()
        return path
    }
}

enum EggKind: CaseIterable {
    case mint
    case peach
    case lavender

    var fill: Color {
        switch self {
        case .mint: SeasonalPalette.eggMint
        case .peach: SeasonalPalette.eggPeach
        case .lavender: SeasonalPalette.eggLavender
        }
    }

    var highlight: Color {
        switch self {
        case .mint: SeasonalPalette.eggHighlight
        case .peach: SeasonalPalette.eggPeachHighlight
        case .lavender: SeasonalPalette.eggLavenderHighlight
        }
    }
}

/// A painted egg as a SwiftUI view, used by the hidden egg buttons.
struct PaintedEgg: View {
    let kind: EggKind

    var body: some View {
        Canvas { context, size in
            SeasonalDraw.egg(kind, in: CGRect(origin: .zero, size: size), rotation: 0, context: &context)
        }
        .aspectRatio(24.0 / 30.0, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A seasonal garland across the top of the Dashboard. Decoration only:
/// hidden from VoiceOver, non-interactive, and frozen by Reduce Motion.
struct SeasonalGarland: View {
    let theme: SeasonalTheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool {
        systemReduceMotion || SeasonalMotionPreference.forceReduced
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: SeasonalMotion.frameInterval, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                SeasonalDraw.garland(theme, context: &context, size: size, time: time, reduceMotion: reduceMotion)
            }
        }
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The vector drawing for the garlands and painted eggs.
enum SeasonalDraw {
    private static func scalePoint(_ x: CGFloat, _ y: CGFloat, in size: CGSize) -> CGPoint {
        CGPoint(x: x / 620 * size.width, y: y / 48 * size.height)
    }

    static func garland(
        _ theme: SeasonalTheme,
        context: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        reduceMotion: Bool
    ) {
        switch theme {
        case .christmas:
            drawChristmasGarland(context: &context, size: size, time: time, reduceMotion: reduceMotion)
        case .newyear:
            drawNewYearGarland(context: &context, size: size, time: time, reduceMotion: reduceMotion)
        case .easter:
            drawEasterGarland(context: &context, size: size, time: time, reduceMotion: reduceMotion)
        case .midsummer:
            drawMidsummerGarland(context: &context, size: size, time: time, reduceMotion: reduceMotion)
        }
    }

    // MARK: - Christmas

    private static func drawChristmasGarland(
        context: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        reduceMotion: Bool
    ) {
        var string = Path()
        string.move(to: scalePoint(-2, 6, in: size))
        string.addCurve(to: scalePoint(195, 12, in: size),
                        control1: scalePoint(70, 34, in: size),
                        control2: scalePoint(130, 34, in: size))
        string.addCurve(to: scalePoint(398, 12, in: size),
                        control1: scalePoint(260, 34, in: size),
                        control2: scalePoint(330, 34, in: size))
        string.addCurve(to: scalePoint(622, 6, in: size),
                        control1: scalePoint(466, 34, in: size),
                        control2: scalePoint(540, 34, in: size))
        context.stroke(string, with: .color(SeasonalPalette.stringGreen),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round))

        let bulbs: [(x: CGFloat, y: CGFloat, color: Color)] = [
            (52, 27, SeasonalPalette.amber),
            (122, 32, SeasonalPalette.bulbRed),
            (194, 23, SeasonalPalette.bulbGreen),
            (266, 32, SeasonalPalette.warmWhite),
            (332, 33, SeasonalPalette.orange),
            (398, 23, SeasonalPalette.amber),
            (470, 32, SeasonalPalette.bulbRed),
            (540, 32, SeasonalPalette.bulbGreen),
            (596, 24, SeasonalPalette.amber),
        ]
        let scale = size.width / 620
        for (index, bulb) in bulbs.enumerated() {
            let point = scalePoint(bulb.x, bulb.y, in: size)
            let twinkle = reduceMotion ? 0.85 : 0.62 + 0.38 * (0.5 + 0.5 * sin(time * SeasonalMotion.twinkleSpeed + Double(index) * 0.9))
            context.drawLayer { layer in
                layer.translateBy(x: point.x, y: point.y)
                layer.scaleBy(x: max(0.65, scale), y: 1)
                // Glow
                layer.fill(Path(ellipseIn: CGRect(x: -14, y: -14, width: 28, height: 28)),
                           with: .color(bulb.color.opacity(0.16 * twinkle)))
                // Cap
                layer.fill(Path(roundedRect: CGRect(x: -2.6, y: -9, width: 5.2, height: 4.4), cornerRadius: 1.4), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.bulbCap))
                // Glass
                layer.fill(Path(ellipseIn: CGRect(x: -4.7, y: -6, width: 9.4, height: 12.6)), // grid: ok vector artwork coordinates
                           with: .color(bulb.color.opacity(twinkle)))
                // Highlight
                layer.fill(Path(ellipseIn: CGRect(x: -2.8, y: -4.5, width: 2.8, height: 4.8)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.bulbHighlight.opacity(0.7 * twinkle)))
            }
        }
    }

    // MARK: - New Year's Eve

    private static func drawNewYearGarland(
        context: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        reduceMotion: Bool
    ) {
        var string = Path()
        string.move(to: scalePoint(-2, 7, in: size))
        string.addCurve(to: scalePoint(195, 11, in: size),
                        control1: scalePoint(70, 32, in: size),
                        control2: scalePoint(130, 32, in: size))
        string.addCurve(to: scalePoint(398, 11, in: size),
                        control1: scalePoint(260, 32, in: size),
                        control2: scalePoint(330, 32, in: size))
        string.addCurve(to: scalePoint(622, 7, in: size),
                        control1: scalePoint(466, 32, in: size),
                        control2: scalePoint(540, 32, in: size))
        context.stroke(string, with: .color(SeasonalPalette.newYearString.opacity(0.75)),
                       style: StrokeStyle(lineWidth: 1.8, lineCap: .round)) // grid: ok vector artwork coordinates

        let stars: [(x: CGFloat, y: CGFloat, radius: CGFloat, color: Color)] = [
            (55, 27, 7, SeasonalPalette.gold),
            (122, 32, 5, SeasonalPalette.lightGold),
            (194, 24, 7, SeasonalPalette.gold),
            (266, 31, 5, SeasonalPalette.lightGold),
            (332, 33, 7, SeasonalPalette.gold),
            (398, 24, 5, SeasonalPalette.lightGold),
            (470, 31, 7, SeasonalPalette.gold),
            (540, 32, 5, SeasonalPalette.lightGold),
            (596, 24, 7, SeasonalPalette.gold),
        ]
        let scale = size.width / 620
        for (index, star) in stars.enumerated() {
            let point = scalePoint(star.x, star.y, in: size)
            let pulse = reduceMotion ? 0.9 : 0.7 + 0.3 * (0.5 + 0.5 * sin(time * 1.1 + Double(index) * 0.8))
            context.drawLayer { layer in
                layer.translateBy(x: point.x, y: point.y)
                layer.scaleBy(x: max(0.7, scale) * (0.85 + 0.15 * pulse), y: 0.85 + 0.15 * pulse)
                layer.fill(fourPointStar(radius: star.radius), with: .color(star.color.opacity(pulse)))
            }
        }

        // Champagne confetti and tiny dots.
        let confetti: [(CGFloat, CGFloat, CGFloat, Color)] = [
            (24, 16, 28, SeasonalPalette.pinkConfetti),
            (150, 25, -34, SeasonalPalette.gold),
            (300, 19, 48, SeasonalPalette.pinkConfetti),
            (444, 26, -22, SeasonalPalette.gold),
            (570, 18, 36, SeasonalPalette.pinkConfetti),
        ]
        for item in confetti {
            let point = scalePoint(item.0, item.1, in: size)
            let color = item.3
            context.drawLayer { layer in
                layer.translateBy(x: point.x, y: point.y)
                layer.rotate(by: .degrees(Double(item.2)))
                layer.scaleBy(x: max(0.7, scale), y: 1)
                layer.fill(Path(roundedRect: CGRect(x: -3, y: -1.2, width: 6, height: 2.4), cornerRadius: 1.2), // grid: ok vector artwork coordinates
                           with: .color(color.opacity(0.85)))
            }
        }
        let dots: [CGFloat] = [40, 168, 306, 436, 566]
        for x in dots {
            let point = scalePoint(x, 34, in: size)
            context.fill(Path(ellipseIn: CGRect(x: point.x - 1.4 * scale, y: point.y - 1.4,
                                                width: 2.8 * scale, height: 2.8)), // grid: ok vector artwork coordinates
                         with: .color(SeasonalPalette.lightGold.opacity(0.8)))
        }
    }

    private static func fourPointStar(radius: CGFloat) -> Path {
        let r = radius
        let q = radius * 0.34
        var path = Path()
        path.move(to: CGPoint(x: 0, y: -r))
        path.addCurve(to: CGPoint(x: r, y: 0),
                      control1: CGPoint(x: q, y: -q), control2: CGPoint(x: q, y: -q))
        path.addCurve(to: CGPoint(x: 0, y: r),
                      control1: CGPoint(x: q, y: q), control2: CGPoint(x: q, y: q))
        path.addCurve(to: CGPoint(x: -r, y: 0),
                      control1: CGPoint(x: -q, y: q), control2: CGPoint(x: -q, y: q))
        path.addCurve(to: CGPoint(x: 0, y: -r),
                      control1: CGPoint(x: -q, y: -q), control2: CGPoint(x: -q, y: -q))
        path.closeSubpath()
        return path
    }

    // MARK: - Easter

    private static func drawEasterGarland(
        context: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        reduceMotion: Bool
    ) {
        var twig = Path()
        twig.move(to: scalePoint(-2, 22, in: size))
        twig.addCurve(to: scalePoint(220, 24, in: size),
                      control1: scalePoint(100, 34, in: size),
                      control2: scalePoint(160, 30, in: size))
        twig.addCurve(to: scalePoint(430, 24, in: size),
                      control1: scalePoint(300, 34, in: size),
                      control2: scalePoint(360, 34, in: size))
        twig.addCurve(to: scalePoint(622, 22, in: size),
                      control1: scalePoint(500, 34, in: size),
                      control2: scalePoint(560, 30, in: size))
        context.stroke(twig, with: .color(SeasonalPalette.twig),
                       style: StrokeStyle(lineWidth: 2.4, lineCap: .round)) // grid: ok vector artwork coordinates

        let scale = size.width / 620
        let leaves: [(CGFloat, CGFloat, CGFloat)] = [
            (36, 26, -24), (160, 30, 20), (252, 28, -18),
            (352, 31, 22), (466, 27, -20), (566, 29, 22),
        ]
        for leaf in leaves {
            let point = scalePoint(leaf.0, leaf.1, in: size)
            context.drawLayer { layer in
                layer.translateBy(x: point.x, y: point.y)
                layer.rotate(by: .degrees(Double(leaf.2)))
                layer.scaleBy(x: max(0.7, scale), y: 1)
                layer.fill(Path(ellipseIn: CGRect(x: -7, y: -3.2, width: 14, height: 6.4)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.leafGreen))
            }
        }

        let blossoms: [(CGFloat, CGFloat)] = [(120, 18), (410, 16), (548, 18)]
        for blossom in blossoms {
            let point = scalePoint(blossom.0, blossom.1, in: size)
            context.drawLayer { layer in
                layer.translateBy(x: point.x, y: point.y)
                layer.scaleBy(x: max(0.7, scale), y: 1)
                layer.fill(Path(ellipseIn: CGRect(x: -3, y: -3, width: 6, height: 6)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.blossom))
                layer.fill(Path(ellipseIn: CGRect(x: -1.2, y: -1.2, width: 2.4, height: 2.4)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.blossomCenter))
            }
        }

        let eggs: [(CGFloat, CGFloat, CGFloat, EggKind)] = [
            (82, 24, -8, .mint),
            (154, 25, 7, .peach),
            (226, 25, -3, .lavender),
            (298, 24, 6, .mint),
            (370, 25, -6, .peach),
            (442, 25, 4, .lavender),
            (514, 24, -5, .mint),
            (582, 25, 5, .peach),
        ]
        for (index, item) in eggs.enumerated() {
            let bob = reduceMotion ? 0 : SeasonalMotion.eggBobDistance
                * CGFloat(sin(time * SeasonalMotion.eggBobSpeed + Double(index) * 0.7))
            let center = scalePoint(item.0, item.1, in: size)
            let rect = CGRect(x: center.x - 8.5 * scale, y: center.y - 11 + bob,
                              width: 17 * scale, height: 22) // grid: ok vector artwork coordinates
            egg(item.3, in: rect, rotation: item.2, context: &context)
        }
    }

    // MARK: - Midsummer

    private static func drawMidsummerGarland(
        context: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        reduceMotion: Bool
    ) {
        var stem = Path()
        stem.move(to: scalePoint(-2, 21.8, in: size))
        stem.addCurve(to: scalePoint(250, 18, in: size),
                      control1: scalePoint(80, 27, in: size),
                      control2: scalePoint(170, 20, in: size))
        stem.addCurve(to: scalePoint(452, 26.3, in: size),
                      control1: scalePoint(330, 16.8, in: size),
                      control2: scalePoint(390, 21, in: size))
        stem.addCurve(to: scalePoint(622, 19.6, in: size),
                      control1: scalePoint(520, 27.1, in: size),
                      control2: scalePoint(580, 22, in: size))
        context.stroke(stem, with: .color(SeasonalPalette.midsummerStem.opacity(0.8)),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round))

        let scale = size.width / 620
        let leaves: [(CGFloat, CGFloat, CGFloat, Color)] = [
            (18, 16.6, -44, SeasonalPalette.birchLight),
            (52, 33.0, 34, SeasonalPalette.birchDark),
            (86, 20.4, -32, SeasonalPalette.birchLight),
            (120, 34.2, 28, SeasonalPalette.birchDark),
            (154, 18.5, -38, SeasonalPalette.birchLight),
            (188, 29.9, 40, SeasonalPalette.birchDark),
            (222, 12.9, -44, SeasonalPalette.birchLight),
            (256, 24.6, 34, SeasonalPalette.birchDark),
            (290, 9.5, -32, SeasonalPalette.birchLight),
            (324, 24.0, 28, SeasonalPalette.birchDark),
            (358, 11.9, -38, SeasonalPalette.birchLight),
            (392, 28.7, 40, SeasonalPalette.birchDark),
            (426, 17.5, -44, SeasonalPalette.birchLight),
            (460, 33.7, 34, SeasonalPalette.birchDark),
            (494, 20.5, -32, SeasonalPalette.birchLight),
            (528, 33.8, 28, SeasonalPalette.birchDark),
            (562, 17.7, -38, SeasonalPalette.birchLight),
            (596, 28.8, 40, SeasonalPalette.birchDark),
        ]
        for leaf in leaves {
            let point = scalePoint(leaf.0, leaf.1, in: size)
            context.drawLayer { layer in
                layer.translateBy(x: point.x, y: point.y)
                layer.rotate(by: .degrees(Double(leaf.2)))
                layer.scaleBy(x: max(0.7, scale), y: 1)
                layer.fill(Path(ellipseIn: CGRect(x: -3.4, y: -8.4, width: 6.8, height: 16.8)), // grid: ok vector artwork coordinates
                           with: .color(leaf.3))
            }
        }

        let flowers: [(CGFloat, CGFloat, FlowerKind)] = [
            (52, 24, .daisy),
            (150, 23.8, .cornflower),
            (246, 16.2, .buttercup),
            (345, 16, .pink),
            (440, 23.5, .daisy),
            (528, 24.8, .cornflower),
            (592, 20.2, .buttercup),
        ]
        for (index, item) in flowers.enumerated() {
            let center = scalePoint(item.0, item.1, in: size)
            let sway = reduceMotion ? 0 : SeasonalMotion.flowerSwayDegrees
                * sin(time * SeasonalMotion.flowerSwaySpeed + Double(index) * 0.6)
            flower(item.2, center: center, scale: max(0.7, scale), rotation: sway, context: &context)
        }
    }

    private enum FlowerKind {
        case daisy
        case pink
        case cornflower
        case buttercup
    }

    private static func flower(
        _ kind: FlowerKind,
        center: CGPoint,
        scale: CGFloat,
        rotation: Double,
        context: inout GraphicsContext
    ) {
        context.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.scaleBy(x: scale, y: 1)
            layer.rotate(by: .degrees(rotation))
            switch kind {
            case .daisy:
                for index in 0..<8 {
                    layer.drawLayer { petal in
                        petal.rotate(by: .degrees(Double(index) * 45))
                        petal.fill(Path(ellipseIn: CGRect(x: -2.1, y: -14, width: 4.2, height: 7.6)), // grid: ok vector artwork coordinates
                                   with: .color(SeasonalPalette.daisyPetal))
                    }
                }
                layer.fill(Path(ellipseIn: CGRect(x: -2.3, y: -2.3, width: 4.6, height: 4.6)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.daisyCenter))
            case .pink:
                for index in 0..<6 {
                    layer.drawLayer { petal in
                        petal.rotate(by: .degrees(Double(index) * 60))
                        petal.fill(Path(ellipseIn: CGRect(x: -2.6, y: -13.4, width: 5.2, height: 8)), // grid: ok vector artwork coordinates
                                   with: .color(SeasonalPalette.flowerPink))
                    }
                }
                layer.fill(Path(ellipseIn: CGRect(x: -2.2, y: -2.2, width: 4.4, height: 4.4)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.flowerPinkCenter))
            case .cornflower:
                for index in 0..<8 {
                    layer.drawLayer { petal in
                        petal.rotate(by: .degrees(Double(index) * 45))
                        petal.fill(Path(ellipseIn: CGRect(x: -1.7, y: -14, width: 3.4, height: 8.6)), // grid: ok vector artwork coordinates
                                   with: .color(SeasonalPalette.cornflowerBlue))
                    }
                }
                layer.fill(Path(ellipseIn: CGRect(x: -2, y: -2, width: 4, height: 4)),
                           with: .color(SeasonalPalette.cornflowerDark))
                layer.fill(Path(ellipseIn: CGRect(x: -0.8, y: -0.8, width: 1.6, height: 1.6)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.cornflowerLight))
            case .buttercup:
                for index in 0..<5 {
                    layer.drawLayer { petal in
                        petal.rotate(by: .degrees(Double(index) * 72))
                        petal.fill(Path(ellipseIn: CGRect(x: -2.8, y: -13.4, width: 5.6, height: 8)), // grid: ok vector artwork coordinates
                                   with: .color(SeasonalPalette.buttercup))
                    }
                }
                layer.fill(Path(ellipseIn: CGRect(x: -2.1, y: -2.1, width: 4.2, height: 4.2)), // grid: ok vector artwork coordinates
                           with: .color(SeasonalPalette.buttercupCenter))
            }
        }
    }

    // MARK: - Painted eggs

    /// Draws one egg in `rect`, rotated around its centre in degrees.
    static func egg(
        _ kind: EggKind,
        in rect: CGRect,
        rotation: Double,
        context: inout GraphicsContext
    ) {
        context.drawLayer { layer in
            layer.translateBy(x: rect.midX, y: rect.midY)
            layer.rotate(by: .degrees(rotation))
            let local = CGRect(x: -rect.width / 2, y: -rect.height / 2,
                               width: rect.width, height: rect.height)
            let path = EggShape().path(in: local)
            let fill = kind.fill
            let highlight = kind.highlight
            layer.fill(path, with: .color(fill))
            layer.clip(to: path)

            let sx = local.width / 24
            let sy = local.height / 30
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: local.minX + x * sx, y: local.minY + y * sy)
            }
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
                layer.fill(Path(ellipseIn: CGRect(x: point(x, y).x - r * sx,
                                                  y: point(x, y).y - r * sy,
                                                  width: 2 * r * sx, height: 2 * r * sy)),
                           with: .color(highlight))
            }

            switch kind {
            case .mint:
                var zigzag = Path()
                let top: [(CGFloat, CGFloat)] = [(4, 15.4), (7.2, 13.4), (10.4, 15.4), (13.6, 13.4),
                                                 (16.8, 15.4), (20, 13.4)]
                for (index, p) in top.enumerated() {
                    if index == 0 { zigzag.move(to: point(p.0, p.1)) }
                    else { zigzag.addLine(to: point(p.0, p.1)) }
                }
                layer.stroke(zigzag, with: .color(highlight),
                             style: StrokeStyle(lineWidth: max(1.2, 1.8 * sx), lineCap: .round, lineJoin: .round))
                dot(8.5, 21.5, 1.2)
                dot(14, 22.8, 1.2)
                dot(18, 19.5, 1.2)
            case .peach:
                dot(8, 10, 1.4)
                dot(15.5, 9, 1.1)
                dot(12, 14.5, 1.6)
                dot(16.5, 19, 1.3)
                dot(7.5, 19.5, 1.2)
                dot(12, 23.5, 1.1)
            case .lavender:
                var wave = Path()
                wave.move(to: point(3.2, 18.6))
                wave.addCurve(to: point(20.8, 18.6),
                              control1: point(9, 22), control2: point(15, 22))
                layer.stroke(wave, with: .color(highlight),
                             style: StrokeStyle(lineWidth: max(1.2, 2 * sx), lineCap: .round))
                dot(8.5, 9.6, 1.1)
                dot(12, 7.8, 1.1)
                dot(15.5, 9.6, 1.1)
            }
        }
    }
}
