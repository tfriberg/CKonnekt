import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The files that are moving to or from the phone.
///
/// Every transfer is a row: the name, how far it has got, and a way to stop
/// it. A file dropped on this page goes to the phone.
struct FilesView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Transfer.timestamp, order: .reverse) private var transfers: [Transfer]
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if transfers.isEmpty {
                ContentUnavailableView {
                    Label("No transfers", systemImage: "folder")
                } description: {
                    Text("Transfers will appear here")
                } actions: {
                    Button("Send a File…") { chooseFile() }
                }
            } else {
                List(transfers) { transfer in
                    TransferRow(transfer: transfer)
                }
            }
        }
        .gridArea("page")
        .navigationTitle("Files")
        .toolbar {
            Button {
                chooseFile()
            } label: {
                Label("Send File…", systemImage: "paperplane")
            }
            .help("Send a file to your device")
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            send(providers)
        }
    }

    /// Lets the user pick a file to send.
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Choose a file to send to your device"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            model.sendFile(at: url)
        }
    }

    /// Sends the files that were dropped on the page.
    private func send(_ providers: [NSItemProvider]) -> Bool {
        var sent = false
        // Capture the target when the drop starts. Loading the dropped URL
        // can finish after the user selects another phone.
        let deviceId = model.selectedDevice?.id
        for provider in providers {
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in model.sendFile(at: url, to: deviceId) }
            }
            sent = true
        }
        return sent
    }
}

/// One transfer in the list.
private struct TransferRow: View {
    @Environment(AppModel.self) private var model
    let transfer: Transfer

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: transfer.direction == "toPhone" ? "paperplane" : "arrow.down.circle")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityLabel(transfer.direction == "toPhone" ? "To your device" : "From your device")
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(transfer.filename)
                    .lineLimit(1)
                if transfer.state == "running" {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                } else {
                    Text(state)
                        .font(.caption)
                        .foregroundStyle(transfer.state == "failed" ? .secondary : .secondary)
                }
                HStack(spacing: Space.xs) {
                    Text(size)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    if transfer.deviceId.isEmpty == false {
                        Text("· \(model.deviceName(for: transfer.deviceId))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: Space.md)
            if transfer.state == "running" || transfer.state == "pending" {
                Button("Cancel") { model.cancelTransfer(transfer) }
                    .help("Stop this transfer")
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// How far the transfer has got, from zero to one.
    private var progress: Double {
        guard transfer.totalBytes > 0 else { return 0 }
        let done = transfer.direction == "toPhone" ? transfer.bytesSent : transfer.bytesReceived
        return min(1, Double(done) / Double(transfer.totalBytes))
    }

    /// What the row says under the name.
    private var state: String {
        switch transfer.state {
        case "done": "Done"
        case "failed": transfer.errorMessage.isEmpty ? "Failed" : "Failed: \(transfer.errorMessage)"
        case "cancelled": "Cancelled"
        default: "Waiting"
        }
    }

    /// How much has gone, and how much there is.
    private var size: String {
        let done = transfer.direction == "toPhone" ? transfer.bytesSent : transfer.bytesReceived
        let sent = ByteCountFormatter.string(fromByteCount: Int64(done), countStyle: .file)
        guard transfer.totalBytes > 0 else { return sent }
        let total = ByteCountFormatter.string(fromByteCount: Int64(transfer.totalBytes), countStyle: .file)
        return "\(sent) of \(total)"
    }
}
