import SwiftUI

struct TodayTasksView: View {
    @Environment(TodayCoordinator.self) private var desk
    let plan: TodayPlan
    @State private var expanded = false

    var body: some View {
        let done = plan.completed.count
        let total = done + plan.tasks.count
        UtilityCard(title: Text("Today's Tasks"), detail: "\(done) / \(total)") {
            ProgressView(value: Double(done), total: Double(max(1, total))).tint(Theme.Colors.brand)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    if !desk.tasks.loaded {
                        if desk.tasks.canRetry {
                            Button("Retry", action: desk.tasks.retry)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    } else if plan.tasks.isEmpty {
                        Text("No pending tasks for today.").foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(plan.tasks) { item in row(item) }
                    if done > 0 {
                        DisclosureGroup("Completed", isExpanded: $expanded) {
                            ForEach(plan.completed) { item in row(item) }
                        }
                        .padding(.vertical, Theme.Spacing.sm)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ item: LocalTodo) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Button {
                desk.tasks.toggle(item)
            } label: {
                SymbolImage(name: item.isCompleted ? "checkmark.circle.fill" : "circle", size: Theme.Size.utilityGlyph)
                    .foregroundStyle(item.isCompleted ? Theme.Colors.success : item.effectivePriority.tint)
            }
            .buttonStyle(UtilityCloseButtonStyle())
            .accessibilityLabel(item.isCompleted ? String(localized: "Mark incomplete") : String(localized: "Mark complete"))
            Button {
                desk.tasks.show(itemID: item.id)
            } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(desk.tasks.title(for: item.id)).strikethrough(item.isCompleted).lineLimit(2)
                    HStack(spacing: Theme.Spacing.sm) {
                        if let parent = item.parentID {
                            Text(desk.tasks.title(for: parent)).lineLimit(1)
                        } else if let project = item.project {
                            Text(project).lineLimit(1)
                        }
                        if !item.isCompleted, let date = item.reminder {
                            Text(date, format: .dateTime.month().day().hour().minute())
                                .foregroundStyle(date < desk.now ? Theme.Colors.destructive : Theme.Colors.textSecondary)
                                .lineLimit(1)
                        } else if !item.isCompleted, let planned = desk.tasks.plannedDate(for: item),
                            !Calendar.current.isDate(planned, inSameDayAs: desk.now)
                        {
                            Text(planned, format: .dateTime.month().day()).foregroundStyle(Theme.Colors.destructive)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Task Details"))
            if !item.isCompleted && desk.focusEnabled && item.parentID == nil {
                Button {
                    desk.startFocus(item)
                } label: {
                    SymbolImage(name: "play.circle", size: Theme.Size.utilityGlyph)
                }
                .buttonStyle(UtilityCloseButtonStyle())
                .help(String(localized: "Start Focus"))
                .accessibilityLabel(String(localized: "Start Focus"))
            }
        }
    }
}
