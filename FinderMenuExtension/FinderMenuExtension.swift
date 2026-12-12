import AppKit
import FinderSync
import OSLog

final class FinderMenuExtension: FIFinderSync {
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Tinycast", category: "Finder")
    private var items: [FinderMenuItem] = []
    private var selected: [String] = []
    private var directory = ""

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(filePath: "/", directoryHint: .isDirectory)]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        guard let folder = FinderBridge.container, let target = controller.targetedURL(), target.isFileURL else { return nil }
        let selection = menuKind == .contextualMenuForContainer ? [] : controller.selectedItemURLs() ?? []
        selected = selection.filter(\.isFileURL).map { $0.path(percentEncoded: false) }
        directory = target.path(percentEncoded: false)
        items.removeAll()
        do {
            let entries = try FinderBridge.readMenu(in: folder)
            let root = NSMenu()
            let group = root.addItem(withTitle: "Tinycast", action: nil, keyEquivalent: "")
            group.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)
            group.submenu = buildMenu(entries.filter { !$0.action.needsSelection || !selected.isEmpty })
            return root
        } catch {
            log.error("Could not load Finder menu: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    private func buildMenu(_ entries: [FinderMenuItem]) -> NSMenu {
        let menu = NSMenu()
        for entry in entries {
            let item = menu.addItem(withTitle: entry.title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
            if entry.children.isEmpty {
                item.action = #selector(performItem(_:))
                item.target = self
                item.tag = items.count + 1
                items.append(entry)
            } else {
                item.submenu = buildMenu(entry.children)
            }
        }
        return menu
    }

    @objc private func performItem(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag - 1), let folder = FinderBridge.container else { return }
        let item = items[sender.tag - 1]
        let command = FinderCommand(
            action: item.action, argument: item.argument, paths: selected, folder: directory, created: Date())
        do {
            let link = try FinderBridge.send(command, in: folder)
            let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.open([link], withApplicationAt: app, configuration: configuration) { [log] _, error in
                if let error { log.error("Finder request failed: \(error.localizedDescription, privacy: .private)") }
            }
        } catch {
            log.error("Could not send Finder request: \(error.localizedDescription, privacy: .private)")
        }
    }
}
