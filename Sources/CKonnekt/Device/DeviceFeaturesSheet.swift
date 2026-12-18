import CKonnektKit
import SwiftUI

/// The sheet that says what a device can do.
///
/// It is CKonnekt's answer to KDE Connect's plugin page. KDE Connect can
/// switch a plugin on the phone; CKonnekt cannot, so it says what the phone
/// has said that it has, and what to do when it does not.
///
/// The list is read, not scanned, so every row says what the feature is
/// and what the phone says about it.
struct DeviceFeaturesSheet: View {
    @Environment(AppModel.self) private var model
    let deviceId: String?

    /// The device the sheet is about.
    private var device: LiveDevice? {
        guard let deviceId else { return nil }
        return model.pairedDevices.first { $0.id == deviceId }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            buttonBar
        }
        .frame(width: 520)
        .noInitialFocus()
        .onExitCommand { model.closeDeviceFeatures() }
    }

    /// The top of the sheet: what the sheet is about, and which device.
    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Features")
                .font(.headline)
            if let device {
                Text(model.deviceDisplayName(for: device.id))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.lg)
    }

    /// The list of features, in a card, and the line under it.
    @ViewBuilder
    private var content: some View {
        if let device {
            VStack(alignment: .leading, spacing: Space.md) {
                card(device)
                Text(footer(device))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Space.lg)
        } else {
            ContentUnavailableView {
                Label("No device", systemImage: "questionmark.circle")
            } description: {
                Text("This device is not paired any more.")
            }
            .padding(Space.lg)
        }
    }

    /// The way out of the sheet.
    ///
    /// A Mac sheet says how it is closed. Escape still works, but the button
    /// is there so that nobody has to guess which key to press.
    private var buttonBar: some View {
        HStack {
            Spacer(minLength: Space.md)
            Button("Done") { model.closeDeviceFeatures() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(Space.md)
    }

    /// The list of features, in a card.
    private func card(_ device: LiveDevice) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ForEach(DeviceFeature.allCases) { feature in
                row(feature, state: feature.state(for: device), device: device)
            }
        }
        .padding(Space.lg)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: Radius.card))
    }

    /// One feature: what it is, what the phone says about it, and the state.
    private func row(_ feature: DeviceFeature, state: FeatureState, device: LiveDevice) -> some View {
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: feature.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .font(.headline)
                Text(detail(for: feature, state: state, device: device))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.md)
            HStack(spacing: Space.xs) {
                Image(systemName: state.symbol)
                    .foregroundStyle(state.color)
                    .accessibilityHidden(true)
                // The word is written in the full ink, so the color is a mark
                // beside it and not the only thing that carries the meaning.
                Text(state.title)
            }
            .font(.caption)
            .fixedSize()
        }
    }

    /// What the row says under the feature's name.
    ///
    /// A feature the phone does not have says what to do about it, because
    /// that is the answer the person came for.
    private func detail(for feature: DeviceFeature, state: FeatureState, device: LiveDevice) -> String {
        switch state {
        case .advertised: feature.detail
        case .notAdvertised: feature.advice(for: device)
        case .waiting: "The phone has not said what it can do yet."
        }
    }

    /// The line under the card.
    ///
    /// The phone's answer is about what its app has, not about what it may do
    /// right now, and the sheet says so instead of promising more than the
    /// phone has said.
    private func footer(_ device: LiveDevice) -> String {
        let kind = DeviceKind(rawType: device.type).title.lowercased()
        return """
            The \(kind) says which plugins its app has. A plugin that is \
            switched off, or a permission that is missing, is on that list \
            too, so say yes on the \(kind) when a feature stays empty.
            """
    }
}
