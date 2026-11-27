import AppKit
import CKonnektKit
import SwiftUI

/// The sheet that looks for devices on the network.
///
/// It has two faces. The first lists the devices it found. The second waits
/// for the user to pair with one of them. Both are one short task, so they
/// share one sheet.
struct FindPhoneSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let pairing = model.pairing {
            PairingView(state: pairing)
        } else {
            DeviceListView()
        }
    }
}

/// The devices the search found.
private struct DeviceListView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: String?
    @FocusState private var listHasFocus: Bool

    /// The height of the device list.
    ///
    /// Five devices fit without scrolling, so a short list is read at a
    /// glance and a long one scrolls.
    private static let listHeight: CGFloat = 240

    /// The devices that are not paired with this Mac.
    ///
    /// These are the ones the sheet is for, so they come first.
    private var unpairedDevices: [LiveDevice] {
        model.listedDevices.filter { $0.isPaired == false }
    }

    /// The devices that are already paired with this Mac.
    private var pairedDevices: [LiveDevice] {
        model.listedDevices.filter(\.isPaired)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if searchFailed {
                SearchFailedView(message: model.discoveryError ?? "")
            } else if model.listedDevices.isEmpty {
                SearchingView()
            } else {
                list
            }
            Divider()
            buttonBar
        }
        .frame(minWidth: 360, idealWidth: 360, minHeight: 180)
        .onExitCommand { model.closeFindPhone() }
    }

    /// True when the search failed and nothing was found.
    ///
    /// The devices that were found always win over the failure: the sheet
    /// shows what it has, and the failure is only worth a whole face of the
    /// sheet when there is nothing to show.
    private var searchFailed: Bool {
        model.listedDevices.isEmpty && model.discoveryError != nil
    }

    /// The top of the sheet: what was found, and a way to look again.
    ///
    /// The scan asks the network a new question, so a device that was
    /// asleep when the app started is found without a long wait.
    private var header: some View {
        HStack(spacing: Space.md) {
            Text(headline)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: Space.sm)
            if model.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("Scanning…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if searchFailed == false {
                // When the search failed, the face of the sheet below
                // carries the button, so there is only one way to look
                // again.
                Button {
                    model.scanForDevices()
                } label: {
                    Label("Scan for Devices", systemImage: "arrow.clockwise")
                }
                .help("Look for the devices on this network again")
            }
        }
        .padding(Space.md)
    }

    /// What the search found, in words.
    private var headline: String {
        if model.isScanning { return "Looking for devices..." }
        let unpaired = unpairedDevices.count
        let total = model.listedDevices.count
        if unpaired > 0 {
            return "\(unpaired) \(unpaired == 1 ? "device" : "devices") not paired"
        }
        return "\(total) \(total == 1 ? "device" : "devices") on this network"
    }

    /// The list of devices.
    ///
    /// The devices that are not paired come first, because they are the
    /// ones a phone would be paired with. The paired ones are listed under
    /// their own heading, so the list says what it is.
    private var list: some View {
        List(selection: $selection) {
            Section("Not paired") {
                ForEach(unpairedDevices) { device in
                    DeviceRow(device: device)
                        .tag(device.id)
                        .onTapGesture {
                            model.pair(with: device)
                        }
                }
            }
            if pairedDevices.isEmpty == false {
                Section("Paired") {
                    ForEach(pairedDevices) { device in
                        DeviceRow(device: device)
                            .tag(device.id)
                            .disabled(true)
                    }
                }
            }
        }
        .listStyle(.inset)
        .frame(height: Self.listHeight)
        .focused($listHasFocus)
        .onChange(of: listHasFocus) { _, focused in
            if focused == false { return }
            // The first phone starts out selected, so the arrow keys work
            // right away.
            if selection == nil { selection = unpairedDevices.first?.id ?? model.listedDevices.first?.id }
        }
        .onChange(of: model.listedDevices.count) { _, _ in
            if selection == nil { selection = unpairedDevices.first?.id ?? model.listedDevices.first?.id }
            listHasFocus = true
        }
        .onKeyPress(.return) {
            guard let selection,
                  let device = model.listedDevices.first(where: { $0.id == selection })
            else { return .ignored }
            model.pair(with: device)
            return .handled
        }
    }

    /// The buttons under the list.
    private var buttonBar: some View {
        HStack(spacing: Space.sm) {
            removedDevices
            Spacer(minLength: Space.md)
            if model.listedDevices.contains(where: { $0.isPaired == false }) {
                Button("Remove Unpaired Devices") { model.removeUnpairedDevices() }
                    .help("Take every device that is not paired out of the list. They can be shown again from the Removed menu.")
            }
            Button("Cancel") { model.closeFindPhone() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(Space.md)
    }

    /// The devices that were taken out of the list, and a way to get them back.
    ///
    /// A device on the network cannot be removed from the network, so the
    /// app forgets it instead. This menu is where it comes back. Only the
    /// devices that are still on the network are in here: the ones that have
    /// gone are forgotten for good.
    @ViewBuilder
    private var removedDevices: some View {
        if model.ignoredDevices.isEmpty == false {
            Menu {
                ForEach(model.ignoredDevices.sorted { $0.value < $1.value }, id: \.key) { device in
                    Button("Show \(Self.name(of: device)) Again") { model.restoreDevice(device.key) }
                }
                Divider()
                Button("Forget All Removed Devices") { model.forgetAllRemovedDevices() }
                    .help("Take the removed devices off the list. They come back if they are on the network again.")
            } label: {
                Label("Removed (\(model.ignoredDevices.count))", systemImage: "eye.slash")
            }
            .help("The devices that were taken out of the list. They can be shown again.")
        }
    }

    /// The name of a removed device.
    private static func name(of device: (key: String, value: String)) -> String {
        device.value.isEmpty ? device.key : device.value
    }
}

/// One device in the list.
private struct DeviceRow: View {
    @Environment(AppModel.self) private var model
    let device: LiveDevice

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: DeviceKind(rawType: device.type).symbol)
                .foregroundStyle(Palette.accent)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(model.deviceDisplayName(for: device.id))
                HStack(spacing: Space.sm) {
                    if device.isPaired {
                        Text("Paired")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(device.id)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: Space.sm)
            if device.status == .connected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .help("Connected")
            }
            if device.isPaired == false {
                // A device cannot be removed from the network, so the app
                // forgets it instead. It then stays out of the list.
                Button {
                    model.ignoreDevice(device.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Take this device out of the list")
                .accessibilityLabel(
                    "Take \(model.deviceDisplayName(for: device.id)) out of the list"
                )
            }
        }
        .padding(.vertical, Space.xs)
    }
}

/// The search is still running.
private struct SearchingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.md) {
            if model.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("Looking for devices...")
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text("No devices found on this network.")
                    .foregroundStyle(.secondary)
                Text("The phone has to be on the same network, and it has to have KDE Connect open.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The search could not run.
private struct SearchFailedView: View {
    @Environment(AppModel.self) private var model
    let message: String

    var body: some View {
        VStack(spacing: Space.md) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
            Text("Unable to look for devices on this network.")
                .multilineTextAlignment(.center)
            Text(message)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            // Looking again is what finds the devices. The Mac's own network
            // settings cannot do that, so they are not offered here.
            Button {
                model.scanForDevices()
            } label: {
                Label("Scan for Devices", systemImage: "arrow.clockwise")
            }
            .help("Look for the devices on this network again")
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The pairing, and where it stands.
private struct PairingView: View {
    @Environment(AppModel.self) private var model
    let state: PairingSheetState

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: Space.md) {
                Image(systemName: symbol)
                    .font(.system(size: 32))
                    .foregroundStyle(Palette.accent)
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let key = state.verificationKey {
                    // The phone shows the same code while it waits. The user
                    // can see that both screens carry the same thing.
                    VStack(spacing: Space.xs) {
                        Text("Key")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(key)
                            .font(.system(.title3, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .padding(.top, Space.xs)
                }
                if let fingerprint = state.certificateFingerprint {
                    // The long form of the same information, so two phones
                    // can be told apart.
                    VStack(spacing: Space.xs) {
                        Text("Certificate")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(fingerprint)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .multilineTextAlignment(.center)
                    }
                }
                if state.phase == .waiting {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            buttonBar
        }
        .frame(minWidth: 360, idealWidth: 360, minHeight: 180)
        .onExitCommand { model.closeFindPhone() }
    }

    private var symbol: String {
        switch state.phase {
        case .waiting: kind.symbol
        case .approvalRequired: "questionmark.circle"
        case .rejected: "xmark.circle"
        case .failed: "exclamationmark.circle"
        }
    }

    /// The kind of device that is being paired with.
    private var kind: DeviceKind {
        guard let device = model.devices.first(where: { $0.id == state.deviceId }) else {
            return .unknown
        }
        return DeviceKind(rawType: device.type)
    }

    private var displayName: String {
        model.devices.first(where: { $0.id == state.deviceId })
            .map { model.deviceDisplayName(for: $0.id) } ?? state.name
    }

    private var title: String {
        switch state.phase {
        case .waiting: "Waiting for approval on \(displayName)"
        case .approvalRequired: "Allow \(displayName) to connect?"
        case .rejected: "Pairing was rejected on \(displayName)"
        case .failed: "Unable to pair with this device."
        }
    }

    private var detail: String {
        switch state.phase {
        case .waiting: "\(displayName) has to say yes on its screen."
        case .approvalRequired: "The device is asking to pair with this Mac."
        case .rejected: "\(displayName) turned the request down."
        case .failed(let message): message
        }
    }

    /// The buttons, which depend on where the pairing stands.
    @ViewBuilder
    private var buttonBar: some View {
        HStack(spacing: Space.sm) {
            switch state.phase {
            case .waiting:
                Button("Cancel") { model.closeFindPhone() }
                    .keyboardShortcut(.cancelAction)
            case .approvalRequired:
                Button("Don't Allow") { model.declinePairing() }
                    .keyboardShortcut(.cancelAction)
                Button("Allow") { model.approvePairing() }
                    .keyboardShortcut(.defaultAction)
            case .rejected, .failed:
                Button("Cancel") { model.closeFindPhone() }
                    .keyboardShortcut(.cancelAction)
                Button("Try Again") { model.retryPairing() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
