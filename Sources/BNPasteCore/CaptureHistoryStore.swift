import CoreGraphics
import Foundation
import ImageIO

public struct CaptureHistoryEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let fileURL: URL
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let pointSize: CGSize
    public let scaleFactor: CGFloat
    public let byteSize: Int
    public let createdAt: Date

    public init(
        id: UUID,
        fileURL: URL,
        pixelWidth: Int,
        pixelHeight: Int,
        pointSize: CGSize,
        scaleFactor: CGFloat,
        byteSize: Int,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.fileURL = fileURL
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointSize = pointSize
        self.scaleFactor = scaleFactor
        self.byteSize = byteSize
        self.createdAt = createdAt
    }
}

public final class CaptureHistoryStore {
    public let directoryURL: URL
    public let maxItemCount: Int
    public let maxTotalBytes: Int
    public private(set) var entries: [CaptureHistoryEntry] = []

    public var totalDiskBytes: Int {
        entries.reduce(0) { partial, entry in partial + entry.byteSize }
    }

    public init(
        directoryURL: URL = CaptureHistoryStore.defaultCacheDirectory(),
        maxItemCount: Int = 8,
        maxTotalBytes: Int = 15 * 1024 * 1024
    ) {
        self.directoryURL = directoryURL
        self.maxItemCount = max(1, maxItemCount)
        self.maxTotalBytes = max(64 * 1024, maxTotalBytes)
        prepareCleanDirectory()
    }

    public static func defaultCacheDirectory() -> URL {
        let cachesRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return cachesRoot
            .appendingPathComponent("com.fengli.bnpaste", isDirectory: true)
            .appendingPathComponent("history", isDirectory: true)
    }

    @discardableResult
    public func record(
        imageResult: CompositedImageResult,
        preEncodedPNGData: Data? = nil
    ) -> CaptureHistoryEntry? {
        guard let pngData = preEncodedPNGData ?? ImageCompositor.encodePNGData(
            from: imageResult.cgImage,
            scaleFactor: imageResult.scaleFactor
        ) else {
            return nil
        }
        guard pngData.count <= maxTotalBytes else {
            return nil
        }

        ensureDirectoryExists()
        let entryID = UUID()
        let fileURL = directoryURL.appendingPathComponent("\(entryID.uuidString).png")
        do {
            try pngData.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }

        let entry = CaptureHistoryEntry(
            id: entryID,
            fileURL: fileURL,
            pixelWidth: imageResult.cgImage.width,
            pixelHeight: imageResult.cgImage.height,
            pointSize: imageResult.pointSize,
            scaleFactor: imageResult.scaleFactor,
            byteSize: pngData.count
        )
        entries.insert(entry, at: 0)
        evictIfNeeded()
        return entry
    }

    public func loadImage(for entry: CaptureHistoryEntry) -> CompositedImageResult? {
        guard let pngData = try? Data(contentsOf: entry.fileURL),
              let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return CompositedImageResult(
            cgImage: cgImage,
            pointSize: entry.pointSize,
            scaleFactor: entry.scaleFactor
        )
    }

    public func clearAll() {
        let fileManager = FileManager.default
        for entry in entries {
            try? fileManager.removeItem(at: entry.fileURL)
        }
        entries.removeAll()
        purgeDirectoryContents()
    }

    private func evictIfNeeded() {
        let fileManager = FileManager.default
        while entries.count > maxItemCount || (entries.count > 1 && totalDiskBytes > maxTotalBytes) {
            guard let evicted = entries.popLast() else { break }
            try? fileManager.removeItem(at: evicted.fileURL)
        }
    }

    private func prepareCleanDirectory() {
        ensureDirectoryExists()
        purgeDirectoryContents()
    }

    private func ensureDirectoryExists() {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    private func purgeDirectoryContents() {
        let fileManager = FileManager.default
        guard let existingFiles = try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for fileURL in existingFiles where fileURL.pathExtension.lowercased() == "png" {
            try? fileManager.removeItem(at: fileURL)
        }
    }
}
