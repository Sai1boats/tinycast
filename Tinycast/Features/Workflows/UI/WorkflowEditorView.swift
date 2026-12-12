import SwiftUI

struct WorkflowEditorView: View {
    @Bindable var draft: WorkflowDraft
    let execution: WorkflowsCoordinator.Execution?

    private enum Anchor {
        case result
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    details
                    steps
                    if let execution {
                        WorkflowResultView(execution: execution).id(Anchor.result)
                    }
                }
            }
            .onChange(of: execution?.isRunning) {
                if execution != nil { proxy.scrollTo(Anchor.result, anchor: .top) }
            }
        }
    }

    private var details: some View {
        UtilityCard(title: Text("Workflow Details")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                TextField("Workflow Name", text: $draft.workflow.name)
                    .textFieldStyle(.roundedBorder)
                Toggle("Ask for Text Before Running", isOn: Binding(
                    get: { draft.workflow.inputPrompt != nil },
                    set: { draft.workflow.inputPrompt = $0 ? String(localized: "Text") : nil }))
                if draft.workflow.inputPrompt != nil {
                    TextField("Input Prompt", text: Binding(
                        get: { draft.workflow.inputPrompt ?? "" },
                        set: { draft.workflow.inputPrompt = $0 }))
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    private var steps: some View {
        UtilityCard(title: Text("Steps")) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                ForEach($draft.workflow.steps) { $step in
                    if let index = draft.workflow.steps.firstIndex(where: { $0.id == step.id }) {
                        WorkflowStepEditor(step: $step, canMoveUp: index > 0,
                                           canMoveDown: index < draft.workflow.steps.count - 1) { offset in
                            draft.moveStep(at: index, by: offset)
                        } remove: {
                            draft.workflow.steps.remove(at: index)
                        }
                        Divider()
                    }
                }
                Menu {
                    ForEach(WorkflowStep.Kind.allCases, id: \.self) { kind in
                        Button {
                            draft.workflow.steps.append(WorkflowStep(kind: kind))
                        } label: {
                            Label(kind.title, systemImage: kind.symbol)
                        }
                    }
                } label: {
                    Label("Add Step", systemImage: "plus")
                }
                .fixedSize()
                .disabled(draft.workflow.steps.count >= Workflow.maximumSteps)
            }
        }
    }
}

struct WorkflowResultView: View {
    let execution: WorkflowsCoordinator.Execution

    var body: some View {
        VStack(spacing: Theme.Spacing.xl) {
            UtilityCard(title: execution.result.mode == .preview ? Text("Preview") : Text("Run Results")) {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    if execution.result.mode == .preview {
                        Text("Preview reads text and shows what each step would do.")
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(execution.workflow.steps) { step in
                        let result = execution.result.steps.first { $0.id == step.id }
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.md) {
                            Label(step.kind.title, systemImage: step.kind.symbol)
                            Spacer(minLength: Theme.Spacing.xs)
                            status(result?.outcome)
                        }
                        .font(.callout)
                    }
                    if execution.isRunning {
                        ProgressView().controlSize(.small)
                    } else if execution.result.cancelled {
                        Text("Workflow stopped.").foregroundStyle(Theme.Colors.textSecondary)
                    } else if let problem = execution.result.problem {
                        Text(problem).foregroundStyle(Theme.Colors.destructive).textSelection(.enabled)
                    }
                }
            }
            if let text = execution.result.text, !text.isEmpty {
                UtilityEditorPane(title: "Output", text: .constant(text), editable: false)
                    .frame(height: Theme.Size.utilityFocusDigestHeight)
            }
        }
    }

    @ViewBuilder
    private func status(_ outcome: WorkflowRunner.Outcome?) -> some View {
        switch outcome {
        case .completed: Text("Completed").foregroundStyle(.secondary)
        case .skipped: Text("Skipped").foregroundStyle(.secondary)
        case .planned: Text("Would Run").foregroundStyle(.secondary)
        case .failed: Text("Failed").foregroundStyle(Theme.Colors.destructive)
        case nil:
            Text(execution.isRunning ? String(localized: "Pending") : String(localized: "Not Run"))
                .foregroundStyle(.secondary)
        }
    }
}
