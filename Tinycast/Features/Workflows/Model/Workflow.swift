import Foundation

struct Workflow: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var inputPrompt: String?
    var steps: [WorkflowStep] = []

    static let maximumSteps = 50

    func validated() throws -> Workflow {
        var workflow = self
        workflow.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workflow.name.isEmpty else { throw WorkflowFailure.missingName }
        if let inputPrompt {
            let prompt = inputPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { throw WorkflowFailure.missingPrompt }
            workflow.inputPrompt = prompt
        }
        guard (1...Self.maximumSteps).contains(steps.count) else { throw WorkflowFailure.invalidStepCount }
        guard Set(steps.map(\.id)).count == steps.count else { throw WorkflowFailure.invalidLibrary }
        for (index, step) in steps.enumerated() {
            do {
                try step.validate()
            } catch let failure as WorkflowFailure {
                throw WorkflowFailure.invalidStep(index + 1, failure.localizedDescription)
            }
        }
        return workflow
    }
}

struct WorkflowStep: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, CaseIterable, Codable, Sendable {
        case readClipboard
        case setText
        case removeBlankLines
        case removeDuplicateLines
        case sortLines
        case copyToClipboard
        case openApplication
        case openWebsite
        case openCommand
        case applyLayout
    }

    enum Condition: String, CaseIterable, Codable, Sendable {
        case always
        case textIsEmpty
        case textIsNotEmpty
        case textContains

        func allows(_ text: String, matching match: String) -> Bool {
            switch self {
            case .always: true
            case .textIsEmpty: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .textIsNotEmpty: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .textContains: text.contains(match)
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var value = ""
    var useCurrentText = false
    var command = WorkflowCommand.todos
    var layoutID: UUID?
    var condition = Condition.always
    var match = ""

    func validate() throws {
        if condition == .textContains, match.isEmpty { throw WorkflowFailure.missingConditionText }
        switch kind {
        case .openApplication:
            guard !value.isEmpty else { throw WorkflowFailure.missingApplication }
        case .openWebsite:
            if !useCurrentText { _ = try Self.website(value) }
        case .applyLayout:
            guard layoutID != nil else { throw WorkflowFailure.missingLayout }
        default:
            break
        }
    }

    static func website(_ value: String) throws -> URL {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text, encodingInvalidCharacters: false),
            ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
            let host = url.host(), !host.isEmpty, url.user() == nil, url.password() == nil
        else { throw WorkflowFailure.invalidWebsite }
        return url
    }
}

enum WorkflowCommand: String, CaseIterable, Codable, Sendable {
    case todos
    case notes
    case pomodoro
}

enum WorkflowFailure: LocalizedError, Equatable {
    case missingName
    case duplicateName
    case missingPrompt
    case invalidStepCount
    case invalidStep(Int, String)
    case missingConditionText
    case missingApplication
    case invalidWebsite
    case unavailableInput
    case unavailableClipboard
    case clipboardWriteFailed
    case appUnavailable
    case appOpenFailed
    case websiteOpenFailed
    case commandUnavailable
    case missingLayout
    case layoutUnavailable
    case layoutFailed
    case textTooLarge
    case libraryTooLarge
    case invalidLibrary
    case changedLibrary

    var errorDescription: String? {
        switch self {
        case .missingName: String(localized: "Enter a workflow name.")
        case .duplicateName: String(localized: "A workflow already uses this name.")
        case .missingPrompt: String(localized: "Enter a prompt for the workflow input.")
        case .invalidStepCount: String(localized: "A workflow needs between 1 and 50 steps.")
        case .invalidStep(let number, let reason): String(localized: "Step \(number) · \(reason)")
        case .missingConditionText: String(localized: "Enter the text to match.")
        case .missingApplication: String(localized: "Choose an application.")
        case .invalidWebsite: String(localized: "Enter a complete HTTP or HTTPS URL.")
        case .unavailableInput: String(localized: "Enter text to run this workflow.")
        case .unavailableClipboard: String(localized: "No readable text is available on the clipboard.")
        case .clipboardWriteFailed: String(localized: "Couldn’t write text to the clipboard.")
        case .appUnavailable: String(localized: "This application is unavailable.")
        case .appOpenFailed: String(localized: "Couldn’t open the application.")
        case .websiteOpenFailed: String(localized: "Couldn’t open the website.")
        case .commandUnavailable: String(localized: "This Tinycast command is unavailable.")
        case .missingLayout: String(localized: "Choose a window layout.")
        case .layoutUnavailable: String(localized: "This window layout is unavailable.")
        case .layoutFailed: String(localized: "Couldn’t fully apply the window layout.")
        case .textTooLarge: String(localized: "Workflow text exceeds 1 MB.")
        case .libraryTooLarge: String(localized: "The workflow library exceeds 1 MB.")
        case .invalidLibrary: String(localized: "The workflow library is damaged or was created by a newer version.")
        case .changedLibrary: String(localized: "The workflow library changed on disk. Reopen Tinycast before saving.")
        }
    }
}
