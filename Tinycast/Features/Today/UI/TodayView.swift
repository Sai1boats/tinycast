import SwiftUI

struct TodayView: View {
    @Environment(TodayCoordinator.self) private var desk

    var body: some View {
        let plan = desk.plan
        FocusPanel(title: CommandID.todayDesk.name, symbol: CommandID.todayDesk.sfSymbol, close: desk.close) {
            HStack(spacing: Theme.Spacing.md) {
                Text(desk.now, format: .dateTime.month(.wide).day().weekday(.wide)).font(.headline)
                Spacer()
                Text(desk.now, style: .time).monospacedDigit().foregroundStyle(Theme.Colors.textSecondary)
            }
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                TodayTasksView(plan: plan)
                VStack(spacing: Theme.Spacing.xl) {
                    schedule(plan)
                    TodayFocusView()
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
            if let error = desk.tasks.errorMessage {
                Text(error).font(.caption).foregroundStyle(Theme.Colors.destructive).textSelection(.enabled)
            }
            UtilityActionBar {
                Button("Quick Add Task", action: desk.addTask).keyboardShortcut("n").disabled(!desk.tasks.loaded)
                Button("Local Todos") { desk.tasks.show() }.keyboardShortcut("t")
            } actions: {
                if desk.notesEnabled {
                    Button("Create Note", action: desk.createNote).keyboardShortcut("n", modifiers: [.command, .shift])
                }
                Button("Copy Summary", action: desk.copySummary).disabled(!desk.tasks.loaded)
            }
        }
    }

    private func schedule(_ plan: TodayPlan) -> some View {
        UtilityCard(title: Text("Up Next")) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    if !desk.hasCalendar {
                        Text("Connect your calendar to see events and find time to focus.")
                            .font(.callout).foregroundStyle(Theme.Colors.textSecondary)
                    } else if plan.agenda.isEmpty {
                        Text("Nothing scheduled today").foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(plan.agenda) { event in
                        Button {
                            desk.openMeeting(event)
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                    Text(event.title).lineLimit(1)
                                    Text(event.start..<event.end, format: .interval.hour().minute())
                                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary)
                                }
                                Spacer()
                                let symbol = event.link == nil ? "calendar" : "video"
                                SymbolImage(name: symbol, size: Theme.Size.utilityGlyph)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(event.link == nil ? String(localized: "Open in Calendar") : String(localized: "Join Meeting"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if desk.hasCalendar && desk.focusEnabled, let slot = plan.focusSlot {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Available for focus").font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                    Text(slot.start..<slot.end, format: .interval.hour().minute()).monospacedDigit()
                }
            }
            Button(desk.hasCalendar ? String(localized: "My Schedule") : String(localized: "Calendar Settings")) {
                desk.openCalendar()
            }
            .buttonStyle(.link)
        }
    }
}
