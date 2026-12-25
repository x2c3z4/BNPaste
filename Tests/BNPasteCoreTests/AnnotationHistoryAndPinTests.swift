import AppKit
import BNPasteCore
import CoreGraphics
import Foundation
import XCTest

final class AnnotationHistoryAndPinTests: XCTestCase {
    func testUndoRedoAndTranslation() {
        var history = AnnotationHistory()
        let first = AnnotationItem(
            payload: .blankCover(BlankCoverAnnotation(rect: CGRect(x: 10, y: 10, width: 30, height: 20), mode: .pureWhite, resolvedColor: .pureWhite))
        )
        let second = AnnotationItem(
            payload: .colorReplace(ColorReplaceAnnotation(shape: .rectangle, rect: CGRect(x: 50, y: 50, width: 40, height: 30), color: .annotationBlue))
        )

        history.append(first)
        history.append(second)
        XCTAssertEqual(history.items.count, 2)
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)

        XCTAssertTrue(history.undo())
        XCTAssertEqual(history.items, [first])
        XCTAssertTrue(history.canRedo)

        XCTAssertTrue(history.redo())
        XCTAssertEqual(history.items, [first, second])

        history.update(id: first.id) { item in item.translated(deltaX: 15, deltaY: -5) }
        if case .blankCover(let moved) = history.items[0].payload {
            XCTAssertEqual(moved.rect, CGRect(x: 25, y: 5, width: 30, height: 20))
        } else {
            XCTFail("Expected blankCover annotation")
        }

        history.remove(id: second.id)
        XCTAssertEqual(history.items.count, 1)
    }

    func testPinTransformStateMath() {
        var transform = PinTransformState()
        let baseSize = CGSize(width: 300, height: 200)

        transform.applyZoomStep(delta: 1)
        XCTAssertGreaterThan(transform.zoomScale, 1.0)
        for _ in 0..<50 {
            transform.applyZoomStep(delta: 1)
        }
        XCTAssertEqual(transform.zoomScale, PinTransformState.maximumZoom)

        for _ in 0..<50 {
            transform.applyOpacityStep(delta: -1)
        }
        XCTAssertEqual(transform.opacity, PinTransformState.minimumOpacity)

        transform.reset()
        XCTAssertEqual(transform.zoomScale, 1.0)
        XCTAssertEqual(transform.opacity, 1.0)

        transform.rotateClockwise()
        XCTAssertEqual(transform.displaySize(forBaseSize: baseSize), CGSize(width: 200, height: 300))

        let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let placed = PinTransformState.centeredFrame(
            ofSize: CGSize(width: 200, height: 100),
            aroundAnchor: CGPoint(x: 980, y: 790),
            clampedTo: visible
        )
        XCTAssertEqual(placed, CGRect(x: 800, y: 700, width: 200, height: 100))
    }

    func testHotkeyDefaultsAndPreferencesPersistence() throws {
        XCTAssertEqual(KeyCombo.defaultCapture.displayString, "F1")
        XCTAssertEqual(KeyCombo.defaultPaste.displayString, "F3")
        XCTAssertEqual(KeyCombo.defaultTogglePins.displayString, "⇧F3")
        XCTAssertEqual(KeyCombo.defaultCapture.appKitKeyEquivalent, String(UnicodeScalar(NSF1FunctionKey)!))
        XCTAssertEqual(KeyCombo.defaultCapture.appKitModifierMask, [])
        XCTAssertEqual(KeyCombo.defaultTogglePins.appKitModifierMask, [.shift])
        XCTAssertTrue(KeyCombo.defaultCapture.matches(keyCode: UInt16(KeyCombo.defaultCapture.keyCode), modifierFlags: [.function]))
        XCTAssertFalse(KeyCombo.defaultCapture.matches(keyCode: UInt16(KeyCombo.defaultCapture.keyCode), modifierFlags: [.function, .shift]))
        XCTAssertTrue(KeyCombo.defaultTogglePins.matches(keyCode: UInt16(KeyCombo.defaultTogglePins.keyCode), modifierFlags: [.function, .shift]))

        let suiteName = "com.fengli.bnpaste.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var prefs = AppPreferences()
        prefs.defaultBlankMode = .smartGradient
        prefs.pinDoubleClickAction = .copyAndClose
        prefs.copyWhenPinningFromCapture = false
        prefs.save(to: defaults)

        let reloaded = AppPreferences.load(from: defaults)
        XCTAssertEqual(reloaded, prefs)
    }
}
