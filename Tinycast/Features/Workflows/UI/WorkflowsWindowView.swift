import SwiftUI

struct WorkflowsWindowView: View {
    @Environment(WorkflowsCoordinator.self) private var coordinator

    var body: some View {
        FocusPanel(title: String(localized: "Workflows"), symbol: "point.3.connected.trianglepath.dotted") {
            coordinator.closeWindow()
        } content: {
            if let prompt = coordinator.prompt {
                WorkflowInputView(prompt: prompt)
            } else {
                editor
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                library
                detail
            }
            .frame(maxHeight: .infinity)
            if let error = coordinator.editorError {
                Text(error).foregroundStyle(Theme.Colors.destructive).textSelection(.enabled)
            }
            UtilityActionBar {
                editorActions
            } actions: {
                libraryActions
            }
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Workflow Library").font(Theme.Typography.utilityPaneTitle)
                Spacer(minLength: 0)
                newWorkflowMenu
            }
            ScrollView {
                LazyVStack(spacing: Theme.Spacing.xs) {
                    ForEach(coordinator.workflows) { workflow in
                        let draft = coordinator.drafts.first { $0.id == workflow.id }
                        row(workflow, changed: draft?.isChanged == true)
                    }
                    ForEach(coordinator.drafts.filter { $0.saved == nil }) { draft in
                        row(draft.workflow, changed: true)
                    }
                }
            }
            if coordinator.isLoading { ProgressView().controlSize(.small) }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: Theme.Size.settingsSidebar)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .utilityCardSurface()
    }

    private var newWorkflowMenu: some View {
        Menu {
            ForEach(WorkflowTemplate.allCases, id: \.self) { template in
                Button(template.title) { coordinator.create(template) }
            }
        } label: {
            SymbolImage(name: "plus", size: Theme.Size.utilityCloseGlyph)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("New Workflow")
        .help("New Workflow")
        .disabled(coordinator.isLoading || coordinator.libraryError != nil || coordinator.isSaving)
    }

    private func row(_ workflow: Workflow, changed: Bool) -> some View {
        let name = workflow.name.isEmpty ? String(localized: "Untitled Workflow") : workflow.name
        let isSelected = workflow.id == coordinator.selectedID
        return Button {
            coordinator.select(id: workflow.id)
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                if changed {
                    SymbolImage(name: "circle.fill", size: Theme.Spacing.sm)
                        .accessibilityLabel("Unsaved Changes")
                }
            }
            .padding(Theme.Spacing.md)
            .background(isSelected ? Theme.Colors.selection : Color.clear,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.barControl))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(name)
    }

    @ViewBuilder
    private var detail: some View {
        if let error = coordinator.libraryError {
            VStack(spacing: Theme.Spacing.xl) {
                Text(error).textSelection(.enabled)
                Button("Retry") { coordinator.start() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let draft = coordinator.draft {
            let execution = coordinator.execution.flatMap { $0.workflow.id == draft.id ? $0 : nil }
            WorkflowEditorView(draft: draft, execution: execution)
                .id(draft.id)
                .frame(maxWidth: .infinity)
                .disabled(coordinator.isSaving)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                Text("New Workflow").font(Theme.Typography.utilityTitle)
                Text("Choose a blank workflow or a template to get started.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                ForEach(WorkflowTemplate.allCases, id: \.self) { template in
                    Button {
                        coordinator.create(template)
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            let kind = template.workflow(named: "").steps.first?.kind
                            SymbolImage(name: kind?.symbol ?? "plus", size: Theme.Size.utilityGlyph)
                            Text(template.title)
                            Spacer(minLength: 0)
                            SymbolImage(name: "chevron.right", size: Theme.Size.utilityCloseGlyph)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .padding(Theme.Spacing.xl)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .utilityCardSurface()
                }
            }
            .padding(.top, Theme.Spacing.xl)
            .disabled(coordinator.isLoading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var editorActions: some View {
        if coordinator.isRunning {
            Button { coordinator.stopExecution() } label: { Label("Stop", systemImage: "stop") }
        } else {
            Button { coordinator.executeDraft(.run) } label: { Label("Run", systemImage: "play") }
                .disabled(!hasSteps)
            Button { coordinator.executeDraft(.preview) } label: { Label("Preview", systemImage: "eye") }
                .disabled(!hasSteps)
        }
        Button { coordinator.save() } label: { Label("Save", systemImage: "checkmark") }
            .keyboardShortcut("s")
            .disabled(coordinator.draft?.isChanged != true || coordinator.isSaving)
    }

    @ViewBuilder
    private var libraryActions: some View {
        if let draft = coordinator.draft {
            Menu {
                if draft.saved != nil {
                    Button("Revert Changes") { coordinator.discardChanges() }
                        .disabled(!draft.isChanged)
                    Button("Delete Workflow", role: .destructive) {
                        Task { await coordinator.delete() }
                    }
                } else {
                    Button("Discard Draft", role: .destructive) { coordinator.discardChanges() }
                }
            } label: {
                SymbolImage(name: "ellipsis.circle", size: Theme.Size.utilityGlyph)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel("Workflow Actions")
            .help("Workflow Actions")
            .disabled(coordinator.isSaving)
        }
    }

    private var hasSteps: Bool {
        coordinator.draft?.workflow.steps.isEmpty == false && !coordinator.isSaving
    }
}

private struct WorkflowInputView: View {
    let prompt: WorkflowsCoordinator.Prompt
    @Environment(WorkflowsCoordinator.self) private var coordinator

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            Text(prompt.workflow.name).font(Theme.Typography.utilityTitle).lineLimit(1)
            UtilityCard(title: Text(prompt.workflow.inputPrompt ?? String(localized: "Text"))) {
                UtilityTextEditor(text: Binding(
                    get: { coordinator.prompt?.text ?? "" },
                    set: { coordinator.prompt?.text = $0 }),
                    editable: true, label: prompt.workflow.inputPrompt ?? String(localized: "Text"))
            }
            UtilityActionBar {
                Button { coordinator.submitInput() } label: {
                    if prompt.mode == .preview {
                        Label("Preview", systemImage: "eye")
                    } else {
                        Label("Run", systemImage: "play")
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
            } actions: {
                Button("Cancel") { coordinator.cancelInput() }
                    .keyboardShortcut(.cancelAction)
            }
        }
    }
}
