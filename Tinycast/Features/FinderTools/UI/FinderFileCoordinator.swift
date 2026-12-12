import AppKit

@MainActor
final class FinderFileCoordinator {
    private typealias Service = FinderFileService

    private unowned let core: AppCore
    private var cutItems: [Service.Item] = []
    private var operation: Task<Void, Never>?
    private var generation = 0

    init(core: AppCore) {
        self.core = core
    }

    func create(_ kind: String, in folder: URL) {
        guard let document = FinderDocument(rawValue: kind) else {
            core.showMessage(String(localized: "Unknown document type"), tone: .danger)
            return
        }
        run {
            let file = try await Service.create(document, in: folder)
            return .created(file)
        }
    }

    func move(_ urls: [URL], to folder: URL) {
        transfer(urls, to: folder, moving: true)
    }

    func copy(_ urls: [URL], to folder: URL) {
        transfer(urls, to: folder, moving: false)
    }

    func cut(_ urls: [URL]) {
        if operation == nil { cutItems.removeAll() }
        run {
            .cut(try await Service.capture(urls))
        }
    }

    func paste(in folder: URL) {
        let items = cutItems
        guard !items.isEmpty else {
            core.showMessage(String(localized: "Cut files in Tinycast first"), tone: .danger)
            return
        }
        run(progress: String(localized: "Moving files…")) {
            .transferred(try await Service.transfer(items, to: folder, moving: true), paste: true)
        }
    }

    func stop() {
        generation += 1
        if operation != nil { core.hideProgress() }
        operation?.cancel()
        operation = nil
        cutItems.removeAll()
    }

    private func transfer(_ urls: [URL], to folder: URL, moving: Bool) {
        run(progress: moving ? String(localized: "Moving files…") : String(localized: "Copying files…")) {
            let items = try await Service.capture(urls)
            return .transferred(try await Service.transfer(items, to: folder, moving: moving), paste: false)
        }
    }

    private enum Outcome {
        case created(URL)
        case cut([Service.Item])
        case transferred(Service.Result, paste: Bool)
    }

    private func run(progress: String? = nil, work: @escaping @MainActor () async throws -> Outcome) {
        guard operation == nil else {
            core.showMessage(String(localized: "Another file operation is in progress"), tone: .danger)
            return
        }
        generation += 1
        let current = generation
        operation = Task { [weak self] in
            let result: Result<Outcome, Error>
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            guard let self, generation == current else { return }
            operation = nil
            if progress != nil { core.hideProgress() }
            // A cancelled paste can already have committed earlier items.
            if case .success(.transferred(let report, paste: true)) = result {
                cutItems = report.pending
            }
            guard !Task.isCancelled else {
                core.showMessage(String(localized: "File operation stopped"), tone: .danger)
                return
            }
            finish(result)
        }
        if let progress {
            core.showProgress(progress) { [weak self] in
                guard let self, generation == current else { return }
                operation?.cancel()
            }
        }
    }

    private func finish(_ result: Result<Outcome, Error>) {
        switch result {
        case .failure(let error):
            core.showMessage(error.localizedDescription, tone: .danger)
        case .success(.created(let url)):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case .success(.cut(let items)):
            cutItems = items
            core.showMessage(String(localized: "Ready to paste in Tinycast"))
        case .success(.transferred(let report, _)):
            if let failure = report.failure {
                core.showMessage(String(localized: "Skipped \(report.pending.count) · \(failure)"), tone: .danger)
            } else {
                core.showMessage(String(localized: "File transfer complete"))
            }
        }
    }
}
