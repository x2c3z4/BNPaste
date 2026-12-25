import CoreGraphics
import Foundation

public struct RGBAColor: Equatable, Hashable, Codable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    public let alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let pureWhite = RGBAColor(red: 255, green: 255, blue: 255, alpha: 255)
    public static let pureBlack = RGBAColor(red: 0, green: 0, blue: 0, alpha: 255)
    public static let clear = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)
    public static let annotationRed = RGBAColor(red: 239, green: 68, blue: 68, alpha: 255)
    public static let annotationOrange = RGBAColor(red: 249, green: 115, blue: 22, alpha: 255)
    public static let annotationYellow = RGBAColor(red: 250, green: 204, blue: 21, alpha: 255)
    public static let annotationGreen = RGBAColor(red: 34, green: 197, blue: 94, alpha: 255)
    public static let annotationBlue = RGBAColor(red: 59, green: 130, blue: 246, alpha: 255)
    public static let annotationPurple = RGBAColor(red: 168, green: 85, blue: 247, alpha: 255)

    public static let defaultAnnotationPalette: [RGBAColor] = [
        .annotationRed,
        .annotationOrange,
        .annotationYellow,
        .annotationGreen,
        .annotationBlue,
        .annotationPurple,
        .pureBlack,
        .pureWhite
    ]

    public var hexString: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    public var rgbString: String {
        "RGB(\(red), \(green), \(blue))"
    }

    public var relativeLuminance: Double {
        let normRed = Double(red) / 255.0
        let normGreen = Double(green) / 255.0
        let normBlue = Double(blue) / 255.0
        return 0.2126 * normRed + 0.7152 * normGreen + 0.0722 * normBlue
    }

    public var isLight: Bool {
        relativeLuminance > 0.62
    }

    public func cgColor(in colorSpace: CGColorSpace) -> CGColor {
        let components: [CGFloat] = [
            CGFloat(red) / 255.0,
            CGFloat(green) / 255.0,
            CGFloat(blue) / 255.0,
            CGFloat(alpha) / 255.0
        ]
        return CGColor(colorSpace: colorSpace, components: components)
            ?? CGColor(red: components[0], green: components[1], blue: components[2], alpha: components[3])
    }

    public func withAlpha(_ newAlpha: UInt8) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: newAlpha)
    }

    public static func parseHex(_ rawText: String) -> RGBAColor? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else {
            return nil
        }
        let hexDigits = String(trimmed.dropFirst())
        if hexDigits.count == 6, let value = UInt32(hexDigits, radix: 16) {
            let red = UInt8((value >> 16) & 0xFF)
            let green = UInt8((value >> 8) & 0xFF)
            let blue = UInt8(value & 0xFF)
            return RGBAColor(red: red, green: green, blue: blue, alpha: 255)
        }
        if hexDigits.count == 3, let value = UInt32(hexDigits, radix: 16) {
            let redNibble = UInt8((value >> 8) & 0xF)
            let greenNibble = UInt8((value >> 4) & 0xF)
            let blueNibble = UInt8(value & 0xF)
            return RGBAColor(
                red: redNibble * 17,
                green: greenNibble * 17,
                blue: blueNibble * 17,
                alpha: 255
            )
        }
        return nil
    }
}

public struct RecentColorHistory: Sendable {
    public private(set) var colors: [RGBAColor]
    public let maxCount: Int

    public init(colors: [RGBAColor] = [], maxCount: Int = 6) {
        self.colors = Array(colors.prefix(maxCount))
        self.maxCount = maxCount
    }

    public mutating func record(_ color: RGBAColor) {
        colors.removeAll { existing in existing == color }
        colors.insert(color, at: 0)
        if colors.count > maxCount {
            colors = Array(colors.prefix(maxCount))
        }
    }
}
