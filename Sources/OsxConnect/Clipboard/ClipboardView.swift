import AppKit
import OsxConnectKit
import SwiftData
import SwiftUI

/// The last things that were on a clipboard, on either side.
///
/// The list keeps the newest twenty. Nothing goes to the phone on its own:
/// the page shows what is on the Mac clipboard, and the user sends it when
/// they want it pasted there.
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
                Label("Send to Phone", systemImage: "paperplane")
            }
            .disabled(model.canSendClipboard == false)
            .help("Send what is on the Mac clipboard to your phone")
        }
    }

    /// What is on the Mac clipboard right now, and the button that sends it.
    private var current: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Text("On this Mac")
                    .font(.headline)
                    .gridProbe("section", area: "page")
                Spacer()
                Button("Send to phone") { model.sendClipboardNow() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.canSendClipboard == false)
                    .help("Put what is on the Mac clipboard on your phone, where you can paste it")
            }
            preview
                .gridProbe("clipboard", area: "page")
            Text("Nothing is sent to your phone until you send it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .gridProbe("promise", area: "page")
            if let notice = model.clipboardNotice {
                Label(notice, systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(notice)
            }
        }
        .padding(Space.margin)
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
                .clipShape(RoundedRectangle(cornerRadius: 8))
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
                .accessibilityLabel(entry.source == "phone" ? "From your phone" : "From this Mac")
            VStack(alignment: .leading, spacing: Space.xs) {
                if entry.kind == "image", let data = entry.imageData, let picture = NSImage(data: data) {
                    Image(nsImage: picture)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Text(entry.kind == "image" ? "Image" : entry.content)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                Text(RelativeTime.describe(entry.timestamp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.md)
            HStack(spacing: Space.sm) {
                Button("Copy") { model.copyLocally(entry) }
                    .help(entry.kind == "image" ? "Put this image back on the clipboard" : "Put this text back on the clipboard")
                Button("Send") { model.sendClipboardEntry(entry) }
                    .help("Put this on your phone, where you can paste it")
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// The symbol that says what the entry is.
    private var symbol: String {
        switch entry.kind {
        case "image": return "photo"
        default: return entry.source == "phone" ? "iphone.gen3" : "laptopcomputer"
        }
    }
}
