import AppKit
import SwiftUI

struct TodosView: View {
    @Environment(TodosCoordinator.self) private var coordinator

    enum TitleFocus: Hashable {
        case list, details, composer, row(UUID), inlineSubtask(UUID), search
        case inspectorTitle, inspectorNotes, inspectorSubtask
    }

    @FocusState private var editingTitle: TitleFocus?
    @State private var reminderPopoverOpen = false

    private var scopeTitle: String {
        switch coordinator.scope {
        case .inbox: String(localized: "Inbox")
        case .today: String(localized: "Today")
        case .scheduled: String(localized: "Scheduled")
        case .all: String(localized: "All")
        case .project(let name): name
        }
    }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = coordinator.now
            let list = coordinator.presentation(at: now)
            let visibleIDs = visibleIDs(in: list)
            GeometryReader { geometry in
                let compact = geometry.size.width < Theme.Size.todosMinimum.width + Theme.Size.todoInspector
                let inspectorItem = coordinator.inspectorOpen ? coordinator.selectedID.flatMap(coordinator.item) : nil
                VStack(spacing: 0) {
                    windowHeader(compactDetail: compact && inspectorItem != nil)
                    Divider()
                    if compact, let item = inspectorItem {
                        banners
                            .padding(.horizontal, Theme.Spacing.xl)
                        inspector(for: item, in: list, now: now)
                            .focusable(interactions: .activate)
                            .focused($editingTitle, equals: .details)
                            .focusEffectDisabled()
                            .onAppear { editingTitle = .details }
                    } else {
                        HStack(spacing: 0) {
                            TodoSidebarView(openCounts: list.openCounts)
                                .frame(width: Theme.Size.todoSidebar)
                            Divider()
                            centerPane(list, visibleIDs: visibleIDs, now: now)
                            if let item = inspectorItem {
                                Divider()
                                inspector(for: item, in: list, now: now)
                                    .frame(width: Theme.Size.todoInspector)
                            }
                        }
                    }
                }
                .onExitCommand { handleEscape(compact: compact) }
            }
            .onChange(of: visibleIDs, initial: true) { _, ids in coordinator.reconcileSelection(visibleIDs: ids) }
        }
        .background(Theme.Colors.utilitySurface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.utilityWindow, style: .continuous))
        .ignoresSafeArea()
        .background { shortcutTriggers }
        .onChange(of: coordinator.composerFocusRequest, initial: true) { _, request in
            if request != 0 { editingTitle = .composer }
        }
    }

    private func inspector(for item: LocalTodo, in list: TodoListPresentation, now: Date) -> some View {
        TodoInspectorView(item: item, subtasks: list.children[item.id, default: []], now: now, editingTitle: $editingTitle)
            .id(item.id)
    }

    private func windowHeader(compactDetail: Bool) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Label("Local Todos", systemImage: "checklist")
                .font(Theme.Typography.utilityTitle)
            Spacer()
            RemoteSyncIndicator(store: coordinator.remoteSync)
            Button {
                if coordinator.inspectorOpen {
                    closeInspector()
                } else if let id = coordinator.selectedID {
                    coordinator.showInspector(for: id)
                }
            } label: {
                Label(compactDetail ? "Back" : "Inspector", systemImage: compactDetail ? "chevron.left" : "sidebar.right")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(
                        coordinator.inspectorOpen
                            ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(height: 26)
                    .background(
                        coordinator.inspectorOpen
                            ? Theme.Colors.selection : Theme.Colors.controlSurface,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(coordinator.selectedID == nil)
            .opacity(coordinator.selectedID == nil ? 0.55 : 1)
            .help(compactDetail ? "Back" : "Toggle Inspector")

            Button("Close", systemImage: "xmark", action: coordinator.close)
                .labelStyle(.iconOnly)
                .buttonStyle(UtilityCloseButtonStyle())
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.xl)
    }

    private func centerPane(_ list: TodoListPresentation, visibleIDs: [UUID], now: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            centerHeader(list)
            progressStrip(list)
            banners
            listSurface(list, visibleIDs: visibleIDs, now: now)
            composerCard(now: now)
        }
        .padding(Theme.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func centerHeader(_ list: TodoListPresentation) -> some View {
        @Bindable var coordinator = coordinator
        return HStack(spacing: Theme.Spacing.md) {
            Text(verbatim: scopeTitle)
                .font(.title.bold())
                .lineLimit(1)
                .layoutPriority(1)
            if list.rootCount > 0 {
                Text(verbatim: "\(list.completed.count)/\(list.rootCount)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            Spacer(minLength: Theme.Spacing.md)

            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                TextField("Search", text: $coordinator.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($editingTitle, equals: .search)
                if !coordinator.searchQuery.isEmpty {
                    Button {
                        coordinator.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .frame(minWidth: 98, idealWidth: 170, maxWidth: 170)
            .frame(height: 30)
            .background(
                Theme.Colors.controlSurface,
                in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))

            Picker("Sort", selection: $coordinator.sortOrder) {
                Text("Default").tag(TodoSortOrder.manual)
                Text("Reminder").tag(TodoSortOrder.reminder)
                Text("Priority").tag(TodoSortOrder.priority)
            }
            .labelsHidden()
            .frame(width: 112)

            if let project = coordinator.project {
                Button("Delete", systemImage: "trash") { coordinator.deleteProject(project) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .help("Delete project")
            }
        }
    }

    @ViewBuilder
    private func progressStrip(_ list: TodoListPresentation) -> some View {
        if list.rootCount > 0 {
            ProgressView(value: Double(list.completed.count), total: Double(list.rootCount))
                .tint(Theme.Colors.success)
                .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var banners: some View {
        if let error = coordinator.errorMessage {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.Colors.warning)
                Text(verbatim: error)
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                if coordinator.canRetry {
                    Button("Retry", action: coordinator.retry)
                        .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .background(
                Theme.Colors.cardFill,
                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }

        if let undoText = coordinator.undoBannerMessage {
            HStack(spacing: Theme.Spacing.md) {
                Text(verbatim: undoText)
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                Spacer()
                Button("Undo", systemImage: "arrow.uturn.backward", action: coordinator.undoDelete)
                    .buttonStyle(.borderless)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.Colors.brand)
                    .disabled(!coordinator.canRestoreDeletion)
                Button("Dismiss", systemImage: "xmark", action: coordinator.dismissUndo)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.sm)
            .background(
                Theme.Colors.controlSurface,
                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func visibleIDs(in list: TodoListPresentation) -> [UUID] {
        let visibleRoots = coordinator.showCompletedGroup ? list.active + list.completed : list.active
        return visibleRoots.flatMap { root in
            [root.id] + (coordinator.isExpanded(root.id, matchingParents: list.matchingParents)
                ? list.children[root.id, default: []].map(\.id) : [])
        }
    }

    private func listSurface(_ list: TodoListPresentation, visibleIDs: [UUID], now: Date) -> some View {
        ZStack {
            if !coordinator.loaded {
                if coordinator.pending != nil { ProgressView() }
            } else if list.rootCount == 0 {
                ContentUnavailableView(
                    coordinator.searchQuery.isEmpty ? "No tasks yet" : "No matching tasks",
                    systemImage: "checklist")
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            ForEach(list.active) { task in taskGroup(task, in: list, now: now) }
                            if !list.completed.isEmpty {
                                completedSection(list, now: now)
                            }
                        }
                    }
                    .onChange(of: coordinator.editingID) { _, id in
                        if let id { scroll.scrollTo(id) }
                    }
                    .onChange(of: coordinator.selectedID) { _, id in
                        if let id { scroll.scrollTo(id) }
                    }
                }
                .focusable(interactions: .activate)
                .focused($editingTitle, equals: .list)
                .focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow, .space, .return]) { press in
                    handleListKey(press, visibleIDs: visibleIDs)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func taskGroup(_ item: LocalTodo, in list: TodoListPresentation, now: Date) -> some View {
        let children = list.children[item.id, default: []]
        let showChildren = coordinator.isExpanded(item.id, matchingParents: list.matchingParents) && !children.isEmpty
        let addingInline = coordinator.inlineSubtaskParentID == item.id
        return VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            TodoTaskRowView(
                item: item, children: children, isSubtask: false, expanded: showChildren,
                now: now, editingTitle: $editingTitle
            ) {
                coordinator.toggleExpansion(item.id, matchingParents: list.matchingParents)
            }
            .id(item.id)
            if showChildren || addingInline {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    if showChildren {
                        ForEach(children) { child in
                            TodoTaskRowView(
                                item: child, children: [], isSubtask: true, expanded: false,
                                now: now, editingTitle: $editingTitle, toggleExpansion: {}
                            )
                            .id(child.id)
                        }
                    }
                    if addingInline {
                        inlineSubtaskComposer(for: item)
                    }
                }
                .padding(.leading, Theme.Spacing.xxl + Theme.Spacing.md)
            }
        }
    }

    private func inlineSubtaskComposer(for parent: LocalTodo) -> some View {
        @Bindable var coordinator = coordinator
        return HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "plus")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
            TextField("New subtask…", text: $coordinator.inlineSubtaskDraft)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($editingTitle, equals: .inlineSubtask(parent.id))
                .onSubmit { coordinator.submitInlineSubtask() }
            Button("Cancel", action: coordinator.cancelInlineSubtask)
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            Theme.Colors.utilityEditor,
            in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        }
        .onAppear { editingTitle = .inlineSubtask(parent.id) }
    }

    private func completedSection(_ list: TodoListPresentation, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Button {
                coordinator.showCompletedGroup.toggle()
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(
                        systemName: coordinator.showCompletedGroup
                            ? "chevron.down" : "chevron.right"
                    )
                    .font(.caption2.weight(.semibold))
                    Text(verbatim: "\(String(localized: "Completed")) (\(list.completed.count))")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(Theme.Colors.textTertiary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            }
            .buttonStyle(.plain)
            .padding(.top, Theme.Spacing.md)

            if coordinator.showCompletedGroup {
                ForEach(list.completed) { task in taskGroup(task, in: list, now: now) }
            }
        }
    }

    private func composerCard(now: Date) -> some View {
        @Bindable var coordinator = coordinator
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if coordinator.editingID == nil {
                composerContext(now: now)
                if reminderPopoverOpen { composerReminderTray(now: now) }
            }

            HStack(spacing: Theme.Spacing.md) {
                if coordinator.editingID == nil {
                    TextField("Task title", text: $coordinator.draft)
                        .textFieldStyle(.plain)
                        .focused($editingTitle, equals: .composer)
                        .onSubmit(coordinator.submit)
                } else {
                    TextField("Task title", text: .constant(coordinator.composerTitle))
                        .textFieldStyle(.plain)
                }

                Button {
                    coordinator.composerPriority = coordinator.composerPriority.next
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: "flag.fill")
                        if coordinator.composerPriority != .none {
                            Text(verbatim: coordinator.composerPriority.title)
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(coordinator.composerPriority.tint)
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(height: 28)
                    .background(
                        Theme.Colors.controlSurface,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Priority")

                Button {
                    reminderPopoverOpen.toggle()
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: "bell")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(
                        coordinator.reminderEnabled
                            ? Theme.Colors.brand : Theme.Colors.textSecondary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(height: 28)
                    .background(
                        coordinator.reminderEnabled
                            ? Theme.Colors.selection : Theme.Colors.controlSurface,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Time reminder")

                Button(action: coordinator.submit) {
                    Image(systemName: "plus")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.Colors.composerSendInk)
                        .frame(width: 28, height: 28)
                        .background(
                            Theme.Colors.composerSend,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Add")
                .disabled(emptyTitle)
                .opacity(emptyTitle ? 0.40 : 1)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.md)
            .background(
                Theme.Colors.utilityEditor,
                in: RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous)
                    .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
            }
        }
        .disabled(!coordinator.loaded || coordinator.editingID != nil)
    }

    @ViewBuilder
    private func composerContext(now: Date) -> some View {
        let parent = coordinator.parentID.flatMap(coordinator.item)
        let planned = coordinator.composerPlan(at: now)
        let reminder = coordinator.reminderEnabled ? coordinator.reminderDate : nil
        if parent != nil || planned != nil || reminder != nil || coordinator.isQuickEntry {
            HStack(spacing: Theme.Spacing.md) {
                if let parent {
                    Label(parent.title, systemImage: "arrow.turn.down.right")
                        .lineLimit(1)
                }
                if let planned {
                    Label(planned.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                        .help("Planned date")
                }
                if let reminder {
                    Label(reminder.formatted(date: .abbreviated, time: .shortened), systemImage: "bell")
                        .help("Time reminder")
                }
                Spacer()
                if parent != nil || coordinator.isQuickEntry {
                    Button("Cancel", action: coordinator.cancelEditing)
                        .buttonStyle(.borderless)
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, Theme.Spacing.xs)
        }
    }

    private func composerReminderTray(now: Date) -> some View {
        @Bindable var coordinator = coordinator
        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Text("Quick Reminder")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                if coordinator.reminderEnabled {
                    Button("Clear reminder", role: .destructive) {
                        coordinator.reminderEnabled = false
                        reminderPopoverOpen = false
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                Button("Close", systemImage: "xmark") {
                    reminderPopoverOpen = false
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.Colors.textTertiary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
                ForEach(TodoReminderPreset.allCases, id: \.self) { preset in
                    let date = coordinator.reminderDate(for: preset, at: now)
                    Button {
                        coordinator.reminderDate = date
                        coordinator.reminderEnabled = true
                    } label: {
                        Text(verbatim: preset.title(isToday: coordinator.isToday(date, relativeTo: now)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, Theme.Spacing.xs + 1)
                            .background(
                                Theme.Colors.controlSurface,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: Theme.Spacing.md) {
                Toggle("Custom time", isOn: $coordinator.reminderEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.caption)
                if coordinator.reminderEnabled {
                    DatePicker(
                        "Time reminder",
                        selection: $coordinator.reminderDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                }
                Spacer()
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

    private var shortcutTriggers: some View {
        Group {
            Button("") { focus(.composer) }
                .keyboardShortcut("n", modifiers: .command)
            Button("") { focus(.search) }
                .keyboardShortcut("f", modifiers: .command)
            Button("") {
                if let selectedID = coordinator.selectedID,
                   let task = coordinator.items.first(where: {
                       $0.id == selectedID && !$0.isCompleted && $0.parentID == nil
                   })
                {
                    coordinator.focusBridge?.focusTask(id: task.id, title: task.title)
                } else {
                    coordinator.focusBridge?.toggleRunning()
                }
            }
            .keyboardShortcut("p", modifiers: .command)
            Button("") {
                if !textInputFocused { coordinator.undoDelete() }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!coordinator.canRestoreDeletion || textInputFocused)
        }
        .hidden()
    }

    private func focus(_ target: TitleFocus) {
        if target == .composer { coordinator.finishRowEditor() }
        if coordinator.inspectorOpen { coordinator.closeInspector() }
        editingTitle = target
    }

    private func closeInspector() {
        coordinator.closeInspector()
        editingTitle = .list
    }

    private var textInputFocused: Bool {
        if let editingTitle, editingTitle != .list, editingTitle != .details { return true }
        return NSApp.keyWindow?.firstResponder is any NSTextInputClient
    }

    private func handleListKey(_ press: KeyPress, visibleIDs: [UUID]) -> KeyPress.Result {
        guard editingTitle == .list, !textInputFocused,
            press.modifiers.isDisjoint(with: [.command, .option, .control, .shift])
        else { return .ignored }
        let current = coordinator.selectedID.flatMap(visibleIDs.firstIndex(of:))
        switch press.key {
        case .upArrow, .downArrow:
            if let current {
                let next = press.key == .upArrow ? current - 1 : current + 1
                if visibleIDs.indices.contains(next) { coordinator.selectTask(visibleIDs[next]) }
            } else {
                coordinator.selectTask(press.key == .upArrow ? visibleIDs.last : visibleIDs.first)
            }
        case .space:
            if let id = coordinator.selectedID, let item = coordinator.item(id) { coordinator.toggle(item) }
        case .return:
            if let id = coordinator.selectedID { coordinator.showInspector(for: id) }
        default: return .ignored
        }
        return .handled
    }

    private func handleEscape(compact: Bool) {
        if let responder = NSApp.keyWindow?.firstResponder as? any NSTextInputClient, responder.hasMarkedText() {
            return
        }
        switch editingTitle {
        case .row:
            coordinator.finishRowEditor()
        case .inlineSubtask:
            coordinator.closeInlineSubtask()
        case .inspectorTitle, .inspectorNotes:
            if let id = coordinator.selectedID { coordinator.saveTextDraft(id) }
        case .composer, .search, .inspectorSubtask:
            break
        case .none, .list, .details:
            if reminderPopoverOpen {
                reminderPopoverOpen = false
            } else if coordinator.inspectorOpen {
                closeInspector()
            } else if coordinator.isQuickEntry {
                coordinator.cancelEditing()
            } else {
                coordinator.close()
            }
            return
        }
        editingTitle = compact && coordinator.inspectorOpen ? .details : .list
    }

    private var emptyTitle: Bool {
        coordinator.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
