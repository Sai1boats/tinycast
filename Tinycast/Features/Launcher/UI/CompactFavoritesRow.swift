import SwiftUI

/// Overflow is a button rather than a slot, so no favorite loses its digit to it.
struct CompactFavoritesRow: View {
    let favorites: [FavoritesStore.Item]
    let showsOverflow: Bool
    let onLaunch: (Int) -> Void
    let onOverflow: () -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.spacing.xs) {
            ForEach(Array(favorites.enumerated()), id: \.element.id) { index, favorite in
                CompactFavoriteButton(help: help(for: favorite, at: index)) {
                    onLaunch(index)
                } content: {
                    icon(for: favorite)
                        .frame(width: metrics.size.rowIcon, height: metrics.size.rowIcon)
                }
            }
            if showsOverflow {
                CompactFavoriteButton(help: String(localized: "Show all  ↓"), action: onOverflow) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: metrics.size.rowIcon, height: metrics.size.rowIcon)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Theme.Colors.controlSurface)
                                .padding(metrics.spacing.xxs)
                        )
                }
            }
        }
    }

    @ViewBuilder
    private func icon(for favorite: FavoritesStore.Item) -> some View {
        switch favorite {
        case .entry(let app):
            AppIconView(app: app, pointSize: metrics.size.resultRowIcon)
        case .file(let file):
            SymbolImage(name: file.isDirectory ? "folder.fill" : "doc.fill", size: metrics.size.resultRowIcon)
        }
    }

    private func help(for favorite: FavoritesStore.Item, at index: Int) -> String {
        let name = switch favorite {
        case .entry(let entry): entry.name
        case .file(let file): file.name
        }
        guard let digit = FavoriteSlots.digit(at: index) else { return name }
        return "\(name)  ⌘\(digit)"
    }
}

/// One compact favorite: bare icon, tooltip, action; no hover chrome, so it reads tight.
private struct CompactFavoriteButton<Content: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.metrics) private var metrics

    var body: some View {
        Button(action: action) {
            content
                .contentShape(RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
