import BNPasteCore
import CoreGraphics
import XCTest

final class PixelBufferAndColorTests: XCTestCase {
    func testDisplayP3ExactPixelSampling() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let backgroundColor = RGBAColor(red: 243, green: 245, blue: 248)
        let accentColor = RGBAColor(red: 42, green: 138, blue: 210)
        let image = try makeSyntheticImage(
            width: 120,
            height: 80,
            colorSpace: colorSpace
        ) { pixelX, pixelY in
            if pixelX >= 40 && pixelX < 80 && pixelY >= 20 && pixelY < 60 {
                return accentColor
            }
            return backgroundColor
        }

        let buffer = try XCTUnwrap(PixelBuffer(cgImage: image))
        XCTAssertEqual(buffer.sampleColor(atX: 10, atY: 10, radius: .exact1x1), backgroundColor)
        XCTAssertEqual(buffer.sampleColor(atX: 55, atY: 35, radius: .exact1x1), accentColor)
        XCTAssertEqual(buffer.sampleColor(atX: 55, atY: 35, radius: .average3x3), accentColor)
    }

    func testDominantSurroundingColorIgnoresStrayBorderNoise() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let pageBackground = RGBAColor(red: 236, green: 239, blue: 244)
        let darkText = RGBAColor(red: 25, green: 28, blue: 32)

        let image = try makeSyntheticImage(width: 160, height: 120, colorSpace: colorSpace) { pixelX, pixelY in
            if pixelX >= 40 && pixelX < 120 && pixelY >= 40 && pixelY < 80 {
                return darkText
            }
            if pixelY == 39 && pixelX >= 40 && pixelX < 62 {
                return darkText
            }
            return pageBackground
        }

        let buffer = try XCTUnwrap(PixelBuffer(cgImage: image))
        let recovered = buffer.dominantSurroundingColor(forPixelRect: CGRect(x: 40, y: 40, width: 80, height: 40))
        XCTAssertEqual(recovered, pageBackground)
    }

    func testSmartGradientReconstructsVerticalGradient() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let obstruction = RGBAColor(red: 220, green: 20, blue: 20)
        let image = try makeSyntheticImage(width: 120, height: 100, colorSpace: colorSpace) { pixelX, pixelY in
            if pixelX >= 30 && pixelX < 90 && pixelY >= 20 && pixelY < 80 {
                return obstruction
            }
            let channel = UInt8(100 + pixelY)
            return RGBAColor(red: channel, green: channel, blue: channel)
        }

        let buffer = try XCTUnwrap(PixelBuffer(cgImage: image))
        let patch = try XCTUnwrap(buffer.makeSmartGradientImage(forPixelRect: CGRect(x: 30, y: 20, width: 60, height: 60)))
        let patchBuffer = try XCTUnwrap(PixelBuffer(cgImage: patch))

        let topSample = patchBuffer.pixel(atX: 30, atY: 0)
        let midSample = patchBuffer.pixel(atX: 30, atY: 30)
        let bottomSample = patchBuffer.pixel(atX: 30, atY: 59)

        XCTAssertLessThanOrEqual(abs(Int(topSample.red) - 120), 2)
        XCTAssertLessThanOrEqual(abs(Int(midSample.red) - 150), 2)
        XCTAssertLessThanOrEqual(abs(Int(bottomSample.red) - 179), 2)
    }

    func testColorHexParsingAndRecentHistory() {
        XCTAssertEqual(RGBAColor.parseHex("#FF8800"), RGBAColor(red: 255, green: 136, blue: 0))
        XCTAssertEqual(RGBAColor.parseHex(" #0fA "), RGBAColor(red: 0, green: 255, blue: 170))
        XCTAssertNil(RGBAColor.parseHex("not-a-color"))
        XCTAssertEqual(RGBAColor(red: 15, green: 160, blue: 255).hexString, "#0FA0FF")

        var history = RecentColorHistory(maxCount: 3)
        let first = RGBAColor(red: 10, green: 20, blue: 30)
        let second = RGBAColor(red: 40, green: 50, blue: 60)
        let third = RGBAColor(red: 70, green: 80, blue: 90)
        let fourth = RGBAColor(red: 100, green: 110, blue: 120)
        history.record(first)
        history.record(second)
        history.record(third)
        history.record(first)
        XCTAssertEqual(history.colors, [first, third, second])
        history.record(fourth)
        XCTAssertEqual(history.colors, [fourth, first, third])
    }
}
