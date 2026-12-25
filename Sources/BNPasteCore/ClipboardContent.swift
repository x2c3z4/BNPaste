import AppKit
import CoreGraphics
import Foundation

public enum PastedPayload: Sendable {
    case image(cgImage: CGImage, pointSize: CGSize, scaleFactor: CGFloat)
    case color(RGBAColor)
    case text(String)
}

public enum ClipboardCardRenderer {
    public static func renderColorCard(
        color: RGBAColor,
        scaleFactor: CGFloat = 2.0
    ) -> CompositedImageResult? {
        let pointSize = CGSize(width: 220, height: 112)
        let scale = max(1.0, scaleFactor)
        let pixelWidth = Int((pointSize.width * scale).rounded())
        let pixelHeight = Int((pointSize.height * scale).rounded())
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.scaleBy(x: scale, y: scale)
        context.setFillColor(color.cgColor(in: colorSpace))
        context.fill(CGRect(origin: .zero, size: pointSize))

        let labelColor: NSColor = color.isLight
            ? NSColor(white: 0.1, alpha: 0.92)
            : NSColor(white: 0.98, alpha: 0.95)

        let graphicsContext = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext

        let hexAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .bold),
            .foregroundColor: labelColor
        ]
        let rgbAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: labelColor.withAlphaComponent(0.82)
        ]
        NSAttributedString(string: color.hexString, attributes: hexAttributes).draw(at: CGPoint(x: 16, y: 58))
        NSAttributedString(string: color.rgbString, attributes: rgbAttributes).draw(at: CGPoint(x: 16, y: 26))

        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = context.makeImage() else { return nil }
        return CompositedImageResult(cgImage: cgImage, pointSize: pointSize, scaleFactor: scale)
    }

    public static func renderTextCard(
        text: String,
        scaleFactor: CGFloat = 2.0,
        maxWidth: CGFloat = 540
    ) -> CompositedImageResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let padding: CGFloat = 18
        let font = NSFont.systemFont(ofSize: 15, weight: .regular)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 4
        paragraphStyle.lineBreakMode = .byWordWrapping

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1.0),
            .paragraphStyle: paragraphStyle
        ]
        let attributed = NSAttributedString(string: trimmed, attributes: attributes)
        let maxTextWidth = max(120, maxWidth - padding * 2)
        let measuredBounds = attributed.boundingRect(
            with: CGSize(width: maxTextWidth, height: 1400),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )

        let pointSize = CGSize(
            width: max(120, ceil(measuredBounds.width) + padding * 2),
            height: max(48, min(900, ceil(measuredBounds.height) + padding * 2))
        )
        let scale = max(1.0, scaleFactor)
        let pixelWidth = Int((pointSize.width * scale).rounded())
        let pixelHeight = Int((pointSize.height * scale).rounded())
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.scaleBy(x: scale, y: scale)
        context.setFillColor(RGBAColor(red: 252, green: 252, blue: 250).cgColor(in: colorSpace))
        context.fill(CGRect(origin: .zero, size: pointSize))
        context.setStrokeColor(RGBAColor(red: 222, green: 222, blue: 226).cgColor(in: colorSpace))
        context.setLineWidth(1)
        context.stroke(CGRect(x: 0.5, y: 0.5, width: pointSize.width - 1, height: pointSize.height - 1))

        context.translateBy(x: 0, y: pointSize.height)
        context.scaleBy(x: 1, y: -1)

        let graphicsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        attributed.draw(
            with: CGRect(
                x: padding,
                y: padding,
                width: pointSize.width - padding * 2,
                height: pointSize.height - padding * 2
            ),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = context.makeImage() else { return nil }
        return CompositedImageResult(cgImage: cgImage, pointSize: pointSize, scaleFactor: scale)
    }
}
