import BNPasteCore
import CoreGraphics
import Foundation
import XCTest

final class CaptureHistoryStoreTests: XCTestCase {
    func testDiskBackedHistoryRoundTripAndCountEviction() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bnpaste-history-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = CaptureHistoryStore(directoryURL: tempDir, maxItemCount: 2, maxTotalBytes: 10 * 1024 * 1024)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))

        let firstImage = try makeSyntheticImage(width: 80, height: 60, colorSpace: colorSpace) { _, _ in
            RGBAColor(red: 210, green: 40, blue: 40)
        }
        let secondImage = try makeSyntheticImage(width: 100, height: 50, colorSpace: colorSpace) { _, _ in
            RGBAColor(red: 40, green: 190, blue: 60)
        }
        let thirdImage = try makeSyntheticImage(width: 120, height: 90, colorSpace: colorSpace) { _, _ in
            RGBAColor(red: 45, green: 95, blue: 220)
        }

        let firstEntry = try XCTUnwrap(store.record(imageResult: CompositedImageResult(cgImage: firstImage, pointSize: CGSize(width: 40, height: 30), scaleFactor: 2.0)))
        let secondEntry = try XCTUnwrap(store.record(imageResult: CompositedImageResult(cgImage: secondImage, pointSize: CGSize(width: 50, height: 25), scaleFactor: 2.0)))
        let thirdEntry = try XCTUnwrap(store.record(imageResult: CompositedImageResult(cgImage: thirdImage, pointSize: CGSize(width: 60, height: 45), scaleFactor: 2.0)))

        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries[0].id, thirdEntry.id)
        XCTAssertEqual(store.entries[1].id, secondEntry.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstEntry.fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thirdEntry.fileURL.path))

        let reloaded = try XCTUnwrap(store.loadImage(for: thirdEntry))
        XCTAssertEqual(reloaded.cgImage.width, 120)
        XCTAssertEqual(reloaded.cgImage.height, 90)
        XCTAssertEqual(reloaded.pointSize, CGSize(width: 60, height: 45))
        let reloadedBuffer = try XCTUnwrap(PixelBuffer(cgImage: reloaded.cgImage))
        XCTAssertEqual(reloadedBuffer.pixel(atX: 20, atY: 20), RGBAColor(red: 45, green: 95, blue: 220))

        store.clearAll()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: thirdEntry.fileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondEntry.fileURL.path))
    }

    func testByteBudgetEvictsOldestFiles() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bnpaste-budget-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let noisyImage = try makeSyntheticImage(width: 240, height: 240, colorSpace: colorSpace) { pixelX, pixelY in
            RGBAColor(
                red: UInt8((pixelX * 37 + pixelY * 17) & 0xFF),
                green: UInt8((pixelX * 13 + pixelY * 53) & 0xFF),
                blue: UInt8((pixelX * 29 + pixelY * 41) & 0xFF)
            )
        }
        let sampleResult = CompositedImageResult(cgImage: noisyImage, pointSize: CGSize(width: 120, height: 120), scaleFactor: 2.0)
        let samplePNG = try XCTUnwrap(ImageCompositor.encodePNGData(from: noisyImage, scaleFactor: 2.0))

        let tightBudget = max(64 * 1024, Int(Double(samplePNG.count) * 1.5))
        let store = CaptureHistoryStore(directoryURL: tempDir, maxItemCount: 10, maxTotalBytes: tightBudget)

        let firstEntry = try XCTUnwrap(store.record(imageResult: sampleResult, preEncodedPNGData: samplePNG))
        let secondEntry = try XCTUnwrap(store.record(imageResult: sampleResult, preEncodedPNGData: samplePNG))

        XCTAssertLessThanOrEqual(store.totalDiskBytes, tightBudget)
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondEntry.fileURL.path))
        if samplePNG.count * 2 > tightBudget {
            XCTAssertEqual(store.entries.count, 1)
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstEntry.fileURL.path))
        }
    }
}
