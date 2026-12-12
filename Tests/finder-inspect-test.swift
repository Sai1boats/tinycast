import Foundation

@main
@MainActor
struct FinderInspectTests {
    typealias Runner = FinderInspectRunner

    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appending(
            component: "TinycastInspector-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let first = root.appending(component: "first")
        let second = root.appending(component: "second")
        let link = root.appending(component: "alias")
        let seed = Data("abc".utf8)
        try seed.write(to: first)
        try seed.write(to: second)
        try fm.createSymbolicLink(at: link, withDestinationURL: first)
        try Data("xyz".utf8).write(to: root.appending(component: "different"))
        try seed.write(to: root.appending(component: ".hidden"))

        let hashes = try await Runner.scan([first, first, link, root], mode: .hashes)
        precondition(hashes.files.count == 1 && hashes.failures.count == 2)
        precondition(hashes.files.first?.md5 == "900150983cd24fb0d6963f7d28e17f72")
        precondition(
            hashes.files.first?.sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        let plan = try await Runner.scan([first, root], mode: .duplicates)
        precondition(plan.groups.count == 1 && plan.groups.first?.files.count == 2)
        precondition(plan.trashChanges(selected: Set(plan.groups.flatMap(\.files).map(\.id))).isEmpty)
        let changes = plan.trashChanges(
            selected: Set(plan.groups.flatMap(\.files).map(\.id).filter { $0.lastPathComponent == "second" }))
        precondition(changes.count == 1)
        let destination = root.appending(component: "trash")
        var succeeded = false
        await Runner.apply(changes, trash: { try FileManager.default.moveItem(at: $0, to: destination) }) {
            succeeded = $0.lastPathComponent == "second" && $1 == nil
        }
        precondition(succeeded && fm.fileExists(atPath: first.path))
        try fm.moveItem(at: destination, to: second)
        let fresh = try await Runner.scan([first, second], mode: .duplicates)
        try Data("def".utf8).write(to: first, options: .atomic)
        var failed = 0
        for selected in [first, second] {
            await Runner.apply(
                fresh.trashChanges(selected: [selected]), trash: { _ in preconditionFailure() }
            ) {
                if $1 != nil { failed += 1 }
            }
        }
        precondition(failed == 2)
        try await protectChangedFiles(first, second)
        try await dates(first)
        let hardLink = root.appending(component: "hard-link")
        try fm.linkItem(at: first, to: hardLink)
        let linked = try await Runner.scan([first, hardLink], mode: .dates)
        precondition(linked.files.isEmpty && linked.failures.count == 2)
        let task = Task { try await Runner.scan([first], mode: .hashes) }
        task.cancel()
        do {
            _ = try await task.value
            preconditionFailure()
        } catch is CancellationError {}
        print("Finder checksums, duplicate safety, date changes and cancellation passed")
    }

    private static func protectChangedFiles(_ first: URL, _ second: URL) async throws {
        let plan = try await Runner.scan([first, second], mode: .hashes)
        guard let keeper = plan.files.first, var other = plan.files.last else { preconditionFailure() }
        other.sha256 = keeper.sha256
        var failed = 0
        await Runner.apply([.trash(other, keeping: keeper)], trash: { _ in preconditionFailure() }) {
            if $1 != nil { failed += 1 }
        }
        let edit = FinderInspectPlan.Dates(created: nil, modified: Date(timeIntervalSince1970: 123))
        try Data("replacement".utf8).write(to: first, options: .atomic)
        await Runner.apply([.setDates(keeper, edit)]) {
            if $1 != nil { failed += 1 }
        }
        precondition(failed == 2)
    }

    private static func dates(_ url: URL) async throws {
        let created = Date(timeIntervalSince1970: 1_560_000_000)
        let modified = Date(timeIntervalSince1970: 1_610_000_000)
        let edits: [FinderInspectPlan.Dates] = [
            .init(created: nil, modified: modified.addingTimeInterval(-50)),
            .init(created: created, modified: nil),
            .init(created: nil, modified: modified),
            .init(created: created.addingTimeInterval(20), modified: modified.addingTimeInterval(10))
        ]
        for edit in edits {
            let before = try await Runner.scan([url], mode: .dates)
            guard let file = before.files.first else { preconditionFailure() }
            var success = false
            await Runner.apply([.setDates(file, edit)]) { _, failure in
                if let failure { print(failure) }
                success = failure == nil
            }
            let after = try await Runner.scan([url], mode: .dates)
            precondition(success)
            precondition(after.files.first?.stamp.created.date == (edit.created ?? file.stamp.created.date))
            precondition(
                after.files.first?.stamp.modified.date == (edit.modified ?? file.stamp.modified.date))
        }
    }
}
