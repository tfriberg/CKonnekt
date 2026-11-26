import AppKit
import CKonnektKit
import SwiftUI

/// The sheet that looks for phones on the network.
///
/// It has two faces. The first lists the phones it found. The second waits
/// for the user to pair with one of them. Both are one short task, so they
/// share one sheet.
struct FindPhoneSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let pairing = model.pairing {
            PairingView(state: pairing)
        } else {
            PhoneListView()
        }
    }
}

/// The phones the search found.
private struct PhoneListView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: String?
    @FocusState private var listHasFocus: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let error = model.discoveryError {
                SearchFailedView(message: error)
            } else if model.devices.isEmpty {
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

    /// The list of phones.
    private var list: some View {
        List(model.devices, selection: $selection) { device in
            PhoneRow(device: device)
                .tag(device.id)
                .disabled(device.isPaired)
                .onTapGesture {
                    guard device.isPaired == false else { return }
                    model.pair(with: device)
                }
        }
        .listStyle(.inset)
        .focused($listHasFocus)
        .onChange(of: listHasFocus) { _, focused in
            if focused == false { return }
            // The first phone starts out selected, so the arrow keys work
            // right away.
            if selection == nil { selection = model.devices.first?.id }
        }
        .onChange(of: model.devices.count) { _, _ in
            if selection == nil { selection = model.devices.first?.id }
            listHasFocus = true
        }
        .onKeyPress(.return) {
            guard let selection,
                  let device = model.devices.first(where: { $0.id == selection })
            else { return .ignored }
            model.pair(with: device)
            return .handled
        }
    }

    /// The Cancel button.
    private var buttonBar: some View {
        HStack {
            Spacer(minLength: Space.md)
            Button("Cancel") { model.closeFindPhone() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(Space.md)
    }
}

/// One phone in the list.
private struct PhoneRow: View {
    @Environment(AppModel.self) private var model
    let device: LiveDevice

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "iphone.gen3")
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
        }
        .padding(.vertical, Space.xs)
    }
}

/// The search is still running.
private struct SearchingView: View {
    var body: some View {
        VStack(spacing: Space.md) {
            ProgressView()
                .controlSize(.small)
            Text("Looking for phones...")
                .foregroundStyle(.secondary)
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
            Text("Unable to look for phones on this network.")
                .multilineTextAlignment(.center)
            Text(message)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            Button("Open Network Settings") { openNetworkSettings() }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Brings up the network settings of the Mac.
    private func openNetworkSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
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
        case .waiting: "iphone.gen3"
        case .approvalRequired: "questionmark.circle"
        case .rejected: "xmark.circle"
        case .failed: "exclamationmark.circle"
        }
    }

    private var displayName: String {
        model.devices.first(where: { $0.id == state.deviceId })
            .map { model.deviceDisplayName(for: $0.id) } ?? state.name
    }

    private var title: String {
        switch state.phase {
        case .waiting: "Waiting for approval on your phone"
        case .approvalRequired: "Allow \(displayName) to connect?"
        case .rejected: "Pairing was rejected on your phone"
        case .failed: "Unable to pair with this phone."
        }
    }

    private var detail: String {
        switch state.phase {
        case .waiting: "\(displayName) has to say yes on its screen."
        case .approvalRequired: "The phone is asking to pair with this Mac."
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
