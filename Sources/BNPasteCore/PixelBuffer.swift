import CoreGraphics
import Foundation

public enum SampleRadius: Int, CaseIterable, Codable, Sendable {
    case exact1x1 = 0
    case average3x3 = 1
    case average5x5 = 2

    public var displayTitle: String {
        switch self {
        case .exact1x1:
            return "1×1"
        case .average3x3:
            return "3×3"
        case .average5x5:
            return "5×5"
        }
    }
}

public final class PixelBuffer: @unchecked Sendable {
    public let width: Int
    public let height: Int
    public let colorSpace: CGColorSpace
    public let bytesPerRow: Int
    public let rawData: Data
    public let cgImage: CGImage

    public init?(cgImage sourceImage: CGImage) {
        let imageWidth = sourceImage.width
        let imageHeight = sourceImage.height
        guard imageWidth > 0, imageHeight > 0 else {
            return nil
        }

        let resolvedColorSpace: CGColorSpace
        if let sourceSpace = sourceImage.colorSpace, sourceSpace.model == .rgb {
            resolvedColorSpace = sourceSpace
        } else {
            resolvedColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }

        let rowStride = imageWidth * 4
        var mutableData = Data(count: rowStride * imageHeight)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let drewSuccessfully: Bool = mutableData.withUnsafeMutableBytes { rawBufferPointer in
            guard let baseAddress = rawBufferPointer.baseAddress else {
                return false
            }
            guard let context = CGContext(
                data: baseAddress,
                width: imageWidth,
                height: imageHeight,
                bitsPerComponent: 8,
                bytesPerRow: rowStride,
                space: resolvedColorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return false
            }
            context.interpolationQuality = .none
            context.draw(sourceImage, in: CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
            return true
        }

        guard drewSuccessfully else {
            return nil
        }

        let immutableData = mutableData
        guard let provider = CGDataProvider(data: immutableData as CFData),
              let canonicalImage = CGImage(
                  width: imageWidth,
                  height: imageHeight,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: rowStride,
                  space: resolvedColorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            return nil
        }

        self.width = imageWidth
        self.height = imageHeight
        self.colorSpace = resolvedColorSpace
        self.bytesPerRow = rowStride
        self.rawData = immutableData
        self.cgImage = canonicalImage
    }

    public func pixel(atX pixelX: Int, atY pixelY: Int) -> RGBAColor {
        let clampedX = max(0, min(width - 1, pixelX))
        let clampedY = max(0, min(height - 1, pixelY))
        let offset = clampedY * bytesPerRow + clampedX * 4
        let redPremul = rawData[offset]
        let greenPremul = rawData[offset + 1]
        let bluePremul = rawData[offset + 2]
        let alphaValue = rawData[offset + 3]
        if alphaValue == 255 || alphaValue == 0 {
            return RGBAColor(red: redPremul, green: greenPremul, blue: bluePremul, alpha: alphaValue)
        }
        let alphaInt = Int(alphaValue)
        let unpremulRed = UInt8(min(255, (Int(redPremul) * 255 + alphaInt / 2) / alphaInt))
        let unpremulGreen = UInt8(min(255, (Int(greenPremul) * 255 + alphaInt / 2) / alphaInt))
        let unpremulBlue = UInt8(min(255, (Int(bluePremul) * 255 + alphaInt / 2) / alphaInt))
        return RGBAColor(red: unpremulRed, green: unpremulGreen, blue: unpremulBlue, alpha: alphaValue)
    }

    public func sampleColor(
        atX pixelX: Int,
        atY pixelY: Int,
        radius: SampleRadius = .exact1x1
    ) -> RGBAColor {
        if radius == .exact1x1 {
            return pixel(atX: pixelX, atY: pixelY)
        }
        let extent = radius.rawValue
        var sumRed = 0
        var sumGreen = 0
        var sumBlue = 0
        var sumAlpha = 0
        var sampleCount = 0
        for deltaY in (-extent)...extent {
            for deltaX in (-extent)...extent {
                let sample = pixel(atX: pixelX + deltaX, atY: pixelY + deltaY)
                sumRed += Int(sample.red)
                sumGreen += Int(sample.green)
                sumBlue += Int(sample.blue)
                sumAlpha += Int(sample.alpha)
                sampleCount += 1
            }
        }
        guard sampleCount > 0 else {
            return pixel(atX: pixelX, atY: pixelY)
        }
        return RGBAColor(
            red: UInt8((sumRed + sampleCount / 2) / sampleCount),
            green: UInt8((sumGreen + sampleCount / 2) / sampleCount),
            blue: UInt8((sumBlue + sampleCount / 2) / sampleCount),
            alpha: UInt8((sumAlpha + sampleCount / 2) / sampleCount)
        )
    }

    public func dominantSurroundingColor(forPixelRect pixelRect: CGRect, ringThickness: Int = 3) -> RGBAColor {
        let minX = max(0, min(width - 1, Int(floor(pixelRect.minX))))
        let minY = max(0, min(height - 1, Int(floor(pixelRect.minY))))
        let maxX = max(minX + 1, min(width, Int(ceil(pixelRect.maxX))))
        let maxY = max(minY + 1, min(height, Int(ceil(pixelRect.maxY))))

        let stepX = max(1, (maxX - minX) / 80)
        let stepY = max(1, (maxY - minY) / 80)
        var ringSamples: [RGBAColor] = []
        ringSamples.reserveCapacity(512)

        if minY > 0 {
            let topStart = max(0, minY - ringThickness)
            for sampleY in topStart..<minY {
                var sampleX = max(0, minX - 1)
                while sampleX < min(width, maxX + 1) {
                    ringSamples.append(pixel(atX: sampleX, atY: sampleY))
                    sampleX += stepX
                }
            }
        }

        if maxY < height {
            let bottomEnd = min(height, maxY + ringThickness)
            for sampleY in maxY..<bottomEnd {
                var sampleX = max(0, minX - 1)
                while sampleX < min(width, maxX + 1) {
                    ringSamples.append(pixel(atX: sampleX, atY: sampleY))
                    sampleX += stepX
                }
            }
        }

        if minX > 0 {
            let leftStart = max(0, minX - ringThickness)
            for sampleX in leftStart..<minX {
                var sampleY = minY
                while sampleY < maxY {
                    ringSamples.append(pixel(atX: sampleX, atY: sampleY))
                    sampleY += stepY
                }
            }
        }

        if maxX < width {
            let rightEnd = min(width, maxX + ringThickness)
            for sampleX in maxX..<rightEnd {
                var sampleY = minY
                while sampleY < maxY {
                    ringSamples.append(pixel(atX: sampleX, atY: sampleY))
                    sampleY += stepY
                }
            }
        }

        if ringSamples.isEmpty {
            return pixel(atX: minX, atY: minY)
        }

        return Self.dominantClusterMedian(of: ringSamples)
    }

    public func makeSmartGradientImage(forPixelRect pixelRect: CGRect) -> CGImage? {
        let minX = max(0, min(width - 1, Int(floor(pixelRect.minX))))
        let minY = max(0, min(height - 1, Int(floor(pixelRect.minY))))
        let maxX = max(minX + 1, min(width, Int(ceil(pixelRect.maxX))))
        let maxY = max(minY + 1, min(height, Int(ceil(pixelRect.maxY))))
        let rectWidth = maxX - minX
        let rectHeight = maxY - minY
        guard rectWidth > 0, rectHeight > 0 else {
            return nil
        }

        let hasLeft = minX > 0
        let hasRight = maxX < width
        let hasTop = minY > 0
        let hasBottom = maxY < height

        let fallbackColor = dominantSurroundingColor(forPixelRect: pixelRect)

        var leftEdge: [RGBAColor] = []
        var rightEdge: [RGBAColor] = []
        if hasLeft {
            leftEdge = (0..<rectHeight).map { rowOffset in
                medianBorderStrip(
                    centerX: minX - 1,
                    centerY: minY + rowOffset,
                    horizontalSpan: (-2)...0,
                    verticalSpan: (-2)...2
                )
            }
        }
        if hasRight {
            rightEdge = (0..<rectHeight).map { rowOffset in
                medianBorderStrip(
                    centerX: maxX,
                    centerY: minY + rowOffset,
                    horizontalSpan: 0...2,
                    verticalSpan: (-2)...2
                )
            }
        }

        var topEdge: [RGBAColor] = []
        var bottomEdge: [RGBAColor] = []
        if hasTop {
            topEdge = (0..<rectWidth).map { colOffset in
                medianBorderStrip(
                    centerX: minX + colOffset,
                    centerY: minY - 1,
                    horizontalSpan: (-2)...2,
                    verticalSpan: (-2)...0
                )
            }
        }
        if hasBottom {
            bottomEdge = (0..<rectWidth).map { colOffset in
                medianBorderStrip(
                    centerX: minX + colOffset,
                    centerY: maxY,
                    horizontalSpan: (-2)...2,
                    verticalSpan: 0...2
                )
            }
        }

        let horizontalConsistency = Self.averageColorDifference(leftEdge, rightEdge)
        let verticalConsistency = Self.averageColorDifference(topEdge, bottomEdge)
        let preferHorizontalInterpolation = hasLeft && hasRight && (
            !(hasTop && hasBottom) || horizontalConsistency <= verticalConsistency * 0.65
        )
        let preferVerticalInterpolation = hasTop && hasBottom && (
            !(hasLeft && hasRight) || verticalConsistency <= horizontalConsistency * 0.65
        )

        let outputStride = rectWidth * 4
        var outputBytes = [UInt8](repeating: 255, count: outputStride * rectHeight)

        for rowOffset in 0..<rectHeight {
            let ratioY = rectHeight > 1 ? Double(rowOffset) / Double(rectHeight - 1) : 0.5
            let distTop = Double(rowOffset + 1)
            let distBottom = Double(rectHeight - rowOffset)
            for colOffset in 0..<rectWidth {
                let ratioX = rectWidth > 1 ? Double(colOffset) / Double(rectWidth - 1) : 0.5
                let distLeft = Double(colOffset + 1)
                let distRight = Double(rectWidth - colOffset)

                let resolved: RGBAColor
                if preferHorizontalInterpolation {
                    resolved = Self.lerpColor(leftEdge[rowOffset], rightEdge[rowOffset], fraction: ratioX)
                } else if preferVerticalInterpolation {
                    resolved = Self.lerpColor(topEdge[colOffset], bottomEdge[colOffset], fraction: ratioY)
                } else {
                    var weightSum = 0.0
                    var redSum = 0.0
                    var greenSum = 0.0
                    var blueSum = 0.0
                    if hasLeft {
                        let weight = 1.0 / distLeft
                        let edgeColor = leftEdge[rowOffset]
                        redSum += Double(edgeColor.red) * weight
                        greenSum += Double(edgeColor.green) * weight
                        blueSum += Double(edgeColor.blue) * weight
                        weightSum += weight
                    }
                    if hasRight {
                        let weight = 1.0 / distRight
                        let edgeColor = rightEdge[rowOffset]
                        redSum += Double(edgeColor.red) * weight
                        greenSum += Double(edgeColor.green) * weight
                        blueSum += Double(edgeColor.blue) * weight
                        weightSum += weight
                    }
                    if hasTop {
                        let weight = 1.0 / distTop
                        let edgeColor = topEdge[colOffset]
                        redSum += Double(edgeColor.red) * weight
                        greenSum += Double(edgeColor.green) * weight
                        blueSum += Double(edgeColor.blue) * weight
                        weightSum += weight
                    }
                    if hasBottom {
                        let weight = 1.0 / distBottom
                        let edgeColor = bottomEdge[colOffset]
                        redSum += Double(edgeColor.red) * weight
                        greenSum += Double(edgeColor.green) * weight
                        blueSum += Double(edgeColor.blue) * weight
                        weightSum += weight
                    }
                    if weightSum > 0 {
                        resolved = RGBAColor(
                            red: UInt8(max(0, min(255, Int((redSum / weightSum).rounded())))),
                            green: UInt8(max(0, min(255, Int((greenSum / weightSum).rounded())))),
                            blue: UInt8(max(0, min(255, Int((blueSum / weightSum).rounded())))),
                            alpha: 255
                        )
                    } else {
                        resolved = fallbackColor
                    }
                }

                let pixelOffset = rowOffset * outputStride + colOffset * 4
                outputBytes[pixelOffset] = resolved.red
                outputBytes[pixelOffset + 1] = resolved.green
                outputBytes[pixelOffset + 2] = resolved.blue
                outputBytes[pixelOffset + 3] = 255
            }
        }

        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let data = Data(outputBytes)
        guard let provider = CGDataProvider(data: data as CFData) else {
            return nil
        }
        return CGImage(
            width: rectWidth,
            height: rectHeight,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: outputStride,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    public func makeLoupePatchImage(centerX: Int, centerY: Int, gridRadius: Int = 5) -> CGImage? {
        let gridSize = gridRadius * 2 + 1
        let outputStride = gridSize * 4
        var patchBytes = [UInt8](repeating: 255, count: outputStride * gridSize)
        for rowOffset in 0..<gridSize {
            let sourceY = centerY - gridRadius + rowOffset
            for colOffset in 0..<gridSize {
                let sourceX = centerX - gridRadius + colOffset
                let sample = pixel(atX: sourceX, atY: sourceY)
                let destOffset = rowOffset * outputStride + colOffset * 4
                patchBytes[destOffset] = sample.red
                patchBytes[destOffset + 1] = sample.green
                patchBytes[destOffset + 2] = sample.blue
                patchBytes[destOffset + 3] = 255
            }
        }
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let data = Data(patchBytes)
        guard let provider = CGDataProvider(data: data as CFData) else {
            return nil
        }
        return CGImage(
            width: gridSize,
            height: gridSize,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: outputStride,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private func medianBorderStrip(
        centerX: Int,
        centerY: Int,
        horizontalSpan: ClosedRange<Int>,
        verticalSpan: ClosedRange<Int>
    ) -> RGBAColor {
        var samples: [RGBAColor] = []
        samples.reserveCapacity(15)
        for deltaY in verticalSpan {
            let sampleY = centerY + deltaY
            guard sampleY >= 0 && sampleY < height else { continue }
            for deltaX in horizontalSpan {
                let sampleX = centerX + deltaX
                guard sampleX >= 0 && sampleX < width else { continue }
                samples.append(pixel(atX: sampleX, atY: sampleY))
            }
        }
        if samples.isEmpty {
            return pixel(atX: centerX, atY: centerY)
        }
        return Self.channelMedian(of: samples)
    }

    private static func dominantClusterMedian(of samples: [RGBAColor]) -> RGBAColor {
        var bucketCounts: [Int: Int] = [:]
        for sample in samples {
            let key = (Int(sample.red >> 4) << 8) | (Int(sample.green >> 4) << 4) | Int(sample.blue >> 4)
            bucketCounts[key, default: 0] += 1
        }
        guard let bestBucket = bucketCounts.max(by: { lhs, rhs in lhs.value < rhs.value })?.key else {
            return channelMedian(of: samples)
        }
        let bucketRed = ((bestBucket >> 8) & 0xF) * 16 + 8
        let bucketGreen = ((bestBucket >> 4) & 0xF) * 16 + 8
        let bucketBlue = (bestBucket & 0xF) * 16 + 8

        let cluster = samples.filter { sample in
            let diff = abs(Int(sample.red) - bucketRed)
                + abs(Int(sample.green) - bucketGreen)
                + abs(Int(sample.blue) - bucketBlue)
            return diff <= 36
        }
        return channelMedian(of: cluster.isEmpty ? samples : cluster)
    }

    private static func channelMedian(of samples: [RGBAColor]) -> RGBAColor {
        let reds = samples.map(\.red).sorted()
        let greens = samples.map(\.green).sorted()
        let blues = samples.map(\.blue).sorted()
        let alphas = samples.map(\.alpha).sorted()
        let midIndex = samples.count / 2
        return RGBAColor(
            red: reds[midIndex],
            green: greens[midIndex],
            blue: blues[midIndex],
            alpha: alphas[midIndex]
        )
    }

    private static func averageColorDifference(_ firstEdge: [RGBAColor], _ secondEdge: [RGBAColor]) -> Double {
        guard !firstEdge.isEmpty, firstEdge.count == secondEdge.count else {
            return Double.greatestFiniteMagnitude
        }
        var totalDiff = 0.0
        for index in 0..<firstEdge.count {
            let first = firstEdge[index]
            let second = secondEdge[index]
            totalDiff += Double(
                abs(Int(first.red) - Int(second.red))
                    + abs(Int(first.green) - Int(second.green))
                    + abs(Int(first.blue) - Int(second.blue))
            )
        }
        return totalDiff / Double(firstEdge.count)
    }

    private static func lerpColor(_ start: RGBAColor, _ end: RGBAColor, fraction: Double) -> RGBAColor {
        let clamped = max(0.0, min(1.0, fraction))
        let red = Int((Double(start.red) * (1.0 - clamped) + Double(end.red) * clamped).rounded())
        let green = Int((Double(start.green) * (1.0 - clamped) + Double(end.green) * clamped).rounded())
        let blue = Int((Double(start.blue) * (1.0 - clamped) + Double(end.blue) * clamped).rounded())
        return RGBAColor(
            red: UInt8(max(0, min(255, red))),
            green: UInt8(max(0, min(255, green))),
            blue: UInt8(max(0, min(255, blue))),
            alpha: 255
        )
    }
}
