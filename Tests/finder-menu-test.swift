import Foundation

@main
struct FinderMenuTests {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(component: "FinderMenu-\(UUID())", directoryHint: .isDirectory)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let directory = root.path(percentEncoded: false)
        let paths = ["~/Desktop", "/Home/Desktop", "\0", "relative", "/Volumes/Backup"]
        precondition(FinderPath.folders(paths, home: "/Home") == ["/Home/Desktop", "/Volumes/Backup"])
        precondition(FinderPath.relative("/a/b/c", to: "/a/d") == "../b/c")
        precondition(FinderPath.relative("/a", to: "/a") == ".")
        precondition(FinderPath.relative("/a/b", to: "/") == "a/b")
        let order = ["name", "newFile", "name", "missing", "settings"]
        let workflow = UUID()
        let menu = FinderMenuCatalog.entries(
            order: order, hidden: ["hashes", "settings"], folders: [directory], workflows: [(workflow, "Run")])
        precondition(menu.first?.action == .name && menu.last?.action == .settings)
        precondition(Set(menu.map(\.action)).count == menu.count && menu.count == FinderAction.allCases.count - 1)
        precondition(!menu.contains { $0.action == .hashes })
        precondition(menu[1].children.map(\.argument) == FinderAction.formats)
        try FinderBridge.publish(menu, in: root)
        let restored = try FinderBridge.readMenu(in: root)
        precondition(restored == menu)
        let now = Date()
        func command(_ action: FinderAction, _ argument: String? = nil, paths: [String] = []) -> FinderCommand {
            FinderCommand(action: action, argument: argument, paths: paths, folder: directory, created: now)
        }
        let request = command(.newFile, "docx")
        precondition(request.isValid(in: menu, now: now))
        precondition(!request.isValid(in: menu, now: now.addingTimeInterval(46)))
        precondition(!request.isValid(in: menu, now: now.addingTimeInterval(-10)))
        precondition(!command(.newFile, "exe").isValid(in: menu, now: now))
        precondition(!command(.move, directory).isValid(in: menu, now: now))
        precondition(!command(.move, "/other", paths: [directory]).isValid(in: menu, now: now))
        precondition(command(.copy, directory, paths: [directory]).isValid(in: menu, now: now))
        precondition(!command(.name, paths: ["file:///fake"]).isValid(in: menu, now: now))
        precondition(!command(.hashes, paths: [directory]).isValid(in: menu, now: now))
        precondition(!command(.workflows, UUID().uuidString).isValid(in: menu, now: now))
        precondition(command(.workflows, workflow.uuidString).isValid(in: menu, now: now))
        let link = try FinderBridge.send(request, in: root)
        precondition(!link.absoluteString.contains(directory))
        let taken = try FinderBridge.take(link, in: root)
        precondition(taken == request)
        precondition((try? FinderBridge.take(link, in: root)) == nil)
        let forged = URL(string: "tinycast://finder/anything?path=/tmp")!
        precondition((try? FinderBridge.take(forged, in: root)) == nil)
        let expired = try FinderBridge.send(request, in: root)
        FinderBridge.clearExpired(in: root, now: now.addingTimeInterval(90))
        precondition((try? FinderBridge.take(expired, in: root)) == nil)
        let targets = ["甲 1.txt", "β#2.txt"].map { root.appending(component: $0) }
        for url in targets { try Data(url.lastPathComponent.utf8).write(to: url) }
        try fm.createDirectory(at: root.appending(component: ".git"), withIntermediateDirectories: false)
        let files = command(.relativePath, paths: targets.map { $0.path(percentEncoded: false) })
        let selection = try await FinderSelection.resolve(files)
        for action in [FinderAction.name, .relativePath, .plainText] {
            let text = try await selection.text(for: action, home: "/home")
            precondition(text == "甲 1.txt\nβ#2.txt")
        }
        let full = try await selection.text(for: .fullPath, home: "/home")
        precondition(full == files.paths.joined(separator: "\n"))
        for bytes in [Data([0, 1, 2]), Data(repeating: 65, count: 4_194_305)] {
            try bytes.write(to: targets[0])
            let invalid = try? await selection.text(for: .plainText, home: "/")
            precondition(invalid == nil)
        }
        print("Finder menu, selection, authorization, replay and file content checks passed")
    }
}
