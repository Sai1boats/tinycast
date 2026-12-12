import SwiftUI

struct FinderInspectView: View {
    @Environment(FinderInspectCoordinator.self) private var state

    var body: some View {
        FocusPanel(title: state.action.title, symbol: state.action.symbol, close: state.close) {
            if state.mode == .dates { dateControls }
            if state.mode == .duplicates {
                Text("Select copies to move to Trash, leaving at least one file per group.")
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            preview
            actions
        }
    }

    private var dateControls: some View {
        @Bindable var editor = state
        return Grid(
            alignment: .leading, horizontalSpacing: Theme.Spacing.lg, verticalSpacing: Theme.Spacing.md
        ) {
            GridRow {
                Toggle("Created", isOn: $editor.editCreated)
                DatePicker(
                    "Created", selection: $editor.created,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden().disabled(!state.editCreated)
            }
            GridRow {
                Toggle("Modified", isOn: $editor.editModified)
                DatePicker(
                    "Modified", selection: $editor.modified,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden().disabled(!state.editModified)
            }
        }
        .datePickerStyle(.field)
        .disabled(state.phase != .preview)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Preview")
                Spacer()
                if state.mode == .duplicates {
                    Text("\(state.selected.count) selected")
                } else {
                    Text("\(state.plan.files.count) ready")
                }
                if !state.plan.failures.isEmpty { Text("\(state.plan.failures.count) skipped") }
            }
            .font(Theme.Typography.utilityPaneTitle)
            .foregroundStyle(Theme.Colors.textSecondary)
            if state.phase == .scanning {
                ProgressView("Checking files…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = state.scanError {
                Text(error).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                rows
            }
        }
        .padding(Theme.Spacing.lg)
        .background(Theme.Colors.utilityEditor, in: RoundedRectangle(cornerRadius: Theme.Radius.formField))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.formField)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
                .allowsHitTesting(false)
        }
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if state.mode == .duplicates, state.plan.groups.isEmpty {
                    Text("No duplicates found").foregroundStyle(Theme.Colors.textSecondary)
                }
                ForEach(state.plan.groups) { group in
                    Section {
                        ForEach(group.files) { file in
                            duplicate(file, group: group)
                        }
                    } header: {
                        Text(verbatim: "SHA-256  " + group.id)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                ForEach(state.plan.files) { file in
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        path(file.id)
                        if state.mode == .dates {
                            dateRow(
                                String(localized: "Created"), file.stamp.created.date,
                                state.editCreated ? state.created : nil)
                            dateRow(
                                String(localized: "Modified"), file.stamp.modified.date,
                                state.editModified ? state.modified : nil)
                            outcome(file.id)
                        } else {
                            digest("MD5", file.md5)
                            digest("SHA-256", file.sha256)
                        }
                    }
                }
                ForEach(state.plan.failures) { failure in
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        path(failure.id)
                        Text(failure.message).font(.caption).foregroundStyle(Theme.Colors.warning)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private func duplicate(_ file: FinderInspectPlan.File, group: FinderInspectPlan.Group) -> some View {
        let selected = state.selected.contains(file.id)
        let last = !selected && state.selectedCounts[group.id, default: 0] == group.files.count - 1
        return HStack(spacing: Theme.Spacing.md) {
            Toggle(isOn: Binding(get: { selected }, set: { state.select(file.id, in: group, enabled: $0) })) {
                path(file.id)
            }
            .toggleStyle(.checkbox)
            .disabled(state.phase != .preview || last)
            Spacer(minLength: 0)
            if selected { outcome(file.id) }
            if last { Text("Keep").font(.caption) }
        }
    }

    private func path(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(url.lastPathComponent).font(.callout.weight(.medium))
            Text(url.deletingLastPathComponent().path(percentEncoded: false))
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .help(url.path(percentEncoded: false))
    }

    private func dateRow(_ label: String, _ before: Date, _ after: Date?) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(label)
            Text(before, format: .dateTime.year().month().day().hour().minute().second())
            if let after {
                SymbolImage(name: "arrow.right", size: Theme.Size.utilityCloseGlyph)
                Text(after, format: .dateTime.year().month().day().hour().minute().second()).fontWeight(
                    .medium)
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(Theme.Colors.textSecondary)
    }

    private func digest(_ name: String, _ value: String) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(verbatim: name).foregroundStyle(Theme.Colors.textSecondary)
            Text(verbatim: value).textSelection(.enabled)
            Spacer(minLength: 0)
            Button {
                state.copy(value)
            } label: {
                SymbolImage(name: "doc.on.doc", size: Theme.Size.utilityGlyph)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(String(localized: "Copy \(name)"))
            .help(String(localized: "Copy \(name)"))
        }
        .font(.caption.monospaced())
    }

    @ViewBuilder private func outcome(_ url: URL) -> some View {
        if let message = state.errors[url] {
            Text(message).font(.caption).foregroundStyle(Theme.Colors.warning)
        } else if state.completed.contains(url) {
            Text("Completed").font(.caption)
        } else if state.phase == .finished {
            Text("Pending when stopped").font(.caption)
        }
    }

    private var actions: some View {
        UtilityActionBar {
            switch state.phase {
            case .scanning, .applying, .stopping:
                Button("Stop", action: state.stop).disabled(state.phase == .stopping)
            case .preview, .confirming, .finished:
                if state.mode == .duplicates {
                    Button("Move to Trash", action: state.apply).disabled(!state.canApply)
                } else if state.mode == .dates {
                    Button("Apply Changes", action: state.apply).disabled(!state.canApply)
                }
                Button("Refresh", action: state.refresh).disabled(state.phase == .confirming)
            }
        } actions: {
            if state.phase == .applying || state.phase == .stopping || state.phase == .finished {
                Text("\(state.completed.count) completed").font(.caption)
                Text("\(state.errors.count) failed").font(.caption)
            }
        }
    }
}
