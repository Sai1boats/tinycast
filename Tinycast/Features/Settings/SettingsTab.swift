import Foundation

enum SettingsTab: CaseIterable, Identifiable {
    case general, applications, systemSettings, systemActions, commands, quicklinks, appleShortcuts,
        fallbacks, clipboard, snippets, fileSearch, finderMenu, windowManagement, navigation, notes,
        pomodoro, calendar, emoji, dictation, ai, quickActions, translation, extensions, permissions, backup,
        about
    /// The case, never an index: a selectable `List` flattens section and row IDs together.
    var id: Self { self }

    var title: String { NSLocalizedString(sourceTitle, comment: "Settings navigation") }

    var sourceTitle: String {
        switch self {
        case .general: return "General"
        case .applications: return "Applications"
        case .systemSettings: return "System Settings"
        case .systemActions: return "System Actions"
        case .commands: return "Commands"
        case .quicklinks: return "Quicklinks"
        case .appleShortcuts: return "Apple Shortcuts"
        case .fallbacks: return "Fallbacks"
        case .ai: return "AI"
        case .quickActions: return "Quick Actions"
        case .translation: return "Translation"
        case .dictation: return "Dictation"
        case .finderMenu: return "Finder Menu"
        case .fileSearch: return "File Search"
        case .notes: return "Notes"
        case .pomodoro: return "Pomodoro"
        case .snippets: return "Snippets"
        case .navigation: return "Navigation"
        case .windowManagement: return "Window Management"
        case .clipboard: return "Clipboard"
        case .emoji: return "Emoji & Symbols"
        case .calendar: return "Calendar"
        case .extensions: return "Extensions"
        case .permissions: return "Permissions"
        case .backup: return "Backup"
        case .about: return "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .applications: return "square.grid.2x2.fill"
        case .systemSettings: return "gearshape.fill"
        case .systemActions: return "bolt.fill"
        case .commands: return "terminal.fill"
        case .quicklinks: return "link"
        case .appleShortcuts: return "square.2.layers.3d.fill"
        case .fallbacks: return "arrow.turn.down.right"
        case .ai: return "sparkles"
        case .quickActions: return "wand.and.sparkles"
        case .translation: return "translate"
        case .dictation: return "waveform"
        case .finderMenu: return "menubar.rectangle"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .notes: return "text.page.fill"
        case .pomodoro: return "timer"
        case .snippets: return "curlybraces"
        case .navigation: return "arrow.left.arrow.right"
        case .windowManagement: return "macwindow"
        case .clipboard: return "list.clipboard.fill"
        case .emoji: return "face.smiling.inverse"
        case .calendar: return "calendar"
        case .extensions: return "puzzlepiece.extension.fill"
        case .permissions: return "lock.shield.fill"
        case .backup: return "arrow.up.arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        }
    }

    var tint: IconTint {
        switch self {
        case .general, .systemSettings, .fallbacks, .about: return .gray
        case .commands, .navigation: return .graphite
        case .permissions, .quicklinks, .finderMenu, .fileSearch: return .blue
        case .applications, .backup: return .cyan
        case .windowManagement, .translation: return .mint
        case .extensions: return .green
        case .notes: return .yellow
        case .systemActions, .emoji: return .orange
        case .calendar, .pomodoro: return .red
        case .appleShortcuts, .dictation: return .pink
        case .ai: return .purple
        case .clipboard, .quickActions: return .indigo
        case .snippets: return .brown
        }
    }
}

/// Declaration order is display order; not `.Section`, which would shadow SwiftUI's `Section`.
enum SettingsSection: CaseIterable, Identifiable {
    case general, launcher, features, advanced
    /// See `SettingsTab.id`: distinct types keep the two namespaces from colliding.
    var id: Self { self }

    var title: String { NSLocalizedString(sourceTitle, comment: "Settings navigation") }

    var sourceTitle: String {
        switch self {
        case .general: return "General"
        case .launcher: return "Launcher"
        case .features: return "Features"
        case .advanced: return "Advanced"
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .general: return [.general, .permissions]
        case .launcher:
            return [
                .applications, .systemSettings, .systemActions, .commands, .quicklinks,
                .appleShortcuts, .fallbacks
            ]
        case .features:
            // Everyday tools first; AI and extensions are opt-in extras.
            return [
                .clipboard, .snippets, .fileSearch, .finderMenu, .windowManagement, .navigation, .notes,
                .pomodoro, .calendar, .emoji, .dictation, .ai, .quickActions, .translation, .extensions
            ]
        case .advanced: return [.backup, .about]
        }
    }
}
