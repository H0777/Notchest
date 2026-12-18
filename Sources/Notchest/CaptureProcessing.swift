import Foundation
import ImageIO
import UniformTypeIdentifiers

struct SavedCapture: Identifiable, Equatable, Sendable {
    let url: URL
    let createdAt: Date?
    let modifiedAt: Date?
    var id: URL { url }
}

enum CaptureIndex {
    // This nonisolated async method performs all filesystem work away from AppKit.
    static func scan(_ directory: URL) async throws -> [SavedCapture] {
        try Task.checkCancellation()
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        var result = [SavedCapture]()
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        for file in files {
            try Task.checkCancellation()
            guard file.pathExtension == "png", file.lastPathComponent.hasPrefix("Capture-"),
                  let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            result.append(SavedCapture(url: file, createdAt: values.creationDate, modifiedAt: values.contentModificationDate))
        }
        try Task.checkCancellation()
        result.sort {
            let left = $0.createdAt ?? .distantPast
            let right = $1.createdAt ?? .distantPast
            return left == right ? $0.url.lastPathComponent < $1.url.lastPathComponent : left > right
        }
        return result
    }
}

actor CaptureThumbnails {
    static let shared = CaptureThumbnails()
    private let cache = NSCache<NSURL, Thumbnail>()

    private final class Thumbnail {
        let file: SavedCapture
        let image: CGImage
        init(file: SavedCapture, image: CGImage) { self.file = file; self.image = image }
    }

    init() {
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 64
    }

    func image(for file: SavedCapture) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = file.url as NSURL
        if let hit = cache.object(forKey: key), hit.file == file { return hit.image }
        return autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 320
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  !Task.isCancelled else { return nil }
            cache.setObject(Thumbnail(file: file, image: image), forKey: key, cost: image.bytesPerRow * image.height)
            return image
        }
    }
}

enum ImageConversion {
    static func write(source: URL, destination: URL, type: UTType) async throws {
        try Task.checkCancellation()
        // Finalize in the same directory so a failed encode cannot truncate the original.
        let folder = destination.deletingLastPathComponent()
        let temporary = folder.appendingPathComponent(".notchest-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try autoreleasepool {
            guard let reader = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(reader, 0, nil),
                  let writer = CGImageDestinationCreateWithURL(temporary as CFURL, type.identifier as CFString, 1, nil)
            else { throw CocoaError(.fileReadCorruptFile) }
            try Task.checkCancellation()
            CGImageDestinationAddImage(writer, image, nil)
            guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
        }
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }
}
