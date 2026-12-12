import SwiftUI

struct FocusPanel<Content: View>: View {
    let title: String
    let symbol: String
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            HStack(spacing: Theme.Spacing.md) {
                SymbolImage(name: symbol, size: Theme.Size.utilityGlyph)
                    .frame(width: Theme.Size.utilityGlyph, height: Theme.Size.utilityGlyph)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text(title)
                    .font(Theme.Typography.utilityTitle)
                Spacer()
                Button(action: close) {
                    SymbolImage(name: "xmark", size: Theme.Size.utilityCloseGlyph, monochrome: true)
                }
                .buttonStyle(UtilityCloseButtonStyle())
                .help(String(localized: "Close"))
                .accessibilityLabel(String(localized: "Close"))
            }
            .accessibilityIdentifier("utility-title")
            content
        }
        .padding(Theme.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.Colors.textPrimary)
        .background(Theme.Colors.utilitySurface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.utilityWindow, style: .continuous))
        .ignoresSafeArea()
    }
}
