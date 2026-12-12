import AppKit
import Carbon.HIToolbox

@MainActor
enum FinderSystemActions {
    static func open(_ action: FinderAction, selection: FinderSelection) async throws {
        let identifier: String
        switch action {
        case .terminal: identifier = "com.apple.Terminal"
        case .vscode: identifier = "com.microsoft.VSCode"
        case .cursor: identifier = "com.todesktop.230313mzl4w4u92"
        default: throw CocoaError(.fileReadUnsupportedScheme)
        }
        guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let urls = action == .terminal ? [selection.destination] : selection.items
        _ = try await NSWorkspace.shared.open(urls, withApplicationAt: editor, configuration: .init())
    }

    static func toggleHidden() -> Bool {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
            Permissions.ensureAccessibility(),
            let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_Period), keyDown: true),
            let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_Period), keyDown: false)
        else { return false }
        for event in [down, up] {
            event.flags = [.maskCommand, .maskShift]
            event.postToPid(finder.processIdentifier)
        }
        return true
    }

    @concurrent
    static func refresh(folder: URL) async -> Bool {
        let source = """
            on refreshFolder(folderPath)
                set theFolder to POSIX file folderPath as alias
                tell application id "com.apple.finder" to update theFolder
            end refreshFolder
            """
        let parameters = NSAppleEventDescriptor.list()
        parameters.insert(NSAppleEventDescriptor(string: folder.path(percentEncoded: false)), at: 1)
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent), targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: "refreshfolder"), forKeyword: AEKeyword(keyASSubroutineName))
        event.setParam(parameters, forKeyword: AEKeyword(keyDirectObject))
        guard let script = NSAppleScript(source: source), !Task.isCancelled else { return false }
        var error: NSDictionary?
        script.executeAppleEvent(event, error: &error)
        return error == nil
    }
}
