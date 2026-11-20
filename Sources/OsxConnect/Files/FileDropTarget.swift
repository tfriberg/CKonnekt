import AppKit
import OsxConnectKit
import SwiftUI

/// The window that takes a file drop.
///
/// The menu bar icon is the place the reference app takes a drop, but a
/// menu bar that macOS puts in the wrong place cannot be used. The window
/// takes the same drop, so a file can always be sent to the phone.
struct FileDropTarget: NSViewRepresentable {
    /// What happens to the files that were dropped.
    let onDrop: ([URL]) -> Void

    func makeNSView(context: Context) -> DropView {
        let view = DropView()
        view.onDrop = onDrop
        return view
    }

    func updateNSView(_ view: DropView, context: Context) {
        view.onDrop = onDrop
    }
}

/// The view that takes the drop.
final class DropView: NSView {
    /// What happens to the files that were dropped.
    var onDrop: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo?) -> NSDragOperation {
        guard let sender, let urls = fileURLs(from: sender), urls.isEmpty == false else { return [] }
        return .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = fileURLs(from: sender) else { return false }
        return urls.isEmpty == false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = fileURLs(from: sender) else { return false }
        let files = DroppedFiles.expand(urls)
        guard files.isEmpty == false else { return false }
        guard files.count <= DroppedFiles.maximumFiles else {
            NSApp.presentError(
                NSError(
                    domain: "OsxConnect",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Only \(DroppedFiles.maximumFiles) files can be sent at once. "
                            + "\(files.count) files were dropped."]
                )
            )
            return false
        }
        onDrop?(files)
        return true
    }

    /// The files in the drag.
    private func fileURLs(from sender: NSDraggingInfo) -> [URL]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return sender.draggingPasteboard
            .readObjects(forClasses: [NSURL.self], options: options)?
            .compactMap { $0 as? URL }
    }
}
