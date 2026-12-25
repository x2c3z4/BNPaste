import CoreGraphics
import Foundation

public enum AnnotationTool: String, CaseIterable, Codable, Sendable {
    case select
    case blankCover
    case colorReplace
    case mosaic
    case rectangle
    case ellipse
    case arrow
    case freehand
    case text

    public var displayTitle: String {
        switch self {
        case .select:
            return "选择"
        case .blankCover:
            return "空白抹除"
        case .colorReplace:
            return "吸色替换"
        case .mosaic:
            return "马赛克"
        case .rectangle:
            return "矩形"
        case .ellipse:
            return "椭圆"
        case .arrow:
            return "箭头"
        case .freehand:
            return "画笔"
        case .text:
            return "文字"
        }
    }
}

public enum BlankCoverMode: String, CaseIterable, Codable, Sendable {
    case smartMedian
    case smartGradient
    case pureWhite
    case pureBlack
    case transparent

    public var displayTitle: String {
        switch self {
        case .smartMedian:
            return "智能背景"
        case .smartGradient:
            return "智能渐变"
        case .pureWhite:
            return "纯白"
        case .pureBlack:
            return "纯黑"
        case .transparent:
            return "透明"
        }
    }
}

public enum ColorReplaceShape: String, CaseIterable, Codable, Sendable {
    case rectangle
    case roundedRectangle
    case brush

    public var displayTitle: String {
        switch self {
        case .rectangle:
            return "矩形块"
        case .roundedRectangle:
            return "圆角块"
        case .brush:
            return "涂抹刷"
        }
    }
}

public enum MosaicStyle: String, CaseIterable, Codable, Sendable {
    case pixelate
    case blur

    public var displayTitle: String {
        switch self {
        case .pixelate:
            return "像素马赛克"
        case .blur:
            return "高斯模糊"
        }
    }
}

public struct BlankCoverAnnotation: Equatable, Sendable {
    public var rect: CGRect
    public var mode: BlankCoverMode
    public var resolvedColor: RGBAColor
    public var cornerRadius: CGFloat

    public init(
        rect: CGRect,
        mode: BlankCoverMode,
        resolvedColor: RGBAColor,
        cornerRadius: CGFloat = 0
    ) {
        self.rect = rect.standardized
        self.mode = mode
        self.resolvedColor = resolvedColor
        self.cornerRadius = cornerRadius
    }
}

public struct ColorReplaceAnnotation: Equatable, Sendable {
    public var shape: ColorReplaceShape
    public var rect: CGRect
    public var points: [CGPoint]
    public var brushWidth: CGFloat
    public var color: RGBAColor
    public var cornerRadius: CGFloat

    public init(
        shape: ColorReplaceShape,
        rect: CGRect = .zero,
        points: [CGPoint] = [],
        brushWidth: CGFloat = 18,
        color: RGBAColor,
        cornerRadius: CGFloat = 6
    ) {
        self.shape = shape
        self.rect = rect.standardized
        self.points = points
        self.brushWidth = brushWidth
        self.color = color
        self.cornerRadius = cornerRadius
    }
}

public struct MosaicAnnotation: Equatable, Sendable {
    public var rect: CGRect
    public var style: MosaicStyle
    public var blockSize: CGFloat

    public init(rect: CGRect, style: MosaicStyle = .pixelate, blockSize: CGFloat = 10) {
        self.rect = rect.standardized
        self.style = style
        self.blockSize = blockSize
    }
}

public struct ShapeAnnotation: Equatable, Sendable {
    public var rect: CGRect
    public var color: RGBAColor
    public var lineWidth: CGFloat
    public var filled: Bool

    public init(rect: CGRect, color: RGBAColor, lineWidth: CGFloat = 3, filled: Bool = false) {
        self.rect = rect.standardized
        self.color = color
        self.lineWidth = lineWidth
        self.filled = filled
    }
}

public struct ArrowAnnotation: Equatable, Sendable {
    public var startPoint: CGPoint
    public var endPoint: CGPoint
    public var color: RGBAColor
    public var lineWidth: CGFloat

    public init(startPoint: CGPoint, endPoint: CGPoint, color: RGBAColor, lineWidth: CGFloat = 3.5) {
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.color = color
        self.lineWidth = lineWidth
    }
}

public struct FreehandAnnotation: Equatable, Sendable {
    public var points: [CGPoint]
    public var color: RGBAColor
    public var lineWidth: CGFloat
    public var isHighlighter: Bool

    public init(
        points: [CGPoint],
        color: RGBAColor,
        lineWidth: CGFloat = 3,
        isHighlighter: Bool = false
    ) {
        self.points = points
        self.color = color
        self.lineWidth = lineWidth
        self.isHighlighter = isHighlighter
    }
}

public struct TextAnnotation: Equatable, Sendable {
    public var origin: CGPoint
    public var text: String
    public var color: RGBAColor
    public var fontSize: CGFloat

    public init(origin: CGPoint, text: String, color: RGBAColor, fontSize: CGFloat = 18) {
        self.origin = origin
        self.text = text
        self.color = color
        self.fontSize = fontSize
    }
}

public enum AnnotationPayload: Equatable, Sendable {
    case blankCover(BlankCoverAnnotation)
    case colorReplace(ColorReplaceAnnotation)
    case mosaic(MosaicAnnotation)
    case rectangle(ShapeAnnotation)
    case ellipse(ShapeAnnotation)
    case arrow(ArrowAnnotation)
    case freehand(FreehandAnnotation)
    case text(TextAnnotation)
}

public struct AnnotationItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var payload: AnnotationPayload

    public init(id: UUID = UUID(), payload: AnnotationPayload) {
        self.id = id
        self.payload = payload
    }

    public var boundingRect: CGRect {
        switch payload {
        case .blankCover(let item):
            return item.rect
        case .colorReplace(let item):
            if item.shape == .brush {
                return Self.pointsBounds(item.points, padding: item.brushWidth * 0.6)
            }
            return item.rect
        case .mosaic(let item):
            return item.rect
        case .rectangle(let item), .ellipse(let item):
            return item.rect.insetBy(dx: -item.lineWidth, dy: -item.lineWidth)
        case .arrow(let item):
            return Geometry.normalizedRect(from: item.startPoint, to: item.endPoint)
                .insetBy(dx: -max(12, item.lineWidth * 3), dy: -max(12, item.lineWidth * 3))
        case .freehand(let item):
            return Self.pointsBounds(item.points, padding: item.lineWidth)
        case .text(let item):
            let lineCount = max(1, item.text.components(separatedBy: .newlines).count)
            let maxLineChars = item.text.components(separatedBy: .newlines).map(\.count).max() ?? 1
            let estimatedWidth = max(40, CGFloat(maxLineChars) * item.fontSize * 0.7 + 16)
            let estimatedHeight = CGFloat(lineCount) * item.fontSize * 1.35 + 10
            return CGRect(x: item.origin.x, y: item.origin.y, width: estimatedWidth, height: estimatedHeight)
        }
    }

    public func translated(deltaX: CGFloat, deltaY: CGFloat) -> AnnotationItem {
        var copy = self
        switch copy.payload {
        case .blankCover(var item):
            item.rect = item.rect.offsetBy(dx: deltaX, dy: deltaY)
            copy.payload = .blankCover(item)
        case .colorReplace(var item):
            item.rect = item.rect.offsetBy(dx: deltaX, dy: deltaY)
            item.points = item.points.map { point in CGPoint(x: point.x + deltaX, y: point.y + deltaY) }
            copy.payload = .colorReplace(item)
        case .mosaic(var item):
            item.rect = item.rect.offsetBy(dx: deltaX, dy: deltaY)
            copy.payload = .mosaic(item)
        case .rectangle(var item):
            item.rect = item.rect.offsetBy(dx: deltaX, dy: deltaY)
            copy.payload = .rectangle(item)
        case .ellipse(var item):
            item.rect = item.rect.offsetBy(dx: deltaX, dy: deltaY)
            copy.payload = .ellipse(item)
        case .arrow(var item):
            item.startPoint = CGPoint(x: item.startPoint.x + deltaX, y: item.startPoint.y + deltaY)
            item.endPoint = CGPoint(x: item.endPoint.x + deltaX, y: item.endPoint.y + deltaY)
            copy.payload = .arrow(item)
        case .freehand(var item):
            item.points = item.points.map { point in CGPoint(x: point.x + deltaX, y: point.y + deltaY) }
            copy.payload = .freehand(item)
        case .text(var item):
            item.origin = CGPoint(x: item.origin.x + deltaX, y: item.origin.y + deltaY)
            copy.payload = .text(item)
        }
        return copy
    }

    private static func pointsBounds(_ points: [CGPoint], padding: CGFloat) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return CGRect(x: minX - padding, y: minY - padding, width: maxX - minX + padding * 2, height: maxY - minY + padding * 2)
    }
}

public struct AnnotationHistory: Sendable {
    public private(set) var items: [AnnotationItem]
    private var undoStack: [[AnnotationItem]]
    private var redoStack: [[AnnotationItem]]

    public init(items: [AnnotationItem] = []) {
        self.items = items
        self.undoStack = []
        self.redoStack = []
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func append(_ item: AnnotationItem) {
        undoStack.append(items)
        redoStack.removeAll()
        items.append(item)
    }

    public mutating func replaceAll(_ newItems: [AnnotationItem]) {
        guard newItems != items else { return }
        undoStack.append(items)
        redoStack.removeAll()
        items = newItems
    }

    public mutating func remove(id: UUID) {
        guard items.contains(where: { existing in existing.id == id }) else { return }
        undoStack.append(items)
        redoStack.removeAll()
        items.removeAll { existing in existing.id == id }
    }

    public mutating func update(id: UUID, transform: (AnnotationItem) -> AnnotationItem) {
        guard let index = items.firstIndex(where: { existing in existing.id == id }) else { return }
        undoStack.append(items)
        redoStack.removeAll()
        items[index] = transform(items[index])
    }

    public mutating func updateWithoutRecording(id: UUID, transform: (AnnotationItem) -> AnnotationItem) {
        guard let index = items.firstIndex(where: { existing in existing.id == id }) else { return }
        items[index] = transform(items[index])
    }

    public mutating func recordSnapshotBeforeLiveEdit() {
        undoStack.append(items)
        redoStack.removeAll()
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(items)
        items = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(items)
        items = next
        return true
    }

    public mutating func clear() {
        guard !items.isEmpty else { return }
        undoStack.append(items)
        redoStack.removeAll()
        items.removeAll()
    }
}
