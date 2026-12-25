import BNPasteCore
import CoreGraphics
import XCTest

final class GeometryTests: XCTestCase {
    func testNormalizedRectAllDirections() {
        let rect = Geometry.normalizedRect(from: CGPoint(x: 120, y: 90), to: CGPoint(x: 40, y: 20))
        XCTAssertEqual(rect, CGRect(x: 40, y: 20, width: 80, height: 70))
    }

    func testTranslatedRectClampsWithinBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let startRect = CGRect(x: 320, y: 240, width: 60, height: 40)
        let moved = Geometry.translatedRect(startRect, deltaX: 100, deltaY: 100, within: bounds)
        XCTAssertEqual(moved, CGRect(x: 340, y: 260, width: 60, height: 40))

        let movedNegative = Geometry.translatedRect(startRect, deltaX: -500, deltaY: -500, within: bounds)
        XCTAssertEqual(movedNegative, CGRect(x: 0, y: 0, width: 60, height: 40))
    }

    func testResizeHandlesAndMinimumSize() {
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 500)
        let rect = CGRect(x: 100, y: 100, width: 100, height: 80)

        XCTAssertEqual(Geometry.hitTestHandle(at: CGPoint(x: 102, y: 101), in: rect), .topLeft)
        XCTAssertEqual(Geometry.hitTestHandle(at: CGPoint(x: 200, y: 180), in: rect), .bottomRight)
        XCTAssertNil(Geometry.hitTestHandle(at: CGPoint(x: 150, y: 140), in: rect))

        let shrunk = Geometry.resizedRect(
            from: rect,
            dragging: .topLeft,
            to: CGPoint(x: 250, y: 250),
            within: bounds,
            minimumSize: 12
        )
        XCTAssertEqual(shrunk.width, 12)
        XCTAssertEqual(shrunk.height, 12)
        XCTAssertEqual(shrunk.maxX, 200)
        XCTAssertEqual(shrunk.maxY, 180)
    }

    func testPixelRectAndCoordinateRetina2x() {
        let canvasSize = CGSize(width: 500, height: 300)
        let pixelRect = Geometry.pixelRect(
            forCanvasRect: CGRect(x: 10.2, y: 20.4, width: 50.0, height: 30.0),
            canvasSize: canvasSize,
            imagePixelWidth: 1000,
            imagePixelHeight: 600
        )
        XCTAssertEqual(pixelRect.minX, 20)
        XCTAssertEqual(pixelRect.minY, 40)
        XCTAssertEqual(pixelRect.maxX, 121)
        XCTAssertEqual(pixelRect.maxY, 101)

        let coords = Geometry.pixelCoordinate(
            forCanvasPoint: CGPoint(x: 250.5, y: 150.0),
            canvasSize: canvasSize,
            imagePixelWidth: 1000,
            imagePixelHeight: 600
        )
        XCTAssertEqual(coords.pixelX, 501)
        XCTAssertEqual(coords.pixelY, 300)
    }

    func testToolbarPlacementFallsBackAboveAndInside() {
        let canvasBounds = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let toolbarSize = CGSize(width: 400, height: 80)

        let middleSelection = CGRect(x: 200, y: 200, width: 300, height: 150)
        let originBelow = Geometry.toolbarOrigin(forSelection: middleSelection, toolbarSize: toolbarSize, in: canvasBounds)
        XCTAssertEqual(originBelow.y, middleSelection.maxY + 10)

        let bottomSelection = CGRect(x: 200, y: 400, width: 300, height: 180)
        let originAbove = Geometry.toolbarOrigin(forSelection: bottomSelection, toolbarSize: toolbarSize, in: canvasBounds)
        XCTAssertEqual(originAbove.y, bottomSelection.minY - toolbarSize.height - 10)

        let fullScreenSelection = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let originInside = Geometry.toolbarOrigin(forSelection: fullScreenSelection, toolbarSize: toolbarSize, in: canvasBounds)
        XCTAssertGreaterThanOrEqual(originInside.y, 10)
        XCTAssertLessThanOrEqual(originInside.y + toolbarSize.height, canvasBounds.maxY - 10)
    }
}
