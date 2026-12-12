import SwiftUI

struct FinderSettingsView: View {
    @Environment(FinderCoordinator.self) private var finder

    var body: some View {
        Form {
            extensionSection
            foldersSection
            workflowSection
            actionsSection
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.finderMenu)
        .onAppear(perform: finder.refreshStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            finder.refreshStatus()
        }
    }

    private var extensionSection: some View {
        Section {
            LabeledContent {
                Button("Manage Extension…", action: finder.manage)
            } label: {
                Label {
                    Text(finder.extensionEnabled ? "Enabled" : "Disabled")
                } icon: {
                    Image(systemName: finder.extensionEnabled ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(finder.extensionEnabled ? Color.green : .secondary)
                }
                if !finder.extensionEnabled {
                    Text("Enable Tinycast Finder in System Settings to show the Tinycast submenu.")
                }
            }
        } header: {
            SettingsSectionHeader(.finderExtension)
        } footer: {
            Text("You can also select files and use Services → Tinycast Finder Tools.")
        }
    }

    private var foldersSection: some View {
        Section {
            ForEach(finder.folders, id: \.self) { folder in
                LabeledContent {
                    Button {
                        finder.removeFolder(folder)
                    } label: {
                        Label("Remove", systemImage: "minus.circle")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                } label: {
                    Label {
                        Text(verbatim: (folder as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle)
                    } icon: {
                        Image(systemName: "folder")
                    }
                }
            }
            Button("Add Folder…", action: finder.addFolder)
        } header: {
            SettingsSectionHeader(.finderFolders)
        }
    }

    private var workflowSection: some View {
        Section {
            if finder.workflows.isEmpty {
                Text("Create a workflow in Tinycast to add it here.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(finder.workflows) { workflow in
                    Toggle(isOn: Binding(
                        get: { finder.isBound(workflow.id) },
                        set: { finder.bind(workflow.id, $0) }
                    )) {
                        Text(verbatim: workflow.name)
                    }
                }
            }
        } header: {
            SettingsSectionHeader(.finderWorkflows)
        } footer: {
            if !finder.workflows.isEmpty {
                Text("Choose which workflows appear in Finder.")
            }
        }
    }

    private var actionsSection: some View {
        let entries = finder.actions
        return Section {
            ForEach(entries, id: \.self) { action in
                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Button { finder.move(action, by: -1) } label: {
                            Label("Move Up", systemImage: "chevron.up")
                        }
                        .help("Move Up")
                        .settingsEnabled(action != entries.first)
                        Button { finder.move(action, by: 1) } label: {
                            Label("Move Down", systemImage: "chevron.down")
                        }
                        .help("Move Down")
                        .settingsEnabled(action != entries.last)
                        Toggle(action.title, isOn: Binding(
                            get: { finder.isVisible(action) },
                            set: { finder.setVisible(action, $0) }
                        )).labelsHidden()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                } label: {
                    Label(action.title, systemImage: action.symbol)
                    if action == .relativePath {
                        Text("Relative paths start at the nearest Git repository or your home folder.")
                    }
                }
            }
            Button("Reset Order", action: finder.resetOrder)
        } header: {
            SettingsSectionHeader(.finderActions)
        }
    }
}
