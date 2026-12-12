import Foundation

enum CommandID: String, CaseIterable, Sendable {
    /// The palette's chat keeps the id it shipped with, so its hotkeys and fallback still reach it.
    case quickAI = "command:ai-chat"
    case aiChat = "command:ai-chat-window"
    case fixGrammar = "command:fix-grammar"
    case rewrite = "command:rewrite"
    case translate = "command:translate"
    case jsonTools = "command:json-tools"
    case timestampConverter = "command:timestamp-converter"
    case currencyConverter = "command:currency-converter"
    case urlCodec = "command:url-codec"
    case base64 = "command:base64"
    case uuidGenerator = "command:uuid-generator"
    case hashGenerator = "command:hash-generator"
    case jwtViewer = "command:jwt-viewer"
    case textDiff = "command:text-diff"
    case quickTranslate = "command:quick-translate"
    case summarize = "command:summarize"
    case qrCode = "command:qr-code"
    case calculatorHistory = "command:calculator-history"
    case clipboardHistory = "command:clipboard-history"
    case pasteSequentially = "command:paste-sequentially"
    case searchEmoji = "command:search-emoji"
    case searchFiles = "command:search-files"
    case searchMenuItems = "command:search-menu-items"
    case switchWindows = "command:switch-windows"
    case switchWindowsBackwards = "command:switch-windows-backwards"
    case openCamera = "command:open-camera"
    case openInBrowser = "command:open-in-browser"
    case openInJWTViewer = "command:open-in-jwt-viewer"
    case openInJSONTools = "command:open-in-json-tools"
    case runShellCommand = "command:run-shell-command"
    case createCustomCommand = "command:create-custom-command"
    case searchCustomCommands = "command:search-custom-commands"
    case define = "command:define"
    case joinNextMeeting = "command:join-next-meeting"
    case mySchedule = "command:my-schedule"
    case createEvent = "command:create-event"
    case copyMeetingLink = "command:copy-meeting-link"
    case openInCalendar = "command:open-in-calendar"
    case quickTodo = "command:quick-todo"
    case todayDesk = "command:today"
    case workflows = "command:workflows"
    case fileBatch = "command:file-batch"
    case localTransfer = "command:local-transfer"
    case portManager = "command:port-manager"
    case localTodos = "command:local-todos"
    case showPomodoro = "command:show-pomodoro"
    case startPomodoro = "command:start-pomodoro"
    case showNotes = "command:show-notes"
    case createNote = "command:create-note"
    case searchNotes = "command:search-notes"
    case createWindowLayout = "command:create-window-layout"
    case captureWindowLayout = "command:capture-window-layout"
    case switchRoom = "command:switch-room"
    case createRoom = "command:create-room"
    case switchToPreviousRoom = "command:switch-to-previous-room"
    case tidyCurrentRoom = "command:tidy-current-room"
    case createQuicklink = "command:create-quicklink"
    case searchQuicklinks = "command:search-quicklinks"
    case importQuicklinks = "command:import-quicklinks"
    case exportQuicklinks = "command:export-quicklinks"
    case searchSnippets = "command:search-snippets"
    case createSnippet = "command:create-snippet"
    case exportSettings = "command:export-settings"
    case importSettings = "command:import-settings"
    case importFromRaycast = "command:import-from-raycast"
    case settings = "command:settings"
    case about = "command:about"
    case support = "command:support"
    case quit = "command:quit"

    var name: String { nameResource.resolved() }

    var englishName: String { nameResource.key }

    private var nameResource: LocalizedStringResource {
        switch self {
        case .quickAI: return "Quick AI"
        case .aiChat: return "AI Chat"
        case .fixGrammar: return BuiltInQuickAction.fixGrammar.titleResource
        case .rewrite: return BuiltInQuickAction.rewrite.titleResource
        case .translate: return BuiltInQuickAction.translate.titleResource
        case .jsonTools: return "JSON Tools"
        case .timestampConverter: return "Timestamp Converter"
        case .currencyConverter: return "Currency Converter"
        case .urlCodec: return "URL Encoder / Decoder"
        case .base64: return "Base64 Encoder / Decoder"
        case .uuidGenerator: return "UUID Generator"
        case .hashGenerator: return "Hash Generator"
        case .jwtViewer: return "JWT Viewer"
        case .textDiff: return "Text Diff"
        case .quickTranslate: return "Quick Translate"
        case .summarize: return BuiltInQuickAction.summarize.titleResource
        case .qrCode: return "Generate QR Code"
        case .calculatorHistory: return "Calculator History"
        case .clipboardHistory: return "Clipboard History"
        case .pasteSequentially: return "Paste Sequentially"
        case .searchEmoji: return "Search Emoji & Symbols"
        case .searchFiles: return "Search Files"
        case .searchMenuItems: return "Search Menu Bar Items"
        case .switchWindows: return "Switch Windows"
        case .switchWindowsBackwards: return "Switch Windows Backwards"
        case .openCamera: return "Open Camera"
        case .openInBrowser: return "Open in Browser"
        case .openInJWTViewer: return "Open in JWT Viewer"
        case .openInJSONTools: return "Open in JSON Tools"
        case .runShellCommand: return "Run Shell Command"
        case .createCustomCommand: return "Create Custom Command"
        case .searchCustomCommands: return "Search Custom Commands"
        case .define: return "Define Word"
        case .joinNextMeeting: return "Join Next Meeting"
        case .mySchedule: return "My Schedule"
        case .createEvent: return "Create Event"
        case .copyMeetingLink: return "Copy Meeting Link"
        case .openInCalendar: return "Open in Calendar"
        case .quickTodo: return "Quick Add Task"
        case .todayDesk: return "Today Dashboard"
        case .workflows: return "Workflows"
        case .fileBatch: return "Batch Process Files"
        case .localTransfer: return "Local Transfer"
        case .portManager: return "Port Manager"
        case .localTodos: return "Local Todos"
        case .showPomodoro: return "Show Pomodoro"
        case .startPomodoro: return "Start Pomodoro"
        case .showNotes: return "Show Notes"
        case .createNote: return "Create Note"
        case .searchNotes: return "Search Notes"
        case .createWindowLayout: return "Create Window Layout"
        case .captureWindowLayout: return "Create Layout from Current Windows"
        case .switchRoom: return "Switch Room"
        case .createRoom: return "Create Room"
        case .switchToPreviousRoom: return "Switch to Previous Room"
        case .tidyCurrentRoom: return "Tidy Current Room"
        case .createQuicklink: return "Create Quicklink"
        case .searchQuicklinks: return "Search Quicklinks"
        case .importQuicklinks: return "Import Quicklinks"
        case .exportQuicklinks: return "Export Quicklinks"
        case .searchSnippets: return "Search Snippets"
        case .createSnippet: return "Create Snippet"
        case .exportSettings: return "Export Backup"
        case .importSettings: return "Import Backup"
        case .importFromRaycast: return "Import from Raycast"
        case .settings: return "Tinycast Settings"
        case .about: return "About Tinycast"
        case .support: return "Support Tinycast"
        case .quit: return "Quit Tinycast"
        }
    }

    var sfSymbol: String {
        switch self {
        case .quickAI: return "sparkles"
        case .aiChat: return "bubble.left.and.bubble.right.fill"
        case .fixGrammar: return BuiltInQuickAction.fixGrammar.symbol
        case .rewrite: return BuiltInQuickAction.rewrite.symbol
        case .translate: return BuiltInQuickAction.translate.symbol
        case .jsonTools: return "curlybraces"
        case .timestampConverter: return "clock.arrow.2.circlepath"
        case .currencyConverter: return "dollarsign.arrow.circlepath"
        case .urlCodec: return "link"
        case .base64: return "arrow.left.arrow.right"
        case .uuidGenerator: return "number"
        case .hashGenerator: return "number.square"
        case .jwtViewer: return "key.horizontal"
        case .textDiff: return "doc.text.magnifyingglass"
        case .quickTranslate: return "translate"
        case .summarize: return BuiltInQuickAction.summarize.symbol
        case .qrCode: return "qrcode"
        case .calculatorHistory: return "plus.forwardslash.minus"
        case .clipboardHistory: return "list.clipboard.fill"
        case .pasteSequentially: return "arrow.right.doc.on.clipboard"
        case .searchEmoji: return "face.smiling.inverse"
        case .searchFiles: return "doc.text.magnifyingglass"
        case .searchMenuItems: return "menubar.rectangle"
        case .switchWindows, .switchWindowsBackwards: return "macwindow.on.rectangle"
        case .openCamera: return "camera.fill"
        case .openInBrowser: return "globe"
        case .openInJWTViewer: return CommandID.jwtViewer.sfSymbol
        case .openInJSONTools: return CommandID.jsonTools.sfSymbol
        case .runShellCommand, .createCustomCommand, .searchCustomCommands: return "terminal.fill"
        case .define: return "book.closed.fill"
        case .joinNextMeeting: return "video.fill"
        case .mySchedule: return "calendar"
        case .createEvent: return "calendar.badge.plus"
        case .copyMeetingLink: return "link"
        case .openInCalendar: return "calendar.badge.clock"
        case .todayDesk: return "sun.max.fill"
        case .workflows: return "square.stack.3d.up.fill"
        case .fileBatch: return "doc.on.doc.fill"
        case .localTransfer: return "arrow.left.arrow.right.circle.fill"
        case .portManager: return "network"
        case .localTodos, .quickTodo: return "checklist"
        case .showPomodoro: return "timer"
        case .startPomodoro: return "play.circle.fill"
        case .showNotes: return "text.page.fill"
        case .createNote: return "note.text.badge.plus"
        case .searchNotes: return "text.magnifyingglass"
        case .createWindowLayout: return "plus.rectangle.on.rectangle.fill"
        case .captureWindowLayout: return "macwindow.badge.plus"
        case .switchRoom: return "door.left.hand.open"
        case .createRoom: return "rectangle.stack.fill.badge.plus"
        case .switchToPreviousRoom: return "arrowshape.turn.up.backward.fill"
        case .tidyCurrentRoom: return "rectangle.grid.2x2.fill"
        case .createQuicklink: return "link.badge.plus"
        case .searchQuicklinks: return Quicklink.sfSymbol
        case .importQuicklinks: return "square.and.arrow.down.fill"
        case .exportQuicklinks: return "square.and.arrow.up.fill"
        case .searchSnippets: return "curlybraces"
        case .createSnippet: return "plus.rectangle.on.rectangle.fill"
        case .exportSettings: return "square.and.arrow.up.fill"
        case .importSettings: return "square.and.arrow.down.fill"
        case .importFromRaycast: return "arrow.down.doc.fill"
        case .settings: return "gearshape.fill"
        case .about: return "info.circle.fill"
        case .support: return "heart.fill"
        case .quit: return "power"
        }
    }

    var searchKeywords: [String] {
        switch self {
        case .todayDesk: ["今日工作台", "今天", "计划", "daily", "agenda"]
        case .workflows: ["超级动作", "工作流", "workflow", "automation", "自动化"]
        case .fileBatch: ["批量处理", "重命名", "图片压缩", "Finder", "rename", "convert"]
        case .localTransfer: ["快传", "局域网", "手机", "transfer", "wifi", "send"]
        case .portManager: ["端口", "进程", "ports", "localhost", "tcp", "pid"]
        case .localTodos: ["todo", "task", "checklist", "待办", "任务", "清单"]
        case .showPomodoro, .startPomodoro:
            ["pomodoro", "timer", "focus", "番茄", "专注", "计时", "倒计时"]
        case .qrCode: ["QR", "QR code", "二维码", "生成二维码", "barcode"]
        case .urlCodec: ["percent encoding", "encode", "decode", "URL 编码", "URL 解码"]
        case .base64: ["base64url", "encode", "decode", "编码", "解码"]
        case .uuidGenerator: ["identifier", "random", "GUID", "标识符"]
        case .hashGenerator: ["checksum", "SHA-256", "SHA-384", "SHA-512", "SHA-1", "MD5", "哈希", "校验"]
        case .jwtViewer: ["JSON Web Token", "Bearer", "header", "payload", "令牌"]
        case .textDiff: ["compare", "difference", "comparison", "对比", "差异"]
        default: []
        }
    }

    var tint: IconTint {
        switch self {
        case .quickAI, .aiChat: return .purple
        case .quickTranslate: return .mint
        case .todayDesk: return .orange
        case .workflows: return .purple
        case .fileBatch: return .blue
        case .localTransfer: return .mint
        case .portManager: return .cyan
        case .localTodos, .quickTodo: return .mint
        case .showPomodoro, .startPomodoro: return .red
        case .qrCode, .jsonTools, .timestampConverter, .currencyConverter, .urlCodec, .base64,
            .uuidGenerator, .hashGenerator, .jwtViewer, .textDiff, .openInJWTViewer, .openInJSONTools:
            return .cyan
        case .fixGrammar, .rewrite, .translate, .summarize, .clipboardHistory, .pasteSequentially:
            return .indigo
        case .calculatorHistory: return .green
        case .searchEmoji: return .orange
        case .searchFiles, .openInBrowser, .createQuicklink, .searchQuicklinks, .importQuicklinks,
            .exportQuicklinks:
            return .blue
        case .searchMenuItems, .switchWindows, .switchWindowsBackwards, .runShellCommand,
            .createCustomCommand, .searchCustomCommands:
            return .graphite
        case .openCamera, .settings, .about: return .gray
        case .define, .searchSnippets, .createSnippet: return .brown
        case .joinNextMeeting, .mySchedule, .createEvent, .copyMeetingLink, .openInCalendar, .quit:
            return .red
        case .showNotes, .createNote, .searchNotes: return .yellow
        case .createWindowLayout, .captureWindowLayout, .switchRoom, .createRoom,
            .switchToPreviousRoom, .tidyCurrentRoom:
            return .mint
        case .exportSettings, .importSettings, .importFromRaycast: return .cyan
        case .support: return .pink
        }
    }

    /// Exhaustive, so a fifth shipped action cannot reach the launcher without a row here.
    init(_ action: BuiltInQuickAction) {
        switch action {
        case .fixGrammar: self = .fixGrammar
        case .rewrite: self = .rewrite
        case .translate: self = .translate
        case .summarize: self = .summarize
        }
    }

    var builtInQuickAction: BuiltInQuickAction? {
        switch self {
        case .fixGrammar: return .fixGrammar
        case .rewrite: return .rewrite
        case .translate: return .translate
        case .summarize: return .summarize
        default: return nil
        }
    }

    /// Queries this command wins until the user opens a rival more.
    var boostedTerms: Set<String> {
        switch self {
        case .quickAI: ["ai"]
        case .aiChat: ["chat"]
        default: []
        }
    }

    /// Suggested, highest first, until the user's own habits fill the section.
    var suggestionPriority: Int? {
        switch self {
        case .clipboardHistory: 80
        case .searchFiles: 70
        case .mySchedule: 60
        case .searchEmoji: 50
        case .createQuicklink, .createSnippet: 30
        default: nil
        }
    }

    /// Query-driven: the typed text is their input, so they are built where offered, never listed.
    var isQueryDriven: Bool {
        self == .openInBrowser || self == .runShellCommand || self == .quickTodo
            || self == .openInJWTViewer || self == .openInJSONTools
    }

    /// A chord carries no query, and none should be able to terminate the app outright.
    var hotKeyAction: HotKeyAction? {
        isQueryDriven || self == .quit ? nil : .command(self)
    }
}
