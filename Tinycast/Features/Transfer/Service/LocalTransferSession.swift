import Foundation
import Network
import Observation
import Security

@MainActor @Observable
final class LocalTransferSession {
    enum EndReason: Equatable {
        case stopped
        case expired
        case networkUnavailable
    }

    enum State: Equatable {
        case starting
        case active(URL)
        case ended(EndReason)
    }

    static let lifetime: Duration = .seconds(15 * 60)
    private static let chunkSize = 64 * 1024
    private static let requestTimeout: Duration = .seconds(60)
    private static let maximumConnections = 8
    private static let startupTimeout: Duration = .seconds(15)

    private(set) var state = State.starting
    private(set) var incoming: [LocalTransferItem] = []
    private(set) var outgoing: [LocalTransferItem] = []
    let deadline: ContinuousClock.Instant

    private let network: LocalTransferNetwork
    private let token: String
    private let page: LocalTransferPage
    @ObservationIgnored private var listenerTask: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var connections = 0
    @ObservationIgnored private var requestCount = 0
    @ObservationIgnored private var rateWindow = ContinuousClock.now
    @ObservationIgnored private var reservedBytes = 0
    @ObservationIgnored private var reservedCount = 0

    var canShare: Bool {
        isActive && outgoing.count < LocalTransferItem.itemLimit
    }

    var isActive: Bool {
        if case .active = state { return ContinuousClock.now < deadline }
        return false
    }

    init(
        network: LocalTransferNetwork, lifetime: Duration = LocalTransferSession.lifetime,
        files: [LocalTransferItem] = []
    ) throws {
        guard files.allSatisfy({ $0.kind == .file }), Self.accepts(files, queued: []) else {
            throw LocalTransferFiles.Failure.queueFull
        }
        outgoing = files
        self.network = network
        deadline = ContinuousClock.now + lifetime
        var random = [UInt8](repeating: 0, count: 24)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else {
            throw LocalTransferHTTP.Status.unavailable
        }
        token = random.map { String(format: "%02x", $0) }.joined()
        page = LocalTransferPage()
        let builder = NWParametersBuilder.parameters { TCP() }
            .localEndpoint(.hostPort(host: .ipv4(network.address), port: .any))
            .localOnly(true)
        let listener = try NetworkListener(using: builder)
        listenerTask = Task { [weak self] in
            do {
                try await listener.onStateUpdate { [weak self] listener, state in
                    self?.listenerChanged(state, port: listener.port)
                }.run { [weak self] connection in
                    await self?.admit(connection)
                }
                if !Task.isCancelled { self?.stop(.networkUnavailable) }
            } catch {
                if !Task.isCancelled { self?.stop(.networkUnavailable) }
            }
        }
        let deadline = deadline
        let mustStartBy = ContinuousClock.now + Self.startupTimeout
        expiryTask = Task { [weak self] in
            while !Task.isCancelled, ContinuousClock.now < deadline {
                do {
                    try await Task.sleep(until: min(.now + .seconds(2), deadline), clock: .continuous)
                } catch { return }
                guard let self else { return }
                let failedToStart = self.state == .starting && ContinuousClock.now >= mustStartBy
                if failedToStart || (!network.address.isLoopback && !LocalTransferNetwork.available().contains(network)) {
                    self.stop(.networkUnavailable)
                    return
                }
            }
            if !Task.isCancelled { self?.stop(.expired) }
        }
    }

    deinit {
        listenerTask?.cancel()
        expiryTask?.cancel()
    }

    func stop(_ reason: EndReason = .stopped) {
        if case .ended = state { return }
        state = .ended(reason)
        listenerTask?.cancel()
        expiryTask?.cancel()
        listenerTask = nil
        expiryTask = nil
        incoming.removeAll()
        outgoing.removeAll()
    }

    func share(_ item: LocalTransferItem) -> Bool {
        share([item])
    }

    func share(_ items: [LocalTransferItem]) -> Bool {
        guard isActive, !items.isEmpty, Self.accepts(items, queued: outgoing) else { return false }
        outgoing.append(contentsOf: items)
        return true
    }

    private static func accepts(_ items: [LocalTransferItem], queued: [LocalTransferItem]) -> Bool {
        guard items.count <= LocalTransferItem.itemLimit - queued.count,
            total(queued) + total(items) <= LocalTransferItem.queueLimit else { return false }
        return items.allSatisfy { item in
            switch item.kind {
            case .text:
                item.data.count <= LocalTransferItem.textLimit
                    && !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .file:
                item.data.count <= LocalTransferItem.fileLimit && LocalTransferItem.validFileName(item.name)
            }
        }
    }

    func removeOutgoing(_ id: UUID) {
        outgoing.removeAll { $0.id == id }
    }

    func removeIncoming(_ id: UUID) {
        incoming.removeAll { $0.id == id }
    }

    private func listenerChanged(_ state: NetworkListener<TCP>.State, port: NWEndpoint.Port?) {
        if case .ended = self.state { return }
        switch state {
        case .ready:
            guard let port, let url = URL(string: "http://\(network.host):\(port.rawValue)/\(token)/") else {
                stop(.networkUnavailable)
                return
            }
            self.state = .active(url)
        case .failed, .cancelled:
            stop(.networkUnavailable)
        default:
            break
        }
    }

    private func admit(_ connection: NetworkConnection<TCP>) async {
        guard isActive, network.contains(connection.remoteEndpoint), connections < Self.maximumConnections else { return }
        let now = ContinuousClock.now
        if rateWindow.duration(to: now) >= .seconds(10) {
            rateWindow = now
            requestCount = 0
        }
        guard requestCount < 80 else { return }
        requestCount += 1
        connections += 1
        defer { connections -= 1 }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in await self?.handle(connection) }
            group.addTask { try? await Task.sleep(for: Self.requestTimeout) }
            await group.next()
            group.cancelAll()
        }
    }

    private func handle(_ connection: NetworkConnection<TCP>) async {
        guard case .active(let url) = state, let port = url.port else { return }
        let host = "\(network.host):\(port)"
        do {
            let (request, initial) = try await readHeader(connection, host: host)
            try Task.checkCancellation()
            guard isActive else { return }
            let response = try await respond(to: request, initial: initial, connection: connection)
            try Task.checkCancellation()
            if isActive { try await send(response, outgoingID: request.route.outgoingID, over: connection) }
        } catch let error as LocalTransferHTTP.Status {
            if isActive { try? await send(.init(status: error), over: connection) }
        } catch {
            // A disconnected peer has no response channel.
        }
    }

    private func readHeader(
        _ connection: NetworkConnection<TCP>, host: String
    ) async throws -> (LocalTransferHTTP.Request, Data) {
        var data = Data()
        while data.count < LocalTransferHTTP.headerLimit + LocalTransferHTTP.headerEnd.count {
            try Task.checkCancellation()
            let remaining = LocalTransferHTTP.headerLimit + LocalTransferHTTP.headerEnd.count - data.count
            let scanFrom = max(0, data.count - LocalTransferHTTP.headerEnd.count + 1)
            let message = try await connection.receive(atMost: remaining)
            data.append(message.content)
            if let end = data.range(of: LocalTransferHTTP.headerEnd, in: scanFrom..<data.count) {
                let request = try LocalTransferHTTP.Request(header: data[..<end.lowerBound], host: host, token: token)
                return (request, data[end.upperBound...])
            }
            if message.metadata.endOfStream || message.content.isEmpty { break }
        }
        throw LocalTransferHTTP.Status.badRequest
    }

    private func respond(
        to request: LocalTransferHTTP.Request, initial: Data, connection: NetworkConnection<TCP>
    ) async throws -> LocalTransferHTTP.Response {
        guard initial.count <= request.length else { throw LocalTransferHTTP.Status.badRequest }
        switch request.route {
        case .page:
            return page.response()
        case .items:
            let summaries = outgoing.map {
                Summary(id: $0.id, kind: $0.kind, name: $0.name, size: $0.data.count, preview: $0.previewPNG != nil)
            }
            return .init(type: "application/json; charset=utf-8", body: try JSONEncoder().encode(summaries))
        case .text(let id):
            guard let item = outgoing.first(where: { $0.id == id && $0.kind == .text })
            else { throw LocalTransferHTTP.Status.notFound }
            return .init(body: item.data)
        case .file(let id):
            guard let item = outgoing.first(where: { $0.id == id && $0.kind == .file })
            else { throw LocalTransferHTTP.Status.notFound }
            return .download(item)
        case .preview(let id):
            guard let data = outgoing.first(where: { $0.id == id })?.previewPNG
            else { throw LocalTransferHTTP.Status.notFound }
            return .init(type: "image/png", body: data)
        case .upload(let kind, let name):
            return try await receive(kind: kind, name: name, length: request.length, initial: initial, over: connection)
        }
    }

    private func receive(
        kind: LocalTransferItem.Kind, name: String, length: Int, initial: Data, over connection: NetworkConnection<TCP>
    ) async throws -> LocalTransferHTTP.Response {
        guard incoming.count + reservedCount < LocalTransferItem.itemLimit,
            Self.total(incoming) + reservedBytes + length <= LocalTransferItem.queueLimit
        else { throw LocalTransferHTTP.Status.conflict }
        reservedCount += 1
        reservedBytes += length
        defer {
            reservedCount -= 1
            reservedBytes -= length
        }
        var body = Data(initial)
        body.reserveCapacity(length)
        while body.count < length {
            try Task.checkCancellation()
            guard isActive else { throw CancellationError() }
            let message = try await connection.receive(atMost: min(Self.chunkSize, length - body.count))
            body.append(message.content)
            if message.content.isEmpty || (message.metadata.endOfStream && body.count < length) {
                throw LocalTransferHTTP.Status.badRequest
            }
        }
        let preview: Data?
        if kind == .text {
            guard let text = String(bytes: body, encoding: .utf8),
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw LocalTransferHTTP.Status.badRequest }
            preview = nil
        } else {
            preview = await LocalTransferFiles.thumbnail(body)
        }
        try Task.checkCancellation()
        guard isActive else { throw CancellationError() }
        incoming.append(LocalTransferItem(kind: kind, name: name, data: body, previewPNG: preview))
        return .init(status: .created)
    }

    private func send(
        _ response: LocalTransferHTTP.Response, outgoingID: UUID? = nil, over connection: NetworkConnection<TCP>
    ) async throws {
        try Task.checkCancellation()
        guard response.status != .ok || canSend(outgoingID) else { return }
        try await connection.send(response.header, endOfStream: response.body.isEmpty)
        let data = response.body
        var start = data.startIndex
        while start < data.endIndex {
            try Task.checkCancellation()
            guard canSend(outgoingID) else { throw CancellationError() }
            let end = min(start + Self.chunkSize, data.endIndex)
            try await connection.send(data[start..<end], endOfStream: end == data.endIndex)
            start = end
        }
    }

    private func canSend(_ id: UUID?) -> Bool {
        guard let id else { return isActive }
        return isActive && outgoing.contains { $0.id == id }
    }

    private static func total(_ items: [LocalTransferItem]) -> Int {
        items.reduce(0) { $0 + $1.data.count }
    }

    private struct Summary: Encodable {
        let id: UUID
        let kind: LocalTransferItem.Kind
        let name: String
        let size: Int
        let preview: Bool
    }
}
