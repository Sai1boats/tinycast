import SwiftUI

struct WorkflowStepEditor: View {
    @Environment(AppIndex.self) private var appIndex
    @Environment(WorkflowsCoordinator.self) private var coordinator
    @Binding var step: WorkflowStep
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let remove: () -> Void
    @State private var choosingApplication = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                SymbolImage(name: step.kind.symbol, size: Theme.Size.utilityGlyph)
                    .frame(width: Theme.Size.utilityGlyph)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityHidden(true)
                Picker("Step Action", selection: $step.kind) {
                    ForEach(WorkflowStep.Kind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .onChange(of: step.kind) {
                    step.value = ""
                    step.useCurrentText = false
                }
                Spacer(minLength: Theme.Spacing.xs)
                iconButton("arrow.up", String(localized: "Move Step Up")) { move(-1) }
                    .disabled(!canMoveUp)
                iconButton("arrow.down", String(localized: "Move Step Down")) { move(1) }
                    .disabled(!canMoveDown)
                iconButton("trash", String(localized: "Remove Step"), action: remove)
            }
            configuration
            Picker("Run when", selection: $step.condition) {
                ForEach(WorkflowStep.Condition.allCases, id: \.self) { condition in
                    Text(condition.title).tag(condition)
                }
            }
            if step.condition == .textContains {
                TextField("Text to match", text: $step.match)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func iconButton(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SymbolImage(name: icon, size: Theme.Size.utilityCloseGlyph)
                .frame(width: Theme.Size.menuIcon, height: Theme.Size.menuIcon)
                .contentShape(Rectangle())
        }
        .buttonStyle(.utilityAction)
        .accessibilityLabel(title)
        .help(title)
    }

    @ViewBuilder
    private var configuration: some View {
        switch step.kind {
        case .setText:
            TextField("Text value", text: $step.value, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...6)
        case .openApplication:
            Button {
                choosingApplication = true
            } label: {
                if step.value.isEmpty {
                    Label("Choose Application", systemImage: "app")
                } else {
                    let app = AppPresentation.resolve(bundleID: step.value, in: appIndex)
                    Label {
                        Text(app.name).lineLimit(1)
                    } icon: {
                        Image(nsImage: app.icon)
                            .resizable()
                            .frame(width: Theme.Size.settingsRowIcon, height: Theme.Size.settingsRowIcon)
                    }
                }
            }
            .popover(isPresented: $choosingApplication, arrowEdge: .bottom) {
                AppPickerPopover { bundleID in
                    step.value = bundleID
                    choosingApplication = false
                }
            }
        case .openWebsite:
            Toggle("Use current text as URL", isOn: $step.useCurrentText)
            if !step.useCurrentText {
                TextField("Website URL", text: $step.value, prompt: Text(verbatim: "https://example.com"))
                    .textFieldStyle(.roundedBorder)
            }
        case .openCommand:
            Picker("Tinycast Tool", selection: $step.command) {
                ForEach(WorkflowCommand.allCases, id: \.self) { command in
                    Text(command.title).tag(command)
                }
            }
        case .applyLayout:
            let layouts = coordinator.availableLayouts?() ?? []
            Picker("Window Layout", selection: $step.layoutID) {
                Text("Choose Layout").tag(nil as UUID?)
                if let id = step.layoutID, !layouts.contains(where: { $0.id == id }) {
                    Text("Layout Unavailable").tag(Optional(id))
                }
                ForEach(layouts) { layout in
                    Text(layout.name).tag(Optional(layout.id))
                }
            }
        case .readClipboard, .removeBlankLines, .removeDuplicateLines, .sortLines, .copyToClipboard:
            EmptyView()
        }
    }
}
