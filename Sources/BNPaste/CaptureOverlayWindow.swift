import AppKit
import Foundation

@MainActor
final class CaptureOverlayWindow: NSWindow {
    init(screenFrame: CGRect, canvasView: CaptureCanvasView) {
        super.init(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        setFrame(screenFrame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        contentView = canvasView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
