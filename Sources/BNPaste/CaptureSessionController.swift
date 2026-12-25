import AppKit
import BNPasteCore
import Foundation

@MainActor
protocol CaptureSessionControllerDelegate: AnyObject {
    func captureSessionDidFinishCopy(_ result: CompositedImageResult)
    func captureSessionDidFinishPin(_ result: CompositedImageResult, screenFrame: CGRect)
    func captureSessionDidFinishSave(_ result: CompositedImageResult)
    func captureSessionDidCopyColorHex(_ hexString: String)
    func captureSessionDidCancel()
}

@MainActor
final class CaptureSessionController: CaptureCanvasViewDelegate {
    weak var delegate: CaptureSessionControllerDelegate?

    private var overlayWindows: [CaptureOverlayWindow] = []
    private var canvasViews: [CaptureCanvasView] = []
    private weak var activeCanvasView: CaptureCanvasView?
    private var editingPinCompletion: ((CompositedImageResult) -> Void)?

    var isActive: Bool { !overlayWindows.isEmpty }
    var activeWindowNumbers: Set<Int> {
        Set(overlayWindows.map(\.windowNumber))
    }

    func startLiveCapture(
        snapshots: [CapturedDisplaySnapshot],
        defaultBlankMode: BlankCoverMode
    ) {
        endSession()
        editingPinCompletion = nil

        let mouseLocation = NSEvent.mouseLocation
        var mouseWindow: CaptureOverlayWindow?

        for snapshot in snapshots {
            let canvas = CaptureCanvasView(snapshot: snapshot, defaultBlankMode: defaultBlankMode)
            canvas.delegate = self
            canvas.initializePointer(fromGlobalMouseLocation: mouseLocation)
            let window = CaptureOverlayWindow(screenFrame: snapshot.screenFrame, canvasView: canvas)
            window.display()
            overlayWindows.append(window)
            canvasViews.append(canvas)
            if snapshot.screenFrame.contains(mouseLocation) {
                mouseWindow = window
                activeCanvasView = canvas
            }
        }

        NSApp.activate(ignoringOtherApps: true)
        for window in overlayWindows {
            window.orderFrontRegardless()
        }
        let targetWindow = mouseWindow ?? overlayWindows.first
        targetWindow?.makeKeyAndOrderFront(nil)
        if let canvas = targetWindow?.contentView as? CaptureCanvasView {
            targetWindow?.makeFirstResponder(canvas)
        }
    }

    func startImageReEdit(
        imageResult: CompositedImageResult,
        defaultBlankMode: BlankCoverMode,
        onComplete: @escaping (CompositedImageResult) -> Void
    ) {
        guard let buffer = PixelBuffer(cgImage: imageResult.cgImage) else { return }
        endSession()
        editingPinCompletion = onComplete

        let targetScreen = NSScreen.screens.first(where: { screen in screen.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
        let screenFrame = targetScreen?.frame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let padding: CGFloat = 80
        let maxDisplayWidth = max(240, screenFrame.width - padding * 2)
        let maxDisplayHeight = max(200, screenFrame.height - padding * 2 - 90)
        let fitScale = min(1.0, min(maxDisplayWidth / max(1, imageResult.pointSize.width), maxDisplayHeight / max(1, imageResult.pointSize.height)))
        let displaySize = CGSize(
            width: (imageResult.pointSize.width * fitScale).rounded(),
            height: (imageResult.pointSize.height * fitScale).rounded()
        )
        let stageSize = CGSize(
            width: min(screenFrame.width, displaySize.width + 160),
            height: min(screenFrame.height, displaySize.height + 180)
        )
        let stageFrame = CGRect(
            x: screenFrame.midX - stageSize.width * 0.5,
            y: screenFrame.midY - stageSize.height * 0.5,
            width: stageSize.width,
            height: stageSize.height
        )
        let imageLocalRect = CGRect(
            x: floor((stageSize.width - displaySize.width) * 0.5),
            y: floor((stageSize.height - displaySize.height) * 0.5),
            width: displaySize.width,
            height: displaySize.height
        )
        let paddedBuffer = Self.makeCenteredStageBuffer(
            source: buffer,
            stagePointSize: stageSize,
            imageLocalRect: imageLocalRect,
            scaleFactor: imageResult.scaleFactor
        ) ?? buffer

        let snapshot = CapturedDisplaySnapshot(
            displayID: CGMainDisplayID(),
            screenFrame: stageFrame,
            backingScaleFactor: imageResult.scaleFactor,
            buffer: paddedBuffer,
            detectedWindows: []
        )
        let canvas = CaptureCanvasView(snapshot: snapshot, defaultBlankMode: defaultBlankMode)
        canvas.delegate = self
        let window = CaptureOverlayWindow(screenFrame: stageFrame, canvasView: canvas)
        window.level = .floating + 20
        overlayWindows = [window]
        canvasViews = [canvas]
        activeCanvasView = canvas

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        canvas.preselect(rect: imageLocalRect, initialTool: .blankCover)
    }

    func pinCurrentSelectionFromHotkey() {
        guard let canvas = activeCanvasView ?? canvasViews.first(where: { view in view.selectionRect != nil }) else {
            return
        }
        canvasDidRequestPinAndFinish(canvas)
    }

    func endSession() {
        for window in overlayWindows {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        overlayWindows.removeAll()
        canvasViews.removeAll()
        activeCanvasView = nil
        NSCursor.arrow.set()
    }

    func canvasDidActivateSelection(_ canvasView: CaptureCanvasView) {
        activeCanvasView = canvasView
        for peerCanvas in canvasViews where peerCanvas !== canvasView {
            peerCanvas.clearSelectionFromPeerActivation()
        }
    }

    func canvasDidRequestCopyAndFinish(_ canvasView: CaptureCanvasView) {
        guard let rendered = canvasView.renderCurrentSelection() else { return }
        let reEditHandler = editingPinCompletion
        editingPinCompletion = nil
        endSession()
        if let handler = reEditHandler {
            handler(rendered)
        }
        delegate?.captureSessionDidFinishCopy(rendered)
    }

    func canvasDidRequestPinAndFinish(_ canvasView: CaptureCanvasView) {
        guard let rendered = canvasView.renderCurrentSelection(),
              let screenFrame = canvasView.selectionFrameInAppKitScreenCoordinates() else {
            return
        }
        let reEditHandler = editingPinCompletion
        editingPinCompletion = nil
        endSession()
        if let handler = reEditHandler {
            handler(rendered)
        } else {
            delegate?.captureSessionDidFinishPin(rendered, screenFrame: screenFrame)
        }
    }

    func canvasDidRequestSaveAndFinish(_ canvasView: CaptureCanvasView) {
        guard let rendered = canvasView.renderCurrentSelection() else { return }
        let reEditHandler = editingPinCompletion
        editingPinCompletion = nil
        endSession()
        if let handler = reEditHandler {
            handler(rendered)
        }
        delegate?.captureSessionDidFinishSave(rendered)
    }

    func canvasDidRequestCancel(_ canvasView: CaptureCanvasView) {
        editingPinCompletion = nil
        endSession()
        delegate?.captureSessionDidCancel()
    }

    func canvasDidCopyHoveredColorHex(_ hexString: String) {
        editingPinCompletion = nil
        endSession()
        delegate?.captureSessionDidCopyColorHex(hexString)
    }

    private static func makeCenteredStageBuffer(
        source: PixelBuffer,
        stagePointSize: CGSize,
        imageLocalRect: CGRect,
        scaleFactor: CGFloat
    ) -> PixelBuffer? {
        let scale = max(1.0, scaleFactor)
        let stagePixelWidth = max(source.width, Int((stagePointSize.width * scale).rounded()))
        let stagePixelHeight = max(source.height, Int((stagePointSize.height * scale).rounded()))
        let drawPixelWidth = Int((imageLocalRect.width * scale).rounded())
        let drawPixelHeight = Int((imageLocalRect.height * scale).rounded())
        let drawOriginX = (imageLocalRect.minX * scale).rounded()
        let drawOriginY = CGFloat(stagePixelHeight) - (imageLocalRect.maxY * scale).rounded()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: nil,
            width: stagePixelWidth,
            height: stagePixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: stagePixelWidth * 4,
            space: source.colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        context.setFillColor(RGBAColor(red: 28, green: 28, blue: 32).cgColor(in: source.colorSpace))
        context.fill(CGRect(x: 0, y: 0, width: stagePixelWidth, height: stagePixelHeight))
        let drawRect = CGRect(
            x: drawOriginX,
            y: drawOriginY,
            width: CGFloat(drawPixelWidth),
            height: CGFloat(drawPixelHeight)
        )
        context.interpolationQuality = .high
        context.draw(source.cgImage, in: drawRect)
        guard let image = context.makeImage() else { return nil }
        return PixelBuffer(cgImage: image)
    }
}
