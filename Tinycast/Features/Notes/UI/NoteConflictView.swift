import SwiftUI

struct NoteConflictView: View {
    @Environment(NotesCoordinator.self) private var notes
    let disk: String
    let draft: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ViewThatFits(in: .horizontal) {
                HStack { previewActions; Spacer(); resolutions }
                VStack(alignment: .leading) { previewActions; resolutions }
            }
            .controlSize(.small)
            .disabled(notes.resolvingConflict)
            if notes.showsChanges {
                Changes(disk: disk, draft: draft)
                    .frame(maxHeight: Theme.Size.noteSingleMinimum.height / 3)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.cardFill)
    }

    private var previewActions: some View {
        HStack {
            Button(notes.showsChanges ? String(localized: "Hide Changes") : String(localized: "View Changes")) {
                notes.showsChanges.toggle()
            }
            Button("Save Draft as Copy") { notes.resolveConflict(.copy) }
        }
    }

    private var resolutions: some View {
        HStack {
            Button("Keep Draft") { notes.resolveConflict(.keep) }
            Button("Load Disk Version") { notes.resolveConflict(.reload) }
        }
    }

    private struct Changes: View {
        let disk: String
        let draft: String
        @State private var result: TextComparison.Result?
        @State private var showBoth = false

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if showBoth {
                        Text("Disk Version").bold()
                        Text(verbatim: disk)
                        Divider()
                        Text("Draft").bold()
                        Text(verbatim: draft)
                    } else if let result {
                        Text("− Disk Version   + Draft").bold()
                        LazyVStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            ForEach(Array(result.rows.enumerated()), id: \.offset) { _, row in
                                line(row)
                            }
                        }
                        .font(.system(.caption, design: .monospaced))
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .task(id: [disk, draft]) {
                result = nil
                showBoth = false
                let comparison = await Self.compare(disk, draft)
                guard !Task.isCancelled else { return }
                result = comparison
                showBoth = comparison == nil
            }
        }

        private func line(_ row: TextComparison.Row) -> some View {
            let marker = switch row.kind {
            case .equal: " "
            case .deleted: "−"
            case .inserted: "+"
            }
            let tint: Color = switch row.kind {
            case .equal: Theme.Colors.textSecondary
            case .deleted: Theme.Colors.destructive
            case .inserted: .green
            }
            return HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                Text(verbatim: marker).foregroundStyle(tint).bold()
                Text(verbatim: String(row.text.dropLast(row.text.last?.isNewline == true ? 1 : 0)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(row.kind == .equal ? Color.clear : tint.opacity(0.09))
        }

        @concurrent
        private static func compare(_ disk: String, _ draft: String) async -> TextComparison.Result? {
            try? TextComparison.compare(original: disk, modified: draft)
        }
    }
}
