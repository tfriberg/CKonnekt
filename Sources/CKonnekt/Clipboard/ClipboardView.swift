import AppKit
import CKonnektKit
import SwiftData
import SwiftUI

/// The last things that were on a clipboard, on either side.
///
/// The list keeps the newest twenty. Automatic sharing is off by default;
/// when the user opts in, newly copied text goes to the selected phone.
/// Manual sends remain available either way.
struct ClipboardView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \ClipboardEntry.timestamp, order: .reverse) private var entries: [ClipboardEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            current
            Divider()
            history
        }
        .gridArea("page")
        .navigationTitle("Clipboard")
        .toolbar {
            Button {
                model.sendClipboardNow()
            } label: {
                Label("Send to Device", systemImage: "paperplane")
            }
            .disabled(model.canSendClipboard == false || model.selectedDevice?.status != .connected)
            .help("Send what is on the Mac clipboard to the selected device")
        }
    }

    /// What is on the Mac clipboard right now, and the button that sends it.
    private var current: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("On this Mac")
                        .font(.headline)
                        .gridProbe("section", area: "page")
                    if let device = model.selectedDevice {
                        Text("Sends to \(model.deviceDisplayName(for: device.id))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No paired device is selected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Send to Device") { model.sendClipboardNow() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.canSendClipboard == false || model.selectedDevice?.status != .connected)
                    .help("Put what is on the Mac clipboard on the selected device, where you can paste it")
            }
            preview
                .gridProbe("clipboard-preview", area: "page", edge: nil)
            Toggle("Share new copied text automatically", isOn: $model.sharesClipboardAutomatically)
                .disabled(model.selectedDevice == nil)
                .help("When on, newly copied text is sent automatically while the selected device is connected")
            Text(model.sharesClipboardAutomatically
                 ? automaticSharingDescription
                 : "Nothing is sent automatically. Use Send to Device when you want to share the clipboard.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .gridProbe("clipboard-promise", area: "page", edge: nil)
            deliveryStatus
            if model.clipboardCanRetry {
                Button("Retry to \(model.clipboardRetryTargetName)") {
                    model.retryClipboard()
                }
                .buttonStyle(.borderedProminent)
                .help("Send the same value again to the device used by the failed attempt")
            }
        }
        .padding(Space.margin)
    }

    /// What automatic sharing can promise while the phone may be offline.
    private var automaticSharingDescription: String {
        guard let device = model.selectedDevice else {
            return "Choose a paired device before turning on automatic sharing."
        }
        return "New copied text is sent automatically while \(model.deviceDisplayName(for: device.id)) is connected. Copies made while it is offline are not queued. Manual Send is still available."
    }

    /// The truthful result of the last clipboard attempt.
    private var deliveryStatus: some View {
        Label(model.clipboardDeliveryDescription, systemImage: deliverySymbol)
            .font(.caption)
            .foregroundStyle(model.clipboardDeliveryIsFailed ? .red : .secondary)
    }

    /// The symbol that matches the last clipboard result.
    private var deliverySymbol: String {
        switch model.clipboardDelivery {
        case .idle: "circle"
        case .sending: "clock"
        case .sent: "checkmark.circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    /// A short look at what is on the Mac clipboard.
    @ViewBuilder
    private var preview: some View {
        if model.clipboardNow.hasImage,
           let data = model.clipboardNow.image,
           let picture = NSImage(data: data) {
            Image(nsImage: picture)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxHeight: 120)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control))
                .accessibilityLabel("The picture on the Mac clipboard")
        } else if model.clipboardNow.hasText {
            Text(model.clipboardNow.text)
                .textSelection(.enabled)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("The clipboard is empty")
                .foregroundStyle(.secondary)
        }
    }

    /// The last things that were on a clipboard, on either side.
    @ViewBuilder
    private var history: some View {
        if entries.isEmpty {
            ContentUnavailableView {
                Label("No clipboard history", systemImage: "doc.on.clipboard")
            } description: {
                Text("Clipboard history will appear here")
            }
        } else {
            List(entries) { entry in
                ClipboardRow(entry: entry)
            }
        }
    }
}

/// One entry: what it was, where it came from, and what can be done with it.
private struct ClipboardRow: View {
    @Environment(AppModel.self) private var model
    let entry: ClipboardEntry

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityLabel(entry.source == "phone" ? "From your device" : "From this Mac")
            VStack(alignment: .leading, spacing: Space.xs) {
                if entry.kind == "image", let data = entry.imageData, let picture = NSImage(data: data) {
                    Image(nsImage: picture)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 120)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.control))
                } else {
                    Text(entry.kind == "image" ? "Image" : entry.content)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                HStack(spacing: Space.xs) {
                    Text(RelativeTime.describe(entry.timestamp))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if entry.deviceId.isEmpty == false {
                        Text("· \(model.deviceName(for: entry.deviceId))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: Space.md)
            HStack(spacing: Space.sm) {
                Button("Copy") { model.copyLocally(entry) }
                    .help(entry.kind == "image" ? "Put this image back on the clipboard" : "Put this text back on the clipboard")
                    .accessibilityLabel(entry.kind == "image" ? "Copy this image" : "Copy this text")
                Button("Send") { model.sendClipboardEntry(entry) }
                    .disabled(model.selectedDevice?.status != .connected)
                    .help("Put this on the selected device, where you can paste it")
                    .accessibilityLabel(sendAccessibilityLabel)
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// The target named for VoiceOver.
    private var sendAccessibilityLabel: String {
        guard let device = model.selectedDevice else { return "Send to the selected device" }
        return "Send to \(model.deviceDisplayName(for: device.id))"
    }

    /// The symbol that says what the entry is.
    ///
    /// A text that came from a device shows the kind of device it came
    /// from, the same icon the dashboard uses for it.
    private var symbol: String {
        switch entry.kind {
        case "image": return "photo"
        default:
            guard entry.source == "phone" else { return "laptopcomputer" }
            let type = model.devices.first { $0.id == entry.deviceId }?.type ?? ""
            return DeviceKind(rawType: type).symbol
        }
    }
}
