import CoreGraphics
import Foundation

public struct PinTransformState: Equatable, Sendable {
    public var zoomScale: CGFloat
    public var opacity: CGFloat
    public var quarterTurns: Int
    public var flipHorizontal: Bool
    public var flipVertical: Bool

    public static let minimumZoom: CGFloat = 0.15
    public static let maximumZoom: CGFloat = 5.0
    public static let minimumOpacity: CGFloat = 0.2
    public static let maximumOpacity: CGFloat = 1.0

    public init(
        zoomScale: CGFloat = 1.0,
        opacity: CGFloat = 1.0,
        quarterTurns: Int = 0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false
    ) {
        self.zoomScale = Self.clampZoom(zoomScale)
        self.opacity = Self.clampOpacity(opacity)
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
    }

    public mutating func applyZoomStep(delta: CGFloat) {
        let multiplier: CGFloat = delta > 0 ? 1.08 : (1.0 / 1.08)
        zoomScale = Self.clampZoom(zoomScale * multiplier)
    }

    public mutating func applyOpacityStep(delta: CGFloat) {
        let step: CGFloat = delta > 0 ? 0.08 : -0.08
        opacity = Self.clampOpacity(opacity + step)
    }

    public mutating func rotateClockwise() {
        quarterTurns = (quarterTurns + 1) % 4
    }

    public mutating func rotateCounterClockwise() {
        quarterTurns = (quarterTurns + 3) % 4
    }

    public mutating func reset() {
        zoomScale = 1.0
        opacity = 1.0
        quarterTurns = 0
        flipHorizontal = false
        flipVertical = false
    }

    public func displaySize(forBaseSize baseSize: CGSize) -> CGSize {
        let isQuarterRotated = quarterTurns % 2 == 1
        let rotatedWidth = isQuarterRotated ? baseSize.height : baseSize.width
        let rotatedHeight = isQuarterRotated ? baseSize.width : baseSize.height
        return CGSize(
            width: max(32, (rotatedWidth * zoomScale).rounded()),
            height: max(32, (rotatedHeight * zoomScale).rounded())
        )
    }

    public static func centeredFrame(
        ofSize size: CGSize,
        aroundAnchor anchorPoint: CGPoint,
        clampedTo visibleFrame: CGRect
    ) -> CGRect {
        let rawOriginX = anchorPoint.x - size.width * 0.5
        let rawOriginY = anchorPoint.y - size.height * 0.5
        let maxOriginX = max(visibleFrame.minX, visibleFrame.maxX - size.width)
        let maxOriginY = max(visibleFrame.minY, visibleFrame.maxY - size.height)
        let clampedX = min(max(rawOriginX, visibleFrame.minX), maxOriginX)
        let clampedY = min(max(rawOriginY, visibleFrame.minY), maxOriginY)
        return CGRect(x: clampedX, y: clampedY, width: size.width, height: size.height)
    }

    public static func clampZoom(_ value: CGFloat) -> CGFloat {
        min(maximumZoom, max(minimumZoom, value))
    }

    public static func clampOpacity(_ value: CGFloat) -> CGFloat {
        min(maximumOpacity, max(minimumOpacity, value))
    }
}
