import CKonnektKit
import SwiftUI

/// One of the four hidden Easter eggs. A real button with an accessible
/// label, a focus ring and a small wiggle when clicked. The wiggle is skipped
/// under Reduce Motion, where the button stays still.
struct HiddenEggButton: View {
    let egg: SeasonalEgg
    let kind: EggKind
    var width: CGFloat = 15 // grid: ok egg artwork proportion (24 x 30)
    var height: CGFloat = 19 // grid: ok egg artwork proportion (24 x 30)

    @Bindable private var seasonal = SeasonalStore.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var angle: Double = 0
    @State private var wiggle: Task<Void, Never>?

    private var reduceMotion: Bool {
        systemReduceMotion || SeasonalMotionPreference.forceReduced
    }

    private var isFound: Bool {
        seasonal.eggHunt.contains(egg)
    }

    var body: some View {
        Button {
            tap()
        } label: {
            PaintedEgg(kind: kind)
                .frame(width: width, height: height)
                .rotationEffect(.degrees(angle))
                .opacity(isFound ? 0.35 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("An egg?")
        .accessibilityLabel(isFound ? "Easter egg found" : "Find hidden Easter egg")
        .onDisappear {
            wiggle?.cancel()
            wiggle = nil
        }
    }

    private func tap() {
        seasonal.findEgg(egg)
        guard reduceMotion == false else {
            angle = 0
            return
        }
        wiggle?.cancel()
        wiggle = Task { @MainActor in
            for _ in 0..<SeasonalMotion.eggWiggleRepeats {
                withAnimation(.easeInOut(duration: SeasonalMotion.eggWiggleDuration)) {
                    angle = SeasonalMotion.eggWiggleDegrees
                }
                try? await Task.sleep(for: .seconds(SeasonalMotion.eggWiggleDuration))
                guard Task.isCancelled == false else { return }
                withAnimation(.easeInOut(duration: SeasonalMotion.eggWiggleDuration)) {
                    angle = -SeasonalMotion.eggWiggleDegrees
                }
                try? await Task.sleep(for: .seconds(SeasonalMotion.eggWiggleDuration))
                guard Task.isCancelled == false else { return }
            }
            withAnimation(.easeOut(duration: SeasonalMotion.eggWiggleDuration)) {
                angle = 0
            }
        }
    }
}

/// The foot of the sidebar: the version on the left and the seasonal
/// ornament on the right. The Easter ornament is the hidden egg button, and
/// after all four are found the footer says so until Easter Monday ends.
struct SeasonalSidebarFooter: View {
    @Bindable private var seasonal = SeasonalStore.shared
    let version: String

    var body: some View {
        HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("v\(version)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if seasonal.theme == .easter, seasonal.eggHunt.isComplete {
                    Text(SeasonalEggHunt.completionMessage)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else if seasonal.theme == .newyear, seasonal.greetingVisible {
                    // The greeting lives here rather than on the Dashboard so
                    // the garland band over the page stays purely decorative.
                    Text("Happy New Year")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Space.xs)
            ornament
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var ornament: some View {
        switch seasonal.theme {
        case .christmas:
            SeasonalArtImage(name: "decor_gingerbread", size: 30) // grid: ok proposal ornament size (30 pt)
        case .newyear:
            SeasonalArtImage(name: "decor_newyear_spark", size: 28)
        case .easter:
            HiddenEggButton(egg: .sidebarFooter, kind: .peach)
        case .midsummer:
            SeasonalArtImage(name: "decor_dala", size: 32)
        case nil:
            EmptyView()
        }
    }
}

/// The seasonal garland as a band over the window's title area, above the
/// Dashboard only. It hangs in front of the page and the title band, so the
/// season never rearranges the layout; the sidebar keeps its own top band,
/// standing in front of the decoration. The band takes no clicks and hides
/// itself from VoiceOver, and the buttons under it keep working.
struct SeasonalGarlandBand: View {
    @Bindable private var seasonal = SeasonalStore.shared

    var body: some View {
        ZStack(alignment: .top) {
            if let theme = seasonal.theme {
                SeasonalGarland(theme: theme)
            }
        }
        .frame(maxWidth: .infinity)
        .ignoresSafeArea(.container, edges: .top)
        .allowsHitTesting(false)
    }
}
