import Foundation
import ImageIO
import UniformTypeIdentifiers

enum FileBatchImageCodec {
    static func validate(_ url: URL) throws {
        _ = try source(at: url)
    }

    static func encode(
        _ url: URL, in parent: URL, options: FileBatchOptions, commit: (URL) throws -> Void
    ) throws {
        let source = try source(at: url)
        guard let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = size[kCGImagePropertyPixelWidth] as? Int,
            let height = size[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { throw FileBatchIssue.unsupportedImage }
        let fullSize = max(width, height)
        let longEdge = options.imageMaxDimension > 0 ? min(fullSize, options.imageMaxDimension) : fullSize
        let decodeOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        try Task.checkCancellation()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOptions as CFDictionary) else {
            throw FileBatchIssue.unsupportedImage
        }
        try Task.checkCancellation()
        let directory = parent.appending(
            component: ".tinycast-image-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let temporary = directory.appending(component: "output", directoryHint: .notDirectory)
        let type =
            switch options.imageFormat {
            case .jpeg: UTType.jpeg
            case .heic: UTType.heic
            case .png: UTType.png
            }
        guard
            let destination = CGImageDestinationCreateWithURL(
                temporary as CFURL, type.identifier as CFString, 1, nil)
        else { throw FileBatchIssue.encodingFailed }
        var encoding: [CFString: Any] = [:]
        if options.imageFormat != .png {
            encoding[kCGImageDestinationLossyCompressionQuality] = options.imageQuality
        }
        if options.imageFormat == .jpeg {
            encoding[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
        }
        CGImageDestinationAddImage(destination, image, encoding as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FileBatchIssue.encodingFailed }
        try commit(temporary)
    }

    private static func source(at url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let identifier = CGImageSourceGetType(source),
            let type = UTType(identifier as String), type.conforms(to: .image),
            CGImageSourceGetCount(source) == 1
        else { throw FileBatchIssue.unsupportedImage }
        return source
    }
}
