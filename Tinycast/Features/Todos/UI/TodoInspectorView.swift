import SwiftUI

struct TodoInspectorView: View {
    @Environment(TodosCoordinator.self) private var coordinator
    let item: LocalTodo
    let subtasks: [LocalTodo]
    let now: Date
    let editingTitle: FocusState<TodosView.TitleFocus?>.Binding
    @State private var customReminderDate: Date?

    var body: some View {
        inspectorContent(for: item)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.cardFill)
    }

    private func inspectorContent(for item: LocalTodo) -> some View {
        let isRoot = item.parentID == nil
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    headerSection(item, isRoot: isRoot)
                    if isRoot, coordinator.focusBridge?.snapshot.isEnabled == true {
                        pomodoroCard(item)
                    }
                    notesSection(item)
                    if let filename = LocalTodo.noteFilename(item.sourceNote), let open = coordinator.openSourceNote {
                        Button("Open Source Note", systemImage: "arrow.up.right.square") { open(filename) }
                            .buttonStyle(.borderless)
                    }
                    prioritySection(item)
                    planSection(item)
                    reminderSection(item)
                    if isRoot {
                        projectSection(item)
                        subtasksSection(item, subtasks: subtasks)
                    }
                }
                .padding(Theme.Spacing.xl)
            }
            Divider()
            HStack {
                saveStatus(for: item.id)
                Spacer()
                Button("Delete", systemImage: "trash", role: .destructive) {
                    coordinator.delete(item)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.Colors.destructive)
                .font(.caption.weight(.medium))
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.lg)
        }
    }

    private func headerSection(_ item: LocalTodo, isRoot: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(isRoot ? "Task Details" : "Subtask Details")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textTertiary)
                Spacer()
                Button {
                    coordinator.toggle(item)
                } label: {
                    Text(item.isCompleted ? "Completed" : "Mark Complete")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(
                            item.isCompleted ? Theme.Colors.success : Theme.Colors.textSecondary)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, Theme.Spacing.xxs + 1)
                        .background(
                            Theme.Colors.controlSurface,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            TextField(
                "Task title",
                text: Binding(
                    get: { coordinator.title(for: item.id) },
                    set: { coordinator.stageText(item.id, title: $0) }))
                .textFieldStyle(.plain)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
                .focused(editingTitle, equals: .inspectorTitle)
                .onSubmit { coordinator.saveTextDraft(item.id) }
        }
    }

    private func pomodoroCard(_ item: LocalTodo) -> some View {
        let est = item.effectiveEstimatedPomodoros
        let done = item.effectiveCompletedPomodoros
        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Label("Pomodoro", systemImage: "timer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                let duration = String(localized: "\(item.effectiveFocusedMinutes) min")
                Text(verbatim: "\(String(localized: "Completed")) \(done) · \(duration)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textTertiary)
            }

            HStack {
                Text("Estimated")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                Spacer()
                HStack(spacing: Theme.Spacing.md) {
                    Button {
                        coordinator.adjustEstimate(item.id, by: -1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.caption2.weight(.bold))
                            .frame(width: 22, height: 22)
                            .background(
                                Theme.Colors.controlSurface,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Text(verbatim: "\(est)")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .frame(minWidth: 16)

                    Button {
                        coordinator.adjustEstimate(item.id, by: 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption2.weight(.bold))
                            .frame(width: 22, height: 22)
                            .background(
                                Theme.Colors.controlSurface,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

        }
        .padding(Theme.Spacing.lg)
        .background(
            Theme.Colors.utilityEditor,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        }
    }

    private func notesSection(_ item: LocalTodo) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Notes")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textTertiary)
            TextEditor(text: Binding(
                get: { coordinator.notes(for: item.id) },
                set: { coordinator.stageText(item.id, notes: $0) }))
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 74, maxHeight: 140)
                .padding(Theme.Spacing.md)
                .background(
                    Theme.Colors.utilityEditor,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
                }
                .focused(editingTitle, equals: .inspectorNotes)
        }
    }

    private func saveStatus(for id: UUID) -> some View {
        let status = coordinator.saveState(for: id)
        return HStack(spacing: Theme.Spacing.sm) {
            switch status {
            case .saved: Text("Saved locally")
            case .unsaved: Text("Unsaved changes")
            case .saving: Text("Saving…")
            case .failed: Text("Couldn’t save")
            }
            if coordinator.canSaveInspector(id) {
                Button(status == .failed ? "Retry" : "Save") { coordinator.saveInspector(id) }
                    .buttonStyle(.borderless)
            }
        }
        .font(.caption)
        .foregroundStyle(status == .failed ? Theme.Colors.destructive : Theme.Colors.textTertiary)
    }

    private func planSection(_ item: LocalTodo) -> some View {
        HStack {
            Text("Planned date")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textTertiary)
            Spacer()
            DatePicker(
                "Planned date",
                selection: Binding(
                    get: { coordinator.plannedDate(for: item) ?? now },
                    set: { coordinator.updatePlannedDay(item.id, date: $0) }),
                displayedComponents: .date
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            if item.plannedDay == nil {
                Button("Apply") { coordinator.updatePlannedDay(item.id, date: now) }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.medium))
            } else {
                Button("Clear") { coordinator.updatePlannedDay(item.id, date: nil) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
    }

    private func prioritySection(_ item: LocalTodo) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Priority")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textTertiary)
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(TodoPriority.allCases, id: \.self) { level in
                    let active = item.effectivePriority == level
                    Button {
                        coordinator.updateTask(item.id, priority: level)
                    } label: {
                        Text(verbatim: level.title)
                            .font(.caption.weight(active ? .semibold : .regular))
                            .foregroundStyle(active ? level.tint : Theme.Colors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(
                                active ? Theme.Colors.selection : Theme.Colors.controlSurface,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func reminderSection(_ item: LocalTodo) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Reminder")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textTertiary)
                Spacer()
                if let date = item.reminder {
                    let overdue = TodoListFilter.isOverdueReminder(item, now: now)
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(overdue ? Theme.Colors.destructive : Theme.Colors.brand)
                } else {
                    Text("None")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: Theme.Spacing.sm
            ) {
                ForEach(TodoReminderPreset.allCases, id: \.self) { preset in
                    let date = coordinator.reminderDate(for: preset, at: now)
                    Button {
                        coordinator.updateTask(item.id, reminder: .some(date))
                    } label: {
                        Text(verbatim: preset.title(isToday: coordinator.isToday(date, relativeTo: now)))
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, Theme.Spacing.sm)
                            .background(
                                Theme.Colors.controlSurface,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            let customDate = customReminderDate ?? item.reminder ?? now.addingTimeInterval(3600)
            HStack {
                DatePicker(
                    "Custom reminder",
                    selection: Binding(get: { customDate }, set: { customReminderDate = $0 }),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                Button("Apply") {
                    coordinator.updateTask(item.id, reminder: .some(customDate))
                }
                .buttonStyle(.borderless)
                .font(.caption.weight(.medium))
                Spacer()
                if item.reminder != nil {
                    Button("Clear") {
                        coordinator.updateTask(item.id, reminder: .some(nil))
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.destructive)
                }
            }
        }
    }

    private func projectSection(_ item: LocalTodo) -> some View {
        HStack {
            Text("Project")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textTertiary)
            Spacer()
            Picker(
                "Project",
                selection: Binding(
                    get: { item.project },
                    set: { coordinator.move(item, to: $0) }
                )
            ) {
                Text("Inbox").tag(String?.none)
                ForEach(coordinator.board.projects, id: \.self) { name in
                    Text(verbatim: name).tag(Optional(name))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 160)
        }
    }

    private func subtasksSection(_ item: LocalTodo, subtasks: [LocalTodo]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            let done = subtasks.filter(\.isCompleted).count
            Text(verbatim: subtasks.isEmpty
                ? String(localized: "Subtasks")
                : "\(String(localized: "Subtasks")) (\(done)/\(subtasks.count))")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textTertiary)

            ForEach(subtasks) { child in
                HStack(spacing: Theme.Spacing.sm) {
                    Button {
                        coordinator.toggle(child)
                    } label: {
                        Image(systemName: child.isCompleted ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(
                                child.isCompleted ? Theme.Colors.success : Theme.Colors.textTertiary)
                    }
                    .buttonStyle(.plain)
                    Text(verbatim: child.title)
                        .font(.callout)
                        .strikethrough(child.isCompleted)
                        .foregroundStyle(
                            child.isCompleted ? Theme.Colors.textTertiary : Theme.Colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        coordinator.delete(child)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "plus")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                TextField(
                    "Add subtask…",
                    text: Binding(
                        get: { coordinator.subtaskDraft(for: item.id) },
                        set: { coordinator.setSubtaskDraft(item.id, title: $0) }))
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused(editingTitle, equals: .inspectorSubtask)
                    .onSubmit { coordinator.submitSubtask(for: item.id) }
            }
        }
    }
}
