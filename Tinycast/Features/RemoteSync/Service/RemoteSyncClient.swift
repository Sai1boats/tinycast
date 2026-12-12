import CryptoKit
import Foundation
import Security

struct RemoteSyncClient: Sendable {
    enum Failure: LocalizedError {
        case configuration, token, response, http(Int), changed, serverUpgrade
        var errorDescription: String? {
            switch self {
            case .configuration: String(localized: "Check the server URL and certificate fingerprint.")
            case .token: String(localized: "Save a sync token for this server.")
            case .response: String(localized: "The sync server returned an invalid response.")
            case .http(let status): String(localized: "The sync server returned HTTP \(status).")
            case .changed: String(localized: "Tinycast will retry syncing the latest changes.")
            case .serverUpgrade: String(localized: "Update the sync server to sync planned dates and Pomodoro sessions.")
            }
        }
    }

    let origin: URL
    private let token: String
    private let session: URLSession

    init(config: RemoteSyncConfig, token: String) throws {
        guard let url = config.origin, let host = url.host, config.credentialScope != nil else {
            throw Failure.configuration
        }
        self.origin = url
        self.token = token
        let options = URLSessionConfiguration.ephemeral
        options.urlCache = nil
        options.urlCredentialStorage = nil
        options.httpCookieStorage = nil
        options.httpShouldSetCookies = false
        options.waitsForConnectivity = false
        options.timeoutIntervalForRequest = 30
        let delegate = SessionDelegate(host: host, pin: RemoteSyncConfig.fingerprint(config.pinnedCertSHA256))
        session = URLSession(configuration: options, delegate: delegate, delegateQueue: nil)
    }

    func close() { session.invalidateAndCancel() }

    private final class SessionDelegate: NSObject, URLSessionTaskDelegate {
        let host: String
        let pin: String?

        init(host: String, pin: String?) {
            self.host = host
            self.pin = pin
        }

        func urlSession(
            _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
            completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
        ) {
            guard let pin, challenge.protectionSpace.host == host,
                challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                let trust = challenge.protectionSpace.serverTrust
            else {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
                let anchor = chain.first(where: {
                    RemoteSyncDigest.hex(SecCertificateCopyData($0) as Data) == pin
                }),
                SecTrustSetAnchorCertificates(trust, [anchor] as CFArray) == errSecSuccess,
                SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
                SecTrustEvaluateWithError(trust, nil)
            else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private func request(_ path: [String], _ method: String = "GET", query: [URLQueryItem] = []) -> URLRequest
    {
        let url = (["api", "v1"] + path).reduce(origin) { $0.appending(component: $1) }
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query))
        request.httpMethod = method
        if path != ["health"] { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return request
    }

    private func data(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw Failure.response }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 409,
                let conflict = try? JSONDecoder().decode(RemoteNoteConflict.self, from: data)
            {
                throw conflict
            }
            throw Failure.http(http.statusCode)
        }
        return data
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        try JSONDecoder().decode(T.self, from: await data(request))
    }

    private func json<T: Encodable>(
        _ path: [String], _ method: String, _ value: T,
        query: [URLQueryItem] = [], encoder: JSONEncoder = JSONEncoder()
    ) throws -> URLRequest {
        var request = request(path, method, query: query)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(value)
        return request
    }

    func health() async throws -> RemoteHealthResponse { try await send(request(["health"])) }

    func verifyAuth() async throws -> Bool {
        struct Auth: Decodable { let verified: Bool }
        let result: Auth = try await send(request(["auth", "verify"], "POST"))
        return result.verified
    }

    func notes() async throws -> RemoteNotesListResponse {
        try await send(request(["notes"], query: [URLQueryItem(name: "include_deleted", value: "1")]))
    }

    func note(_ filename: String) async throws -> RemoteNoteDocument {
        try await send(request(["notes", filename]))
    }

    func putNote(_ filename: String, _ edit: RemoteNotePutRequest) async throws -> RemoteNoteReceipt {
        try await send(json(["notes", filename], "PUT", edit))
    }

    func pin(_ filename: String, pinned: Bool) async throws {
        _ = try await data(json(["notes", filename, "pin"], "PATCH", ["pinned": pinned]))
    }

    func deleteNote(_ filename: String) async throws {
        _ = try await data(request(["notes", filename], "DELETE"))
    }

    func uploadAsset(_ bytes: Data, filename: String) async throws -> RemoteAssetUploadResponse {
        var req = request(
            ["notes", "assets"], "POST", query: [URLQueryItem(name: "filename", value: filename)])
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.httpBody = bytes
        return try await send(req)
    }

    func downloadAsset(_ name: String) async throws -> Data {
        try await data(request(["notes", "assets", name]))
    }

    func hasAsset(_ name: String) async throws -> Bool {
        var req = request(["notes", "assets", name])
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        do {
            _ = try await data(req)
            return true
        } catch Failure.http(404) { return false }
    }

    func todos(includeNoteLinks: Bool = true) async throws -> RemoteTodoBoardResponse {
        try await send(request(["todos"], query: todoQuery(includeNoteLinks: includeNoteLinks)))
    }

    func putTodos(
        _ board: RemoteTodoBoardPutRequest, includesPlannedDay: Bool = false, includeNoteLinks: Bool = true
    ) async throws -> RemoteTodoBoardResponse {
        let encoder = JSONEncoder()
        encoder.userInfo[RemoteTodoItem.includesPlannedDay] = includesPlannedDay
        encoder.userInfo[RemoteTodoItem.includesSourceNote] = includesPlannedDay && includeNoteLinks
        return try await send(json(
            ["todos"], "PUT", board, query: todoQuery(includeNoteLinks: includeNoteLinks), encoder: encoder))
    }

    private func todoQuery(includeNoteLinks: Bool) -> [URLQueryItem] {
        includeNoteLinks ? [] : [URLQueryItem(name: "include_note_links", value: "false")]
    }

    func pomodoro() async throws -> RemotePomodoroState { try await send(request(["pomodoro"])) }

    func putPomodoro(_ value: RemotePomodoroState) async throws -> RemotePomodoroState {
        try await send(json(["pomodoro"], "PUT", value))
    }

    func heartbeat(id: String, name: String, app: String) async throws {
        let body = ["device_id": id, "device_name": name, "platform": "macOS", "app": app]
        _ = try await data(json(["devices", "heartbeat"], "POST", body))
    }

    func listen(onEvent: @Sendable (String, String) async -> Void) async throws {
        var req = request(["events"])
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            http.mimeType == "text/event-stream"
        else { throw Failure.response }
        await onEvent("connected", "")
        var parser = RemoteEventParser()
        for try await byte in bytes {
            try Task.checkCancellation()
            if let event = try parser.consume(byte) { await onEvent(event.name, event.data) }
        }
    }
}

enum RemoteSyncDigest {
    static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
