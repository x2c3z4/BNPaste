import AppKit
import Foundation

@MainActor
final class HUDToastManager {
    static let shared = HUDToastManager()
    private var panel: NSPanel?
    private var label: NSTextField?
    private var hideTask: Task<Void, Never>?

    private init() {}

    func show(message: String, duration: TimeInterval = 1.35, nearPoint: CGPoint? = nil) {
        hideTask?.cancel()

        let hudPanel = ensurePanel()
        guard let hudLabel = label else { return }
        hudLabel.stringValue = message
        hudLabel.sizeToFit()

        let panelWidth = max(120, hudLabel.frame.width + 36)
        let panelHeight: CGFloat = 38
        hudLabel.frame = CGRect(
            x: 18,
            y: (panelHeight - hudLabel.frame.height) * 0.5,
            width: hudLabel.frame.width,
            height: hudLabel.frame.height
        )

        let anchorScreen = screenContaining(point: nearPoint ?? NSEvent.mouseLocation) ?? NSScreen.main
        let visibleFrame = anchorScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let originX: CGFloat
        let originY: CGFloat
        if let customPoint = nearPoint {
            originX = min(max(customPoint.x - panelWidth * 0.5, visibleFrame.minX + 16), visibleFrame.maxX - panelWidth - 16)
            originY = min(max(customPoint.y + 24, visibleFrame.minY + 24), visibleFrame.maxY - panelHeight - 24)
        } else {
            originX = visibleFrame.midX - panelWidth * 0.5
            originY = visibleFrame.minY + visibleFrame.height * 0.16
        }

        hudPanel.setFrame(CGRect(x: originX, y: originY, width: panelWidth, height: panelHeight), display: true)
        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { animationContext in
            animationContext.duration = 0.14
            hudPanel.animator().alphaValue = 1.0
        }

        let durationNanoseconds = UInt64(max(0.05, duration) * 1_000_000_000)
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: durationNanoseconds)
            guard !Task.isCancelled, let self, let activePanel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ animationContext in
                animationContext.duration = 0.22
                activePanel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    if activePanel.alphaValue <= 0.01 {
                        activePanel.orderOut(nil)
                    }
                }
            })
        }
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let createdPanel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 180, height: 38),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        createdPanel.isOpaque = false
        createdPanel.backgroundColor = .clear
        createdPanel.hasShadow = true
        createdPanel.ignoresMouseEvents = true
        createdPanel.level = .statusBar + 20
        createdPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let effectView = NSVisualEffectView(frame: CGRect(x: 0, y: 0, width: 180, height: 38))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 11
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.5
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        effectView.autoresizingMask = [.width, .height]

        let textField = NSTextField(labelWithString: "")
        textField.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        textField.textColor = NSColor.white.withAlphaComponent(0.95)
        textField.alignment = .center
        effectView.addSubview(textField)

        createdPanel.contentView = effectView
        panel = createdPanel
        label = textField
        return createdPanel
    }

    private func screenContaining(point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { screen in screen.frame.contains(point) }
    }
}
