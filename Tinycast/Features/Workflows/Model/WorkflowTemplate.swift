import Foundation

enum WorkflowTemplate: CaseIterable {
    case blank
    case cleanClipboard
    case openWebsite
    case focusWorkspace

    func workflow(named name: String) -> Workflow {
        switch self {
        case .blank:
            Workflow(name: name)
        case .cleanClipboard:
            Workflow(name: name, steps: [
                WorkflowStep(kind: .readClipboard),
                WorkflowStep(kind: .removeBlankLines),
                WorkflowStep(kind: .removeDuplicateLines),
                WorkflowStep(kind: .sortLines),
                WorkflowStep(kind: .copyToClipboard)
            ])
        case .openWebsite:
            Workflow(name: name, inputPrompt: String(localized: "Website URL"), steps: [
                WorkflowStep(kind: .openWebsite, useCurrentText: true)
            ])
        case .focusWorkspace:
            Workflow(name: name, steps: [
                WorkflowStep(kind: .openCommand, command: .notes),
                WorkflowStep(kind: .openCommand, command: .todos),
                WorkflowStep(kind: .openCommand, command: .pomodoro)
            ])
        }
    }

    var title: String {
        switch self {
        case .blank: String(localized: "Blank Workflow")
        case .cleanClipboard: String(localized: "Clean Clipboard Text")
        case .openWebsite: String(localized: "Open Website from Input")
        case .focusWorkspace: String(localized: "Focus Workspace")
        }
    }
}
