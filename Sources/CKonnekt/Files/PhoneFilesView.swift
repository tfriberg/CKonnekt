import CKonnektKit
import SwiftUI

/// The folders and files on the phone.
///
/// The places are on the left, the contents of the folder that is open on
/// the right. A file is pulled to the Mac when it is chosen.
struct PhoneFilesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= Self.twoColumnWidth {
                wideLayout
            } else {
                // At the smallest window the two columns do not fit side by
                // side. The places then sit above the files, so the sidebar
                // keeps its width and nothing is cut off.
                VStack(spacing: 0) {
                    places
                        .frame(height: 160)
                    Divider()
                    contents
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .gridArea("page")
        .navigationTitle("Phone Files")
        .navigationSubtitle(
            model.selectedDevice.map { model.deviceDisplayName(for: $0.id) } ?? "No phone selected"
        )
        .toolbar {
            Button {
                model.goUpOneFolder()
            } label: {
                Label("Back", systemImage: "chevron.left")
            }
            .disabled(model.canGoUp == false)
            .help("Go to the folder above")
        }
        .task {
            // The phone is asked for its files, so the browser has
            // something to show.
            model.requestPhoneFiles()
        }
    }

    /// The two columns side by side.
    private var wideLayout: some View {
        HSplitView {
            places
                .frame(minWidth: 160, idealWidth: 220, maxWidth: 300)
            contents
                .frame(minWidth: 300, maxWidth: .infinity)
        }
    }

    /// The width at which the two columns fit side by side.
    ///
    /// The places keep 160 points and the files 300, so the columns need
    /// 460 points and a little room for the divider. Every window the app
    /// allows is wide enough for them.
    private static let twoColumnWidth: CGFloat = 500

    /// The folders the phone shares.
    private var places: some View {
        List(model.phoneFilePlaces, selection: Binding(
            get: { model.fileBrowserPath },
            set: { path in
                guard let path else { return }
                model.openPhoneFolder(path)
            }
        )) { place in
            Label(place.name, systemImage: "folder")
                .tag(place.path)
        }
        .accessibilityLabel("Places on your phone")
    }

    /// The files in the folder that is open.
    private var contents: some View {
        Group {
            if model.isReadingPhoneFiles {
                ProgressView("Reading the phone…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.fileBrowserError {
                ContentUnavailableView {
                    Label("The phone could not be read", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { model.requestPhoneFiles() }
                }
            } else if model.fileBrowserEntries.isEmpty {
                ContentUnavailableView {
                    Label("No files", systemImage: "folder")
                } description: {
                    Text("This folder is empty")
                }
            } else {
                List(model.fileBrowserEntries) { entry in
                    PhoneFileRow(entry: entry)
                }
            }
        }
    }
}

/// One file on the phone.
private struct PhoneFileRow: View {
    @Environment(AppModel.self) private var model
    let entry: SftpEntry

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: entry.isDirectory ? "folder.fill" : "doc")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(entry.name)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.md)
            if entry.isDirectory == false {
                Button("Pull") { model.pullFileFromPhone(entry) }
                    .help("Put this file on the Mac")
            }
        }
        .padding(.vertical, Space.xs)
        .contentShape(Rectangle())
        .onTapGesture {
            guard entry.isDirectory else { return }
            model.openPhoneFolder(entry.path)
        }
    }

    /// The size and the date under the name.
    private var detail: String {
        var parts: [String] = []
        if entry.isDirectory == false {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
        }
        if let modified = entry.modified {
            parts.append(RelativeTime.describe(modified))
        }
        return parts.joined(separator: " · ")
    }
}
