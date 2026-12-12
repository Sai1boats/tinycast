import SwiftUI

struct TranslationPanelView: View {
    @Environment(TranslationCoordinator.self) private var coordinator
    @State private var isWide = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            header
            languages
            let layout = isWide
                ? AnyLayout(HStackLayout(spacing: Theme.Spacing.xl))
                : AnyLayout(VStackLayout(spacing: Theme.Spacing.xl))
            layout {
                sourcePane
                resultPane
            }
            footer
            if !coordinator.message.isEmpty {
                Text(coordinator.message)
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.destructive)
                    .textSelection(.enabled)
            }
        }
        .padding(Theme.Spacing.xxl)
        .onGeometryChange(for: Bool.self) { $0.size.width >= Theme.Size.translationSideBySideWidth } action: {
            isWide = $0
        }
        .task(id: coordinator.activeEngine) { await coordinator.checkConfiguration() }
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.panel)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            Text("Quick Translate").font(.title3.weight(.medium)).lineLimit(1)
            if let app = coordinator.capturedAppName {
                Text("From \(app)")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(Theme.Colors.controlSurface, in: Capsule())
            }
            if coordinator.isReadingSelection || coordinator.isTranslating {
                ProgressView().controlSize(.small)
            }
            Spacer()
            optionsMenu
            TranslationToolButton(
                title: coordinator.isExpanded ? "Restore Size" : "Expand",
                symbol: coordinator.isExpanded
                    ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                action: coordinator.toggleExpanded)
            TranslationToolButton(title: "Keep on Top", symbol: coordinator.isPinned ? "pin.fill" : "pin") {
                coordinator.isPinned.toggle()
            }
            .accessibilityValue(coordinator.isPinned ? String(localized: "On") : String(localized: "Off"))
            TranslationToolButton(title: "Close", symbol: "xmark", action: coordinator.close)
        }
    }

    private var optionsMenu: some View {
        Menu {
            Button("Smaller Text", systemImage: "textformat.size.smaller") {
                coordinator.adjustTextSize(by: -Theme.Size.translationTextStep)
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(coordinator.textSize <= Theme.Size.translationTextMinimum)
            Button("Larger Text", systemImage: "textformat.size.larger") {
                coordinator.adjustTextSize(by: Theme.Size.translationTextStep)
            }
            .keyboardShortcut("=", modifiers: .command)
            .disabled(coordinator.textSize >= Theme.Size.translationTextMaximum)
            Divider()
            Button("Translation Settings…", action: coordinator.openSettings)
        } label: {
            Image(systemName: "gearshape")
                .frame(minWidth: Theme.Size.translationTool, minHeight: Theme.Size.translationTool)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(String(localized: "Options"))
        .accessibilityLabel(Text("Options"))
    }

    private var engineMenu: some View {
        Menu {
            ForEach(TranslationEngine.allCases) { engine in
                Button {
                    coordinator.selectEngine(engine)
                } label: {
                    let title = engineTitle(engine, model: coordinator.aiModelLabel)
                    if engine == coordinator.activeEngine {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Text(coordinator.activeEngine == .ai ? String(localized: "AI Translate") : coordinator.activeEngine.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .background(Theme.Colors.controlSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.barControl))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(Text("Translation Engine"))
        .accessibilityValue(Text(engineTitle(coordinator.activeEngine, model: coordinator.aiModelLabel)))
    }

    private var languages: some View {
        @Bindable var coordinator = coordinator
        return HStack(spacing: Theme.Spacing.lg) {
            engineMenu
                .disabled(coordinator.isComposingSource)
            TranslationLanguageMenu(value: $coordinator.source, isTarget: false)
                .disabled(coordinator.isComposingSource)
            TranslationToolButton(title: "Swap Languages", symbol: "arrow.left.arrow.right", action: coordinator.swapLanguages)
                .disabled(coordinator.isComposingSource)
            TranslationLanguageMenu(value: $coordinator.destination, isTarget: true)
                .disabled(coordinator.isComposingSource)
            Button(action: coordinator.submit) {
                Text(coordinator.isTranslating ? "Stop" : "Translate")
            }
            .buttonStyle(.modalAction(.primary, fillsWidth: false))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!coordinator.canTranslate || coordinator.isComposingSource)
        }
    }

    private var sourcePane: some View {
        @Bindable var coordinator = coordinator
        return TranslationPane {
            Text("Source").font(Theme.Typography.utilityPaneTitle).foregroundStyle(Theme.Colors.textSecondary)
            if !coordinator.text.isEmpty {
                Text(Self.summary(of: coordinator.text))
                    .font(.caption).foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.sm)
            TranslationToolButton(title: "Previous Translation", symbol: "arrow.up") {
                coordinator.browseHistory(older: true)
            }
            .disabled(!coordinator.canBrowseHistory(older: true))
            TranslationToolButton(title: "Next Translation", symbol: "arrow.down") {
                coordinator.browseHistory(older: false)
            }
            .disabled(!coordinator.canBrowseHistory(older: false))
            TranslationToolButton(title: "Clear Source", symbol: "eraser") { coordinator.text = "" }
                .disabled(coordinator.text.isEmpty || coordinator.isComposingSource)
            TranslationToolButton(title: "Read Clipboard", symbol: "clipboard", action: coordinator.readClipboard)
                .disabled(coordinator.isComposingSource)
            TranslationToolButton(title: "Copy Source", symbol: "doc.on.doc") { coordinator.copy(coordinator.text) }
                .disabled(coordinator.text.isEmpty)
        } content: {
            ZStack(alignment: .topLeading) {
                if coordinator.text.isEmpty {
                    Text("Enter text and press Return · Shift-Return for a new line")
                        .font(.system(size: coordinator.textSize))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .padding(.top, Theme.Spacing.sm)
                        .allowsHitTesting(false)
                }
                TranslationTextEditor(
                    text: $coordinator.text, fontSize: coordinator.textSize,
                    onSubmit: { if !coordinator.isTranslating { coordinator.submit() } },
                    onHistory: coordinator.browseHistory, onCompositionChange: coordinator.sourceCompositionChanged)
            }
        }
    }

    private var resultPane: some View {
        TranslationPane {
            Text("Translation").font(Theme.Typography.utilityPaneTitle).foregroundStyle(Theme.Colors.textSecondary)
            if let progress = coordinator.progress, progress.total > 1 {
                Text("Translating part \(min(progress.completed + 1, progress.total)) of \(progress.total)")
                    .font(.caption).foregroundStyle(Theme.Colors.textTertiary)
                    .monospacedDigit()
            }
            Spacer(minLength: Theme.Spacing.sm)
            TranslationToolButton(
                title: coordinator.showsBilingual ? "Show Translation Only" : "Show Side by Side",
                symbol: coordinator.showsBilingual ? "text.alignleft" : "rectangle.split.1x2"
            ) {
                coordinator.showsBilingual.toggle()
            }
            .disabled(coordinator.displayedResult == nil)
        } content: {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let reasoning = coordinator.reasoning {
                    TranslationReasoningRow(reasoning: reasoning, isThinking: coordinator.isThinking)
                }
                ZStack(alignment: .topLeading) {
                    if coordinator.displayedResult == nil {
                        Text(coordinator.isTranslating
                             ? String(localized: "Translating…") : String(localized: "Your translation appears here."))
                            .font(.system(size: coordinator.textSize))
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .padding(.top, Theme.Spacing.sm)
                            .allowsHitTesting(false)
                    }
                    TranslationResultText(
                        paragraphs: coordinator.displayedResult?.paragraphs ?? [],
                        bilingual: coordinator.showsBilingual, fontSize: coordinator.textSize)
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.md) {
                let engine = coordinator.displayedEngine
                Image(systemName: engine.symbol)
                    .foregroundStyle(Theme.Colors.primaryAction)
                    .accessibilityHidden(true)
                Text(engineTitle(engine, model: coordinator.displayedModelLabel, compact: true))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                if let languages = coordinator.displayedLanguages {
                    Text("\(languages.source) → \(languages.target)")
                        .lineLimit(1)
                        .fixedSize()
                }
                if coordinator.requiresConfiguration {
                    Button("Open Settings…", action: coordinator.openSettings)
                        .buttonStyle(.link)
                        .fixedSize()
                }
                Spacer(minLength: Theme.Spacing.sm)
                resultActions
            }
            if !coordinator.fallbackReason.isEmpty {
                Text(coordinator.fallbackReason)
                    .lineLimit(2)
                    .tooltip(coordinator.fallbackReason)
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.Colors.textTertiary)
    }

    private var resultActions: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button {
                coordinator.copy(coordinator.result?.text ?? "")
            } label: {
                Label("Copy Translation", systemImage: "doc.on.doc").lineLimit(1)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(coordinator.result == nil)
            Button(action: coordinator.pasteResult) {
                let title = coordinator.pasteDestinationName.map { String(localized: "Paste to \($0)") }
                    ?? String(localized: "Paste Translation")
                Label(title, systemImage: "arrow.up.doc")
                    .lineLimit(1)
                    .help(title)
            }
            .keyboardShortcut(.return, modifiers: [.command, .shift])
            .disabled(!coordinator.canPasteResult || coordinator.isComposingSource)
        }
        .buttonStyle(.modalAction(.standard, fillsWidth: false))
    }

    private func engineTitle(_ engine: TranslationEngine, model: String?, compact: Bool = false) -> String {
        guard engine == .ai, let model else { return engine.title }
        let title = compact ? String(localized: "AI") : engine.title
        return title + " · " + model
    }

    static func summary(of text: String) -> String {
        let characters = text.count
        let paragraphs = text.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }.count
        return String(localized: "\(characters) characters · \(paragraphs) paragraphs")
    }
}

private struct TranslationReasoningRow: View {
    let reasoning: String
    let isThinking: Bool

    @State private var expanded = false

    var body: some View {
        let title = isThinking ? String(localized: "Thinking…") : String(localized: "Thought")
        Group {
            if reasoning.isEmpty {
                Label(title, systemImage: "sparkles")
            } else {
                DisclosureGroup(isExpanded: $expanded) {
                    ScrollView {
                        Text(reasoning)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: Theme.Size.editorTextHeight / 2)
                    .scrollBounceBehavior(.basedOnSize)
                } label: {
                    Text(title)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.controlSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.barControl))
    }
}

private struct TranslationPane<Tools: View, Content: View>: View {
    @ViewBuilder let tools: Tools
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) { tools }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

private struct TranslationToolButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        let label = NSLocalizedString(title, comment: "Translation toolbar")
        Button(action: action) {
            Image(systemName: symbol)
                .frame(minWidth: Theme.Size.translationTool, minHeight: Theme.Size.translationTool)
        }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.textSecondary)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .help(label)
            .accessibilityLabel(label)
    }
}

private struct TranslationLanguageMenu: View {
    @Binding var value: String
    let isTarget: Bool

    private var title: String {
        if isTarget && value == "auto" { return String(localized: "Auto · Chinese ↔ English") }
        let name = TranslationLanguage.all.first { $0.id == value }?.name ?? "Auto Detect"
        return NSLocalizedString(name, comment: "Translation language")
    }

    var body: some View {
        Menu {
            ForEach(TranslationLanguage.all) { language in
                Button {
                    value = language.id
                } label: {
                    let name = isTarget && language.id == "auto" ? "Auto · Chinese ↔ English" : language.name
                    if value == language.id {
                        Label(NSLocalizedString(name, comment: "Translation language"), systemImage: "checkmark")
                    } else {
                        Text(NSLocalizedString(name, comment: "Translation language"))
                    }
                }
            }
        } label: {
            HStack {
                Spacer()
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                Spacer()
            }
            .padding(.vertical, Theme.Spacing.md)
            .padding(.horizontal, Theme.Spacing.xl)
            .background(Theme.Colors.controlSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .menuIndicator(.hidden)
        .accessibilityLabel(isTarget ? String(localized: "Target Language") : String(localized: "Source Language"))
    }
}
