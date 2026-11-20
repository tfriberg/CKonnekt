import AppKit
import OsxConnectKit
import SwiftData
import SwiftUI

/// The last things that were on a clipboard, on either side.
///
/// The list keeps the newest twenty. Copy puts an entry back on the Mac
/// clipboard, and Send Clipboard Now pushes what is there to the phone.
struct ClipboardView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \ClipboardEntry.timestamp, order: .reverse) private var entries: [ClipboardEntry]

    var body: some View {
        Group {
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
        .gridArea("page")
        .navigationTitle("Clipboard")
        .toolbar {
            Button {
                model.sendClipboardNow()
            } label: {
                Label("Send Clipboard Now", systemImage: "paperplane")
            }
            .disabled(model.canSendClipboard == false)
            .help("Send what is on the Mac clipboard to your phone")
        }
    }
}

/// One entry: what it was, where it came from, and a Copy button.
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
            Button("Copy") { model.copyLocally(entry) }
                .help(entry.kind == "image" ? "Put this image back on the clipboard" : "Put this text back on the clipboard")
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
