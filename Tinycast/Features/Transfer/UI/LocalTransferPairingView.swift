import AppKit
import SwiftUI

struct LocalTransferPairingView: View {
    let url: URL
    let deadline: ContinuousClock.Instant
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        UtilityCard(title: Text("Connect Your Phone")) {
            HStack(alignment: .center, spacing: Theme.Spacing.xl) {
                Group {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.none)
                            .accessibilityLabel(Text("QR Code"))
                    } else if failed {
                        SymbolImage(name: "qrcode", size: Theme.Size.noteEmptyGlyph)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: Theme.Size.transferCode, height: Theme.Size.transferCode)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.formField))
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    if failed {
                        Text("Open the link on a phone on the same network.")
                    } else {
                        Text("Scan the QR code with a phone on the same network, or open the link.")
                    }
                    Text(url.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let remaining = UInt64(max(0, ContinuousClock.now.duration(to: deadline).components.seconds))
                        Text("Sharing ends in \(Self.timeString(remaining))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Text("Use a trusted local network. Transfers are not encrypted.")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: url) {
            do {
                let data = try await QRCodeRenderer.png(for: url.absoluteString)
                try Task.checkCancellation()
                image = NSImage(data: data)
                failed = image == nil
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private static func timeString(_ seconds: UInt64) -> String {
        String(format: "%llu:%02llu", seconds / 60, seconds % 60)
    }
}
