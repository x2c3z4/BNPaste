import Foundation

public enum LaunchAtLoginState: Equatable, Sendable {
    case enabled
    case requiresApproval
    case disabled

    public var isOn: Bool {
        self == .enabled || self == .requiresApproval
    }

    public var statusDescription: String {
        switch self {
        case .enabled:
            return "已开启开机自动启动"
        case .requiresApproval:
            return "等待系统授权：请在“系统设置 -> 通用 -> 登录项与扩展”中允许 BNPaste"
        case .disabled:
            return "未开启开机自动启动"
        }
    }
}

public enum LaunchAgentPlistBuilder {
    public static let defaultLabel = "com.fengli.bnpaste"

    public static func plistDictionary(
        label: String = defaultLabel,
        executablePath: String
    ) -> [String: Any] {
        [
            "Label": label,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive"
        ]
    }

    public static func encodePlistData(
        label: String = defaultLabel,
        executablePath: String
    ) throws -> Data {
        let payload = plistDictionary(label: label, executablePath: executablePath)
        return try PropertyListSerialization.data(
            fromPropertyList: payload,
            format: .xml,
            options: 0
        )
    }
}
