import AppKit
import Carbon
import Foundation

public struct KeyCombo: Equatable, Codable, Sendable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32 = 0) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public static let defaultCapture = KeyCombo(keyCode: UInt32(kVK_F1), carbonModifiers: 0)
    public static let defaultPaste = KeyCombo(keyCode: UInt32(kVK_F3), carbonModifiers: 0)
    public static let defaultTogglePins = KeyCombo(keyCode: UInt32(kVK_F3), carbonModifiers: UInt32(shiftKey))

    public var appKitModifierMask: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { flags.insert(.control) }
        if (carbonModifiers & UInt32(optionKey)) != 0 { flags.insert(.option) }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { flags.insert(.shift) }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { flags.insert(.command) }
        return flags
    }

    public var appKitKeyEquivalent: String {
        Self.keyEquivalentString(for: keyCode)
    }

    public func matches(keyCode incomingKeyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        guard UInt32(incomingKeyCode) == keyCode else {
            return false
        }
        var normalizedCarbonModifiers: UInt32 = 0
        if modifierFlags.contains(.command) { normalizedCarbonModifiers |= UInt32(cmdKey) }
        if modifierFlags.contains(.shift) { normalizedCarbonModifiers |= UInt32(shiftKey) }
        if modifierFlags.contains(.option) { normalizedCarbonModifiers |= UInt32(optionKey) }
        if modifierFlags.contains(.control) { normalizedCarbonModifiers |= UInt32(controlKey) }
        return normalizedCarbonModifiers == carbonModifiers
    }

    private static func keyEquivalentString(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_F1: return String(UnicodeScalar(NSF1FunctionKey)!)
        case kVK_F2: return String(UnicodeScalar(NSF2FunctionKey)!)
        case kVK_F3: return String(UnicodeScalar(NSF3FunctionKey)!)
        case kVK_F4: return String(UnicodeScalar(NSF4FunctionKey)!)
        case kVK_F5: return String(UnicodeScalar(NSF5FunctionKey)!)
        case kVK_F6: return String(UnicodeScalar(NSF6FunctionKey)!)
        case kVK_F7: return String(UnicodeScalar(NSF7FunctionKey)!)
        case kVK_F8: return String(UnicodeScalar(NSF8FunctionKey)!)
        case kVK_F9: return String(UnicodeScalar(NSF9FunctionKey)!)
        case kVK_F10: return String(UnicodeScalar(NSF10FunctionKey)!)
        case kVK_F11: return String(UnicodeScalar(NSF11FunctionKey)!)
        case kVK_F12: return String(UnicodeScalar(NSF12FunctionKey)!)
        case kVK_Space: return " "
        default:
            let name = keyName(for: keyCode)
            return name.count == 1 ? name.lowercased() : ""
        }
    }

    public var displayString: String {
        var parts: [String] = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts.append("⌃") }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts.append("⌥") }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts.append("⇧") }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts.append("⌘") }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined()
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        default: return "Key(\(keyCode))"
        }
    }
}

public enum PinDoubleClickAction: String, CaseIterable, Codable, Sendable {
    case copyToClipboard
    case copyAndClose
    case closeWindow

    public var displayTitle: String {
        switch self {
        case .copyToClipboard:
            return "复制到剪贴板"
        case .copyAndClose:
            return "复制到剪贴板并关闭贴图"
        case .closeWindow:
            return "关闭贴图"
        }
    }
}

public struct AppPreferences: Equatable, Codable, Sendable {
    public var captureHotkey: KeyCombo
    public var pasteHotkey: KeyCombo
    public var togglePinsHotkey: KeyCombo
    public var defaultBlankMode: BlankCoverMode
    public var pinDoubleClickAction: PinDoubleClickAction
    public var copyWhenPinningFromCapture: Bool

    public init(
        captureHotkey: KeyCombo = .defaultCapture,
        pasteHotkey: KeyCombo = .defaultPaste,
        togglePinsHotkey: KeyCombo = .defaultTogglePins,
        defaultBlankMode: BlankCoverMode = .smartMedian,
        pinDoubleClickAction: PinDoubleClickAction = .copyToClipboard,
        copyWhenPinningFromCapture: Bool = true
    ) {
        self.captureHotkey = captureHotkey
        self.pasteHotkey = pasteHotkey
        self.togglePinsHotkey = togglePinsHotkey
        self.defaultBlankMode = defaultBlankMode
        self.pinDoubleClickAction = pinDoubleClickAction
        self.copyWhenPinningFromCapture = copyWhenPinningFromCapture
    }

    private static let storageKey = "com.fengli.bnpaste.preferences.v1"

    public static func load(from defaults: UserDefaults = .standard) -> AppPreferences {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let encoded = try? JSONEncoder().encode(self) {
            defaults.set(encoded, forKey: Self.storageKey)
        }
    }
}
