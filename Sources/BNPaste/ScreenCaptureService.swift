import AppKit
import BNPasteCore
import CoreGraphics
import Foundation
import ScreenCaptureKit

struct CapturedDisplaySnapshot: Sendable {
    let displayID: CGDirectDisplayID
    let screenFrame: CGRect
    let backingScaleFactor: CGFloat
    let buffer: PixelBuffer
    let detectedWindows: [CGRect]
}

enum ScreenCaptureError: LocalizedError {
    case permissionDenied
    case noDisplaysFound
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "尚未获得屏幕录制权限，请在系统设置中允许 BNPaste 录制屏幕。"
        case .noDisplaysFound:
            return "未检测到可截取的显示器。"
        case .captureFailed(let message):
            return "屏幕截图失败：\(message)"
        }
    }
}

@MainActor
final class ScreenCaptureService {
    private struct ScreenDescriptor: Sendable {
        let displayID: CGDirectDisplayID
        let frame: CGRect
        let scaleFactor: CGFloat
        let localWindowRects: [CGRect]
    }

    func hasScreenCapturePermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    func requestScreenCapturePermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func openScreenCaptureSystemSettings() {
        let privacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        if let targetURL = privacyURL {
            NSWorkspace.shared.open(targetURL)
        }
    }

    func captureAllDisplays(excludingWindowNumbers: Set<Int>) async throws -> [CapturedDisplaySnapshot] {
        guard hasScreenCapturePermission() else {
            _ = requestScreenCapturePermission()
            throw ScreenCaptureError.permissionDenied
        }

        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            throw ScreenCaptureError.noDisplaysFound
        }

        let primaryHeight = screens.first(where: { screen in screen.frame.origin == .zero })?.frame.height
            ?? screens.first?.frame.height
            ?? 0

        let rawWindowBounds = Self.visibleOnScreenWindowBounds(excludingWindowNumbers: excludingWindowNumbers)

        let descriptors: [ScreenDescriptor] = screens.compactMap { screen in
            guard let displayNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let displayID = CGDirectDisplayID(displayNumber.uint32Value)
            let cgOriginX = screen.frame.minX
            let cgOriginY = primaryHeight - screen.frame.maxY
            let localBounds = CGRect(origin: .zero, size: screen.frame.size)
            let mappedWindows: [CGRect] = rawWindowBounds.compactMap { globalRect in
                let translated = CGRect(
                    x: globalRect.minX - cgOriginX,
                    y: globalRect.minY - cgOriginY,
                    width: globalRect.width,
                    height: globalRect.height
                )
                let clipped = translated.intersection(localBounds)
                guard !clipped.isNull, clipped.width >= 24, clipped.height >= 24 else {
                    return nil
                }
                return clipped
            }
            return ScreenDescriptor(
                displayID: displayID,
                frame: screen.frame,
                scaleFactor: screen.backingScaleFactor,
                localWindowRects: mappedWindows
            )
        }

        return try await Self.captureSnapshots(
            for: descriptors,
            excludingWindowNumbers: excludingWindowNumbers
        )
    }

    private nonisolated static func captureSnapshots(
        for descriptors: [ScreenDescriptor],
        excludingWindowNumbers: Set<Int>
    ) async throws -> [CapturedDisplaySnapshot] {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        let excludedSCWindows = content.windows.filter { scWindow in
            excludingWindowNumbers.contains(Int(scWindow.windowID))
        }
        let displaysByID = Dictionary(uniqueKeysWithValues: content.displays.map { display in
            (display.displayID, display)
        })

        var snapshots: [CapturedDisplaySnapshot] = []
        for descriptor in descriptors {
            guard let scDisplay = displaysByID[descriptor.displayID] else {
                continue
            }
            let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedSCWindows)
            let configuration = SCStreamConfiguration()
            configuration.width = max(1, Int((descriptor.frame.width * descriptor.scaleFactor).rounded()))
            configuration.height = max(1, Int((descriptor.frame.height * descriptor.scaleFactor).rounded()))
            configuration.showsCursor = false
            configuration.scalesToFit = false
            configuration.captureResolution = .best

            let capturedCGImage: CGImage
            do {
                capturedCGImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: configuration
                )
            } catch {
                throw ScreenCaptureError.captureFailed(error.localizedDescription)
            }

            guard let pixelBuffer = PixelBuffer(cgImage: capturedCGImage) else {
                continue
            }

            snapshots.append(
                CapturedDisplaySnapshot(
                    displayID: descriptor.displayID,
                    screenFrame: descriptor.frame,
                    backingScaleFactor: descriptor.scaleFactor,
                    buffer: pixelBuffer,
                    detectedWindows: descriptor.localWindowRects
                )
            )
        }

        guard !snapshots.isEmpty else {
            throw ScreenCaptureError.noDisplaysFound
        }
        return snapshots
    }

    private static func visibleOnScreenWindowBounds(excludingWindowNumbers: Set<Int>) -> [CGRect] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ignoredOwnerNames: Set<String> = [
            "Window Server",
            "Dock",
            "程序坞",
            "NotificationCenter",
            "通知中心",
            "Control Center",
            "控制中心",
            "SystemUIServer"
        ]
        var rectangles: [CGRect] = []
        for entry in windowInfoList {
            if let windowNumber = entry[kCGWindowNumber as String] as? Int,
               excludingWindowNumbers.contains(windowNumber) {
                continue
            }
            if let ownerPID = entry[kCGWindowOwnerPID as String] as? Int32, ownerPID == ownPID {
                continue
            }
            if let ownerName = entry[kCGWindowOwnerName as String] as? String,
               ignoredOwnerNames.contains(ownerName) {
                continue
            }
            if let layer = entry[kCGWindowLayer as String] as? Int, layer < 0 || layer > 10 {
                continue
            }
            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0.05 {
                continue
            }
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.width >= 24,
                  rect.height >= 24 else {
                continue
            }
            rectangles.append(rect)
        }
        return rectangles
    }
}
