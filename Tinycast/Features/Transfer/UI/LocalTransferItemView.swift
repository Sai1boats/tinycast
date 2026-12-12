import AppKit
import SwiftUI

struct LocalTransferItemView<Actions: View>: View {
    let item: LocalTransferItem
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if item.kind == .text {
                DisclosureGroup {
                    ScrollView {
                        Text(verbatim: item.text)
                            .font(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: Theme.Size.utilityFocusDigestHeight)
                } label: {
                    Text(item.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            } else {
                filePreview
            }
            HStack(spacing: Theme.Spacing.md) { actions }
                .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var filePreview: some View {
        HStack(spacing: Theme.Spacing.md) {
            if let data = item.previewPNG, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Theme.Size.transferThumbnail, height: Theme.Size.transferThumbnail)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.formField))
                    .accessibilityHidden(true)
            } else {
                SymbolImage(name: "doc", size: Theme.Size.utilityGlyph)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: item.name).lineLimit(2)
                Text(Int64(item.data.count), format: .byteCount(style: .binary))
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}
