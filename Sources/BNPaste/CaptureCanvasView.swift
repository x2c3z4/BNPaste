import AppKit
import BNPasteCore
import Foundation

@MainActor
protocol CaptureCanvasViewDelegate: AnyObject {
    func canvasDidActivateSelection(_ canvasView: CaptureCanvasView)
    func canvasDidRequestCopyAndFinish(_ canvasView: CaptureCanvasView)
    func canvasDidRequestPinAndFinish(_ canvasView: CaptureCanvasView)
    func canvasDidRequestSaveAndFinish(_ canvasView: CaptureCanvasView)
    func canvasDidRequestCancel(_ canvasView: CaptureCanvasView)
    func canvasDidCopyHoveredColorHex(_ hexString: String)
}

@MainActor
final class CaptureCanvasView: NSView, CaptureToolbarDelegate, NSTextFieldDelegate {
    let snapshot: CapturedDisplaySnapshot
    weak var delegate: CaptureCanvasViewDelegate?

    private(set) var selectionRect: CGRect?
    private(set) var history = AnnotationHistory()
    private var toolState = CaptureToolState()
    private var hoveredWindowRect: CGRect?
    private var cursorLocation: CGPoint?
    private var optionKeyHeld = false

    private var selectedAnnotationID: UUID?
    private var draftAnnotation: AnnotationItem?
    private var dragMode: DragMode = .none
    private var dragStartPoint: CGPoint = .zero
    private var dragInitialRect: CGRect = .zero
    private var dragPreviousPoint: CGPoint = .zero
    private var activeResizeHandle: SelectionHandle?
    private var didMoveDuringDrag = false
    private var lastColorPickTimestamp: TimeInterval = 0

    private let toolbarView = CaptureToolbarView(frame: .zero)
    private var activeTextField: NSTextField?
    private var activeTextOrigin: CGPoint = .zero
    private var trackingAreaRef: NSTrackingArea?

    private enum DragMode {
        case none
        case creatingSelection
        case movingSelection
        case resizingSelection
        case movingAnnotation
        case drawingAnnotation
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(snapshot: CapturedDisplaySnapshot, defaultBlankMode: BlankCoverMode) {
        self.snapshot = snapshot
        super.init(frame: CGRect(origin: .zero, size: snapshot.screenFrame.size))
        self.toolState.blankMode = defaultBlankMode
        self.toolbarView.delegate = self
        self.toolbarView.isHidden = true
        addSubview(toolbarView)
        toolbarView.update(state: toolState)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func preselect(rect: CGRect, initialTool: AnnotationTool = .blankCover) {
        let clamped = Geometry.clampedRect(rect, within: bounds)
        guard clamped.width >= 8, clamped.height >= 8 else { return }
        selectionRect = clamped
        toolState.activeTool = initialTool
        toolbarView.isHidden = false
        syncToolbarStateAndPosition()
        needsDisplay = true
    }

    func initializePointer(fromGlobalMouseLocation globalMouseLocation: CGPoint) {
        let localPoint = CGPoint(
            x: globalMouseLocation.x - snapshot.screenFrame.minX,
            y: snapshot.screenFrame.maxY - globalMouseLocation.y
        )
        if bounds.contains(localPoint) {
            cursorLocation = localPoint
            if selectionRect == nil {
                hoveredWindowRect = snapshot.detectedWindows.first { windowRect in
                    windowRect.contains(localPoint)
                }
            }
        } else {
            cursorLocation = nil
            hoveredWindowRect = nil
        }
        needsDisplay = true
    }

    func clearSelectionFromPeerActivation() {
        guard selectionRect != nil else { return }
        commitActiveTextFieldIfNeeded()
        selectionRect = nil
        hoveredWindowRect = nil
        selectedAnnotationID = nil
        draftAnnotation = nil
        toolbarView.isHidden = true
        needsDisplay = true
    }

    func renderCurrentSelection() -> CompositedImageResult? {
        commitActiveTextFieldIfNeeded()
        guard let activeSelection = selectionRect, activeSelection.width >= 2, activeSelection.height >= 2 else {
            return nil
        }
        return ImageCompositor.render(
            buffer: snapshot.buffer,
            canvasSize: bounds.size,
            selectionRect: activeSelection,
            annotations: history.items,
            scaleFactor: snapshot.backingScaleFactor
        )
    }

    func selectionFrameInAppKitScreenCoordinates() -> CGRect? {
        guard let activeSelection = selectionRect else { return nil }
        let appKitX = snapshot.screenFrame.minX + activeSelection.minX
        let appKitY = snapshot.screenFrame.maxY - activeSelection.maxY
        return CGRect(
            x: appKitX,
            y: appKitY,
            width: activeSelection.width,
            height: activeSelection.height
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateCursorAppearance()
    }

    override func flagsChanged(with event: NSEvent) {
        let nextOptionHeld = event.modifierFlags.contains(.option)
        if nextOptionHeld != optionKeyHeld {
            optionKeyHeld = nextOptionHeld
            updateCursorAppearance()
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        cursorLocation = localPoint
        if selectionRect == nil {
            hoveredWindowRect = snapshot.detectedWindows.first { windowRect in
                windowRect.contains(localPoint)
            }
        } else {
            hoveredWindowRect = nil
        }
        updateCursorAppearance()
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        cursorLocation = nil
        hoveredWindowRect = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)

        let localPoint = convert(event.locationInWindow, from: nil)
        cursorLocation = localPoint
        didMoveDuringDrag = false

        if !toolbarView.isHidden && toolbarView.frame.contains(localPoint) {
            return
        }

        if activeTextField != nil {
            commitActiveTextFieldIfNeeded()
            if toolState.activeTool == .text {
                if let currentSelection = selectionRect, currentSelection.contains(localPoint) {
                    beginInlineTextInput(at: localPoint)
                }
                return
            }
        }

        let isEyedropperActive = toolState.activeTool == .colorReplace
            && (toolState.isPickingColor || optionKeyHeld || event.modifierFlags.contains(.option))

        if isEyedropperActive {
            sampleColorFromCanvas(at: localPoint)
            return
        }

        guard let currentSelection = selectionRect else {
            delegate?.canvasDidActivateSelection(self)
            dragMode = .creatingSelection
            dragStartPoint = localPoint
            dragPreviousPoint = localPoint
            needsDisplay = true
            return
        }

        if event.clickCount == 2 && currentSelection.contains(localPoint) {
            let elapsedSincePick = ProcessInfo.processInfo.systemUptime - lastColorPickTimestamp
            if elapsedSincePick > 0.45 {
                draftAnnotation = nil
                dragMode = .none
                delegate?.canvasDidRequestCopyAndFinish(self)
                return
            }
        }

        if let handle = Geometry.hitTestHandle(at: localPoint, in: currentSelection, tolerance: 8) {
            dragMode = .resizingSelection
            activeResizeHandle = handle
            dragInitialRect = currentSelection
            dragStartPoint = localPoint
            dragPreviousPoint = localPoint
            return
        }

        if !currentSelection.contains(localPoint) {
            if toolState.activeTool == .select && history.items.isEmpty {
                dragMode = .creatingSelection
                dragStartPoint = localPoint
                dragPreviousPoint = localPoint
                selectionRect = nil
                toolbarView.isHidden = true
                needsDisplay = true
            }
            return
        }

        switch toolState.activeTool {
        case .select:
            if let hitAnnotation = hitTestAnnotation(at: localPoint) {
                selectedAnnotationID = hitAnnotation.id
                history.recordSnapshotBeforeLiveEdit()
                dragMode = .movingAnnotation
                dragStartPoint = localPoint
                dragPreviousPoint = localPoint
                needsDisplay = true
            } else {
                selectedAnnotationID = nil
                dragMode = .movingSelection
                dragInitialRect = currentSelection
                dragStartPoint = localPoint
                dragPreviousPoint = localPoint
                needsDisplay = true
            }

        case .text:
            beginInlineTextInput(at: localPoint)

        case .blankCover, .colorReplace, .mosaic, .rectangle, .ellipse, .arrow, .freehand:
            selectedAnnotationID = nil
            dragMode = .drawingAnnotation
            dragStartPoint = localPoint
            dragPreviousPoint = localPoint
            startDraftAnnotation(at: localPoint)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        cursorLocation = localPoint
        let distanceFromStart = hypot(localPoint.x - dragStartPoint.x, localPoint.y - dragStartPoint.y)
        if distanceFromStart >= 2.5 {
            didMoveDuringDrag = true
        }

        switch dragMode {
        case .none:
            break

        case .creatingSelection:
            let nextSelection = Geometry.clampedRect(
                Geometry.normalizedRect(from: dragStartPoint, to: localPoint),
                within: bounds
            )
            if nextSelection.width >= 4 || nextSelection.height >= 4 {
                selectionRect = nextSelection
                hoveredWindowRect = nil
            }
            toolbarView.isHidden = true
            needsDisplay = true

        case .movingSelection:
            let deltaX = localPoint.x - dragStartPoint.x
            let deltaY = localPoint.y - dragStartPoint.y
            selectionRect = Geometry.translatedRect(
                dragInitialRect,
                deltaX: deltaX,
                deltaY: deltaY,
                within: bounds
            )
            syncToolbarStateAndPosition()
            needsDisplay = true

        case .resizingSelection:
            if let handle = activeResizeHandle {
                selectionRect = Geometry.resizedRect(
                    from: dragInitialRect,
                    dragging: handle,
                    to: localPoint,
                    within: bounds
                )
                syncToolbarStateAndPosition()
                needsDisplay = true
            }

        case .movingAnnotation:
            if let movingID = selectedAnnotationID {
                let stepX = localPoint.x - dragPreviousPoint.x
                let stepY = localPoint.y - dragPreviousPoint.y
                history.updateWithoutRecording(id: movingID) { existing in
                    existing.translated(deltaX: stepX, deltaY: stepY)
                }
                dragPreviousPoint = localPoint
                needsDisplay = true
            }

        case .drawingAnnotation:
            updateDraftAnnotation(to: localPoint)
            dragPreviousPoint = localPoint
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        cursorLocation = localPoint

        switch dragMode {
        case .creatingSelection:
            if !didMoveDuringDrag, let snappedWindow = hoveredWindowRect {
                selectionRect = Geometry.clampedRect(snappedWindow, within: bounds)
                hoveredWindowRect = nil
            } else if let created = selectionRect, (created.width < 6 || created.height < 6) {
                selectionRect = nil
            }
            if selectionRect != nil {
                toolbarView.isHidden = false
                syncToolbarStateAndPosition()
            }

        case .drawingAnnotation:
            if let finishedDraft = draftAnnotation, isMeaningfulAnnotation(finishedDraft) {
                history.append(finishedDraft)
                lastColorPickTimestamp = 0
                syncToolbarStateAndPosition()
            }
            draftAnnotation = nil

        case .movingSelection, .resizingSelection:
            syncToolbarStateAndPosition()

        case .movingAnnotation:
            if !didMoveDuringDrag {
                _ = history.undo()
            }
            syncToolbarStateAndPosition()

        case .none:
            break
        }

        dragMode = .none
        activeResizeHandle = nil
        updateCursorAppearance()
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        if activeTextField != nil {
            cancelActiveTextField()
            return
        }
        if toolState.isPickingColor {
            toolState.isPickingColor = false
            syncToolbarStateAndPosition()
            updateCursorAppearance()
            needsDisplay = true
            return
        }
        if selectionRect != nil && toolState.activeTool != .select {
            toolState.activeTool = .select
            syncToolbarStateAndPosition()
            updateCursorAppearance()
            needsDisplay = true
            return
        }
        delegate?.canvasDidRequestCancel(self)
    }

    override func keyDown(with event: NSEvent) {
        if activeTextField != nil {
            super.keyDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 53:
            delegate?.canvasDidRequestCancel(self)
            return
        case 36, 76:
            if selectionRect != nil {
                delegate?.canvasDidRequestCopyAndFinish(self)
                return
            }
        case 51, 117:
            if let targetID = selectedAnnotationID {
                history.remove(id: targetID)
                selectedAnnotationID = nil
                syncToolbarStateAndPosition()
                needsDisplay = true
                return
            }
        case 99:
            if selectionRect != nil {
                delegate?.canvasDidRequestPinAndFinish(self)
                return
            }
        case 123, 124, 125, 126:
            if nudgeSelection(keyCode: event.keyCode, step: flags.contains(.shift) ? 10 : 1) {
                return
            }
        default:
            break
        }

        guard let keyChars = event.charactersIgnoringModifiers?.lowercased() else {
            return
        }

        if flags.contains(.command) {
            switch keyChars {
            case "c":
                if selectionRect != nil {
                    delegate?.canvasDidRequestCopyAndFinish(self)
                }
            case "s":
                if selectionRect != nil {
                    delegate?.canvasDidRequestSaveAndFinish(self)
                }
            case "t":
                if selectionRect != nil {
                    delegate?.canvasDidRequestPinAndFinish(self)
                }
            case "z":
                if flags.contains(.shift) {
                    performRedo()
                } else {
                    performUndo()
                }
            default:
                break
            }
            return
        }

        switch keyChars {
        case "c":
            if let cursor = cursorLocation, shouldShowLoupe {
                let coords = Geometry.pixelCoordinate(
                    forCanvasPoint: cursor,
                    canvasSize: bounds.size,
                    imagePixelWidth: snapshot.buffer.width,
                    imagePixelHeight: snapshot.buffer.height
                )
                let sampled = snapshot.buffer.sampleColor(atX: coords.pixelX, atY: coords.pixelY, radius: .exact1x1)
                delegate?.canvasDidCopyHoveredColorHex(sampled.hexString)
            }
        case "v":
            selectTool(.select)
        case "b":
            selectTool(.blankCover)
        case "i":
            if toolState.activeTool == .colorReplace {
                toolState.isPickingColor.toggle()
                syncToolbarStateAndPosition()
                updateCursorAppearance()
                needsDisplay = true
            } else {
                selectTool(.colorReplace)
            }
        case "m":
            selectTool(.mosaic)
        case "r":
            selectTool(.rectangle)
        case "o":
            selectTool(.ellipse)
        case "a":
            selectTool(.arrow)
        case "p":
            selectTool(.freehand)
        case "t":
            selectTool(.text)
        default:
            break
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        drawBaseCapturedImage(in: context)

        if let activeSelection = selectionRect {
            drawDimMask(excluding: activeSelection, alpha: 0.48, in: context)
            drawAnnotationsLivePreview(clippedTo: activeSelection, in: context)
            drawSelectionChrome(for: activeSelection, in: context)
            drawDimensionBadge(for: activeSelection, in: context)
        } else if let hoveredRect = hoveredWindowRect {
            drawDimMask(excluding: hoveredRect, alpha: 0.36, in: context)
            drawHoveredWindowHighlight(hoveredRect, in: context)
        } else {
            context.saveGState()
            let idleAlpha: CGFloat = cursorLocation != nil ? 0.22 : 0.28
            context.setFillColor(NSColor.black.withAlphaComponent(idleAlpha).cgColor)
            context.fill(bounds)
            context.restoreGState()
            if cursorLocation != nil {
                drawInitialInstructionBanner(in: context)
            }
        }

        if shouldShowLoupe, let pointer = cursorLocation {
            drawMagnifierLoupe(near: pointer, in: context)
        }
    }

    private var shouldShowLoupe: Bool {
        guard let pointer = cursorLocation else { return false }
        if !toolbarView.isHidden && toolbarView.frame.contains(pointer) {
            return false
        }
        if toolState.activeTool == .colorReplace && (toolState.isPickingColor || optionKeyHeld) {
            return true
        }
        if selectionRect == nil || dragMode == .creatingSelection || dragMode == .resizingSelection {
            return true
        }
        return false
    }

    private func drawBaseCapturedImage(in context: CGContext) {
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .none
        context.draw(snapshot.buffer.cgImage, in: bounds)
        context.restoreGState()
    }

    private func drawDimMask(excluding brightRect: CGRect, alpha: CGFloat, in context: CGContext) {
        context.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)
        maskPath.addRect(brightRect)
        context.addPath(maskPath)
        context.setFillColor(NSColor.black.withAlphaComponent(alpha).cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    private func drawAnnotationsLivePreview(clippedTo selection: CGRect, in context: CGContext) {
        let scaleX = CGFloat(snapshot.buffer.width) / max(1, bounds.width)
        let scaleY = CGFloat(snapshot.buffer.height) / max(1, bounds.height)
        var allItems = history.items
        if let draft = draftAnnotation {
            allItems.append(draft)
        }
        guard !allItems.isEmpty else { return }

        context.saveGState()
        context.clip(to: selection)

        for item in allItems {
            if case .blankCover(let blank) = item.payload, blank.mode == .transparent {
                drawTransparencyCheckerboard(in: blank.rect, context: context)
                continue
            }
            context.saveGState()
            context.scaleBy(x: 1.0 / scaleX, y: 1.0 / scaleY)
            ImageCompositor.drawAnnotation(
                item,
                in: context,
                buffer: snapshot.buffer,
                canvasSize: bounds.size,
                cropPixelOrigin: .zero,
                scaleX: scaleX,
                scaleY: scaleY
            )
            context.restoreGState()
        }

        if let selectedID = selectedAnnotationID,
           let selectedItem = history.items.first(where: { item in item.id == selectedID }) {
            let box = selectedItem.boundingRect.insetBy(dx: -3, dy: -3)
            context.saveGState()
            context.setStrokeColor(NSColor.systemYellow.withAlphaComponent(0.95).cgColor)
            context.setLineWidth(1.5)
            context.setLineDash(phase: 0, lengths: [5, 3])
            context.stroke(box)
            context.restoreGState()
        }

        context.restoreGState()
    }

    private func drawTransparencyCheckerboard(in rect: CGRect, context: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }
        let tileSize: CGFloat = 6
        context.saveGState()
        context.clip(to: rect)
        let startCol = Int(floor(rect.minX / tileSize))
        let endCol = Int(ceil(rect.maxX / tileSize))
        let startRow = Int(floor(rect.minY / tileSize))
        let endRow = Int(ceil(rect.maxY / tileSize))
        for row in startRow..<endRow {
            for col in startCol..<endCol {
                let isEven = (row + col) % 2 == 0
                context.setFillColor(
                    (isEven ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.74, alpha: 1)).cgColor
                )
                context.fill(
                    CGRect(
                        x: CGFloat(col) * tileSize,
                        y: CGFloat(row) * tileSize,
                        width: tileSize,
                        height: tileSize
                    )
                )
            }
        }
        context.restoreGState()
    }

    private func drawSelectionChrome(for rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(NSColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1.0).cgColor)
        context.setLineWidth(1.5)
        context.stroke(rect)

        let handleRadius: CGFloat = 3.8
        for handle in SelectionHandle.allCases {
            let center = Geometry.handleCenter(for: handle, in: rect)
            let handleRect = CGRect(
                x: center.x - handleRadius,
                y: center.y - handleRadius,
                width: handleRadius * 2,
                height: handleRadius * 2
            )
            context.setFillColor(NSColor.white.cgColor)
            context.fillEllipse(in: handleRect)
            context.setStrokeColor(NSColor(red: 0.09, green: 0.45, blue: 0.78, alpha: 1.0).cgColor)
            context.setLineWidth(1.2)
            context.strokeEllipse(in: handleRect)
        }
        context.restoreGState()
    }

    private func drawHoveredWindowHighlight(_ rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(NSColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.95).cgColor)
        context.setLineWidth(2.5)
        context.stroke(rect.insetBy(dx: 1, dy: 1))
        context.restoreGState()
        drawDimensionBadge(for: rect, in: context)
    }

    private func drawInitialInstructionBanner(in context: CGContext) {
        let bannerText = "拖拽框选截图区域 · 单击自动选中窗口 · Esc 退出"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ]
        let attributed = NSAttributedString(string: bannerText, attributes: attributes)
        let textSize = attributed.size()
        let pillRect = CGRect(
            x: (bounds.width - textSize.width - 28) * 0.5,
            y: 36,
            width: textSize.width + 28,
            height: textSize.height + 14
        )
        context.saveGState()
        let path = CGPath(roundedRect: pillRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        context.addPath(path)
        context.setFillColor(NSColor.black.withAlphaComponent(0.72).cgColor)
        context.fillPath()
        context.restoreGState()
        attributed.draw(at: CGPoint(x: pillRect.minX + 14, y: pillRect.minY + 7))
    }

    private func drawDimensionBadge(for rect: CGRect, in context: CGContext) {
        let pixelRect = Geometry.pixelRect(
            forCanvasRect: rect,
            canvasSize: bounds.size,
            imagePixelWidth: snapshot.buffer.width,
            imagePixelHeight: snapshot.buffer.height
        )
        let widthPx = Int(pixelRect.width)
        let heightPx = Int(pixelRect.height)
        let text = "\(widthPx) × \(heightPx)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let textSize = attributed.size()
        let pillWidth = textSize.width + 16
        let pillHeight = textSize.height + 8
        let originX = max(8, min(rect.minX, bounds.maxX - pillWidth - 8))
        let originY = rect.minY >= pillHeight + 8 ? rect.minY - pillHeight - 6 : rect.minY + 8
        let pillRect = CGRect(x: originX, y: originY, width: pillWidth, height: pillHeight)

        context.saveGState()
        let path = CGPath(roundedRect: pillRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        context.addPath(path)
        context.setFillColor(NSColor.black.withAlphaComponent(0.76).cgColor)
        context.fillPath()
        context.restoreGState()

        attributed.draw(at: CGPoint(x: pillRect.minX + 8, y: pillRect.minY + 4))
    }

    private func drawMagnifierLoupe(near pointer: CGPoint, in context: CGContext) {
        let pixelCoords = Geometry.pixelCoordinate(
            forCanvasPoint: pointer,
            canvasSize: bounds.size,
            imagePixelWidth: snapshot.buffer.width,
            imagePixelHeight: snapshot.buffer.height
        )
        let activeRadius: SampleRadius = (toolState.activeTool == .colorReplace) ? toolState.sampleRadius : .exact1x1
        let sampled = snapshot.buffer.sampleColor(
            atX: pixelCoords.pixelX,
            atY: pixelCoords.pixelY,
            radius: activeRadius
        )

        let loupeWidth: CGFloat = 156
        let gridSize: CGFloat = 132
        let loupeHeight: CGFloat = 198
        let offset: CGFloat = 20

        var originX = pointer.x + offset
        var originY = pointer.y + offset
        if originX + loupeWidth + 10 > bounds.maxX {
            originX = pointer.x - loupeWidth - offset
        }
        if originY + loupeHeight + 10 > bounds.maxY {
            originY = pointer.y - loupeHeight - offset
        }
        originX = max(8, min(bounds.maxX - loupeWidth - 8, originX))
        originY = max(8, min(bounds.maxY - loupeHeight - 8, originY))

        let cardRect = CGRect(x: originX, y: originY, width: loupeWidth, height: loupeHeight)
        let gridRect = CGRect(x: originX + 12, y: originY + 10, width: gridSize, height: gridSize)

        context.saveGState()
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        context.addPath(cardPath)
        context.setFillColor(NSColor(white: 0.1, alpha: 0.92).cgColor)
        context.fillPath()
        context.addPath(cardPath)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
        context.setLineWidth(1.0)
        context.strokePath()

        if let patchImage = snapshot.buffer.makeLoupePatchImage(
            centerX: pixelCoords.pixelX,
            centerY: pixelCoords.pixelY,
            gridRadius: 5
        ) {
            context.saveGState()
            let clipPath = CGPath(roundedRect: gridRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            context.addPath(clipPath)
            context.clip()
            context.translateBy(x: gridRect.minX, y: gridRect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .none
            context.draw(patchImage, in: CGRect(origin: .zero, size: gridRect.size))
            context.restoreGState()
        }

        let cellSize = gridSize / 11.0
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
        context.setLineWidth(0.5)
        for step in 1..<11 {
            let lineX = gridRect.minX + CGFloat(step) * cellSize
            context.move(to: CGPoint(x: lineX, y: gridRect.minY))
            context.addLine(to: CGPoint(x: lineX, y: gridRect.maxY))
            let lineY = gridRect.minY + CGFloat(step) * cellSize
            context.move(to: CGPoint(x: gridRect.minX, y: lineY))
            context.addLine(to: CGPoint(x: gridRect.maxX, y: lineY))
        }
        context.strokePath()

        let centerCell = CGRect(
            x: gridRect.minX + 5.0 * cellSize,
            y: gridRect.minY + 5.0 * cellSize,
            width: cellSize,
            height: cellSize
        )
        context.setStrokeColor(NSColor.systemCyan.cgColor)
        context.setLineWidth(1.6)
        context.stroke(centerCell)

        let swatchRect = CGRect(x: originX + 12, y: gridRect.maxY + 10, width: 16, height: 16)
        context.setFillColor(sampled.cgColor(in: snapshot.buffer.colorSpace))
        context.fill(swatchRect)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
        context.setLineWidth(1)
        context.stroke(swatchRect)
        context.restoreGState()

        let hexAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let subAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.76)
        ]
        NSAttributedString(string: sampled.hexString, attributes: hexAttributes)
            .draw(at: CGPoint(x: originX + 34, y: gridRect.maxY + 10))
        NSAttributedString(string: sampled.rgbString, attributes: subAttributes)
            .draw(at: CGPoint(x: originX + 12, y: gridRect.maxY + 28))

        let footerText = (toolState.activeTool == .colorReplace)
            ? "单击吸取该颜色"
            : "(\(pixelCoords.pixelX), \(pixelCoords.pixelY)) · C 复制色值"
        NSAttributedString(string: footerText, attributes: subAttributes)
            .draw(at: CGPoint(x: originX + 12, y: gridRect.maxY + 42))
    }

    private func sampleColorFromCanvas(at canvasPoint: CGPoint) {
        let coords = Geometry.pixelCoordinate(
            forCanvasPoint: canvasPoint,
            canvasSize: bounds.size,
            imagePixelWidth: snapshot.buffer.width,
            imagePixelHeight: snapshot.buffer.height
        )
        let sampled = snapshot.buffer.sampleColor(
            atX: coords.pixelX,
            atY: coords.pixelY,
            radius: toolState.sampleRadius
        )
        toolState.sampledColor = sampled
        toolState.hasPickedColorOnce = true
        toolState.isPickingColor = false
        lastColorPickTimestamp = ProcessInfo.processInfo.systemUptime
        toolState.recentSampledColors.record(sampled)
        syncToolbarStateAndPosition()
        updateCursorAppearance()
        needsDisplay = true
        HUDToastManager.shared.show(message: "已吸取 \(sampled.hexString)，拖拽即可替换区域", duration: 1.25)
    }

    private func startDraftAnnotation(at startPoint: CGPoint) {
        switch toolState.activeTool {
        case .blankCover:
            let rect = CGRect(origin: startPoint, size: .zero)
            let resolved = resolveBlankColor(forCanvasRect: rect)
            draftAnnotation = AnnotationItem(
                payload: .blankCover(
                    BlankCoverAnnotation(rect: rect, mode: toolState.blankMode, resolvedColor: resolved)
                )
            )

        case .colorReplace:
            let payload = ColorReplaceAnnotation(
                shape: toolState.colorReplaceShape,
                rect: CGRect(origin: startPoint, size: .zero),
                points: [startPoint],
                brushWidth: toolState.colorReplaceBrushWidth,
                color: toolState.sampledColor
            )
            draftAnnotation = AnnotationItem(payload: .colorReplace(payload))

        case .mosaic:
            let payload = MosaicAnnotation(
                rect: CGRect(origin: startPoint, size: .zero),
                style: toolState.mosaicStyle,
                blockSize: toolState.mosaicBlockSize
            )
            draftAnnotation = AnnotationItem(payload: .mosaic(payload))

        case .rectangle:
            let payload = ShapeAnnotation(
                rect: CGRect(origin: startPoint, size: .zero),
                color: toolState.annotationColor,
                lineWidth: toolState.strokeWidth,
                filled: toolState.shapeFilled
            )
            draftAnnotation = AnnotationItem(payload: .rectangle(payload))

        case .ellipse:
            let payload = ShapeAnnotation(
                rect: CGRect(origin: startPoint, size: .zero),
                color: toolState.annotationColor,
                lineWidth: toolState.strokeWidth,
                filled: toolState.shapeFilled
            )
            draftAnnotation = AnnotationItem(payload: .ellipse(payload))

        case .arrow:
            let payload = ArrowAnnotation(
                startPoint: startPoint,
                endPoint: startPoint,
                color: toolState.annotationColor,
                lineWidth: max(2.5, toolState.strokeWidth)
            )
            draftAnnotation = AnnotationItem(payload: .arrow(payload))

        case .freehand:
            let payload = FreehandAnnotation(
                points: [startPoint],
                color: toolState.annotationColor,
                lineWidth: toolState.strokeWidth,
                isHighlighter: toolState.brushHighlighter
            )
            draftAnnotation = AnnotationItem(payload: .freehand(payload))

        case .select, .text:
            draftAnnotation = nil
        }
    }

    private func updateDraftAnnotation(to currentPoint: CGPoint) {
        guard var currentDraft = draftAnnotation else { return }
        let clampedPoint: CGPoint
        if let activeSelection = selectionRect {
            clampedPoint = CGPoint(
                x: min(max(currentPoint.x, activeSelection.minX), activeSelection.maxX),
                y: min(max(currentPoint.y, activeSelection.minY), activeSelection.maxY)
            )
        } else {
            clampedPoint = currentPoint
        }
        let rect = Geometry.normalizedRect(from: dragStartPoint, to: clampedPoint)

        switch currentDraft.payload {
        case .blankCover(var blank):
            blank.rect = rect
            blank.resolvedColor = resolveBlankColor(forCanvasRect: rect)
            currentDraft.payload = .blankCover(blank)

        case .colorReplace(var replace):
            if replace.shape == .brush {
                replace.points.append(clampedPoint)
            } else {
                replace.rect = rect
            }
            currentDraft.payload = .colorReplace(replace)

        case .mosaic(var mosaic):
            mosaic.rect = rect
            currentDraft.payload = .mosaic(mosaic)

        case .rectangle(var shape):
            shape.rect = rect
            currentDraft.payload = .rectangle(shape)

        case .ellipse(var shape):
            shape.rect = rect
            currentDraft.payload = .ellipse(shape)

        case .arrow(var arrow):
            arrow.endPoint = clampedPoint
            currentDraft.payload = .arrow(arrow)

        case .freehand(var stroke):
            stroke.points.append(clampedPoint)
            currentDraft.payload = .freehand(stroke)

        case .text:
            break
        }
        draftAnnotation = currentDraft
    }

    private func resolveBlankColor(forCanvasRect canvasRect: CGRect) -> RGBAColor {
        switch toolState.blankMode {
        case .pureWhite:
            return .pureWhite
        case .pureBlack:
            return .pureBlack
        case .transparent:
            return .clear
        case .smartMedian, .smartGradient:
            let pixelRect = Geometry.pixelRect(
                forCanvasRect: canvasRect,
                canvasSize: bounds.size,
                imagePixelWidth: snapshot.buffer.width,
                imagePixelHeight: snapshot.buffer.height
            )
            return snapshot.buffer.dominantSurroundingColor(forPixelRect: pixelRect)
        }
    }

    private func isMeaningfulAnnotation(_ item: AnnotationItem) -> Bool {
        switch item.payload {
        case .blankCover(let blank):
            return blank.rect.width >= 3 && blank.rect.height >= 3
        case .colorReplace(let replace):
            if replace.shape == .brush {
                return replace.points.count >= 2 || didMoveDuringDrag
            }
            return replace.rect.width >= 3 && replace.rect.height >= 3
        case .mosaic(let mosaic):
            return mosaic.rect.width >= 4 && mosaic.rect.height >= 4
        case .rectangle(let shape), .ellipse(let shape):
            return shape.rect.width >= 4 && shape.rect.height >= 4
        case .arrow(let arrow):
            return hypot(arrow.endPoint.x - arrow.startPoint.x, arrow.endPoint.y - arrow.startPoint.y) >= 6
        case .freehand(let stroke):
            return stroke.points.count >= 2
        case .text(let textAnnotation):
            return !textAnnotation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func hitTestAnnotation(at point: CGPoint) -> AnnotationItem? {
        for item in history.items.reversed() {
            if item.boundingRect.insetBy(dx: -4, dy: -4).contains(point) {
                return item
            }
        }
        return nil
    }

    private func beginInlineTextInput(at point: CGPoint) {
        commitActiveTextFieldIfNeeded()
        activeTextOrigin = point
        let textField = NSTextField(frame: CGRect(x: point.x, y: point.y, width: 220, height: toolState.textFontSize + 12))
        textField.delegate = self
        textField.isBordered = false
        textField.drawsBackground = true
        textField.backgroundColor = NSColor.black.withAlphaComponent(0.35)
        textField.focusRingType = .none
        textField.font = NSFont.systemFont(ofSize: toolState.textFontSize, weight: .semibold)
        textField.textColor = NSColor(cgColor: toolState.annotationColor.cgColor(in: snapshot.buffer.colorSpace)) ?? .systemRed
        textField.placeholderString = "输入文字，回车确认"
        textField.wantsLayer = true
        textField.layer?.cornerRadius = 4
        textField.layer?.borderWidth = 1
        textField.layer?.borderColor = NSColor.controlAccentColor.cgColor
        addSubview(textField)
        activeTextField = textField
        window?.makeFirstResponder(textField)
    }

    private func commitActiveTextFieldIfNeeded() {
        guard let field = activeTextField else { return }
        let enteredText = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        activeTextField = nil
        window?.makeFirstResponder(self)
        if !enteredText.isEmpty {
            let item = AnnotationItem(
                payload: .text(
                    TextAnnotation(
                        origin: activeTextOrigin,
                        text: enteredText,
                        color: toolState.annotationColor,
                        fontSize: toolState.textFontSize
                    )
                )
            )
            history.append(item)
            syncToolbarStateAndPosition()
        }
        needsDisplay = true
    }

    private func cancelActiveTextField() {
        activeTextField?.removeFromSuperview()
        activeTextField = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitActiveTextFieldIfNeeded()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelActiveTextField()
            return true
        }
        return false
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = activeTextField else { return }
        let text = field.stringValue.isEmpty ? (field.placeholderString ?? "") : field.stringValue
        let font = field.font ?? NSFont.systemFont(ofSize: toolState.textFontSize, weight: .semibold)
        let measured = (text as NSString).size(withAttributes: [.font: font])
        let maxAllowedWidth = max(140, (selectionRect?.maxX ?? bounds.maxX) - field.frame.minX - 8)
        var frame = field.frame
        frame.size.width = min(maxAllowedWidth, max(160, ceil(measured.width) + 24))
        field.frame = frame
    }

    private func nudgeSelection(keyCode: UInt16, step: CGFloat) -> Bool {
        guard let activeSelection = selectionRect else { return false }
        let deltaX: CGFloat
        let deltaY: CGFloat
        switch keyCode {
        case 123:
            deltaX = -step
            deltaY = 0
        case 124:
            deltaX = step
            deltaY = 0
        case 125:
            deltaX = 0
            deltaY = step
        case 126:
            deltaX = 0
            deltaY = -step
        default:
            return false
        }
        selectionRect = Geometry.translatedRect(activeSelection, deltaX: deltaX, deltaY: deltaY, within: bounds)
        syncToolbarStateAndPosition()
        needsDisplay = true
        return true
    }

    private func selectTool(_ tool: AnnotationTool) {
        commitActiveTextFieldIfNeeded()
        toolState.activeTool = tool
        if tool == .colorReplace {
            if !toolState.hasPickedColorOnce {
                toolState.isPickingColor = true
            }
        } else {
            toolState.isPickingColor = false
        }
        selectedAnnotationID = nil
        syncToolbarStateAndPosition()
        updateCursorAppearance()
        needsDisplay = true
    }

    private func performUndo() {
        if history.undo() {
            selectedAnnotationID = nil
            syncToolbarStateAndPosition()
            needsDisplay = true
        }
    }

    private func performRedo() {
        if history.redo() {
            selectedAnnotationID = nil
            syncToolbarStateAndPosition()
            needsDisplay = true
        }
    }

    private func syncToolbarStateAndPosition() {
        toolState.canUndo = history.canUndo
        toolState.canRedo = history.canRedo
        toolbarView.update(state: toolState)
        guard let activeSelection = selectionRect else {
            toolbarView.isHidden = true
            return
        }
        let size = toolbarView.preferredSize
        let origin = Geometry.toolbarOrigin(
            forSelection: activeSelection,
            toolbarSize: size,
            in: bounds,
            margin: 10
        )
        toolbarView.frame = CGRect(origin: origin, size: size)
        toolbarView.isHidden = false
    }

    private func updateCursorAppearance() {
        if let pointer = cursorLocation, !toolbarView.isHidden, toolbarView.frame.contains(pointer) {
            NSCursor.arrow.set()
            return
        }
        if toolState.activeTool == .colorReplace && (toolState.isPickingColor || optionKeyHeld) {
            NSCursor.crosshair.set()
            return
        }
        guard let activeSelection = selectionRect else {
            NSCursor.crosshair.set()
            return
        }
        if let pointer = cursorLocation, Geometry.hitTestHandle(at: pointer, in: activeSelection, tolerance: 8) != nil {
            NSCursor.crosshair.set()
            return
        }
        switch toolState.activeTool {
        case .select:
            if let pointer = cursorLocation, activeSelection.contains(pointer) {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        case .text:
            NSCursor.iBeam.set()
        default:
            NSCursor.crosshair.set()
        }
    }

    func toolbarDidSelectTool(_ tool: AnnotationTool) {
        if tool == .colorReplace && toolState.activeTool == .colorReplace {
            toolState.isPickingColor = true
            syncToolbarStateAndPosition()
            updateCursorAppearance()
            needsDisplay = true
            return
        }
        selectTool(tool)
    }

    func toolbarDidSelectBlankMode(_ mode: BlankCoverMode) {
        toolState.blankMode = mode
        syncToolbarStateAndPosition()
    }

    func toolbarDidToggleColorPicker(_ active: Bool) {
        toolState.isPickingColor = active
        syncToolbarStateAndPosition()
        updateCursorAppearance()
        needsDisplay = true
    }

    func toolbarDidSelectSampleRadius(_ radius: SampleRadius) {
        toolState.sampleRadius = radius
        syncToolbarStateAndPosition()
        needsDisplay = true
    }

    func toolbarDidSelectColorReplaceShape(_ shape: ColorReplaceShape) {
        toolState.colorReplaceShape = shape
        syncToolbarStateAndPosition()
    }

    func toolbarDidSelectColorReplaceBrushWidth(_ width: CGFloat) {
        toolState.colorReplaceBrushWidth = width
        syncToolbarStateAndPosition()
    }

    func toolbarDidSelectSampledColor(_ color: RGBAColor) {
        toolState.sampledColor = color
        toolState.hasPickedColorOnce = true
        toolState.isPickingColor = false
        syncToolbarStateAndPosition()
        updateCursorAppearance()
        needsDisplay = true
    }

    func toolbarDidSelectMosaicStyle(_ style: MosaicStyle) {
        toolState.mosaicStyle = style
        syncToolbarStateAndPosition()
    }

    func toolbarDidSelectMosaicBlockSize(_ size: CGFloat) {
        toolState.mosaicBlockSize = size
        syncToolbarStateAndPosition()
    }

    func toolbarDidSelectAnnotationColor(_ color: RGBAColor) {
        toolState.annotationColor = color
        syncToolbarStateAndPosition()
    }

    func toolbarDidSelectStrokeWidth(_ width: CGFloat) {
        toolState.strokeWidth = width
        syncToolbarStateAndPosition()
    }

    func toolbarDidSelectTextFontSize(_ fontSize: CGFloat) {
        toolState.textFontSize = fontSize
        syncToolbarStateAndPosition()
    }

    func toolbarDidToggleShapeFilled(_ filled: Bool) {
        toolState.shapeFilled = filled
        syncToolbarStateAndPosition()
    }

    func toolbarDidToggleBrushHighlighter(_ enabled: Bool) {
        toolState.brushHighlighter = enabled
        syncToolbarStateAndPosition()
    }

    func toolbarDidClickUndo() {
        performUndo()
    }

    func toolbarDidClickRedo() {
        performRedo()
    }

    func toolbarDidClickSave() {
        delegate?.canvasDidRequestSaveAndFinish(self)
    }

    func toolbarDidClickPin() {
        delegate?.canvasDidRequestPinAndFinish(self)
    }

    func toolbarDidClickCancel() {
        delegate?.canvasDidRequestCancel(self)
    }

    func toolbarDidClickCopyDone() {
        delegate?.canvasDidRequestCopyAndFinish(self)
    }
}
