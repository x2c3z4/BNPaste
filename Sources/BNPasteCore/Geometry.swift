import CoreGraphics
import Foundation

public enum SelectionHandle: CaseIterable, Sendable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
}

public enum Geometry {
    public static func normalizedRect(from startPoint: CGPoint, to endPoint: CGPoint) -> CGRect {
        let minX = min(startPoint.x, endPoint.x)
        let minY = min(startPoint.y, endPoint.y)
        let width = abs(endPoint.x - startPoint.x)
        let height = abs(endPoint.y - startPoint.y)
        return CGRect(x: minX, y: minY, width: width, height: height)
    }

    public static func clampedRect(_ rect: CGRect, within bounds: CGRect) -> CGRect {
        let standardized = rect.standardized
        let clipped = standardized.intersection(bounds)
        if clipped.isNull {
            return .zero
        }
        return clipped
    }

    public static func translatedRect(
        _ rect: CGRect,
        deltaX: CGFloat,
        deltaY: CGFloat,
        within bounds: CGRect
    ) -> CGRect {
        let maxOriginX = max(bounds.minX, bounds.maxX - rect.width)
        let maxOriginY = max(bounds.minY, bounds.maxY - rect.height)
        let nextX = min(max(rect.minX + deltaX, bounds.minX), maxOriginX)
        let nextY = min(max(rect.minY + deltaY, bounds.minY), maxOriginY)
        return CGRect(x: nextX, y: nextY, width: rect.width, height: rect.height)
    }

    public static func handleCenter(for handle: SelectionHandle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft:
            return CGPoint(x: rect.minX, y: rect.minY)
        case .top:
            return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight:
            return CGPoint(x: rect.maxX, y: rect.minY)
        case .right:
            return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight:
            return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom:
            return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft:
            return CGPoint(x: rect.minX, y: rect.maxY)
        case .left:
            return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    public static func hitTestHandle(
        at point: CGPoint,
        in rect: CGRect,
        tolerance: CGFloat = 9
    ) -> SelectionHandle? {
        for handle in SelectionHandle.allCases {
            let center = handleCenter(for: handle, in: rect)
            if abs(point.x - center.x) <= tolerance && abs(point.y - center.y) <= tolerance {
                return handle
            }
        }
        return nil
    }

    public static func resizedRect(
        from original: CGRect,
        dragging handle: SelectionHandle,
        to point: CGPoint,
        within bounds: CGRect,
        minimumSize: CGFloat = 8
    ) -> CGRect {
        var minX = original.minX
        var maxX = original.maxX
        var minY = original.minY
        var maxY = original.maxY

        let clampedX = min(max(point.x, bounds.minX), bounds.maxX)
        let clampedY = min(max(point.y, bounds.minY), bounds.maxY)

        switch handle {
        case .topLeft:
            minX = min(clampedX, maxX - minimumSize)
            minY = min(clampedY, maxY - minimumSize)
        case .top:
            minY = min(clampedY, maxY - minimumSize)
        case .topRight:
            maxX = max(clampedX, minX + minimumSize)
            minY = min(clampedY, maxY - minimumSize)
        case .right:
            maxX = max(clampedX, minX + minimumSize)
        case .bottomRight:
            maxX = max(clampedX, minX + minimumSize)
            maxY = max(clampedY, minY + minimumSize)
        case .bottom:
            maxY = max(clampedY, minY + minimumSize)
        case .bottomLeft:
            minX = min(clampedX, maxX - minimumSize)
            maxY = max(clampedY, minY + minimumSize)
        case .left:
            minX = min(clampedX, maxX - minimumSize)
        }

        return CGRect(
            x: minX,
            y: minY,
            width: max(minimumSize, maxX - minX),
            height: max(minimumSize, maxY - minY)
        )
    }

    public static func pixelRect(
        forCanvasRect canvasRect: CGRect,
        canvasSize: CGSize,
        imagePixelWidth: Int,
        imagePixelHeight: Int
    ) -> CGRect {
        guard canvasSize.width > 0, canvasSize.height > 0, imagePixelWidth > 0, imagePixelHeight > 0 else {
            return .zero
        }
        let scaleX = CGFloat(imagePixelWidth) / canvasSize.width
        let scaleY = CGFloat(imagePixelHeight) / canvasSize.height
        let standardized = canvasRect.standardized
        let rawMinX = floor(standardized.minX * scaleX)
        let rawMinY = floor(standardized.minY * scaleY)
        let rawMaxX = ceil(standardized.maxX * scaleX)
        let rawMaxY = ceil(standardized.maxY * scaleY)

        let clampedMinX = max(0, min(CGFloat(imagePixelWidth), rawMinX))
        let clampedMinY = max(0, min(CGFloat(imagePixelHeight), rawMinY))
        let clampedMaxX = max(clampedMinX, min(CGFloat(imagePixelWidth), rawMaxX))
        let clampedMaxY = max(clampedMinY, min(CGFloat(imagePixelHeight), rawMaxY))

        return CGRect(
            x: clampedMinX,
            y: clampedMinY,
            width: clampedMaxX - clampedMinX,
            height: clampedMaxY - clampedMinY
        )
    }

    public static func pixelCoordinate(
        forCanvasPoint canvasPoint: CGPoint,
        canvasSize: CGSize,
        imagePixelWidth: Int,
        imagePixelHeight: Int
    ) -> (pixelX: Int, pixelY: Int) {
        guard canvasSize.width > 0, canvasSize.height > 0, imagePixelWidth > 0, imagePixelHeight > 0 else {
            return (0, 0)
        }
        let scaleX = CGFloat(imagePixelWidth) / canvasSize.width
        let scaleY = CGFloat(imagePixelHeight) / canvasSize.height
        let pixelX = max(0, min(imagePixelWidth - 1, Int(floor(canvasPoint.x * scaleX))))
        let pixelY = max(0, min(imagePixelHeight - 1, Int(floor(canvasPoint.y * scaleY))))
        return (pixelX, pixelY)
    }

    public static func toolbarOrigin(
        forSelection selectionRect: CGRect,
        toolbarSize: CGSize,
        in canvasBounds: CGRect,
        margin: CGFloat = 10
    ) -> CGPoint {
        var originX = selectionRect.maxX - toolbarSize.width
        originX = max(canvasBounds.minX + margin, min(originX, canvasBounds.maxX - toolbarSize.width - margin))

        let belowY = selectionRect.maxY + margin
        if belowY + toolbarSize.height + margin <= canvasBounds.maxY {
            return CGPoint(x: originX, y: belowY)
        }

        let aboveY = selectionRect.minY - toolbarSize.height - margin
        if aboveY >= canvasBounds.minY + margin {
            return CGPoint(x: originX, y: aboveY)
        }

        let insideBottomY = max(
            canvasBounds.minY + margin,
            min(selectionRect.maxY - toolbarSize.height - margin, canvasBounds.maxY - toolbarSize.height - margin)
        )
        return CGPoint(x: originX, y: insideBottomY)
    }
}
