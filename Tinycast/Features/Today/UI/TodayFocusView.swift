import SwiftUI

struct TodayFocusView: View {
    @Environment(TodayCoordinator.self) private var desk
    @State private var length = 7

    var body: some View {
        let focus = desk.focus
        UtilityCard(title: Text("Focus time"), detail: desk.focusEnabled ? duration(focus.stats.focusSeconds) : "") {
            if desk.focusEnabled {
                HStack(spacing: Theme.Spacing.md) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(focus.state.taskName.isEmpty ? focus.titleText : focus.state.taskName)
                            .font(.callout).lineLimit(1)
                        Text(focus.remainingText).font(.title2.monospacedDigit())
                    }
                    Spacer(minLength: 0)
                    Button(focus.primaryActionLabel, action: focus.toggleRunning).buttonStyle(.utilityAction)
                }
                trend
            } else {
                Button("Pomodoro", action: desk.openFocusSettings).buttonStyle(.link)
            }
        }
    }

    private var trend: some View {
        let days = desk.days(length)
        let peak = max(1, days.map(\.stats.focusSeconds).max() ?? 1)
        let total = days.reduce(0) { $0 + $1.stats.focusSeconds }
        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Picker("Focus time", selection: $length) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer(minLength: 0)
                Text(duration(total)).font(.caption).foregroundStyle(Theme.Colors.textSecondary)
            }
            HStack(alignment: .bottom, spacing: Theme.Spacing.xs) {
                ForEach(days) { day in
                    let seconds = max(0, day.stats.focusSeconds)
                    let label = day.date.formatted(date: .abbreviated, time: .omitted) + " · " + duration(seconds)
                    VStack(spacing: Theme.Spacing.xs) {
                        let ratio = CGFloat(seconds) / CGFloat(peak)
                        Capsule()
                            .fill(seconds == 0 ? Theme.Colors.controlSurface : Theme.Colors.brand)
                            .frame(height: max(Theme.Spacing.xs, ratio * Theme.Size.bottomBarHeight))
                        if length == 7 {
                            Text(day.date, format: .dateTime.weekday(.narrow))
                                .font(.caption2).foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label)
                    .help(label)
                }
            }
            .frame(height: Theme.Size.utilityCountWidth, alignment: .bottom)
        }
    }

    private func duration(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
