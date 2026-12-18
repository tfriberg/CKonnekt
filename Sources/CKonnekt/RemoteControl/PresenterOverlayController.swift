import AppKit
import CKonnektKit

/// Shows the pointer that the phone moves during a presentation.
///
/// The overlay is a borderless, non-activating panel above ordinary windows.
/// It never takes focus and ignores the mouse, so it can sit over a slide
/// deck without changing what the presenter is doing.
@MainActor
final class PresenterOverlayController {
    private var panel: NSPanel?
    private let pointerView = PresenterPointerView()
    private var normalizedX = 0.5
    private var normalizedY = 0.5
    /// The upstream presenter hides the dot shortly after the phone stops
    /// moving it. A later movement starts again in the middle of the screen.
    private var hideTask: Task<Void, Never>?

    /// Moves the pointer, or hides it when the phone stops.
    func handle(_ request: PresenterRequest) {
        if request.stop {
            hideTask?.cancel()
            hideTask = nil
            hideOverlay()
            return
        }

        guard let screen = targetScreen() else { return }
        let ratio = screen.frame.width / max(screen.frame.height, 1)
        normalizedX += request.deltaX
        normalizedY += request.deltaY * ratio
        normalizedX = min(max(normalizedX, 0), 1)
        normalizedY = min(max(normalizedY, 0), 1)

        let overlay = makePanelIfNeeded(on: screen)
        pointerView.normalizedX = normalizedX
        pointerView.normalizedY = normalizedY
        pointerView.needsDisplay = true
        overlay.orderFrontRegardless()

        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard Task.isCancelled == false else { return }
            self?.hideTask = nil
            self?.hideOverlay()
        }
    }

    private func hideOverlay() {
        panel?.orderOut(nil)
        panel = nil
        normalizedX = 0.5
        normalizedY = 0.5
    }

    private func targetScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func makePanelIfNeeded(on screen: NSScreen) -> NSPanel {
        if let panel { return panel }

        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .screenSaver
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = pointerView
        panel.setFrame(screen.frame, display: true)
        self.panel = panel
        return panel
    }
}

/// The red dot drawn over the presentation.
private final class PresenterPointerView: NSView {
    var normalizedX = 0.5
    var normalizedY = 0.5

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let diameter = max(12, min(bounds.width, bounds.height) / 150)
        let dot = CGRect(
            x: normalizedX * bounds.width - diameter / 2,
            y: normalizedY * bounds.height - diameter / 2,
            width: diameter,
            height: diameter
        )
        let path = NSBezierPath(ovalIn: dot)
        NSColor.systemRed.withAlphaComponent(0.8).setFill()
        path.fill()
        NSColor.white.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}
