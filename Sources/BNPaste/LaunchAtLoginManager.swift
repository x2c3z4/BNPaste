import BNPasteCore
import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginManager {
    private let bundleIdentifier: String
    private let launchAgentsDirectory: URL

    init(
        bundleIdentifier: String = Bundle.main.bundleIdentifier ?? LaunchAgentPlistBuilder.defaultLabel,
        launchAgentsDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.launchAgentsDirectory = launchAgentsDirectory
    }

    private var fallbackPlistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(bundleIdentifier).plist")
    }

    func currentState() -> LaunchAtLoginState {
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        default:
            if FileManager.default.fileExists(atPath: fallbackPlistURL.path) {
                return .enabled
            }
            return .disabled
        }
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginState {
        if enabled {
            do {
                try SMAppService.mainApp.register()
                let registeredState = currentState()
                if registeredState.isOn {
                    removeFallbackPlistIfPresent()
                    return registeredState
                }
            } catch {
                if let executablePath = Bundle.main.executablePath, !executablePath.isEmpty {
                    try writeFallbackPlist(executablePath: executablePath)
                    return .enabled
                }
                throw error
            }

            if let executablePath = Bundle.main.executablePath, !executablePath.isEmpty {
                try writeFallbackPlist(executablePath: executablePath)
                return .enabled
            }
            return currentState()
        } else {
            let smStatus = SMAppService.mainApp.status
            if smStatus == .enabled || smStatus == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
            removeFallbackPlistIfPresent()
            return currentState()
        }
    }

    func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func writeFallbackPlist(executablePath: String) throws {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: launchAgentsDirectory.path) {
            try fileManager.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
        }
        let plistData = try LaunchAgentPlistBuilder.encodePlistData(
            label: bundleIdentifier,
            executablePath: executablePath
        )
        try plistData.write(to: fallbackPlistURL, options: .atomic)
    }

    private func removeFallbackPlistIfPresent() {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: fallbackPlistURL.path) {
            try? fileManager.removeItem(at: fallbackPlistURL)
        }
    }
}
