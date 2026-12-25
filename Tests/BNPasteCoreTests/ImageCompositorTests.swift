import BNPasteCore
import CoreGraphics
import ImageIO
import XCTest

final class ImageCompositorTests: XCTestCase {
    func testColorReplaceBlockIsByteForByteSeamlessInDisplayP3() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let background = RGBAColor(red: 244, green: 246, blue: 249)
        let secretBlock = RGBAColor(red: 230, green: 40, blue: 40)

        let sourceImage = try makeSyntheticImage(width: 400, height: 300, colorSpace: colorSpace) { pixelX, pixelY in
            if pixelX >= 140 && pixelX < 260 && pixelY >= 100 && pixelY < 180 {
                return secretBlock
            }
            return background
        }
        let buffer = try XCTUnwrap(PixelBuffer(cgImage: sourceImage))
        let sampled = buffer.sampleColor(atX: 20, atY: 20, radius: .exact1x1)
        XCTAssertEqual(sampled, background)

        let annotation = AnnotationItem(
            payload: .colorReplace(
                ColorReplaceAnnotation(
                    shape: .rectangle,
                    rect: CGRect(x: 68, y: 48, width: 64, height: 44),
                    color: sampled
                )
            )
        )
        let rendered = try XCTUnwrap(
            ImageCompositor.render(
                buffer: buffer,
                canvasSize: CGSize(width: 200, height: 150),
                selectionRect: CGRect(x: 20, y: 20, width: 160, height: 110),
                annotations: [annotation],
                scaleFactor: 2.0
            )
        )

        XCTAssertEqual(rendered.cgImage.width, 320)
        XCTAssertEqual(rendered.cgImage.height, 220)
        XCTAssertEqual(rendered.pointSize, CGSize(width: 160, height: 110))

        let outBuffer = try XCTUnwrap(PixelBuffer(cgImage: rendered.cgImage))
        for sampleY in stride(from: 60, to: 140, by: 4) {
            for sampleX in stride(from: 100, to: 220, by: 4) {
                XCTAssertEqual(
                    outBuffer.pixel(atX: sampleX, atY: sampleY),
                    background,
                    "Mismatch at (\(sampleX), \(sampleY))"
                )
            }
        }
    }

    func testBlankCoverModesSmartPureWhitePureBlackAndTransparent() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let surface = RGBAColor(red: 235, green: 238, blue: 242)
        let darkInk = RGBAColor(red: 18, green: 20, blue: 24)

        let sourceImage = try makeSyntheticImage(width: 200, height: 200, colorSpace: colorSpace) { pixelX, pixelY in
            if pixelX >= 20 && pixelX < 180 && pixelY >= 20 && pixelY < 180 {
                return (pixelX % 20 < 10 && pixelY % 20 < 10) ? darkInk : surface
            }
            return surface
        }
        let buffer = try XCTUnwrap(PixelBuffer(cgImage: sourceImage))
        let smartColor = buffer.dominantSurroundingColor(forPixelRect: CGRect(x: 20, y: 20, width: 40, height: 40))

        let annotations: [AnnotationItem] = [
            AnnotationItem(payload: .blankCover(BlankCoverAnnotation(rect: CGRect(x: 20, y: 20, width: 40, height: 40), mode: .smartMedian, resolvedColor: smartColor))),
            AnnotationItem(payload: .blankCover(BlankCoverAnnotation(rect: CGRect(x: 70, y: 20, width: 40, height: 40), mode: .pureWhite, resolvedColor: .pureWhite))),
            AnnotationItem(payload: .blankCover(BlankCoverAnnotation(rect: CGRect(x: 120, y: 20, width: 40, height: 40), mode: .pureBlack, resolvedColor: .pureBlack))),
            AnnotationItem(payload: .blankCover(BlankCoverAnnotation(rect: CGRect(x: 20, y: 80, width: 40, height: 40), mode: .transparent, resolvedColor: .clear)))
        ]

        let rendered = try XCTUnwrap(
            ImageCompositor.render(
                buffer: buffer,
                canvasSize: CGSize(width: 200, height: 200),
                selectionRect: CGRect(x: 0, y: 0, width: 200, height: 200),
                annotations: annotations,
                scaleFactor: 1.0
            )
        )
        let outBuffer = try XCTUnwrap(PixelBuffer(cgImage: rendered.cgImage))
        XCTAssertEqual(outBuffer.pixel(atX: 35, atY: 35), surface)
        XCTAssertEqual(outBuffer.pixel(atX: 85, atY: 35), .pureWhite)
        XCTAssertEqual(outBuffer.pixel(atX: 135, atY: 35), .pureBlack)
        XCTAssertEqual(outBuffer.pixel(atX: 35, atY: 95).alpha, 0)
    }

    func testSmartGradientBlankOrientationInCompositor() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let sourceImage = try makeSyntheticImage(width: 120, height: 120, colorSpace: colorSpace) { pixelX, pixelY in
            if pixelX >= 30 && pixelX < 90 && pixelY >= 30 && pixelY < 90 {
                return RGBAColor(red: 255, green: 0, blue: 0)
            }
            let redVal = UInt8(40 + pixelY * 1)
            let blueVal = UInt8(220 - pixelY * 1)
            return RGBAColor(red: redVal, green: 120, blue: blueVal)
        }
        let buffer = try XCTUnwrap(PixelBuffer(cgImage: sourceImage))
        let blank = AnnotationItem(
            payload: .blankCover(
                BlankCoverAnnotation(
                    rect: CGRect(x: 30, y: 30, width: 60, height: 60),
                    mode: .smartGradient,
                    resolvedColor: .pureWhite
                )
            )
        )
        let rendered = try XCTUnwrap(
            ImageCompositor.render(
                buffer: buffer,
                canvasSize: CGSize(width: 120, height: 120),
                selectionRect: CGRect(x: 0, y: 0, width: 120, height: 120),
                annotations: [blank],
                scaleFactor: 1.0
            )
        )
        let outBuffer = try XCTUnwrap(PixelBuffer(cgImage: rendered.cgImage))
        let nearTop = outBuffer.pixel(atX: 60, atY: 32)
        let nearBottom = outBuffer.pixel(atX: 60, atY: 87)
        XCTAssertLessThan(nearTop.red, nearBottom.red)
        XCTAssertGreaterThan(nearTop.blue, nearBottom.blue)
    }

    func testAllAnnotationTypesAndPNGMetadata() throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let sourceImage = try makeSyntheticImage(width: 300, height: 240, colorSpace: colorSpace) { pixelX, pixelY in
            RGBAColor(
                red: UInt8((pixelX * 255) / 300),
                green: UInt8((pixelY * 255) / 240),
                blue: 200
            )
        }
        let buffer = try XCTUnwrap(PixelBuffer(cgImage: sourceImage))
        let annotations: [AnnotationItem] = [
            AnnotationItem(payload: .mosaic(MosaicAnnotation(rect: CGRect(x: 10, y: 10, width: 40, height: 30), style: .pixelate, blockSize: 8))),
            AnnotationItem(payload: .mosaic(MosaicAnnotation(rect: CGRect(x: 60, y: 10, width: 40, height: 30), style: .blur, blockSize: 10))),
            AnnotationItem(payload: .rectangle(ShapeAnnotation(rect: CGRect(x: 10, y: 50, width: 40, height: 30), color: .annotationRed, lineWidth: 3))),
            AnnotationItem(payload: .ellipse(ShapeAnnotation(rect: CGRect(x: 60, y: 50, width: 40, height: 30), color: .annotationBlue, lineWidth: 3))),
            AnnotationItem(payload: .arrow(ArrowAnnotation(startPoint: CGPoint(x: 15, y: 95), endPoint: CGPoint(x: 90, y: 95), color: .annotationGreen, lineWidth: 4))),
            AnnotationItem(payload: .freehand(FreehandAnnotation(points: [CGPoint(x: 10, y: 105), CGPoint(x: 40, y: 112), CGPoint(x: 80, y: 108)], color: .annotationOrange, lineWidth: 3))),
            AnnotationItem(payload: .colorReplace(ColorReplaceAnnotation(shape: .brush, points: [CGPoint(x: 110, y: 20), CGPoint(x: 135, y: 40)], brushWidth: 12, color: .pureWhite))),
            AnnotationItem(payload: .text(TextAnnotation(origin: CGPoint(x: 15, y: 60), text: "BNPaste", color: .pureBlack, fontSize: 16)))
        ]

        let rendered = try XCTUnwrap(
            ImageCompositor.render(
                buffer: buffer,
                canvasSize: CGSize(width: 150, height: 120),
                selectionRect: CGRect(x: 0, y: 0, width: 150, height: 120),
                annotations: annotations,
                scaleFactor: 2.0
            )
        )
        let pngData = try XCTUnwrap(ImageCompositor.encodePNGData(from: rendered.cgImage, scaleFactor: 2.0))
        XCTAssertGreaterThan(pngData.count, 500)

        let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
        let dpiWidth = try XCTUnwrap(properties[kCGImagePropertyDPIWidth] as? Double)
        XCTAssertEqual(dpiWidth, 144.0, accuracy: 0.5)
    }

    func testClipboardCardRenderersProduceImages() throws {
        let colorCard = try XCTUnwrap(ClipboardCardRenderer.renderColorCard(color: RGBAColor(red: 36, green: 122, blue: 240), scaleFactor: 2.0))
        XCTAssertEqual(colorCard.cgImage.width, 440)
        XCTAssertEqual(colorCard.cgImage.height, 224)

        let textCard = try XCTUnwrap(ClipboardCardRenderer.renderTextCard(text: "Hello BNPaste\nLine two content", scaleFactor: 2.0))
        XCTAssertGreaterThan(textCard.cgImage.width, 200)
        XCTAssertGreaterThan(textCard.cgImage.height, 80)
    }

    func testImageContainsTransparentPixelsDistinguishesOpaqueAndTransparent() throws {
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let opaqueImage = try makeSyntheticImage(width: 24, height: 24, colorSpace: srgb) { _, _ in
            RGBAColor(red: 40, green: 80, blue: 120, alpha: 255)
        }
        XCTAssertFalse(ImageCompositor.imageContainsTransparentPixels(opaqueImage))

        let transparentImage = try makeSyntheticImage(width: 24, height: 24, colorSpace: srgb) { colX, rowY in
            if colX == 12 && rowY == 12 {
                return RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)
            }
            return RGBAColor(red: 40, green: 80, blue: 120, alpha: 255)
        }
        XCTAssertTrue(ImageCompositor.imageContainsTransparentPixels(transparentImage))
    }
}

func makeSyntheticImage(
    width: Int,
    height: Int,
    colorSpace: CGColorSpace,
    generator: (Int, Int) -> RGBAColor
) throws -> CGImage {
    let strideBytes = width * 4
    var bytes = [UInt8](repeating: 255, count: strideBytes * height)
    for rowY in 0..<height {
        for colX in 0..<width {
            let color = generator(colX, rowY)
            let offset = rowY * strideBytes + colX * 4
            bytes[offset] = color.red
            bytes[offset + 1] = color.green
            bytes[offset + 2] = color.blue
            bytes[offset + 3] = color.alpha
        }
    }
    let data = Data(bytes)
    let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    return try XCTUnwrap(
        CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: strideBytes,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    )
}
