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
            Image(systemName: entry.source == "phone" ? "iphone.gen3" : "laptopcomputer")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityLabel(entry.source == "phone" ? "From your phone" : "From this Mac")
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(entry.content)
                    .textSelection(.enabled)
                    .lineLimit(2)
                Text(RelativeTime.describe(entry.timestamp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.md)
            Button("Copy") { model.copyLocally(entry) }
                .help("Put this text back on the clipboard")
        }
        .padding(.vertical, Space.xs)
    }
}
