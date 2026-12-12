import Foundation

@main
@MainActor
struct WorkflowTests {
    static var passed = 0
    static var failed = 0

    static func main() async throws {
        try await preservesLibrary()
        try validatesDefinitions()
        try await runsInOrder()
        await previewsWithoutWriting()
        await stopsOnFailureAndCancellation()
        await usesConditionsAndInput()
        try await usesFinderSelection()
        await waitsForWindowLayout()
        print("\(passed) passed, \(failed) failed")
        if failed > 0 { exit(1) }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
        } else {
            failed += 1
            print("FAIL: \(message)")
        }
    }

    private static func preservesLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "workflows.json")
        let repository = WorkflowRepository(url: url)
        let original = try await repository.load()
        expect(original.library.workflows.isEmpty, "a missing file starts with an empty library")
        let draft = WorkflowTemplate.cleanClipboard.workflow(named: "  Tidy ")
        let first = try original.library.saving(draft)
        let saved = try await repository.write(first, replacing: original)
        let reopened = try await repository.load()
        expect(reopened.library == first, "a relaunch restores the same library")
        expect(reopened.library.workflows.first?.name == "Tidy", "save trims the workflow name")
        expect(reopened.library.workflows.first?.steps == draft.steps, "save preserves the step identities and order")

        var rename = draft
        rename.name = "Cleanup"
        let clean = try first.saving(rename)
        let newSnapshot = try await repository.write(clean, replacing: saved)
        expect(newSnapshot.library.workflows.map(\.id) == [draft.id], "renaming updates a row and preserves its ID")
        do {
            _ = try await repository.write(first, replacing: saved)
            expect(false, "a stale snapshot must not overwrite a newer version")
        } catch {
            expect(error as? WorkflowFailure == .changedLibrary, "a stale editor receives a conflict error")
        }

        let broken = Data("invalid workflow data".utf8)
        try broken.write(to: url)
        do {
            _ = try await repository.load()
            expect(false, "corrupt data must not look like a blank library")
        } catch {
            expect(error as? WorkflowFailure == .invalidLibrary, "corrupt data produces a readable error")
        }
        do {
            _ = try await repository.write(first, replacing: newSnapshot)
            expect(false, "corrupt data must survive refused writes")
        } catch {
            let remaining = try Data(contentsOf: url)
            expect(remaining == broken, "the stored bytes are untouched")
        }
        let deleted = clean.removing(draft.id)
        expect(deleted.workflows.isEmpty, "deletion removes the specified workflow")
    }

    private static func validatesDefinitions() throws {
        let draft = WorkflowTemplate.cleanClipboard.workflow(named: "Résumé")
        let library = try WorkflowLibrary().saving(draft)
        do {
            _ = try library.saving(WorkflowTemplate.cleanClipboard.workflow(named: " resume "))
            expect(false, "a second workflow must have a unique name")
        } catch {
            expect(error as? WorkflowFailure == .duplicateName, "name collisions ignore spaces, case, and accents")
        }
        let future = try WorkflowLibrary(version: 2, workflows: [draft]).encode()
        expect((try? WorkflowLibrary.decode(future)) == nil, "newer library versions are refused")
        let duplicate = try WorkflowLibrary(workflows: [draft, draft]).encode()
        expect((try? WorkflowLibrary.decode(duplicate)) == nil, "duplicate workflow identifiers are refused")
        let editable = WorkflowDraft(draft, saved: true)
        editable.moveStep(at: 0, by: 1)
        expect(editable.workflow.steps[1].id == draft.steps[0].id, "reordering retains the moved step's identity")
        editable.moveStep(at: 0, by: -1)
        expect(editable.workflow.steps[1].id == draft.steps[0].id, "reordering stops at the edges")
        for url in ["file:///tmp/example", "javascript:alert(1)", "https://", "https://user:pass@example.com", "a.com"] {
            expect((try? WorkflowStep.website(url)) == nil, "refuses an unsupported or incomplete website: \(url)")
        }
        expect((try? WorkflowStep.website(" HTTPS://example.com/a ")) != nil, "opens a complete HTTP(S) URL")
        var invalid = draft
        invalid.steps[1].condition = .textContains
        expect((try? invalid.validated()) == nil, "a contains test needs a non-empty search value")
    }

    private static func runsInOrder() async throws {
        let draft = Workflow(
            name: "Process text and open tools", steps: [
                WorkflowStep(kind: .readClipboard),
                WorkflowStep(kind: .removeBlankLines),
                WorkflowStep(kind: .removeDuplicateLines),
                WorkflowStep(kind: .sortLines),
                WorkflowStep(kind: .copyToClipboard),
                WorkflowStep(kind: .openApplication, value: "test.example"),
                WorkflowStep(kind: .openWebsite, value: "https://example.com"),
                WorkflowStep(kind: .openCommand, command: .notes)
            ])
        var events: [String] = []
        var progress = [Int]()
        let effects = WorkflowRunner.Effects(
            readClipboard: {
                events.append("read")
                return "beta\r\n   \r\nalpha\r\nbeta\r\n"
            },
            writeClipboard: {
                events.append($0)
                return true
            },
            openApplication: { events.append($0) },
            openWebsite: { events.append($0.absoluteString) },
            openCommand: { events.append($0.rawValue) })
        let result = await WorkflowRunner.execute(draft, input: nil, mode: .run, effects: effects) {
            progress.append($0.steps.count)
        }
        expect(events == ["read", "alpha\nbeta\n", "test.example", "https://example.com", "notes"],
               "effects run in order with each transformation consuming the current text")
        expect(result.text == "alpha\nbeta\n", "output retains its trailing newline")
        expect(result.steps.map(\.id) == draft.steps.map(\.id), "results retain step order and identity")
        expect(progress == Array(1...draft.steps.count), "progress publishes each finished step once")
        expect(result.problem == nil, "a complete run reports no error")
    }

    private static func previewsWithoutWriting() async {
        let draft = Workflow(
            name: "Preview", inputPrompt: "Address", steps: [
                WorkflowStep(kind: .openWebsite, useCurrentText: true),
                WorkflowStep(kind: .copyToClipboard),
                WorkflowStep(kind: .openApplication, value: "test.example"),
                WorkflowStep(kind: .openCommand)
            ])
        let preview = await WorkflowRunner.execute(
            draft, input: "https://example.com", mode: .preview, effects: readOnlyEffects())
        expect(preview.text == "https://example.com", "preview exposes the current text")
        expect(preview.steps.map(\.outcome) == [.planned, .planned, .planned, .planned],
               "preview simulates all side effects without invoking them")
        let invalid = await WorkflowRunner.execute(draft, input: "file:///tmp", mode: .preview, effects: readOnlyEffects())
        expect(invalid.problem != nil && invalid.steps.count == 1, "preview fails invalid dynamic URLs in step order")
        let absent = await WorkflowRunner.execute(draft, input: nil, mode: .run, effects: readOnlyEffects())
        expect(absent.problem != nil && absent.steps.isEmpty, "required runtime input gates effects")
    }

    private static func stopsOnFailureAndCancellation() async {
        let draft = Workflow(name: "Stop", steps: [
            WorkflowStep(kind: .readClipboard),
            WorkflowStep(kind: .openApplication, value: "test.example"),
            WorkflowStep(kind: .copyToClipboard)
        ])
        var effects = readOnlyEffects()
        effects.readClipboard = { nil }
        let failure = await WorkflowRunner.execute(draft, input: nil, mode: .run, effects: effects)
        expect(failure.problem != nil && failure.steps.count == 1, "a failed early step prevents later effects")
        if case .failed = failure.steps.first?.outcome {
            expect(true, "the failed step is identified")
        } else {
            expect(false, "the failed step is identified")
        }
        effects.readClipboard = { "Text" }
        effects.openApplication = { _ in throw CancellationError() }
        let cancelled = await WorkflowRunner.execute(draft, input: nil, mode: .run, effects: effects)
        expect(cancelled.cancelled && cancelled.steps.count == 1 && cancelled.problem == nil,
               "cancellation settles without performing later steps or reporting a failure")
    }

    private static func usesConditionsAndInput() async {
        let draft = Workflow(name: "Conditional", inputPrompt: "Text", steps: [
            WorkflowStep(kind: .setText, value: "Fallback", condition: .textIsEmpty),
            WorkflowStep(kind: .setText, value: "Matched", condition: .textContains, match: "Alpha"),
            WorkflowStep(kind: .setText, value: "Passed", condition: .textContains, match: "Matched")
        ])
        let input = await WorkflowRunner.execute(draft, input: "Alpha", mode: .run, effects: readOnlyEffects())
        expect(input.text == "Passed" && input.steps.map(\.outcome) == [.skipped, .completed, .completed],
               "each condition reads the current text")
        let blank = await WorkflowRunner.execute(draft, input: " \n ", mode: .run, effects: readOnlyEffects())
        expect(blank.text == "Fallback" && blank.steps.map(\.outcome) == [.completed, .skipped, .skipped],
               "whitespace-only input satisfies the empty condition")
        let tooBig = String(repeating: "a", count: WorkflowText.maximumBytes + 1)
        let oversized = await WorkflowRunner.execute(draft, input: tooBig, mode: .run, effects: readOnlyEffects())
        expect(oversized.problem != nil && oversized.steps.isEmpty, "input over the text limit is rejected before any step")
    }

    private static func usesFinderSelection() async throws {
        let paths = ["/tmp/猫 #1.txt", "/tmp/100% real", "/tmp/b"]
        let files = paths.map { URL(filePath: $0, directoryHint: .notDirectory) }
        let input = try WorkflowText.finderInput(files)
        expect(input == paths.joined(separator: "\n"), "Finder preserves path order, Unicode, spaces and percent signs")
        expect((try? WorkflowText.finderInput([])) == nil, "empty selections cannot trigger workflow effects")
        let remote = try? URL(string: "https://example.com").map { try WorkflowText.finderInput([$0]) }
        expect(remote == nil, "non-file URLs cannot trigger workflow effects")
        let long = URL(filePath: "/" + String(repeating: "x", count: 1023), directoryHint: .notDirectory)
        let large = Array(repeating: long, count: 1024)
        expect((try? WorkflowText.finderInput(large)) == nil, "path separators count towards the input limit")
        var workflow = Workflow(name: "Copy paths", steps: [
            WorkflowStep(kind: .copyToClipboard),
            WorkflowStep(kind: .openCommand, command: .notes)
        ])
        var written = [String]()
        var effects = readOnlyEffects()
        effects.writeClipboard = { written.append($0); return true }
        effects.openCommand = { _ in throw WorkflowFailure.commandUnavailable }
        let result = await WorkflowRunner.execute(workflow, input: input, mode: .run, effects: effects)
        expect(written == [input] && result.problem != nil, "Finder input reaches steps and disabled tools stop the run")
        workflow.inputPrompt = "Files"
        let preview = await WorkflowRunner.execute(workflow, input: input, mode: .preview, effects: effects)
        expect(preview.text == input && preview.problem == nil, "a workflow with an input prompt accepts path text")
    }

    private static func waitsForWindowLayout() async {
        let layout = UUID()
        let draft = Workflow(name: "Arrange", steps: [
            WorkflowStep(kind: .applyLayout, layoutID: layout),
            WorkflowStep(kind: .openCommand, command: .notes)
        ])
        var recorded: [String] = []
        var effects = readOnlyEffects()
        effects.applyLayout = { id in
            expect(id == layout, "window layout uses the stable saved layout ID")
            recorded.append("layout started")
            await Task.yield()
            recorded.append("layout finished")
        }
        effects.openCommand = { recorded.append($0.rawValue) }
        let preview = await WorkflowRunner.execute(draft, input: nil, mode: .preview, effects: effects)
        expect(preview.steps.map(\.outcome) == [.planned, .planned] && recorded.isEmpty,
               "preview leaves the window layout and Tinycast tool untouched")
        let result = await WorkflowRunner.execute(draft, input: nil, mode: .run, effects: effects)
        expect(result.problem == nil && recorded == ["layout started", "layout finished", "notes"],
               "a workflow waits for placement to finish before opening the next tool")
        recorded = []
        effects.applyLayout = { _ in throw WorkflowFailure.layoutUnavailable }
        let failure = await WorkflowRunner.execute(draft, input: nil, mode: .run, effects: effects)
        expect(failure.problem != nil && failure.steps.count == 1 && recorded.isEmpty,
               "a layout removed after saving the workflow stops later steps")
        var invalid = draft
        invalid.steps[0].layoutID = nil
        expect((try? invalid.validated()) == nil, "a layout step needs a target")
    }

    private static func readOnlyEffects() -> WorkflowRunner.Effects {
        WorkflowRunner.Effects(readClipboard: { "Text" }, writeClipboard: { _ in
            expect(false, "unexpected clipboard write")
            return false
        }, openApplication: { _ in
            expect(false, "unexpected app open")
        }, openWebsite: { _ in
            expect(false, "unexpected website open")
        }, openCommand: { _ in
            expect(false, "unexpected Tinycast command")
        })
    }
}
