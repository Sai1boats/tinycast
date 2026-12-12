import SwiftUI

struct FileBatchRow: View {
    let entry: FileBatchPlan.Entry
    let outcome: FileBatchResult.Outcome?
    let hasRun: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            SymbolImage(name: symbol, size: Theme.Size.utilityGlyph)
                .frame(width: Theme.Size.utilityGlyph, height: Theme.Size.utilityGlyph)
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.md) {
                    Text(entry.source.lastPathComponent)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let destination = entry.destination {
                        SymbolImage(name: "arrow.right", size: Theme.Size.utilityCloseGlyph)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        Text(targetName(destination))
                            .fontWeight(.medium)
                            .lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(destination.path(percentEncoded: false))
                    }
                }
                .font(.callout)
                Text(entry.source.deletingLastPathComponent().path(percentEncoded: false))
                    .font(.caption).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(Theme.Colors.textSecondary)
                if let issue {
                    Text(issue.message)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.warning)
                } else if case .completed? = outcome {
                    Text("Completed")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else if hasRun {
                    Text("Pending when stopped")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .textSelection(.enabled)
            .help(entry.source.path(percentEncoded: false))
            Spacer(minLength: 0)
        }
    }

    private func targetName(_ destination: URL) -> String {
        let folder = destination.deletingLastPathComponent()
        if folder == entry.source.deletingLastPathComponent() { return destination.lastPathComponent }
        return folder.lastPathComponent + "/" + destination.lastPathComponent
    }

    private var issue: FileBatchIssue? {
        if case .failed(let issue)? = outcome { return issue }
        return entry.issue
    }

    private var symbol: String {
        if issue != nil { return "exclamationmark.circle" }
        if case .completed? = outcome { return "checkmark.circle" }
        return "doc"
    }
}

private extension FileBatchIssue {
    var message: String {
        switch self {
        case .notRegularFile: String(localized: "Select a regular file.")
        case .unchanged: String(localized: "The name is unchanged.")
        case .invalidName: String(localized: "The new filename is invalid.")
        case .destinationExists:
            String(localized: "The destination already exists or another file would use the same name.")
        case .invalidFolder: String(localized: "The destination folder is blocked by another item.")
        case .unsupportedImage: String(localized: "This image could not be read as a single frame.")
        case .sourceChanged: String(localized: "This file changed after the preview.")
        case .encodingFailed: String(localized: "The image could not be encoded.")
        case .filesystem(let message): message
        }
    }
}
