import Foundation

extension WorkflowStep.Kind {
    var title: String {
        switch self {
        case .readClipboard: String(localized: "Read Clipboard Text")
        case .setText: String(localized: "Set Text")
        case .removeBlankLines: String(localized: "Remove Blank Lines")
        case .removeDuplicateLines: String(localized: "Remove Duplicate Lines")
        case .sortLines: String(localized: "Sort Lines")
        case .copyToClipboard: String(localized: "Copy to Clipboard")
        case .openApplication: String(localized: "Open Application")
        case .openWebsite: String(localized: "Open Website")
        case .openCommand: String(localized: "Open Tinycast Tool")
        case .applyLayout: String(localized: "Apply Window Layout")
        }
    }

    var symbol: String {
        switch self {
        case .readClipboard: "clipboard"
        case .setText: "text.cursor"
        case .removeBlankLines: "text.line.first.and.arrowtriangle.forward"
        case .removeDuplicateLines: "line.3.horizontal.decrease"
        case .sortLines: "arrow.up.arrow.down"
        case .copyToClipboard: "document.on.document"
        case .openApplication: "app"
        case .openWebsite: "globe"
        case .openCommand: "macwindow"
        case .applyLayout: "macwindow.on.rectangle"
        }
    }
}

extension WorkflowStep.Condition {
    var title: String {
        switch self {
        case .always: String(localized: "Always")
        case .textIsEmpty: String(localized: "Text is empty")
        case .textIsNotEmpty: String(localized: "Text is not empty")
        case .textContains: String(localized: "Text contains")
        }
    }
}

extension WorkflowCommand {
    var title: String {
        switch self {
        case .todos: String(localized: "To-Dos")
        case .notes: String(localized: "Notes")
        case .pomodoro: String(localized: "Pomodoro")
        }
    }
}

struct WorkflowLayoutChoice: Identifiable {
    let id: UUID
    let name: String
}
