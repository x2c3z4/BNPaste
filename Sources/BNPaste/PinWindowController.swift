import AppKit
import BNPasteCore
import Foundation
import QuartzCore

@MainActor
protocol PinWindowControllerDelegate: AnyObject {
    func pinWindowDidRequestCopy(_ controller: PinWindowController, imageResult: CompositedImageResult)
    func pinWindowDidRequestSave(_ controller: PinWindowController, imageResult: CompositedImageResult)
    func pinWindowDidRequestReEdit(_ controller: PinWindowController, imageResult: CompositedImageResult)
    func pinWindowDidRequestHideAll(_ controller: PinWindowController)
    func pinWindowDidClose(_ controller: PinWindowController)
    func pinDoubleClickAction() -> PinDoubleClickAction
}

@MainActor
private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class PinImageCanvasView: NSView {
    var onDoubleClick: (() -> Void)?
    var onScrollZoom: ((CGFloat) -> Void)?
    var onScrollOpacity: ((CGFloat) -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    var onKeyAction: ((NSEvent) -> Bool)?

    private let imageLayer = CALayer()
    private let flashLayer = CALayer()
    private let borderLayer = CALayer()
    private var transformState: PinTransformState
    private var isHovered: Bool = false
    private var pendingDragMouseDownEvent: NSEvent?
    private var trackingAreaRef: NSTrackingArea?

    init(frame: CGRect, cgImage: CGImage, transformState: PinTransformState, imageHasTransparency: Bool) {
        self.transformState = transformState
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true

        imageLayer.contents = cgImage
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        imageLayer.isOpaque = !imageHasTransparency
        imageLayer.allowsEdgeAntialiasing = false

        flashLayer.backgroundColor = NSColor.white.cgColor
        flashLayer.opacity = 0

        borderLayer.backgroundColor = nil

        layer?.addSublayer(imageLayer)
        layer?.addSublayer(flashLayer)
        layer?.addSublayer(borderLayer)

        updateLayerGeometry()
        updateBorderAppearance()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        updateLayerGeometry()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateLayerGeometry()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncBackingScale()
    }

    private func syncBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = scale
        imageLayer.contentsScale = scale
        flashLayer.contentsScale = scale
        borderLayer.contentsScale = scale
        CATransaction.commit()
    }

    func updateImage(_ cgImage: CGImage, hasTransparency: Bool, transformState: PinTransformState) {
        self.transformState = transformState
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = cgImage
        imageLayer.isOpaque = !hasTransparency
        CATransaction.commit()
        updateLayerGeometry()
    }

    func updateTransformState(_ transformState: PinTransformState) {
        self.transformState = transformState
        updateLayerGeometry()
    }

    func playCopyFlash() {
        flashLayer.removeAnimation(forKey: "copyFlash")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flashLayer.opacity = 0
        CATransaction.commit()

        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = Float(0.42)
        animation.toValue = Float(0.0)
        animation.duration = 0.16
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        flashLayer.add(animation, forKey: "copyFlash")
    }

    func releaseRenderResources() {
        pendingDragMouseDownEvent = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flashLayer.removeAllAnimations()
        imageLayer.contents = nil
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isHovered else { return }
        isHovered = true
        updateBorderAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        guard isHovered else { return }
        isHovered = false
        updateBorderAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        window?.orderFrontRegardless()
        window?.makeKey()
        window?.makeFirstResponder(self)
        if event.clickCount == 2 {
            pendingDragMouseDownEvent = nil
            onDoubleClick?()
            return
        }
        pendingDragMouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragInitiatingEvent = pendingDragMouseDownEvent else {
            return
        }
        pendingDragMouseDownEvent = nil
        window?.performDrag(with: dragInitiatingEvent)
    }

    override func mouseUp(with event: NSEvent) {
        pendingDragMouseDownEvent = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.orderFrontRegardless()
        window?.makeKey()
        window?.makeFirstResponder(self)
        onContextMenu?(event)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
        guard abs(delta) > 0.05 else { return }
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command) {
            onScrollOpacity?(delta)
        } else {
            onScrollZoom?(delta)
        }
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    private func updateLayerGeometry() {
        let isRotated = transformState.quarterTurns % 2 == 1
        let drawWidth = isRotated ? bounds.height : bounds.width
        let drawHeight = isRotated ? bounds.width : bounds.height
        let angleRadians = -CGFloat(transformState.quarterTurns) * (.pi * 0.5)
        let scaleX: CGFloat = transformState.flipHorizontal ? -1 : 1
        let scaleY: CGFloat = transformState.flipVertical ? -1 : 1

        var transform = CATransform3DIdentity
        transform = CATransform3DRotate(transform, angleRadians, 0, 0, 1)
        transform = CATransform3DScale(transform, scaleX, scaleY, 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.transform = CATransform3DIdentity
        imageLayer.bounds = CGRect(x: 0, y: 0, width: drawWidth, height: drawHeight)
        imageLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        imageLayer.transform = transform
        flashLayer.frame = bounds
        borderLayer.frame = bounds
        CATransaction.commit()
    }

    private func updateBorderAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let borderColor = isHovered
                ? NSColor.controlAccentColor.withAlphaComponent(0.85)
                : NSColor.black.withAlphaComponent(0.22)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            borderLayer.borderColor = borderColor.cgColor
            borderLayer.borderWidth = isHovered ? 2.0 : 1.0
            CATransaction.commit()
        }
    }
}

@MainActor
final class PinWindowController {
    let id = UUID()
    weak var delegate: PinWindowControllerDelegate?

    private(set) var imageResult: CompositedImageResult
    private var transformState = PinTransformState()
    private var imageHasTransparency: Bool
    private let panel: PinPanel
    private let canvasView: PinImageCanvasView
    private var isClickThrough = false

    var windowNumber: Int { panel.windowNumber }
    var isVisible: Bool { panel.isVisible }

    init(imageResult: CompositedImageResult, initialFrame: CGRect, delegate: PinWindowControllerDelegate) {
        self.imageResult = imageResult
        self.delegate = delegate
        let hasTransparency = ImageCompositor.imageContainsTransparentPixels(imageResult.cgImage)
        self.imageHasTransparency = hasTransparency

        let createdPanel = PinPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        createdPanel.isOpaque = !hasTransparency
        createdPanel.backgroundColor = hasTransparency ? .clear : .black
        createdPanel.hasShadow = true
        createdPanel.isMovable = true
        createdPanel.level = .floating
        createdPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        createdPanel.hidesOnDeactivate = false
        createdPanel.isReleasedWhenClosed = false

        let createdCanvas = PinImageCanvasView(
            frame: CGRect(origin: .zero, size: initialFrame.size),
            cgImage: imageResult.cgImage,
            transformState: transformState,
            imageHasTransparency: hasTransparency
        )
        createdCanvas.autoresizingMask = [.width, .height]
        createdPanel.contentView = createdCanvas

        self.panel = createdPanel
        self.canvasView = createdCanvas
        wireCallbacks()
    }

    func show() {
        panel.orderFrontRegardless()
        if NSApp.isActive {
            panel.makeKey()
            panel.makeFirstResponder(canvasView)
        }
    }

    func hide() {
        panel.orderOut(nil)
    }

    func close() {
        canvasView.onDoubleClick = nil
        canvasView.onScrollZoom = nil
        canvasView.onScrollOpacity = nil
        canvasView.onContextMenu = nil
        canvasView.onKeyAction = nil
        canvasView.releaseRenderResources()
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
        delegate?.pinWindowDidClose(self)
    }

    func updateImage(_ updatedResult: CompositedImageResult) {
        imageResult = updatedResult
        let hasTransparency = ImageCompositor.imageContainsTransparentPixels(updatedResult.cgImage)
        imageHasTransparency = hasTransparency
        panel.isOpaque = !hasTransparency
        panel.backgroundColor = hasTransparency ? .clear : .black
        canvasView.updateImage(updatedResult.cgImage, hasTransparency: hasTransparency, transformState: transformState)
        applyTransformLayout(announceMetric: nil)
        panel.invalidateShadow()
    }

    private func wireCallbacks() {
        canvasView.onDoubleClick = { [weak self] in
            guard let self else { return }
            let action = self.delegate?.pinDoubleClickAction() ?? .copyToClipboard
            switch action {
            case .copyToClipboard:
                self.copyTransformedToClipboard()
            case .copyAndClose:
                self.copyTransformedToClipboard()
                self.close()
            case .closeWindow:
                self.close()
            }
        }

        canvasView.onScrollZoom = { [weak self] delta in
            guard let self else { return }
            self.transformState.applyZoomStep(delta: delta)
            let percent = Int((self.transformState.zoomScale * 100).rounded())
            self.applyTransformLayout(announceMetric: "缩放 \(percent)%")
        }

        canvasView.onScrollOpacity = { [weak self] delta in
            guard let self else { return }
            self.transformState.applyOpacityStep(delta: delta)
            self.panel.alphaValue = self.transformState.opacity
            let percent = Int((self.transformState.opacity * 100).rounded())
            HUDToastManager.shared.show(
                message: "透明度 \(percent)%",
                duration: 0.85,
                nearPoint: CGPoint(x: self.panel.frame.midX, y: self.panel.frame.maxY)
            )
        }

        canvasView.onContextMenu = { [weak self] event in
            self?.presentContextMenu(for: event)
        }

        canvasView.onKeyAction = { [weak self] event in
            self?.handleKeyDown(event) ?? false
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 {
            close()
            return true
        }
        guard let chars = event.charactersIgnoringModifiers?.lowercased() else {
            return false
        }
        if flags.contains(.command) {
            switch chars {
            case "c":
                copyTransformedToClipboard()
                return true
            case "s":
                delegate?.pinWindowDidRequestSave(self, imageResult: currentExportResult())
                return true
            case "w":
                close()
                return true
            default:
                return false
            }
        }
        switch chars {
        case "0":
            resetTransform()
            return true
        case "1":
            transformState.rotateCounterClockwise()
            applyTransformLayout(announceMetric: "左转 90°")
            return true
        case "2":
            transformState.rotateClockwise()
            applyTransformLayout(announceMetric: "右转 90°")
            return true
        case "3":
            transformState.flipHorizontal.toggle()
            applyTransformLayout(announceMetric: "水平翻转")
            return true
        case "4":
            transformState.flipVertical.toggle()
            applyTransformLayout(announceMetric: "垂直翻转")
            return true
        case "e":
            delegate?.pinWindowDidRequestReEdit(self, imageResult: currentExportResult())
            return true
        default:
            return false
        }
    }

    private func copyTransformedToClipboard() {
        triggerCopyFlash()
        delegate?.pinWindowDidRequestCopy(self, imageResult: currentExportResult())
    }

    private func triggerCopyFlash() {
        canvasView.playCopyFlash()
    }

    private func resetTransform() {
        transformState.reset()
        panel.alphaValue = 1.0
        applyTransformLayout(announceMetric: "已重置 100%")
    }

    private func applyTransformLayout(announceMetric: String?) {
        let oldCenter = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        let nextSize = transformState.displaySize(forBaseSize: imageResult.pointSize)
        let nextFrame = CGRect(
            x: oldCenter.x - nextSize.width * 0.5,
            y: oldCenter.y - nextSize.height * 0.5,
            width: nextSize.width,
            height: nextSize.height
        )
        panel.setFrame(nextFrame, display: false)
        canvasView.updateTransformState(transformState)
        if let metricText = announceMetric {
            HUDToastManager.shared.show(
                message: metricText,
                duration: 0.85,
                nearPoint: CGPoint(x: nextFrame.midX, y: nextFrame.maxY)
            )
        }
    }

    private func currentExportResult() -> CompositedImageResult {
        let needsTransform = transformState.quarterTurns != 0
            || transformState.flipHorizontal
            || transformState.flipVertical
        guard needsTransform else {
            return imageResult
        }
        let sourceWidth = imageResult.cgImage.width
        let sourceHeight = imageResult.cgImage.height
        let isRotated = transformState.quarterTurns % 2 == 1
        let destWidth = isRotated ? sourceHeight : sourceWidth
        let destHeight = isRotated ? sourceWidth : sourceHeight
        let colorSpace = imageResult.cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: nil,
            width: destWidth,
            height: destHeight,
            bitsPerComponent: 8,
            bytesPerRow: destWidth * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return imageResult
        }
        context.translateBy(x: CGFloat(destWidth) * 0.5, y: CGFloat(destHeight) * 0.5)
        let angleRadians = -CGFloat(transformState.quarterTurns) * (.pi * 0.5)
        context.rotate(by: angleRadians)
        context.scaleBy(
            x: transformState.flipHorizontal ? -1 : 1,
            y: transformState.flipVertical ? -1 : 1
        )
        context.draw(
            imageResult.cgImage,
            in: CGRect(
                x: -CGFloat(sourceWidth) * 0.5,
                y: -CGFloat(sourceHeight) * 0.5,
                width: CGFloat(sourceWidth),
                height: CGFloat(sourceHeight)
            )
        )
        guard let transformedImage = context.makeImage() else {
            return imageResult
        }
        let pointSize = CGSize(
            width: CGFloat(destWidth) / imageResult.scaleFactor,
            height: CGFloat(destHeight) / imageResult.scaleFactor
        )
        return CompositedImageResult(
            cgImage: transformedImage,
            pointSize: pointSize,
            scaleFactor: imageResult.scaleFactor
        )
    }

    private func presentContextMenu(for event: NSEvent) {
        let menu = NSMenu(title: "贴图操作")

        let copyItem = NSMenuItem(title: "复制到剪贴板", action: #selector(menuCopy), keyEquivalent: "c")
        copyItem.target = self
        menu.addItem(copyItem)

        let editItem = NSMenuItem(title: "二次标注 / 空白抹除", action: #selector(menuReEdit), keyEquivalent: "e")
        editItem.target = self
        menu.addItem(editItem)

        let saveItem = NSMenuItem(title: "保存为 PNG...", action: #selector(menuSave), keyEquivalent: "s")
        saveItem.target = self
        menu.addItem(saveItem)

        menu.addItem(.separator())

        let resetItem = NSMenuItem(title: "重置 100%", action: #selector(menuReset), keyEquivalent: "0")
        resetItem.target = self
        menu.addItem(resetItem)

        let rotateLeftItem = NSMenuItem(title: "逆时针旋转 90°", action: #selector(menuRotateLeft), keyEquivalent: "1")
        rotateLeftItem.target = self
        menu.addItem(rotateLeftItem)

        let rotateRightItem = NSMenuItem(title: "顺时针旋转 90°", action: #selector(menuRotateRight), keyEquivalent: "2")
        rotateRightItem.target = self
        menu.addItem(rotateRightItem)

        let flipHItem = NSMenuItem(title: "水平翻转", action: #selector(menuFlipH), keyEquivalent: "3")
        flipHItem.target = self
        menu.addItem(flipHItem)

        let flipVItem = NSMenuItem(title: "垂直翻转", action: #selector(menuFlipV), keyEquivalent: "4")
        flipVItem.target = self
        menu.addItem(flipVItem)

        let opacityMenuItem = NSMenuItem(title: "透明度", action: nil, keyEquivalent: "")
        let opacitySubmenu = NSMenu(title: "透明度")
        for percent in [100, 85, 70, 50, 30] {
            let option = NSMenuItem(title: "\(percent)%", action: #selector(menuSetOpacity(_:)), keyEquivalent: "")
            option.target = self
            option.tag = percent
            if Int((transformState.opacity * 100).rounded()) == percent {
                option.state = .on
            }
            opacitySubmenu.addItem(option)
        }
        opacityMenuItem.submenu = opacitySubmenu
        menu.addItem(opacityMenuItem)

        let clickThroughItem = NSMenuItem(
            title: isClickThrough ? "关闭鼠标穿透" : "鼠标穿透（可从菜单栏恢复）",
            action: #selector(menuToggleClickThrough),
            keyEquivalent: ""
        )
        clickThroughItem.target = self
        menu.addItem(clickThroughItem)

        menu.addItem(.separator())

        let hideAllItem = NSMenuItem(title: "隐藏所有贴图", action: #selector(menuHideAll), keyEquivalent: "")
        hideAllItem.target = self
        menu.addItem(hideAllItem)

        let closeItem = NSMenuItem(title: "关闭贴图", action: #selector(menuClose), keyEquivalent: "")
        closeItem.target = self
        menu.addItem(closeItem)

        NSMenu.popUpContextMenu(menu, with: event, for: canvasView)
    }

    func setClickThrough(_ enabled: Bool) {
        isClickThrough = enabled
        panel.ignoresMouseEvents = enabled
    }

    @objc private func menuCopy() {
        copyTransformedToClipboard()
    }

    @objc private func menuReEdit() {
        delegate?.pinWindowDidRequestReEdit(self, imageResult: currentExportResult())
    }

    @objc private func menuSave() {
        delegate?.pinWindowDidRequestSave(self, imageResult: currentExportResult())
    }

    @objc private func menuReset() {
        resetTransform()
    }

    @objc private func menuRotateLeft() {
        transformState.rotateCounterClockwise()
        applyTransformLayout(announceMetric: "左转 90°")
    }

    @objc private func menuRotateRight() {
        transformState.rotateClockwise()
        applyTransformLayout(announceMetric: "右转 90°")
    }

    @objc private func menuFlipH() {
        transformState.flipHorizontal.toggle()
        applyTransformLayout(announceMetric: "水平翻转")
    }

    @objc private func menuFlipV() {
        transformState.flipVertical.toggle()
        applyTransformLayout(announceMetric: "垂直翻转")
    }

    @objc private func menuSetOpacity(_ sender: NSMenuItem) {
        let opacityValue = CGFloat(sender.tag) / 100.0
        transformState.opacity = PinTransformState.clampOpacity(opacityValue)
        panel.alphaValue = transformState.opacity
    }

    @objc private func menuToggleClickThrough() {
        setClickThrough(!isClickThrough)
        HUDToastManager.shared.show(message: isClickThrough ? "已开启鼠标穿透" : "已关闭鼠标穿透")
    }

    @objc private func menuHideAll() {
        delegate?.pinWindowDidRequestHideAll(self)
    }

    @objc private func menuClose() {
        close()
    }
}
