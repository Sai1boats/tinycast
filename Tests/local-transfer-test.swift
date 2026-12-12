import Foundation
import Network

@main
struct LocalTransferTest {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func main() async throws {
        try validatePolicy()
        try await roundTrip()
        try await shareSelection()
        try await writeWithoutOverwrite()
        try await expires()
        print("PASS  Local transfer HTTP, bidirectional payloads, save safety, teardown and expiration.")
    }

    private static func validatePolicy() throws {
        let host = "192.168.1.2:54321"
        let token = String(repeating: "a", count: 48)
        let prefix = "/\(token)/"
        let local = "Host: \(host)\r\n"
        let origin = "Origin: http://\(host)\r\n"
        let upload = origin + "X-Tinycast-Transfer: 1\r\nContent-Type: application/octet-stream\r\n"
        func check(_ line: String, _ fields: String, _ expected: LocalTransferHTTP.Status?) throws {
            let data = Data((line + " HTTP/1.1\r\n" + (local + fields).dropLast()).utf8)
            do {
                _ = try LocalTransferHTTP.Request(header: data, host: host, token: token)
                try expect(expected == nil, "accepted invalid request")
            } catch let status as LocalTransferHTTP.Status {
                try expect(status == expected, "\(line): status \(status) did not match \(String(describing: expected))")
            }
        }
        try check("GET \(prefix)", "", nil)
        try check("GET /invalid/", "", .notFound)
        try check("GET \(prefix)", "Host: invalid\r\n", .badRequest)
        try check("GET \(prefix)", "Sec-Fetch-Site: cross-site\r\n", .forbidden)
        try check("GET \(prefix)", "Origin: https://other.example\r\n", .forbidden)
        try check("GET \(prefix)", "Transfer-Encoding: chunked\r\n", .badRequest)
        try check("GET \(prefix)", "Content-Length: 4\r\n", .badRequest)
        try check("GET \(prefix)items", "", .forbidden)
        try check("GET \(prefix)items", "X-Tinycast-Transfer: 1\r\n", nil)
        try check("POST \(prefix)send-text", "Content-Length: 3\r\n", .forbidden)
        try check("POST \(prefix)send-text", upload + "Content-Length: 3\r\n", nil)
        try check("POST \(prefix)send-text", upload + "Content-Length: 65537\r\n", .tooLarge)
        try check("POST \(prefix)send-text", upload + "Content-Length: -1\r\n", .badRequest)
        let namedFile = upload + "Content-Length: 3\r\nX-Tinycast-Filename: "
        try check("POST \(prefix)send-file", namedFile + "notes.txt\r\n", nil)
        try check("POST \(prefix)send-file", namedFile + "..%2Fsecret\r\n", .badRequest)
        try check("POST \(prefix)send-file", namedFile + "bad%0d%0aheader\r\n", .badRequest)
        try check("POST \(prefix)send-file", namedFile + "wrong%5Cpreamble\r\n", .badRequest)
        try check("POST \(prefix)send-file", namedFile + "evil%E2%80%AExxx\r\n", .badRequest)
        try check("GET \(prefix)file/%2Fetc%2Fpasswd", "", .notFound)
        let subnet = LocalTransferNetwork(interface: "en0", address: .init("192.168.1.2") ?? .any, netmask: 0xFFFFFF00)
        try expect(subnet.contains(.hostPort(host: "192.168.1.10", port: .http)), "rejects neighboring IP")
        try expect(!subnet.contains(.hostPort(host: "192.168.2.10", port: .http)), "accepts a different subnet")
        try expect(!subnet.contains(.hostPort(host: "8.8.8.8", port: .http)), "accepts public IP")
    }

    @MainActor
    private static func roundTrip() async throws {
        let web = browser()
        defer { web.invalidateAndCancel() }
        let session = try LocalTransferSession(network: loopback)
        defer { session.stop() }
        let link = try await ready(session)
        try expect(link.pathComponents.last?.count == 48, "session token length")
        let (page, pageResponse) = try await request(web, link)
        let html = String(bytes: page, encoding: .utf8) ?? ""
        try expect(pageResponse.statusCode == 200 && html.contains("type=\"file\""), "phone page")
        try expect(pageResponse.value(forHTTPHeaderField: "Cache-Control") == "no-store", "page can be cached")
        try expect(pageResponse.value(forHTTPHeaderField: "Content-Security-Policy")?.contains("frame-ancestors 'none'") == true,
                   "page can be framed")

        let text = "  中文\n🙂 & <b>plain</b>\n"
        let textItem = LocalTransferItem(kind: .text, name: "", data: Data(text.utf8))
        let photo = LocalTransferItem(kind: .file, name: "猫 🐈.png", data: png, previewPNG: png)
        try expect(session.share(textItem) && session.share(photo), "cannot select outgoing items")
        let (list, listing) = try await request(web, link.appending(path: "items"))
        let decoded = try JSONSerialization.jsonObject(with: list) as? [[String: Any]]
        try expect(listing.statusCode == 200 && decoded?.count == 2, "outgoing list")
        try expect(decoded?[1]["name"] as? String == photo.name && decoded?[1]["preview"] as? Bool == true,
                   "file listing metadata")
        let (plain, textResponse) = try await request(web, link.appending(path: "text/" + textItem.id.uuidString))
        try expect(textResponse.statusCode == 200 && plain == textItem.data, "outgoing text changed")
        let (preview, imageResponse) = try await request(web, link.appending(path: "preview/" + photo.id.uuidString))
        try expect(imageResponse.value(forHTTPHeaderField: "Content-Type") == "image/png" && preview == png,
                   "outgoing image preview")
        let fileLink = link.appending(path: "file/" + photo.id.uuidString)
        let (file, fileResponse) = try await request(web, fileLink)
        try expect(fileResponse.statusCode == 200 && file == photo.data, "downloaded bytes changed")
        let disposition = fileResponse.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        try expect(disposition.hasPrefix("attachment;") && disposition.contains("%E7%8C%AB"), "attachment name lost")
        session.removeOutgoing(photo.id)
        let (_, removed) = try await request(web, fileLink)
        try expect(removed.statusCode == 404, "removed file still accessible")

        let textStatus = try await upload(web, link, route: "send-text", data: Data(text.utf8))
        let fileStatus = try await upload(web, link, route: "send-file", data: png, name: "%E7%8C%AB.png")
        try expect(textStatus == 201 && fileStatus == 201, "upload failed")
        try expect(session.incoming.count == 2 && session.incoming[0].text == text, "incoming text changed")
        try expect(session.incoming[1].name == "猫.png" && session.incoming[1].previewPNG != nil, "incoming image")
        let (_, privateItem) = try await request(web, link.appending(path: "file/" + session.incoming[1].id.uuidString))
        try expect(privateItem.statusCode == 404, "incoming items available to other devices")

        for _ in 2..<LocalTransferItem.itemLimit {
            let response = try await upload(web, link, route: "send-file", data: Data(), name: "empty.txt")
            try expect(response == 201, "zero-byte file rejected")
        }
        let fullStatus = try await upload(web, link, route: "send-text", data: Data("queued".utf8))
        try expect(fullStatus == 409, "inbox item limit missing")
        session.removeIncoming(session.incoming[0].id)

        guard let port = link.port, let localPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            throw Failure(description: "invalid listener port")
        }
        let stalled = NetworkConnection(to: .hostPort(host: .ipv4(.loopback), port: localPort)) { TCP() }
        let base = "http://127.0.0.1:\(port)"
        let headers = """
            POST \(link.path.hasSuffix("/") ? link.path : link.path + "/")send-text HTTP/1.1\r
            Host: 127.0.0.1:\(port)\r
            Origin: \(base)\r
            X-Tinycast-Transfer: 1\r
            Content-Type: application/octet-stream\r
            Content-Length: 100\r
            \r

            """
        try await stalled.send(Data(headers.utf8))
        try await Task.sleep(for: .milliseconds(25))
        session.stop()
        let response = try? await stalled.receive(atMost: 100).content
        try expect(response?.isEmpty != false, "stopping a session left a connection alive")
        try expect(session.state == .ended(.stopped) && session.incoming.isEmpty && session.outgoing.isEmpty, "stop leaked data")
        let stopped = try? await request(web, link)
        try expect(stopped == nil, "listener still running")
    }

    @MainActor
    private static func expires() async throws {
        let web = browser()
        defer { web.invalidateAndCancel() }
        let session = try LocalTransferSession(network: loopback, lifetime: .seconds(1))
        defer { session.stop() }
        let link = try await ready(session)
        try await Task.sleep(until: session.deadline + .milliseconds(100), clock: .continuous)
        try expect(session.state == .ended(.expired), "session does not expire")
        let expired = try? await request(web, link)
        try expect(expired == nil, "expired listener still running")
    }

    @MainActor
    private static func shareSelection() async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(component: "tinycast-transfer-" + UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let first = directory.appending(component: "猫 #1.txt")
        let second = directory.appending(component: "test.txt")
        try Data("first".utf8).write(to: first)
        try Data("second".utf8).write(to: second)
        let selection = try await LocalTransferFiles.read([second, first], queued: [])
        try expect(selection.map(\.name) == [second.lastPathComponent, first.lastPathComponent], "selection order")
        let session = try LocalTransferSession(network: loopback, files: selection)
        defer { session.stop() }
        let link = try await ready(session)
        let web = browser()
        defer { web.invalidateAndCancel() }
        try Data("changed".utf8).write(to: first)
        let (download, response) = try await request(web, link.appending(path: "file/" + selection[1].id.uuidString))
        try expect(response.statusCode == 200 && download == Data("first".utf8), "confirmed snapshot changed")
        let invalid = LocalTransferItem(kind: .file, name: "../invalid", data: Data())
        try expect(!session.share([selection[0], invalid]) && session.outgoing.count == 2, "partial invalid share")
        let excess = Array(repeating: first, count: LocalTransferItem.itemLimit - 1)
        let tooMany = try? await LocalTransferFiles.read(excess, queued: session.outgoing)
        try expect(tooMany == nil, "batch exceeded remaining queue slots")
        let overflow = try? await LocalTransferFiles.read(first, remaining: 6)
        try expect(overflow == nil, "batch exceeded remaining byte limit")
        let badBatch = try? await LocalTransferFiles.read([first, directory], queued: session.outgoing)
        try expect(badBatch == nil && session.outgoing.count == 2, "invalid batch published a partial selection")
        let more = try await LocalTransferFiles.read([first, second], queued: session.outgoing)
        try expect(session.share(more) && session.outgoing.count == 4, "cannot add selection to active session")
        try expect(!session.share(selection + more + more) && session.outgoing.count == 4, "queue overflow")
        session.stop()
        try expect(!session.share(more) && session.outgoing.isEmpty, "stopped session accepted files")
    }

    private static func writeWithoutOverwrite() async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(component: "tinycast-transfer-" + UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let item = LocalTransferItem(kind: .file, name: "hello.txt", data: Data("new".utf8))
        let original = directory.appending(component: item.name)
        try Data("old".utf8).write(to: original)
        let symlink = directory.appending(component: "hello 2.txt")
        try files.createSymbolicLink(at: symlink, withDestinationURL: original)
        let saved = try await LocalTransferFiles.write(item, into: directory)
        try expect(saved.lastPathComponent == "hello 3.txt", "file collision replaced an existing file or symlink")
        let originalContent = try Data(contentsOf: original)
        let savedContent = try Data(contentsOf: saved)
        try expect(originalContent == Data("old".utf8) && savedContent == item.data, "saved file data")
        let roundTrip = try await LocalTransferFiles.read(saved)
        try expect(roundTrip.data == item.data, "selected file could not be read")
        let linked = try? await LocalTransferFiles.read(symlink)
        try expect(linked == nil, "selected symlink followed")
        try expect(try files.contentsOfDirectory(atPath: directory.path).count == 3, "staging file leaked")
    }

    @MainActor
    private static func ready(_ session: LocalTransferSession) async throws -> URL {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if case .active(let link) = session.state { return link }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Failure(description: "listener failed to start")
    }

    private static let loopback = LocalTransferNetwork(interface: "lo0", address: .loopback, netmask: 0xFF000000)
    // 1 × 1 PNG with a valid checksum.
    private static let png = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=") ?? Data()

    private static func browser() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 3
        return URLSession(configuration: configuration)
    }

    private static func request(_ web: URLSession, _ url: URL) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "X-Tinycast-Transfer")
        return try await send(web, request)
    }

    private static func upload(
        _ web: URLSession, _ link: URL, route: String, data: Data, name: String? = nil
    ) async throws -> Int {
        var request = URLRequest(url: link.appending(path: route))
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("http://127.0.0.1:\(link.port ?? 0)", forHTTPHeaderField: "Origin")
        request.setValue("1", forHTTPHeaderField: "X-Tinycast-Transfer")
        request.setValue(name, forHTTPHeaderField: "X-Tinycast-Filename")
        return try await send(web, request).1.statusCode
    }

    private static func send(_ web: URLSession, _ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await web.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure(description: "non-HTTP response") }
        return (data, http)
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ description: String) throws {
        if try !condition() { throw Failure(description: description) }
    }
}
