import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
@MainActor
struct FileBatchTests {
    static func main() async throws {
        let fm = FileManager.default
        let workspace = fm.temporaryDirectory.appending(component: "TinycastBatch-\(UUID().uuidString)")
        try fm.createDirectory(at: workspace, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: workspace) }
        try await rename(in: workspace)
        try await preventOverwrite(in: workspace)
        try await organize(in: workspace)
        try await convert(in: workspace)
        print(
            "File batch preview, rename, collisions, source changes, grouping, cancellation and image conversion passed"
        )
    }

    private static func rename(in parent: URL) async throws {
        let root = try folder("rename", in: parent)
        let second = try file("screen12.JPG", in: root)
        let first = try file("screen2.JPG", in: root)
        let directory = try folder("folder.jpg", in: root)
        let link = root.appending(component: "link.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)

        var options = FileBatchOptions()
        options.find = "screen"
        options.replacement = "photo"
        options.prefix = "Trip-"
        options.suffix = "-edited"
        options.numberFiles = true
        let plan = try await preview([second, first, second, directory, link], options)
        let candidates = plan.entries.filter(\.canRun)
        precondition(plan.entries.count == 4)
        precondition(candidates.map(\.source) == [first, second])
        let firstDestination = root.appending(component: "Trip-photo2-edited-03.JPG")
        precondition(candidates.first?.destination == firstDestination)
        precondition(plan.entries.filter { $0.issue == .notRegularFile }.count == 2)
        precondition(FileManager.default.fileExists(atPath: first.path))
        precondition(!FileManager.default.fileExists(atPath: firstDestination.path))

        var completed = 0
        await FileBatchRunner.run(plan) { result in
            guard case .completed = result.outcome else { return }
            completed += 1
        }
        precondition(completed == 2)
        precondition(!FileManager.default.fileExists(atPath: first.path))
        let renamed = try String(contentsOf: firstDestination, encoding: .utf8)
        precondition(renamed == "seed")

        let unchanged = try await preview([firstDestination], FileBatchOptions())
        precondition(unchanged.entries.first?.issue == .unchanged)
        options.prefix = "../"
        let invalid = try await preview([firstDestination], options)
        precondition(invalid.entries.first?.issue == .invalidName)
    }

    private static func preventOverwrite(in parent: URL) async throws {
        let root = try folder("collisions", in: parent)
        let a = try file("aa.txt", in: root)
        let b = try file("a.txt", in: root)
        var options = FileBatchOptions()
        options.find = "a"
        options.prefix = "same"
        let overlap = try await preview([a, b], options)
        precondition(overlap.entries.count(where: \.canRun) == 1)
        precondition(overlap.entries.count(where: { $0.issue == .destinationExists }) == 1)

        options = FileBatchOptions()
        options.prefix = "new-"
        let plan = try await preview([a, b], options)
        let competingOutput = try file("new-aa.txt", in: root, content: "other writer")
        try Data("changed after preview".utf8).write(to: b, options: .atomic)
        var failures: [URL: FileBatchIssue] = [:]
        await FileBatchRunner.run(plan) { result in
            guard case .failed(let failure) = result.outcome else { return }
            failures[result.id] = failure
        }
        precondition(failures == [a: .destinationExists, b: .sourceChanged])
        let content = try String(contentsOf: competingOutput, encoding: .utf8)
        precondition(content == "other writer")
        precondition([a, b].allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    private static func organize(in parent: URL) async throws {
        let root = try folder("organize", in: parent)
        let a = try file("a.TXT", in: root)
        let b = try file("b.txt", in: root)
        let c = try file("c.png", in: root)
        let elsewhere = try folder("elsewhere", in: parent)
        try FileManager.default.createSymbolicLink(
            at: root.appending(component: "png"), withDestinationURL: elsewhere)
        var options = FileBatchOptions()
        options.operation = .organize
        let typed = try await preview([a, b, c], options)
        precondition(typed.entries.last?.issue == .invalidFolder)
        precondition(typed.entries.first?.destination == root.appending(path: "txt/a.TXT"))

        let stopped = await Task {
            var served = 0
            await FileBatchRunner.run(typed) { result in
                guard case .completed = result.outcome else { return }
                served += 1
                withUnsafeCurrentTask { $0?.cancel() }
            }
            return served
        }.value
        precondition(stopped == 1)
        precondition(FileManager.default.fileExists(atPath: root.appending(path: "txt/a.TXT").path))
        precondition(FileManager.default.fileExists(atPath: b.path))

        options.grouping = .modificationMonth
        let timestamp = Date(timeIntervalSince1970: 1_704_067_200)
        try FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: b.path)
        let dated = try await preview([b], options)
        let dateDestination = root.appending(path: "2024-01/b.txt")
        precondition(dated.entries.first?.destination == dateDestination)
        await FileBatchRunner.run(dated) { _ in }
        precondition(FileManager.default.fileExists(atPath: dateDestination.path))
    }

    private static func convert(in parent: URL) async throws {
        let root = try folder("images", in: parent)
        let image = root.appending(component: "image.png")
        let multiple = root.appending(component: "animated.gif")
        let context = try unwrap(
            CGContext(
                data: nil, width: 72, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        )
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 0.25)
        context.fill(CGRect(x: 0, y: 0, width: 72, height: 48))
        let drawing = try unwrap(context.makeImage())
        try writeImage(drawing, to: image, format: .png, frames: 1)
        try writeImage(drawing, to: multiple, format: .gif, frames: 2)
        let bytes = try Data(contentsOf: image)

        var options = FileBatchOptions()
        options.operation = .images
        options.imageMaxDimension = 36
        options.imageQuality = 0.4
        let plan = try await preview([image, multiple], options)
        precondition(plan.entries.count(where: { $0.issue == .unsupportedImage }) == 1)
        let output = root.appending(component: "image.jpg")
        precondition(plan.entries.first(where: \.canRun)?.destination == output)
        var completed = false
        await FileBatchRunner.run(plan) { result in
            if case .completed = result.outcome { completed = true }
        }
        precondition(completed)
        let jpeg = try unwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let resized = try unwrap(CGImageSourceCreateImageAtIndex(jpeg, 0, nil))
        precondition(CGImageSourceGetType(jpeg) as String? == UTType.jpeg.identifier)
        precondition(resized.width == 36 && resized.height == 24)
        let original = try Data(contentsOf: image)
        precondition(original == bytes)
        let children = try FileManager.default.contentsOfDirectory(atPath: root.path)
        precondition(children.sorted() == ["animated.gif", "image.jpg", "image.png"])

        options.imageFormat = .png
        let png = try await preview([image], options)
        precondition(png.entries.first?.destination?.lastPathComponent == "image-converted.png")
    }

    private static func preview(_ urls: [URL], _ options: FileBatchOptions) async throws -> FileBatchPlan {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return try await FileBatchRunner.preview(urls: urls, options: options, calendar: calendar)
    }

    private static func folder(_ name: String, in parent: URL) throws -> URL {
        let url = parent.appending(component: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private static func file(_ name: String, in folder: URL, content: String = "seed") throws -> URL {
        let url = folder.appending(component: name, directoryHint: .notDirectory)
        try Data(content.utf8).write(to: url)
        return url
    }

    private static func writeImage(_ image: CGImage, to url: URL, format: UTType, frames: Int) throws {
        let destination = try unwrap(
            CGImageDestinationCreateWithURL(url as CFURL, format.identifier as CFString, frames, nil))
        for _ in 0..<frames { CGImageDestinationAddImage(destination, image, nil) }
        precondition(CGImageDestinationFinalize(destination))
    }

    private static func unwrap<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw CocoaError(.coderInvalidValue) }
        return value
    }
}
