import AppKit
import OsxConnectKit

/// The view on the menu bar icon that takes a file drop.
///
/// A SwiftUI menu bar extra cannot be a drop target, so the icon is an
/// AppKit status item with a view of its own on top of it. The view draws
/// the icon and the highlight, and leaves the clicks to the button.
final class StatusItemDropView: NSView {
    /// What happens to the files that were dropped.
    var onDrop: (([URL]) -> Void)?
    /// What happens when a drop carries more files than the app will take.
    var onRefused: ((String) -> Void)?

    /// True while a drag is over the icon.
    private var isHighlighted = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The click belongs to the menu bar button, not to this view.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo?) -> NSDragOperation {
        guard let sender, let urls = fileURLs(from: sender), urls.isEmpty == false else { return [] }
        isHighlighted = true
        needsDisplay = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isHighlighted = false
        needsDisplay = true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = fileURLs(from: sender) else { return false }
        return urls.isEmpty == false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHighlighted = false
        needsDisplay = true
        guard let urls = fileURLs(from: sender) else { return false }
        let files = DroppedFiles.expand(urls)
        guard files.isEmpty == false else { return false }
        guard files.count <= DroppedFiles.maximumFiles else {
            onRefused?(
                "Only \(DroppedFiles.maximumFiles) files can be sent at once. "
                    + "\(files.count) files were dropped."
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

    /// The icon, and the highlight while a drag is over it.
    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
            NSBezierPath(
                roundedRect: bounds.insetBy(dx: -3, dy: -1),
                xRadius: 5,
                yRadius: 5
            ).fill()
        }

        let symbol = NSImage(
            systemSymbolName: "iphone.gen3",
            accessibilityDescription: "OsxConnect"
        )?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        )
        guard let symbol else { return }
        let size = symbol.size
        let origin = NSPoint(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2
        )
        symbol.draw(in: NSRect(origin: origin, size: size))
    }
}
