import CoreServices
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum LocalTransferFiles {
    enum Failure: Error {
        case invalidFile
        case tooLarge
        case queueFull
    }

    @concurrent static func read(_ files: [URL], queued: [LocalTransferItem]) async throws -> [LocalTransferItem] {
        guard !files.isEmpty, files.count <= LocalTransferItem.itemLimit - queued.count else { throw Failure.queueFull }
        var remaining = LocalTransferItem.queueLimit - queued.reduce(0) { $0 + $1.data.count }
        var items: [LocalTransferItem] = []
        for url in files {
            let item = try await read(url, remaining: remaining)
            remaining -= item.data.count
            items.append(item)
        }
        return items
    }

    @concurrent static func read(_ url: URL, remaining: Int = LocalTransferItem.queueLimit) async throws -> LocalTransferItem {
        try Task.checkCancellation()
        let name = url.lastPathComponent
        guard url.isFileURL, LocalTransferItem.validFileName(name) else { throw Failure.invalidFile }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw Failure.invalidFile }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw Failure.invalidFile }
        guard info.st_size <= LocalTransferItem.fileLimit else { throw Failure.tooLarge }
        guard info.st_size <= remaining else { throw Failure.queueFull }
        var data = Data()
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard data.count + chunk.count <= LocalTransferItem.fileLimit else { throw Failure.tooLarge }
            guard data.count + chunk.count <= remaining else { throw Failure.queueFull }
            data.append(chunk)
        }
        return LocalTransferItem(kind: .file, name: name, data: data, previewPNG: imagePreview(data))
    }

    @concurrent static func write(_ item: LocalTransferItem, into directory: URL) async throws -> URL {
        try Task.checkCancellation()
        guard item.kind == .file, LocalTransferItem.validFileName(item.name) else { throw Failure.invalidFile }
        let folder = directory.appending(component: ".tinycast-" + UUID().uuidString, directoryHint: .isDirectory)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }
        var staging = folder.appending(component: "received")
        try item.data.write(to: staging, options: .withoutOverwriting)
        var resources = URLResourceValues()
        resources.quarantineProperties = [
            kLSQuarantineAgentNameKey as String: "Tinycast",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload
        ]
        try staging.setResourceValues(resources)
        let original = directory.appending(component: item.name)
        let stem = original.deletingPathExtension().lastPathComponent
        let suffix = original.pathExtension.isEmpty ? "" : "." + original.pathExtension
        for number in 1...999 {
            try Task.checkCancellation()
            let destination = number == 1 ? original : directory.appending(component: "\(stem) \(number)\(suffix)")
            if renamex_np(staging.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            guard errno == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        throw POSIXError(.EEXIST)
    }

    @concurrent static func thumbnail(_ data: Data) async -> Data? {
        guard !Task.isCancelled else { return nil }
        return imagePreview(data)
    }

    private static func imagePreview(_ data: Data) -> Data? {
        let noCache = [kCGImageSourceShouldCache: false] as CFDictionary
        let types: [UTType] = [.png, .jpeg, .gif, .webP, .bmp, .heic, .tiff]
        guard let source = CGImageSourceCreateWithData(data as CFData, noCache),
            let type = CGImageSourceGetType(source) as String?,
            types.contains(where: { $0.identifier == type }),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, noCache) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            (1...16_384).contains(width), (1...16_384).contains(height), width * height <= 100_000_000
        else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let png = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(output, image, nil)
        return CGImageDestinationFinalize(output) ? png as Data : nil
    }
}
