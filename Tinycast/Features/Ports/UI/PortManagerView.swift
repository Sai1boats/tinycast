import SwiftUI

struct PortManagerView: View {
    @Environment(PortCoordinator.self) private var ports
    @FocusState private var searching: Bool

    var body: some View {
        @Bindable var ports = ports
        FocusPanel(title: CommandID.portManager.name, symbol: CommandID.portManager.sfSymbol, close: ports.close) {
            HStack(spacing: Theme.Spacing.md) {
                SymbolImage(name: "magnifyingglass", size: Theme.Size.utilityGlyph)
                TextField("Filter by port, process, PID or path", text: $ports.query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                if ports.busy { ProgressView().controlSize(.small) }
            }
            .padding(Theme.Spacing.xl)
            .utilityCardSurface()
            let results = ports.results
            List(results, selection: $ports.selection) { item in
                HStack(spacing: Theme.Spacing.xl) {
                    Text(verbatim: String(item.id.port)).font(.body.monospacedDigit().bold())
                        .frame(width: Theme.Size.utilityCountWidth, alignment: .leading)
                    Text(item.name).lineLimit(1)
                    Spacer()
                    Text(verbatim: item.families.sorted().joined(separator: " / ")).font(.caption)
                    Text(verbatim: "PID \(item.id.pid)").monospacedDigit()
                        .frame(minWidth: Theme.Size.utilityCountWidth, alignment: .trailing)
                }
                .padding(.vertical, Theme.Spacing.xs)
                .tag(item.id)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .utilityCardSurface()
            .overlay {
                if results.isEmpty && !ports.busy {
                    Text(ports.error ?? String(localized: "No matching TCP listeners."))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            if let item = ports.selected {
                UtilityCard(title: Text(item.name), detail: "TCP · \(item.id.port)") {
                    path("Executable", item.executable)
                    if !item.directory.isEmpty { path("Working Directory", item.directory) }
                }
            }
            UtilityActionBar {
                Button("Refresh", action: ports.refresh).keyboardShortcut("r").disabled(ports.busy)
                Button("Copy Port", action: ports.copyPort).disabled(ports.selected == nil)
            } actions: {
                Button("Show in Finder", action: ports.revealDirectory).disabled(ports.selected?.directory.isEmpty != false)
                Button("Stop Process", action: ports.confirmStop).disabled(!ports.canStop)
            }
        }
        .onAppear { searching = true }
    }

    private func path(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label).font(.caption).foregroundStyle(Theme.Colors.textSecondary)
            Text(value).textSelection(.enabled).lineLimit(1).truncationMode(.middle).help(value)
        }
    }
}
