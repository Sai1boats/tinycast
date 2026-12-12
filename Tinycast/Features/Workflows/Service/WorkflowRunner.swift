import Foundation

@MainActor
enum WorkflowRunner {
    struct Effects {
        var readClipboard: () -> String?
        var writeClipboard: (String) -> Bool
        var openApplication: (String) async throws -> Void
        var openWebsite: (URL) async throws -> Void
        var openCommand: (WorkflowCommand) throws -> Void
        var applyLayout: (UUID) async throws -> Void = { _ in throw WorkflowFailure.layoutUnavailable }
    }

    enum Mode {
        case preview
        case run
    }

    enum Outcome: Equatable {
        case completed
        case skipped
        case planned
        case failed(String)
    }

    struct StepResult: Equatable, Identifiable {
        let id: UUID
        let outcome: Outcome
    }

    struct Result {
        let mode: Mode
        var steps: [StepResult] = []
        var text: String?
        var problem: String?
        var cancelled = false
    }

    static func execute(
        _ draft: Workflow, input: String?, mode: Mode, effects: Effects, progress: (Result) -> Void = { _ in }
    ) async -> Result {
        var result = Result(mode: mode)
        do {
            let workflow = try draft.validated()
            if workflow.inputPrompt != nil, input == nil { throw WorkflowFailure.unavailableInput }
            var text = try checkedText(input ?? "")
            for (index, step) in workflow.steps.enumerated() {
                try Task.checkCancellation()
                do {
                    let outcome = try await perform(step, text: &text, mode: mode, effects: effects)
                    result.steps.append(StepResult(id: step.id, outcome: outcome))
                    progress(result)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    result.steps.append(StepResult(id: step.id, outcome: .failed(error.localizedDescription)))
                    throw WorkflowFailure.invalidStep(index + 1, error.localizedDescription)
                }
            }
            try Task.checkCancellation()
            result.text = text
        } catch is CancellationError {
            result.cancelled = true
        } catch {
            result.problem = error.localizedDescription
        }
        return result
    }

    private static func perform(
        _ step: WorkflowStep, text: inout String, mode: Mode, effects: Effects
    ) async throws -> Outcome {
        guard step.condition.allows(text, matching: step.match) else { return .skipped }
        switch step.kind {
        case .readClipboard:
            guard let clipboard = effects.readClipboard() else { throw WorkflowFailure.unavailableClipboard }
            text = try checkedText(clipboard)
        case .setText:
            text = try checkedText(step.value)
        case .removeBlankLines, .removeDuplicateLines, .sortLines:
            text = await WorkflowText.transform(text, using: step.kind)
            try Task.checkCancellation()
        case .copyToClipboard:
            guard mode == .run else { return .planned }
            guard effects.writeClipboard(text) else { throw WorkflowFailure.clipboardWriteFailed }
        case .openWebsite:
            let url = try WorkflowStep.website(step.useCurrentText ? text : step.value)
            guard mode == .run else { return .planned }
            try await effects.openWebsite(url)
        case .openApplication:
            guard mode == .run else { return .planned }
            try await effects.openApplication(step.value)
        case .openCommand:
            guard mode == .run else { return .planned }
            try effects.openCommand(step.command)
        case .applyLayout:
            guard let layoutID = step.layoutID else { throw WorkflowFailure.missingLayout }
            guard mode == .run else { return .planned }
            try await effects.applyLayout(layoutID)
        }
        return .completed
    }

    private static func checkedText(_ text: String) throws -> String {
        guard text.utf8.count <= WorkflowText.maximumBytes else { throw WorkflowFailure.textTooLarge }
        return text
    }
}
