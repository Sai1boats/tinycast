import SwiftUI

struct ClipboardMergePreview: View {
    @Environment(\.metrics) private var metrics
    let entries: [ClipboardItem]
    let remove: (ClipboardItem) -> Void
    let copy: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            Text("Merge Clipboard Text")
                .font(metrics.typography.menuRow.weight(.semibold))
            if entries.isEmpty {
                Text("Add text entries in the order you want to copy them.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: metrics.spacing.xs) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            selectedRow(entry, number: index + 1)
                        }
                    }
                }
            }
            HStack(spacing: metrics.spacing.sm) {
                Button("Cancel", action: cancel)
                Spacer(minLength: 0)
                Button("Copy Merged Text", action: copy)
                    .disabled(entries.count < 2)
            }
            .controlSize(.small)
        }
        .padding(metrics.spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func selectedRow(_ entry: ClipboardItem, number: Int) -> some View {
        HStack(spacing: metrics.spacing.sm) {
            Text(number, format: .number)
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(String((entry.text ?? "").prefix(200)))
                .font(metrics.typography.menuRow)
                .lineLimit(2)
            Spacer(minLength: 0)
            BarButton(isCompact: true, action: { remove(entry) }) {
                SymbolImage(
                    name: "xmark", size: metrics.scaled(Theme.Size.utilityCloseGlyph), monochrome: true)
            }
            .help(String(localized: "Remove from Merge"))
            .accessibilityLabel(String(localized: "Remove from Merge"))
        }
        .padding(.leading, metrics.spacing.sm)
    }
}
