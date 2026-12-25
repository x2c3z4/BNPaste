import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct CompositedImageResult: Sendable {
    public let cgImage: CGImage
    public let pointSize: CGSize
    public let scaleFactor: CGFloat

    public init(cgImage: CGImage, pointSize: CGSize, scaleFactor: CGFloat) {
        self.cgImage = cgImage
        self.pointSize = pointSize
        self.scaleFactor = scaleFactor
    }
}

public enum ImageCompositor {
    private nonisolated(unsafe) static let sharedCIContext: CIContext = CIContext(
        options: [
            .useSoftwareRenderer: false,
            .cacheIntermediates: false
        ]
    )

    public static func render(
        buffer: PixelBuffer,
        canvasSize: CGSize,
        selectionRect: CGRect,
        annotations: [AnnotationItem],
        scaleFactor: CGFloat
    ) -> CompositedImageResult? {
        let cropPixelRect = Geometry.pixelRect(
            forCanvasRect: selectionRect,
            canvasSize: canvasSize,
            imagePixelWidth: buffer.width,
            imagePixelHeight: buffer.height
        )
        let outputWidth = Int(cropPixelRect.width)
        let outputHeight = Int(cropPixelRect.height)
        guard outputWidth > 0, outputHeight > 0 else {
            return nil
        }

        guard let croppedBase = buffer.cgImage.cropping(to: cropPixelRect) else {
            return nil
        }

        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: nil,
            width: outputWidth,
            height: outputHeight,
            bitsPerComponent: 8,
            bytesPerRow: outputWidth * 4,
            space: buffer.colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .high
        context.draw(croppedBase, in: CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight))

        let scaleX = CGFloat(buffer.width) / max(1, canvasSize.width)
        let scaleY = CGFloat(buffer.height) / max(1, canvasSize.height)

        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(outputHeight))
        context.scaleBy(x: 1, y: -1)

        for annotation in annotations {
            drawAnnotation(
                annotation,
                in: context,
                buffer: buffer,
                canvasSize: canvasSize,
                cropPixelOrigin: cropPixelRect.origin,
                scaleX: scaleX,
                scaleY: scaleY
            )
        }

        context.restoreGState()

        guard let finalImage = context.makeImage() else {
            return nil
        }

        let effectiveScale = max(1.0, scaleFactor)
        let pointSize = CGSize(
            width: CGFloat(outputWidth) / effectiveScale,
            height: CGFloat(outputHeight) / effectiveScale
        )
        return CompositedImageResult(
            cgImage: finalImage,
            pointSize: pointSize,
            scaleFactor: effectiveScale
        )
    }

    public static func drawAnnotation(
        _ annotation: AnnotationItem,
        in context: CGContext,
        buffer: PixelBuffer,
        canvasSize: CGSize,
        cropPixelOrigin: CGPoint,
        scaleX: CGFloat,
        scaleY: CGFloat
    ) {
        let colorSpace = buffer.colorSpace
        let averageScale = (scaleX + scaleY) * 0.5

        func toLocalPixelRect(_ canvasRect: CGRect) -> CGRect {
            let globalPixelRect = Geometry.pixelRect(
                forCanvasRect: canvasRect,
                canvasSize: canvasSize,
                imagePixelWidth: buffer.width,
                imagePixelHeight: buffer.height
            )
            return globalPixelRect.offsetBy(dx: -cropPixelOrigin.x, dy: -cropPixelOrigin.y)
        }

        func toLocalPoint(_ canvasPoint: CGPoint) -> CGPoint {
            CGPoint(
                x: canvasPoint.x * scaleX - cropPixelOrigin.x,
                y: canvasPoint.y * scaleY - cropPixelOrigin.y
            )
        }

        switch annotation.payload {
        case .blankCover(let blank):
            let globalPixelRect = Geometry.pixelRect(
                forCanvasRect: blank.rect,
                canvasSize: canvasSize,
                imagePixelWidth: buffer.width,
                imagePixelHeight: buffer.height
            )
            let localRect = globalPixelRect.offsetBy(dx: -cropPixelOrigin.x, dy: -cropPixelOrigin.y)
            guard localRect.width > 0, localRect.height > 0 else { return }

            context.saveGState()
            switch blank.mode {
            case .transparent:
                context.setShouldAntialias(false)
                context.setBlendMode(.clear)
                context.fill(localRect)
            case .smartGradient:
                context.setShouldAntialias(false)
                if let gradientImage = buffer.makeSmartGradientImage(forPixelRect: globalPixelRect) {
                    drawUnflippedImage(gradientImage, in: localRect, context: context)
                } else {
                    context.setBlendMode(.copy)
                    context.setFillColor(blank.resolvedColor.cgColor(in: colorSpace))
                    context.fill(localRect)
                }
            case .smartMedian, .pureWhite, .pureBlack:
                let fillColor: RGBAColor
                switch blank.mode {
                case .pureWhite:
                    fillColor = .pureWhite
                case .pureBlack:
                    fillColor = .pureBlack
                default:
                    fillColor = blank.resolvedColor
                }
                context.setShouldAntialias(blank.cornerRadius > 0)
                context.setBlendMode(.copy)
                context.setFillColor(fillColor.cgColor(in: colorSpace))
                if blank.cornerRadius > 0 {
                    let radius = min(blank.cornerRadius * averageScale, min(localRect.width, localRect.height) * 0.5)
                    let path = CGPath(roundedRect: localRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                    context.addPath(path)
                    context.fillPath()
                } else {
                    context.fill(localRect)
                }
            }
            context.restoreGState()

        case .colorReplace(let replace):
            context.saveGState()
            context.setBlendMode(.copy)
            let fillColor = replace.color.cgColor(in: colorSpace)
            switch replace.shape {
            case .rectangle:
                let localRect = toLocalPixelRect(replace.rect)
                guard localRect.width > 0, localRect.height > 0 else {
                    context.restoreGState()
                    return
                }
                context.setShouldAntialias(false)
                context.setFillColor(fillColor)
                context.fill(localRect)
            case .roundedRectangle:
                let localRect = toLocalPixelRect(replace.rect)
                guard localRect.width > 0, localRect.height > 0 else {
                    context.restoreGState()
                    return
                }
                context.setShouldAntialias(true)
                context.setBlendMode(.normal)
                context.setFillColor(fillColor)
                let radius = min(replace.cornerRadius * averageScale, min(localRect.width, localRect.height) * 0.5)
                let path = CGPath(roundedRect: localRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                context.addPath(path)
                context.fillPath()
            case .brush:
                guard !replace.points.isEmpty else {
                    context.restoreGState()
                    return
                }
                context.setShouldAntialias(true)
                context.setBlendMode(.normal)
                context.setStrokeColor(fillColor)
                context.setFillColor(fillColor)
                let strokeWidth = max(2, replace.brushWidth * averageScale)
                context.setLineWidth(strokeWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                let localPoints = replace.points.map(toLocalPoint)
                if localPoints.count == 1 {
                    let center = localPoints[0]
                    context.fillEllipse(in: CGRect(
                        x: center.x - strokeWidth * 0.5,
                        y: center.y - strokeWidth * 0.5,
                        width: strokeWidth,
                        height: strokeWidth
                    ))
                } else {
                    context.beginPath()
                    context.move(to: localPoints[0])
                    for point in localPoints.dropFirst() {
                        context.addLine(to: point)
                    }
                    context.strokePath()
                }
            }
            context.restoreGState()

        case .mosaic(let mosaic):
            let globalPixelRect = Geometry.pixelRect(
                forCanvasRect: mosaic.rect,
                canvasSize: canvasSize,
                imagePixelWidth: buffer.width,
                imagePixelHeight: buffer.height
            )
            let localRect = globalPixelRect.offsetBy(dx: -cropPixelOrigin.x, dy: -cropPixelOrigin.y)
            guard localRect.width > 0, localRect.height > 0 else { return }
            if let filteredImage = makeMosaicPatch(
                buffer: buffer,
                globalPixelRect: globalPixelRect,
                style: mosaic.style,
                pixelBlockSize: max(4, mosaic.blockSize * averageScale)
            ) {
                context.saveGState()
                context.setShouldAntialias(false)
                drawUnflippedImage(filteredImage, in: localRect, context: context)
                context.restoreGState()
            }

        case .rectangle(let shape):
            let localRect = CGRect(
                x: shape.rect.minX * scaleX - cropPixelOrigin.x,
                y: shape.rect.minY * scaleY - cropPixelOrigin.y,
                width: shape.rect.width * scaleX,
                height: shape.rect.height * scaleY
            )
            context.saveGState()
            context.setShouldAntialias(true)
            let cgColor = shape.color.cgColor(in: colorSpace)
            if shape.filled {
                context.setFillColor(cgColor)
                context.fill(localRect)
            } else {
                context.setStrokeColor(cgColor)
                context.setLineWidth(max(1, shape.lineWidth * averageScale))
                context.setLineJoin(.miter)
                context.stroke(localRect)
            }
            context.restoreGState()

        case .ellipse(let shape):
            let localRect = CGRect(
                x: shape.rect.minX * scaleX - cropPixelOrigin.x,
                y: shape.rect.minY * scaleY - cropPixelOrigin.y,
                width: shape.rect.width * scaleX,
                height: shape.rect.height * scaleY
            )
            context.saveGState()
            context.setShouldAntialias(true)
            let cgColor = shape.color.cgColor(in: colorSpace)
            if shape.filled {
                context.setFillColor(cgColor)
                context.fillEllipse(in: localRect)
            } else {
                context.setStrokeColor(cgColor)
                context.setLineWidth(max(1, shape.lineWidth * averageScale))
                context.strokeEllipse(in: localRect)
            }
            context.restoreGState()

        case .arrow(let arrow):
            let start = toLocalPoint(arrow.startPoint)
            let end = toLocalPoint(arrow.endPoint)
            drawTaperedArrow(
                from: start,
                to: end,
                color: arrow.color.cgColor(in: colorSpace),
                lineWidth: max(2, arrow.lineWidth * averageScale),
                in: context
            )

        case .freehand(let stroke):
            guard !stroke.points.isEmpty else { return }
            let localPoints = stroke.points.map(toLocalPoint)
            context.saveGState()
            context.setShouldAntialias(true)
            let effectiveColor = stroke.isHighlighter ? stroke.color.withAlpha(110) : stroke.color
            context.setStrokeColor(effectiveColor.cgColor(in: colorSpace))
            context.setFillColor(effectiveColor.cgColor(in: colorSpace))
            let strokeWidth = max(1, stroke.lineWidth * averageScale * (stroke.isHighlighter ? 3.0 : 1.0))
            context.setLineWidth(strokeWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            if localPoints.count == 1 {
                let point = localPoints[0]
                context.fillEllipse(in: CGRect(
                    x: point.x - strokeWidth * 0.5,
                    y: point.y - strokeWidth * 0.5,
                    width: strokeWidth,
                    height: strokeWidth
                ))
            } else {
                context.beginPath()
                context.move(to: localPoints[0])
                for index in 1..<localPoints.count {
                    let previous = localPoints[index - 1]
                    let current = localPoints[index]
                    let midpoint = CGPoint(
                        x: (previous.x + current.x) * 0.5,
                        y: (previous.y + current.y) * 0.5
                    )
                    context.addQuadCurve(to: midpoint, control: previous)
                }
                if let lastPoint = localPoints.last {
                    context.addLine(to: lastPoint)
                }
                context.strokePath()
            }
            context.restoreGState()

        case .text(let textAnnotation):
            guard !textAnnotation.text.isEmpty else { return }
            let localOrigin = toLocalPoint(textAnnotation.origin)
            let scaledFontSize = max(10, textAnnotation.fontSize * averageScale)
            let nsColor = NSColor(cgColor: textAnnotation.color.cgColor(in: colorSpace)) ?? .systemRed
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: scaledFontSize, weight: .semibold),
                .foregroundColor: nsColor
            ]
            let attributedString = NSAttributedString(string: textAnnotation.text, attributes: attributes)
            let graphicsContext = NSGraphicsContext(cgContext: context, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphicsContext
            attributedString.draw(at: localOrigin)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    public static func drawTaperedArrow(
        from startPoint: CGPoint,
        to endPoint: CGPoint,
        color: CGColor,
        lineWidth: CGFloat,
        in context: CGContext
    ) {
        let deltaX = endPoint.x - startPoint.x
        let deltaY = endPoint.y - startPoint.y
        let length = hypot(deltaX, deltaY)
        guard length >= 2 else { return }

        let unitX = deltaX / length
        let unitY = deltaY / length
        let perpX = -unitY
        let perpY = unitX

        let headLength = min(length * 0.48, max(lineWidth * 4.2, 16))
        let headHalfWidth = headLength * 0.48
        let tailHalfWidth = max(1.0, lineWidth * 0.35)
        let neckHalfWidth = max(lineWidth * 0.65, headHalfWidth * 0.36)

        let neckCenter = CGPoint(
            x: endPoint.x - unitX * headLength * 0.78,
            y: endPoint.y - unitY * headLength * 0.78
        )
        let headBaseCenter = CGPoint(
            x: endPoint.x - unitX * headLength,
            y: endPoint.y - unitY * headLength
        )

        let tailLeft = CGPoint(x: startPoint.x + perpX * tailHalfWidth, y: startPoint.y + perpY * tailHalfWidth)
        let tailRight = CGPoint(x: startPoint.x - perpX * tailHalfWidth, y: startPoint.y - perpY * tailHalfWidth)
        let neckLeft = CGPoint(x: neckCenter.x + perpX * neckHalfWidth, y: neckCenter.y + perpY * neckHalfWidth)
        let neckRight = CGPoint(x: neckCenter.x - perpX * neckHalfWidth, y: neckCenter.y - perpY * neckHalfWidth)
        let wingLeft = CGPoint(x: headBaseCenter.x + perpX * headHalfWidth, y: headBaseCenter.y + perpY * headHalfWidth)
        let wingRight = CGPoint(x: headBaseCenter.x - perpX * headHalfWidth, y: headBaseCenter.y - perpY * headHalfWidth)

        context.saveGState()
        context.setShouldAntialias(true)
        context.setFillColor(color)
        context.beginPath()
        context.move(to: tailLeft)
        context.addLine(to: neckLeft)
        context.addLine(to: wingLeft)
        context.addLine(to: endPoint)
        context.addLine(to: wingRight)
        context.addLine(to: neckRight)
        context.addLine(to: tailRight)
        context.closePath()
        context.fillPath()
        context.restoreGState()
    }

    public static func encodePNGData(from cgImage: CGImage, scaleFactor: CGFloat = 2.0) -> Data? {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let dpi = max(72.0, 72.0 * Double(scaleFactor))
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi
        ]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }

    public static func makeNSImage(from result: CompositedImageResult) -> NSImage {
        let bitmapRep = NSBitmapImageRep(cgImage: result.cgImage)
        bitmapRep.size = result.pointSize
        let image = NSImage(size: result.pointSize)
        image.addRepresentation(bitmapRep)
        return image
    }

    public static func makeMosaicPatch(
        buffer: PixelBuffer,
        globalPixelRect: CGRect,
        style: MosaicStyle,
        pixelBlockSize: CGFloat
    ) -> CGImage? {
        let clampedRect = Geometry.clampedRect(
            globalPixelRect,
            within: CGRect(x: 0, y: 0, width: buffer.width, height: buffer.height)
        )
        let patchWidth = Int(clampedRect.width)
        let patchHeight = Int(clampedRect.height)
        guard patchWidth > 0, patchHeight > 0 else { return nil }

        switch style {
        case .pixelate:
            let block = max(2, Int(pixelBlockSize.rounded()))
            let startX = Int(clampedRect.minX)
            let startY = Int(clampedRect.minY)
            let stride = patchWidth * 4
            var outputBytes = [UInt8](repeating: 255, count: stride * patchHeight)

            var blockY = 0
            while blockY < patchHeight {
                let endBlockY = min(patchHeight, blockY + block)
                var blockX = 0
                while blockX < patchWidth {
                    let endBlockX = min(patchWidth, blockX + block)
                    var sumRed = 0
                    var sumGreen = 0
                    var sumBlue = 0
                    var sumAlpha = 0
                    var count = 0
                    for innerY in blockY..<endBlockY {
                        for innerX in blockX..<endBlockX {
                            let sample = buffer.pixel(atX: startX + innerX, atY: startY + innerY)
                            sumRed += Int(sample.red)
                            sumGreen += Int(sample.green)
                            sumBlue += Int(sample.blue)
                            sumAlpha += Int(sample.alpha)
                            count += 1
                        }
                    }
                    let avgRed = UInt8(sumRed / max(1, count))
                    let avgGreen = UInt8(sumGreen / max(1, count))
                    let avgBlue = UInt8(sumBlue / max(1, count))
                    let avgAlpha = UInt8(sumAlpha / max(1, count))

                    for innerY in blockY..<endBlockY {
                        for innerX in blockX..<endBlockX {
                            let offset = innerY * stride + innerX * 4
                            outputBytes[offset] = avgRed
                            outputBytes[offset + 1] = avgGreen
                            outputBytes[offset + 2] = avgBlue
                            outputBytes[offset + 3] = avgAlpha
                        }
                    }
                    blockX += block
                }
                blockY += block
            }

            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let data = Data(outputBytes)
            guard let provider = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(
                width: patchWidth,
                height: patchHeight,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: stride,
                space: buffer.colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )

        case .blur:
            guard let cropped = buffer.cgImage.cropping(to: clampedRect) else { return nil }
            let ciImage = CIImage(cgImage: cropped)
            let clampedCI = ciImage.clampedToExtent()
            guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
            filter.setValue(clampedCI, forKey: kCIInputImageKey)
            filter.setValue(max(4.0, pixelBlockSize * 0.9), forKey: kCIInputRadiusKey)
            guard let outputCI = filter.outputImage?.cropped(to: ciImage.extent) else { return nil }
            return sharedCIContext.createCGImage(
                outputCI,
                from: ciImage.extent,
                format: .RGBA8,
                colorSpace: buffer.colorSpace
            )
        }
    }

    private static func drawUnflippedImage(_ image: CGImage, in flippedRect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: flippedRect.minX, y: flippedRect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: flippedRect.width, height: flippedRect.height))
        context.restoreGState()
    }

    public static func imageContainsTransparentPixels(_ cgImage: CGImage) -> Bool {
        switch cgImage.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        case .alphaOnly:
            return true
        case .premultipliedFirst, .premultipliedLast, .first, .last:
            break
        @unknown default:
            return true
        }

        guard cgImage.bitsPerComponent == 8,
              cgImage.bitsPerPixel == 32,
              let cfData = cgImage.dataProvider?.data,
              let basePointer = CFDataGetBytePtr(cfData) else {
            return true
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else {
            return false
        }

        let bytesPerRow = cgImage.bytesPerRow
        let requiredLength = (height - 1) * bytesPerRow + width * 4
        guard CFDataGetLength(cfData) >= requiredLength else {
            return true
        }

        let isLittleEndian32 = cgImage.bitmapInfo.contains(.byteOrder32Little)
        let alphaByteOffset: Int
        switch cgImage.alphaInfo {
        case .premultipliedLast, .last:
            alphaByteOffset = isLittleEndian32 ? 0 : 3
        case .premultipliedFirst, .first:
            alphaByteOffset = isLittleEndian32 ? 3 : 0
        default:
            return true
        }

        for rowY in 0..<height {
            let rowBase = rowY * bytesPerRow + alphaByteOffset
            for colX in 0..<width {
                if basePointer[rowBase + colX * 4] < 255 {
                    return true
                }
            }
        }
        return false
    }
}
