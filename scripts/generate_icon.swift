import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

private func rgba(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: srgbColorSpace, components: [red, green, blue, alpha])!
}

private func drawCornerBrackets(
    in context: CGContext,
    rect: CGRect,
    armLength: CGFloat,
    lineWidth: CGFloat,
    color: CGColor
) {
    context.saveGState()
    context.setStrokeColor(color)
    context.setLineWidth(lineWidth)
    context.setLineCap(.round)
    context.setLineJoin(.round)

    let corners: [(CGPoint, CGPoint, CGPoint)] = [
        (
            CGPoint(x: rect.minX, y: rect.maxY - armLength),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.minX + armLength, y: rect.maxY)
        ),
        (
            CGPoint(x: rect.maxX - armLength, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY - armLength)
        ),
        (
            CGPoint(x: rect.maxX, y: rect.minY + armLength),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX - armLength, y: rect.minY)
        ),
        (
            CGPoint(x: rect.minX + armLength, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.minY + armLength)
        )
    ]
    for (firstPoint, vertexPoint, secondPoint) in corners {
        context.beginPath()
        context.move(to: firstPoint)
        context.addLine(to: vertexPoint)
        context.addLine(to: secondPoint)
        context.strokePath()
    }
    context.restoreGState()
}

func renderMasterIcon(size: Int) -> CGImage? {
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: srgbColorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        return nil
    }

    let canvas = CGFloat(size)
    let margin = canvas * 0.088
    let bodyRect = CGRect(x: margin, y: margin, width: canvas - margin * 2, height: canvas - margin * 2)
    let cornerRadius = bodyRect.width * 0.2237
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -canvas * 0.022),
        blur: canvas * 0.045,
        color: rgba(0.04, 0.12, 0.36, 0.36)
    )
    context.addPath(bodyPath)
    context.setFillColor(rgba(0.10, 0.70, 0.94))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(bodyPath)
    context.clip()

    let backgroundColors = [
        rgba(0.11, 0.25, 0.72),
        rgba(0.08, 0.45, 0.88),
        rgba(0.10, 0.70, 0.94)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: srgbColorSpace, colors: backgroundColors, locations: [0.0, 0.52, 1.0]) {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: canvas * 0.15, y: canvas * 0.92),
            end: CGPoint(x: canvas * 0.88, y: canvas * 0.10),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    let sheenColors = [rgba(1, 1, 1, 0.22), rgba(1, 1, 1, 0.0)] as CFArray
    if let sheenGradient = CGGradient(colorsSpace: srgbColorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        context.drawLinearGradient(
            sheenGradient,
            start: CGPoint(x: bodyRect.midX, y: bodyRect.maxY),
            end: CGPoint(x: bodyRect.midX, y: bodyRect.minY + bodyRect.height * 0.48),
            options: []
        )
    }

    context.addPath(bodyPath)
    context.setStrokeColor(rgba(1, 1, 1, 0.35))
    context.setLineWidth(canvas * 0.012)
    context.strokePath()

    let glowColors = [
        rgba(0.55, 0.92, 1.0, 0.42),
        rgba(0.55, 0.92, 1.0, 0.0)
    ] as CFArray
    if let glowGradient = CGGradient(colorsSpace: srgbColorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        context.drawRadialGradient(
            glowGradient,
            startCenter: CGPoint(x: bodyRect.minX + bodyRect.width * 0.24, y: bodyRect.maxY - bodyRect.height * 0.18),
            startRadius: 0,
            endCenter: CGPoint(x: bodyRect.minX + bodyRect.width * 0.24, y: bodyRect.maxY - bodyRect.height * 0.18),
            endRadius: bodyRect.width * 0.72,
            options: []
        )
    }

    let cropRect = bodyRect.insetBy(dx: bodyRect.width * 0.145, dy: bodyRect.height * 0.145)
    drawCornerBrackets(
        in: context,
        rect: cropRect,
        armLength: cropRect.width * 0.22,
        lineWidth: canvas * 0.032,
        color: rgba(1, 1, 1, 0.90)
    )

    context.saveGState()
    context.translateBy(x: canvas * 0.50, y: canvas * 0.48)
    context.rotate(by: -0.09)

    let cardRect = CGRect(x: -canvas * 0.245, y: -canvas * 0.185, width: canvas * 0.49, height: canvas * 0.37)
    let cardPath = CGPath(
        roundedRect: cardRect,
        cornerWidth: canvas * 0.055,
        cornerHeight: canvas * 0.055,
        transform: nil
    )

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -canvas * 0.025),
        blur: canvas * 0.05,
        color: rgba(0.02, 0.08, 0.26, 0.42)
    )
    context.addPath(cardPath)
    context.setFillColor(rgba(0.98, 0.99, 1.0, 0.96))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(cardPath)
    context.clip()

    let cardColors = [rgba(1, 1, 1, 1), rgba(0.90, 0.95, 1.0, 1)] as CFArray
    if let cardGradient = CGGradient(colorsSpace: srgbColorSpace, colors: cardColors, locations: [0.0, 1.0]) {
        context.drawLinearGradient(
            cardGradient,
            start: CGPoint(x: 0, y: cardRect.maxY),
            end: CGPoint(x: 0, y: cardRect.minY),
            options: []
        )
    }

    context.setFillColor(rgba(0.68, 0.78, 0.90, 0.75))
    let firstLineBar = CGPath(
        roundedRect: CGRect(
            x: cardRect.minX + canvas * 0.055,
            y: cardRect.maxY - canvas * 0.115,
            width: canvas * 0.18,
            height: canvas * 0.032
        ),
        cornerWidth: canvas * 0.016,
        cornerHeight: canvas * 0.016,
        transform: nil
    )
    let secondLineBar = CGPath(
        roundedRect: CGRect(
            x: cardRect.minX + canvas * 0.055,
            y: cardRect.maxY - canvas * 0.175,
            width: canvas * 0.28,
            height: canvas * 0.028
        ),
        cornerWidth: canvas * 0.014,
        cornerHeight: canvas * 0.014,
        transform: nil
    )
    context.addPath(firstLineBar)
    context.addPath(secondLineBar)
    context.fillPath()

    let patchRect = CGRect(
        x: cardRect.minX + canvas * 0.055,
        y: cardRect.minY + canvas * 0.055,
        width: canvas * 0.38,
        height: canvas * 0.095
    )
    let patchPath = CGPath(
        roundedRect: patchRect,
        cornerWidth: canvas * 0.024,
        cornerHeight: canvas * 0.024,
        transform: nil
    )
    let patchColors = [rgba(0.18, 0.76, 0.98, 0.30), rgba(0.24, 0.88, 0.72, 0.28)] as CFArray
    if let patchGradient = CGGradient(colorsSpace: srgbColorSpace, colors: patchColors, locations: [0.0, 1.0]) {
        context.saveGState()
        context.addPath(patchPath)
        context.clip()
        context.drawLinearGradient(
            patchGradient,
            start: CGPoint(x: patchRect.minX, y: patchRect.midY),
            end: CGPoint(x: patchRect.maxX, y: patchRect.midY),
            options: []
        )
        context.restoreGState()
    }
    context.addPath(patchPath)
    context.setStrokeColor(rgba(0.14, 0.65, 0.92, 0.55))
    context.setLineWidth(canvas * 0.008)
    context.strokePath()
    context.restoreGState()

    let pinCenter = CGPoint(x: cardRect.maxX - canvas * 0.035, y: cardRect.maxY - canvas * 0.025)
    let pinRadius = canvas * 0.092
    let pinRect = CGRect(
        x: pinCenter.x - pinRadius,
        y: pinCenter.y - pinRadius,
        width: pinRadius * 2,
        height: pinRadius * 2
    )

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -canvas * 0.018),
        blur: canvas * 0.032,
        color: rgba(0.45, 0.08, 0.04, 0.45)
    )
    context.setFillColor(rgba(1.0, 0.36, 0.28, 1.0))
    context.fillEllipse(in: pinRect)
    context.restoreGState()

    context.saveGState()
    context.addEllipse(in: pinRect)
    context.clip()
    let pinColors = [
        rgba(1.0, 0.58, 0.38),
        rgba(0.96, 0.28, 0.24),
        rgba(0.78, 0.14, 0.18)
    ] as CFArray
    if let pinGradient = CGGradient(colorsSpace: srgbColorSpace, colors: pinColors, locations: [0.0, 0.55, 1.0]) {
        context.drawRadialGradient(
            pinGradient,
            startCenter: CGPoint(x: pinCenter.x - pinRadius * 0.28, y: pinCenter.y + pinRadius * 0.32),
            startRadius: 0,
            endCenter: pinCenter,
            endRadius: pinRadius * 1.1,
            options: []
        )
    }
    context.restoreGState()

    context.setStrokeColor(rgba(1, 1, 1, 0.92))
    context.setLineWidth(canvas * 0.016)
    context.strokeEllipse(in: pinRect)

    let innerPinRect = CGRect(
        x: pinCenter.x - canvas * 0.026,
        y: pinCenter.y - canvas * 0.026,
        width: canvas * 0.052,
        height: canvas * 0.052
    )
    context.setFillColor(rgba(1, 1, 1, 0.88))
    context.fillEllipse(in: innerPinRect)

    context.restoreGState()
    context.restoreGState()
    return context.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) -> Bool {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        return false
    }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
}

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output_png_path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let outputURL = URL(fileURLWithPath: outputPath)
guard let master = renderMasterIcon(size: 1024), writePNG(master, to: outputURL) else {
    fputs("Failed to generate icon\n", stderr)
    exit(1)
}
print("Generated \(outputPath)")
