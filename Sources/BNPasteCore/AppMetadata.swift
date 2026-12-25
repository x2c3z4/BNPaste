import Foundation

public struct AppAboutInfo: Equatable, Sendable {
    public let appName: String
    public let shortVersion: String
    public let buildNumber: String?
    public let author: String
    public let summary: String

    public init(
        appName: String,
        shortVersion: String,
        buildNumber: String?,
        author: String,
        summary: String
    ) {
        self.appName = appName
        self.shortVersion = shortVersion
        self.buildNumber = buildNumber
        self.author = author
        self.summary = summary
    }

    public var versionDisplayText: String {
        return "版本 \(shortVersion)"
    }

    public var authorDisplayText: String {
        "作者：\(author)"
    }

    public static func from(
        infoDictionary: [String: Any]?,
        defaultVersion: String = "1.0.9",
        author: String = "x2c3z4"
    ) -> AppAboutInfo {
        let resolvedName = (infoDictionary?["CFBundleDisplayName"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = (infoDictionary?["CFBundleName"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let appName: String
        if let resolvedName, !resolvedName.isEmpty {
            appName = resolvedName
        } else if let fallbackName, !fallbackName.isEmpty {
            appName = fallbackName
        } else {
            appName = "BNPaste"
        }

        let rawShortVersion = (infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shortVersion = (rawShortVersion?.isEmpty == false) ? rawShortVersion! : defaultVersion

        let rawBuildNumber = (infoDictionary?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let buildNumber = (rawBuildNumber?.isEmpty == false) ? rawBuildNumber : nil

        return AppAboutInfo(
            appName: appName,
            shortVersion: shortVersion,
            buildNumber: buildNumber,
            author: author,
            summary: "macOS 截图、无痕覆盖与桌面贴图工具"
        )
    }
}
