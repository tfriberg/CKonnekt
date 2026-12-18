import CKonnektKit
import SwiftUI

/// The split between the places and the files on the phone.
///
/// The places and the files are the same width to begin with, and the
/// divider between them can be dragged, so the places can be made narrower
/// or wider.
enum PhoneFilesLayout {
    /// The width of the line between the two columns.
    ///
    /// The line is thin and the area around it is wider, so it is easy to
    /// take hold of.
    static let dividerWidth: CGFloat = 8
    /// The narrowest the places may become.
    ///
    /// A folder name still has to fit in it, even when the window is made
    /// narrow.
    static let placesMinWidth: CGFloat = 180
    /// The narrowest the files may become.
    ///
    /// A file name and its details need room to be read in.
    static let contentsMinWidth: CGFloat = 300
    /// The width at which the two columns fit side by side.
    ///
    /// The places keep 180 points and the files 300, so the columns need
    /// 480 points and a little room for the divider. Every window the app
    /// allows is wide enough for them.
    static let twoColumnWidth: CGFloat = 500

    /// The name of the space the two columns are measured in.
    ///
    /// The space belongs to the two columns and not to the line between
    /// them, so the place of the pointer does not move when the line is
    /// dragged.
    static let columnsSpace = "files-columns"

    /// The width of the places.
    ///
    /// The places take the share the divider leaves them, within the room
    /// the two columns have. The width sits on the 4 pt grid, so the edge
    /// of the files sits on it too.
    static func placesWidth(fraction: CGFloat, room: CGFloat) -> CGFloat {
        let wanted = room * fraction
        let upper = max(placesMinWidth, room - contentsMinWidth)
        let clamped = min(max(wanted, placesMinWidth), upper)
        return (clamped / 4).rounded(.down) * 4
    }
}

/// The folders and files on the phone.
///
/// The places are on the left, the contents of the folder that is open on
/// the right. A file is pulled to the Mac when it is chosen.
struct PhoneFilesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= PhoneFilesLayout.twoColumnWidth {
                wideLayout(width: proxy.size.width, height: proxy.size.height)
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
    ///
    /// The places and the files are the same width to begin with, and the
    /// divider between them can be dragged, so the places can be made
    /// narrower or wider. The places keep a width that fits a folder name,
    /// even when the window is made narrow, and the files keep enough room
    /// to be read in.
    ///
    /// The two columns take the whole page. A folder with nothing in it
    /// shows an empty view, and that view must not take the height away
    /// from the places beside it, or the places are cut off.
    private func wideLayout(width: CGFloat, height: CGFloat) -> some View {
        let room = max(0, width - PhoneFilesLayout.dividerWidth)
        let placesWidth = PhoneFilesLayout.placesWidth(
            fraction: model.phoneFilesPlacesFraction,
            room: room
        )
        return HStack(spacing: 0) {
            places
                .frame(width: placesWidth)
                .gridProbe("places", area: "files-columns", edge: nil)
            SplitDivider(
                space: PhoneFilesLayout.columnsSpace,
                leadingWidth: placesWidth,
                onMove: { newWidth in
                    let width = PhoneFilesLayout.placesWidth(fraction: newWidth / room, room: room)
                    model.phoneFilesPlacesFraction = width / room
                }
            )
            .frame(width: PhoneFilesLayout.dividerWidth)
            contents
                .frame(maxWidth: .infinity)
                .gridProbe("contents", area: "files-columns", edge: nil)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .coordinateSpace(name: PhoneFilesLayout.columnsSpace)
        .gridArea("files-columns", inset: 0)
    }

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
        // The column takes the whole height of the page, whatever it shows.
        // An empty view must not take the height away from the places
        // beside it and cut them off.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
