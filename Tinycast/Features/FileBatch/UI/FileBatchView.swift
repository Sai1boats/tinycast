import SwiftUI

struct FileBatchView: View {
    @Environment(FileBatchCoordinator.self) private var coordinator

    var body: some View {
        @Bindable var state = coordinator
        FocusPanel(
            title: String(localized: "Batch Process Files"), symbol: "doc.on.doc", close: coordinator.close
        ) {
            Picker("Operation", selection: $state.options.operation) {
                Text("Rename").tag(FileBatchOptions.Operation.rename)
                Text("Compress / Convert Images").tag(FileBatchOptions.Operation.images)
                Text("Organize").tag(FileBatchOptions.Operation.organize)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(state.isRunning)
            FileBatchControls(options: $state.options)
                .disabled(state.isRunning)
            preview
            actions
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Preview")
                .font(Theme.Typography.utilityPaneTitle)
                .foregroundStyle(Theme.Colors.textSecondary)
            if let plan = coordinator.plan {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        ForEach(plan.entries) { entry in
                            FileBatchRow(
                                entry: entry, outcome: coordinator.results[entry.id],
                                hasRun: coordinator.hasRun)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            } else if coordinator.isPreviewing {
                ProgressView("Checking files…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Choose files to preview changes.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(Theme.Spacing.lg)
        .background(
            Theme.Colors.utilityEditor,
            in: RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
                .allowsHitTesting(false)
        }
    }

    private var actions: some View {
        VStack(spacing: Theme.Spacing.sm) {
            UtilityActionBar {
                if coordinator.isRunning {
                    Button("Stop", action: coordinator.cancel)
                        .disabled(coordinator.isStopping)
                } else {
                    Button("Apply Changes", action: coordinator.apply)
                        .disabled(coordinator.hasRun || coordinator.plan?.hasWork != true)
                }
            } actions: {
                Button("Choose Files…", action: coordinator.chooseFiles).disabled(coordinator.isRunning)
            }
            if coordinator.isStopping {
                Text("Stopping after the current file…")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else if let plan = coordinator.plan {
                batchProgress(plan)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }

    @ViewBuilder private func batchProgress(_ plan: FileBatchPlan) -> some View {
        if coordinator.isRunning || coordinator.hasRun {
            HStack(spacing: Theme.Spacing.lg) {
                Text("\(coordinator.completed) completed")
                Text("\(coordinator.failed) failed")
                Text("\(coordinator.skipped) skipped")
                let remaining =
                    plan.entries.count - coordinator.completed - coordinator.failed - coordinator.skipped
                if remaining > 0 { Text("\(remaining) pending") }
            }
        } else {
            HStack(spacing: Theme.Spacing.lg) {
                Text("\(plan.entries.count - coordinator.skipped) ready")
                Text("\(coordinator.skipped) skipped")
            }
        }
    }
}

private struct FileBatchControls: View {
    @Binding var options: FileBatchOptions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            switch options.operation {
            case .rename:
                HStack(spacing: Theme.Spacing.lg) {
                    TextField("Find text", text: $options.find)
                    TextField("Replace with", text: $options.replacement)
                        .disabled(options.find.isEmpty)
                }
                HStack(spacing: Theme.Spacing.lg) {
                    TextField("Prefix", text: $options.prefix)
                    TextField("Suffix", text: $options.suffix)
                    Toggle("Add sequence numbers", isOn: $options.numberFiles)
                }
            case .images:
                HStack(spacing: Theme.Spacing.lg) {
                    Picker("Format", selection: $options.imageFormat) {
                        Text(verbatim: "JPEG").tag(FileBatchOptions.ImageFormat.jpeg)
                        Text(verbatim: "HEIC").tag(FileBatchOptions.ImageFormat.heic)
                        Text(verbatim: "PNG").tag(FileBatchOptions.ImageFormat.png)
                    }
                    Picker("Long Edge", selection: $options.imageMaxDimension) {
                        Text("Original size").tag(0)
                        Text(verbatim: "4096 px").tag(4096)
                        Text(verbatim: "2048 px").tag(2048)
                        Text(verbatim: "1024 px").tag(1024)
                    }
                    if options.imageFormat != .png {
                        Slider(value: $options.imageQuality, in: 0.1...1) { Text("Quality") }
                        Text(options.imageQuality, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                }
                Text("Converted copies are saved beside the originals.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            case .organize:
                Picker("Group By", selection: $options.grouping) {
                    Text("File Extension").tag(FileBatchOptions.Grouping.fileType)
                    Text("Modification Month").tag(FileBatchOptions.Grouping.modificationMonth)
                }
                Text("Files move into subfolders in their original locations.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}
